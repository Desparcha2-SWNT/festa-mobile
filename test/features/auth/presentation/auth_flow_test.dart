import 'package:festa/app/festa_app.dart';
import 'package:festa/core/network/api_exception.dart';
import 'package:festa/features/auth/application/auth_providers.dart';
import 'package:festa/features/auth/domain/account.dart';
import 'package:festa/features/events/application/events_providers.dart';
import 'package:festa/features/location/application/location_providers.dart';
import 'package:festa/features/location/domain/location_consent.dart';
import 'package:festa/features/merchant/application/merchant_providers.dart';
import 'package:festa/features/merchant/domain/merchant_profile.dart';
import 'package:festa/features/passes/data/passes_cache.dart';
import 'package:festa/features/passes/domain/pass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../../support/fakes.dart';

void main() {
  late MockAuthApi api;
  late MockMerchantApi merchantApi;
  late InMemoryTokenStorage storage;
  late InMemoryPassesCache passesCache;

  setUpAll(() {
    registerFallbackValue(AccountType.user);
    registerFallbackValue(testMerchantDraft);
  });

  setUp(() {
    api = MockAuthApi();
    merchantApi = MockMerchantApi();
    storage = InMemoryTokenStorage();
    passesCache = InMemoryPassesCache();
  });

  Future<void> pumpApp(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authApiProvider.overrideWithValue(api),
          merchantApiProvider.overrideWithValue(merchantApi),
          tokenStorageProvider.overrideWithValue(storage),
          passesCacheProvider.overrideWithValue(passesCache),
          // La cuenta de prueba ya decidió sobre su ubicación: estas pruebas son del flujo de auth.
          locationConsentStoreProvider.overrideWithValue(
            InMemoryLocationConsentStore()
              ..consents[testAccount.id] = const StoredLocationConsent(decision: LocationConsent.granted, synced: true),
          ),
          deviceLocationProvider.overrideWithValue(FakeDeviceLocation()),
        ],
        child: const FestaApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
  }

  void stubLogin(Future<Never> Function() failure) => when(
    () => api.login(
      email: any(named: 'email'),
      password: any(named: 'password'),
    ),
  ).thenAnswer((_) => failure());

  testWidgets('sin sesión guardada abre el login', (tester) async {
    await pumpApp(tester);

    expect(find.text('Iniciar sesión'), findsOneWidget);
  });

  testWidgets('el login no ofrece Google: quedó fuera del MVP (SCRUM-136)', (tester) async {
    await pumpApp(tester);

    expect(find.text('Continuar con Google'), findsNothing);
    expect(find.byKey(const Key('login.google')), findsNothing);
  });

  testWidgets('con sesión guardada entra directo al inicio', (tester) async {
    storage.refreshToken = 'refresh-0';
    when(() => api.refresh('refresh-0')).thenAnswer((_) async => testSession());

    await pumpApp(tester);

    expect(find.text('Hola, Ana'), findsOneWidget);
  });

  testWidgets('Explorar lista los planes cercanos, no solo el saludo', (tester) async {
    storage.refreshToken = 'refresh-0';
    when(() => api.refresh('refresh-0')).thenAnswer((_) async => testSession());

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authApiProvider.overrideWithValue(api),
          merchantApiProvider.overrideWithValue(merchantApi),
          tokenStorageProvider.overrideWithValue(storage),
          passesCacheProvider.overrideWithValue(passesCache),
          locationConsentStoreProvider.overrideWithValue(
            InMemoryLocationConsentStore()
              ..consents[testAccount.id] = const StoredLocationConsent(decision: LocationConsent.granted, synced: true),
          ),
          deviceLocationProvider.overrideWithValue(FakeDeviceLocation()),
          exploreEventsProvider.overrideWith(
            (ref) async => ExploreEvents(
              events: [
                testEvent(id: 'e1'),
                testEvent(id: 'e2', title: 'Noche de jazz'),
              ],
            ),
          ),
        ],
        child: const FestaApp(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();

    expect(find.text('Planes cerca de ti'), findsOneWidget);
    expect(find.text('Noche de jazz'), findsOneWidget);
  });

  testWidgets('si la app abre sin señal, desde el login se llega al QR guardado (SCRUM-91)', (tester) async {
    storage.refreshToken = 'refresh-0';
    when(() => api.refresh('refresh-0'))
        .thenThrow(const ApiException(code: ApiException.networkError, message: 'Sin conexión.'));
    await passesCache.save(testAccount.id, [
      Pass(
        passId: 'p1',
        eventId: 'e1',
        eventTitle: 'Noche de jazz',
        status: PassStatus.valid,
        ticket: false,
        eventStartsAt: DateTime(2030, 11, 14, 15, 5),
        eventEndsAt: DateTime(2030, 11, 14, 18, 5),
        qr: 'FESTA1.qr',
      ),
    ], DateTime(2030, 11, 13, 20, 30));

    await pumpApp(tester);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    // El token sigue guardado para cuando vuelva la señal.
    expect(storage.refreshToken, 'refresh-0');

    await tester.ensureVisible(find.byKey(const Key('login.savedPasses')));
    await tester.tap(find.byKey(const Key('login.savedPasses')));
    await tester.pumpAndSettle();
    expect(find.text('Mis entradas guardadas'), findsOneWidget);
    expect(find.byKey(const Key('passes.offline')), findsOneWidget);

    await tester.tap(find.byKey(const Key('passes.item.p1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('passes.qr')), findsOneWidget);
  });

  testWidgets('al entrar una cuenta se borran las entradas guardadas de otra (SCRUM-91)', (tester) async {
    when(() => api.login(email: 'ana@escuelaing.edu.co', password: 'festa123')).thenAnswer((_) async => testSession());
    await passesCache.save('otra-cuenta', [], DateTime(2030, 11, 13));

    await pumpApp(tester);
    await tester.enterText(find.byKey(const Key('login.email')), 'ana@escuelaing.edu.co');
    await tester.enterText(find.byKey(const Key('login.password')), 'festa123');
    await tester.ensureVisible(find.byKey(const Key('login.submit')));
    await tester.tap(find.byKey(const Key('login.submit')));
    await tester.pumpAndSettle();

    expect(passesCache.copies.containsKey('otra-cuenta'), isFalse);
  });

  testWidgets('sin entradas guardadas el login no muestra el acceso', (tester) async {
    await pumpApp(tester);

    expect(find.byKey(const Key('login.savedPasses')), findsNothing);
  });

  testWidgets('una cuenta del equipo Festa ve la entrada a «Revisión de comercios» en el inicio (SCRUM-61)', (
    tester,
  ) async {
    storage.refreshToken = 'refresh-0';
    const admin = Account(id: 'a1', email: 'equipo@escuelaing.edu.co', displayName: 'Ana', role: Role.admin);
    when(() => api.refresh('refresh-0')).thenAnswer((_) async => testSession('1', admin));

    await pumpApp(tester);

    expect(find.byKey(const Key('home.team')), findsOneWidget);
  });

  testWidgets('una cuenta normal no ve la entrada del equipo', (tester) async {
    storage.refreshToken = 'refresh-0';
    when(() => api.refresh('refresh-0')).thenAnswer((_) async => testSession());

    await pumpApp(tester);

    expect(find.text('Hola, Ana'), findsOneWidget);
    expect(find.byKey(const Key('home.team')), findsNothing);
  });

  testWidgets('el login valida el formulario antes de llamar al servidor', (tester) async {
    await pumpApp(tester);

    await tester.ensureVisible(find.byKey(const Key('login.submit')));
    await tester.tap(find.byKey(const Key('login.submit')));
    await tester.pump();

    expect(find.text('El correo es obligatorio.'), findsOneWidget);
    verifyNever(
      () => api.login(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    );
  });

  testWidgets('tras un envío fallido los errores se actualizan al escribir', (tester) async {
    await pumpApp(tester);

    await tester.ensureVisible(find.byKey(const Key('login.submit')));
    await tester.tap(find.byKey(const Key('login.submit')));
    await tester.pump();
    expect(find.text('El correo es obligatorio.'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('login.email')), 'ana@escuelaing.edu.co');
    await tester.pump();
    expect(find.text('El correo es obligatorio.'), findsNothing);
  });

  testWidgets('el login muestra el mensaje del servidor con credenciales inválidas', (tester) async {
    stubLogin(
      () => throw const ApiException(
        code: 'INVALID_CREDENTIALS',
        message: 'Correo o contraseña incorrectos.',
        statusCode: 401,
      ),
    );
    await pumpApp(tester);

    await tester.enterText(find.byKey(const Key('login.email')), 'ana@escuelaing.edu.co');
    await tester.enterText(find.byKey(const Key('login.password')), 'otra1234');
    await tester.ensureVisible(find.byKey(const Key('login.submit')));
    await tester.tap(find.byKey(const Key('login.submit')));
    await tester.pumpAndSettle();

    expect(find.text('Correo o contraseña incorrectos.'), findsOneWidget);
    expect(find.text('Iniciar sesión'), findsOneWidget);
  });

  testWidgets('login y logout completos', (tester) async {
    when(() => api.login(email: 'ana@escuelaing.edu.co', password: 'festa123')).thenAnswer((_) async => testSession());
    when(() => api.logout(any())).thenAnswer((_) async {});
    await pumpApp(tester);

    await tester.enterText(find.byKey(const Key('login.email')), 'ana@escuelaing.edu.co');
    await tester.enterText(find.byKey(const Key('login.password')), 'festa123');
    await tester.ensureVisible(find.byKey(const Key('login.submit')));
    await tester.tap(find.byKey(const Key('login.submit')));
    await tester.pumpAndSettle();
    expect(find.text('Hola, Ana'), findsOneWidget);

    await tester.tap(find.byKey(const Key('home.logout')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
    await tester.pumpAndSettle();

    verify(() => api.logout('refresh-1')).called(1);
    expect(storage.refreshToken, isNull);
    // Las entradas guardadas para usar sin conexión se borran del teléfono (SCRUM-91): antes de publicar la
    // sesión nula y otra vez después, por si una descarga alcanzó a guardar en medio. Solo la cuenta que salió.
    expect(passesCache.cleared, [testAccount.id, testAccount.id]);
    expect(find.text('Iniciar sesión'), findsOneWidget);
  });

  testWidgets('el registro muestra que el correo ya existe', (tester) async {
    when(
      () => api.register(
        email: any(named: 'email'),
        password: any(named: 'password'),
        displayName: any(named: 'displayName'),
        accountType: any(named: 'accountType'),
        acceptedPrivacyPolicy: any(named: 'acceptedPrivacyPolicy'),
      ),
    ).thenThrow(
      const ApiException(code: 'EMAIL_TAKEN', message: 'Ya existe una cuenta con ese correo.', statusCode: 409),
    );
    await pumpApp(tester);
    await tester.ensureVisible(find.text('¿No tienes cuenta? Regístrate'));
    await tester.tap(find.text('¿No tienes cuenta? Regístrate'));
    await tester.pumpAndSettle();

    await _fillRegister(tester);
    await tester.ensureVisible(find.byKey(const Key('register.submit')));
    await tester.tap(find.byKey(const Key('register.submit')));
    await tester.pumpAndSettle();

    expect(find.text('Ya existe una cuenta con ese correo.'), findsOneWidget);
  });

  testWidgets('el registro no se envía si no se autoriza el tratamiento de datos', (tester) async {
    await pumpApp(tester);
    await tester.ensureVisible(find.text('¿No tienes cuenta? Regístrate'));
    await tester.tap(find.text('¿No tienes cuenta? Regístrate'));
    await tester.pumpAndSettle();

    await _fillRegister(tester, acceptPrivacy: false);
    await tester.ensureVisible(find.byKey(const Key('register.submit')));
    await tester.tap(find.byKey(const Key('register.submit')));
    await tester.pumpAndSettle();

    expect(find.text('Debes autorizar el tratamiento de tus datos personales para registrarte.'), findsOneWidget);
    verifyNever(
      () => api.register(
        email: any(named: 'email'),
        password: any(named: 'password'),
        displayName: any(named: 'displayName'),
        accountType: any(named: 'accountType'),
        acceptedPrivacyPolicy: any(named: 'acceptedPrivacyPolicy'),
      ),
    );
  });

  testWidgets('el registro no se envía sin confirmar la mayoría de edad y aceptar los términos', (tester) async {
    await pumpApp(tester);
    await tester.ensureVisible(find.text('¿No tienes cuenta? Regístrate'));
    await tester.tap(find.text('¿No tienes cuenta? Regístrate'));
    await tester.pumpAndSettle();

    await _fillRegister(tester, acceptTerms: false);
    await tester.ensureVisible(find.byKey(const Key('register.submit')));
    await tester.tap(find.byKey(const Key('register.submit')));
    await tester.pumpAndSettle();

    expect(
      find.text('Debes ser mayor de 18 años y aceptar los Términos y condiciones para registrarte.'),
      findsOneWidget,
    );
    verifyNever(
      () => api.register(
        email: any(named: 'email'),
        password: any(named: 'password'),
        displayName: any(named: 'displayName'),
        accountType: any(named: 'accountType'),
        acceptedPrivacyPolicy: any(named: 'acceptedPrivacyPolicy'),
      ),
    );
  });

  testWidgets('el registro deja leer la política y los términos antes de aceptarlos', (tester) async {
    await pumpApp(tester);
    await tester.ensureVisible(find.text('¿No tienes cuenta? Regístrate'));
    await tester.tap(find.text('¿No tienes cuenta? Regístrate'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('legal.privacy')), findsOneWidget);
    expect(find.byKey(const Key('legal.terms')), findsOneWidget);
  });

  Future<void> fillMerchantWizard(WidgetTester tester) async {
    await pumpApp(tester);
    await tester.ensureVisible(find.text('¿No tienes cuenta? Regístrate'));
    await tester.tap(find.text('¿No tienes cuenta? Regístrate'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Comercio'));
    await tester.tap(find.text('Comercio'));
    await _fillRegister(tester);
    await tester.ensureVisible(find.byKey(const Key('register.next1')));
    await tester.tap(find.byKey(const Key('register.next1')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('register.address')), 'Calle 205 # 59-00, Bogotá');
    await tester.tap(find.byKey(const Key('register.category.Cultural')));
    await tester.ensureVisible(find.byKey(const Key('register.next2')));
    await tester.tap(find.byKey(const Key('register.next2')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('register.submit')));
    await tester.tap(find.byKey(const Key('register.submit')));
    await tester.pumpAndSettle();
  }

  void stubMerchantRegister() => when(
    () => api.register(
      email: any(named: 'email'),
      password: any(named: 'password'),
      displayName: any(named: 'displayName'),
      accountType: any(named: 'accountType'),
      acceptedPrivacyPolicy: any(named: 'acceptedPrivacyPolicy'),
    ),
  ).thenAnswer((_) async => merchantSession);

  testWidgets('el registro de comercio crea la cuenta, envía la solicitud y llega a la verificación', (tester) async {
    stubMerchantRegister();
    when(() => merchantApi.submit(any())).thenAnswer((_) async => testMerchantProfile(MerchantStatus.pending));
    when(() => merchantApi.mine()).thenAnswer((_) async => testMerchantProfile(MerchantStatus.pending));

    await fillMerchantWizard(tester);

    verify(
      () => api.register(
        email: 'ana@escuelaing.edu.co',
        password: 'festa123',
        displayName: 'Ana',
        accountType: AccountType.merchant,
        acceptedPrivacyPolicy: true,
      ),
    ).called(1);
    final draft = verify(() => merchantApi.submit(captureAny())).captured.single as MerchantDraft;
    expect(draft.businessName, 'Ana');
    expect(draft.category, MerchantCategory.cultural);
    expect(draft.address, 'Calle 205 # 59-00, Bogotá');
    expect(find.byKey(const Key('merchant.status.title')), findsOneWidget);
    expect(find.text('Estamos revisando tu perfil'), findsOneWidget);
  });

  testWidgets('si la solicitud falla, se queda en el registro y al reintentar no repite la cuenta', (tester) async {
    stubMerchantRegister();
    var attempts = 0;
    when(() => merchantApi.submit(any())).thenAnswer((_) async {
      if (++attempts == 1) throw networkFailure;
      return testMerchantProfile(MerchantStatus.pending);
    });
    when(() => merchantApi.mine()).thenAnswer((_) async => testMerchantProfile(MerchantStatus.pending));

    await fillMerchantWizard(tester);
    expect(find.byKey(const Key('merchant.status.title')), findsNothing);
    expect(find.byKey(const Key('register.submit')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('register.submit')));
    await tester.tap(find.byKey(const Key('register.submit')));
    await tester.pumpAndSettle();

    verify(
      () => api.register(
        email: any(named: 'email'),
        password: any(named: 'password'),
        displayName: any(named: 'displayName'),
        accountType: any(named: 'accountType'),
        acceptedPrivacyPolicy: any(named: 'acceptedPrivacyPolicy'),
      ),
    ).called(1);
    expect(find.byKey(const Key('merchant.status.title')), findsOneWidget);
  });
}

Future<void> _fillRegister(WidgetTester tester, {bool acceptPrivacy = true, bool acceptTerms = true}) async {
  await tester.enterText(find.byKey(const Key('register.name')), 'Ana');
  await tester.enterText(find.byKey(const Key('register.email')), 'ana@escuelaing.edu.co');
  await tester.enterText(find.byKey(const Key('register.password')), 'festa123');
  await tester.enterText(find.byKey(const Key('register.confirmPassword')), 'festa123');
  if (acceptPrivacy) {
    await tester.ensureVisible(find.byKey(const Key('register.privacyCheckbox')));
    await tester.tap(find.byKey(const Key('register.privacyCheckbox')));
    await tester.pump();
  }
  if (acceptTerms) {
    await tester.ensureVisible(find.byKey(const Key('register.termsCheckbox')));
    await tester.tap(find.byKey(const Key('register.termsCheckbox')));
    await tester.pump();
  }
}

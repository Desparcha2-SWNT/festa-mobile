import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

/// Documentos legales de Festa, publicados en el repositorio de documentación (rama `main`).
///
/// La autorización de datos tiene que ser informada (Ley 1581 de 2012): la persona debe poder leer la política
/// antes de marcar la casilla y en cualquier momento después, desde «Mi perfil».
abstract final class LegalLinks {
  static final privacyPolicy = Uri.parse(
    'https://github.com/Desparcha2-SWNT/.github/blob/main/docs/privacidad/politica-de-privacidad.md',
  );
  static final termsOfUse = Uri.parse(
    'https://github.com/Desparcha2-SWNT/.github/blob/main/docs/legal/terminos-y-condiciones.md',
  );
}

/// Abre un documento legal en el navegador. Si no se puede abrir, lo avisa en vez de fallar en silencio.
Future<void> openLegalLink(BuildContext context, Uri uri) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  var opened = false;
  try {
    opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
  } on Object {
    opened = false;
  }
  if (!opened) {
    messenger?.showSnackBar(SnackBar(content: Text('No pudimos abrir el documento. Está en $uri')));
  }
}

/// Enlaces a la política de privacidad y a los términos, con área táctil de al menos 48 px.
class LegalLinksRow extends StatelessWidget {
  const LegalLinksRow({super.key});

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 4,
      children: [
        TextButton(
          key: const Key('legal.privacy'),
          onPressed: () => openLegalLink(context, LegalLinks.privacyPolicy),
          child: const Text('Política de privacidad'),
        ),
        TextButton(
          key: const Key('legal.terms'),
          onPressed: () => openLegalLink(context, LegalLinks.termsOfUse),
          child: const Text('Términos y condiciones'),
        ),
      ],
    );
  }
}

import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../presentation/widgets/app_toast.dart';

/// Servicio centralizado para comunicación directa con clientes y garantes
/// (apertura de chat directo en WhatsApp y llamadas telefónicas nativas).
class ComunicacionService {
  /// Normaliza el número telefónico asegurando el código de país de Bolivia (+591)
  /// si el número tiene 8 dígitos y no tiene prefijo internacional.
  static String normalizarTelefono(String raw) {
    String limpio = raw.replaceAll(RegExp(r'[^\d+]'), '');
    if (limpio.startsWith('+')) {
      limpio = limpio.substring(1);
    }
    // Si tiene 8 dígitos (celular boliviano típico), anteponer código de país 591
    if (limpio.length == 8) {
      limpio = '591$limpio';
    }
    return limpio;
  }

  /// Abre WhatsApp directamente en la conversación con el número indicado.
  /// Si WhatsApp no está disponible o falla, copia el número y muestra notificación.
  static Future<void> abrirWhatsApp({
    required String telefono,
    required String nombreVisual,
    String? mensaje,
  }) async {
    final numeroNormalizado = normalizarTelefono(telefono);
    final query = mensaje != null ? '?text=${Uri.encodeComponent(mensaje)}' : '';
    final uri = Uri.parse('https://wa.me/$numeroNormalizado$query');

    try {
      final lanzado = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!lanzado) {
        _copiarConAviso(
          telefono: telefono,
          nombreVisual: nombreVisual,
          motivo: 'No se pudo abrir WhatsApp',
        );
      }
    } catch (_) {
      _copiarConAviso(
        telefono: telefono,
        nombreVisual: nombreVisual,
        motivo: 'No se pudo abrir WhatsApp',
      );
    }
  }

  /// Abre el marcador telefónico nativo con el número puesto listo para llamar.
  /// Si falla (ej: emulador o PC sin telefonía), copia el número con aviso.
  static Future<void> llamarTelefono({
    required String telefono,
    required String nombreVisual,
  }) async {
    final limpio = telefono.replaceAll(RegExp(r'[^\d+]'), '');
    final uri = Uri.parse('tel:$limpio');

    try {
      final lanzado = await launchUrl(uri);
      if (!lanzado) {
        _copiarConAviso(
          telefono: telefono,
          nombreVisual: nombreVisual,
          motivo: 'Marcador telefónico no disponible',
        );
      }
    } catch (_) {
      _copiarConAviso(
        telefono: telefono,
        nombreVisual: nombreVisual,
        motivo: 'Marcador telefónico no disponible',
      );
    }
  }

  /// Copia el número al portapapeles y notifica al usuario con un Toast informativo.
  static void copiarTelefono({
    required String telefono,
    required String nombreVisual,
  }) {
    Clipboard.setData(ClipboardData(text: telefono));
    AppToast.mostrarInfo(
      titulo: 'Teléfono copiado',
      mensaje: '$nombreVisual: $telefono',
    );
  }

  static void _copiarConAviso({
    required String telefono,
    required String nombreVisual,
    required String motivo,
  }) {
    Clipboard.setData(ClipboardData(text: telefono));
    AppToast.mostrarInfo(
      titulo: '$motivo (Copiado)',
      mensaje: '$nombreVisual: $telefono',
    );
  }
}

import 'dart:convert';
import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../domain/models/distribucion_pago.dart';
import '../../domain/models/ficha_cobro.dart';
import '../../domain/models/perfil_prestamista.dart';
import '../domain/money.dart';

/// Servicio para la generación e impresión/compartición de comprobantes y fichas en PDF.
class PdfReciboService {
  /// Genera el documento PDF formal para un comprobante de cobro ya asentado.
  static Future<Uint8List> generarReciboCobroPdf({
    required String nombreCliente,
    required Money totalCobrado,
    required DistribucionPago distribucion,
    required DateTime fecha,
    PerfilPrestamista? perfil,
    String? pagadorNombre,
  }) async {
    final doc = pw.Document();
    final fechaStr =
        '${fecha.day.toString().padLeft(2, '0')}/${fecha.month.toString().padLeft(2, '0')}/${fecha.year} ${fecha.hour.toString().padLeft(2, '0')}:${fecha.minute.toString().padLeft(2, '0')}';

    final nuevoSaldo = distribucion.nuevoSaldo;

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a5,
        margin: const pw.EdgeInsets.all(24),
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // Encabezado
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'PASAKI',
                        style: pw.TextStyle(
                          fontSize: 22,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.deepPurple,
                        ),
                      ),
                      pw.Text(
                        'Comprobante de Cobro',
                        style: pw.TextStyle(fontSize: 12, color: PdfColors.grey700),
                      ),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        'FECHA Y HORA',
                        style: pw.TextStyle(fontSize: 8, color: PdfColors.grey600, fontWeight: pw.FontWeight.bold),
                      ),
                      pw.Text(
                        fechaStr,
                        style: const pw.TextStyle(fontSize: 10),
                      ),
                    ],
                  ),
                ],
              ),

              pw.SizedBox(height: 12),
              pw.Divider(thickness: 1, color: PdfColors.grey300),
              pw.SizedBox(height: 8),

              // Datos del Prestamista y Cliente
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('CLIENTE:', style: pw.TextStyle(fontSize: 8, color: PdfColors.grey600, fontWeight: pw.FontWeight.bold)),
                        pw.Text(nombreCliente.isNotEmpty ? nombreCliente : 'Cliente General', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
                        if (pagadorNombre != null && pagadorNombre.trim().isNotEmpty) ...[
                          pw.SizedBox(height: 3),
                          pw.Text('PAGADO POR:', style: pw.TextStyle(fontSize: 7, color: PdfColors.deepPurple, fontWeight: pw.FontWeight.bold)),
                          pw.Text(pagadorNombre.trim(), style: pw.TextStyle(fontSize: 10, color: PdfColors.deepPurple, fontWeight: pw.FontWeight.bold)),
                        ],
                      ],
                    ),
                  ),
                  if (perfil != null && perfil.nombreTitular.isNotEmpty)
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.end,
                        children: [
                          pw.Text('RECIBIDO POR:', style: pw.TextStyle(fontSize: 8, color: PdfColors.grey600, fontWeight: pw.FontWeight.bold)),
                          pw.Text(perfil.nombreTitular, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
                          if (perfil.banco != null && perfil.banco!.isNotEmpty)
                            pw.Text('Banco: ${perfil.banco}', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                        ],
                      ),
                    ),
                ],
              ),

              pw.SizedBox(height: 16),

              // Tarjeta Total Cobrado
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.symmetric(vertical: 12, horizontal: 16),
                decoration: pw.BoxDecoration(
                  color: PdfColors.grey100,
                  borderRadius: pw.BorderRadius.circular(8),
                  border: pw.Border.all(color: PdfColors.deepPurple, width: 1.5),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      'TOTAL COBRADO:',
                      style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColors.deepPurple),
                    ),
                    pw.Text(
                      totalCobrado.formatBs(),
                      style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: PdfColors.deepPurple),
                    ),
                  ],
                ),
              ),

              pw.SizedBox(height: 16),

              // Desglose de Imputación
              pw.Text('DESGLOSE DEL COBRO:', style: pw.TextStyle(fontSize: 9, color: PdfColors.grey600, fontWeight: pw.FontWeight.bold)),
              pw.SizedBox(height: 6),
              pw.Container(
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey300),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Column(
                  children: [
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text('Abono a Interés:', style: const pw.TextStyle(fontSize: 11)),
                        pw.Text(distribucion.abonadoAInteres.formatBs(), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: PdfColors.red800)),
                      ],
                    ),
                    pw.SizedBox(height: 6),
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text('Abono a Capital:', style: const pw.TextStyle(fontSize: 11)),
                        pw.Text(distribucion.abonadoACapital.formatBs(), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: PdfColors.green800)),
                      ],
                    ),
                  ],
                ),
              ),

              pw.SizedBox(height: 16),

              // Estado de Deuda Resultante
              pw.Text('SALDOS PENDIENTES TRAS EL PAGO:', style: pw.TextStyle(fontSize: 9, color: PdfColors.grey600, fontWeight: pw.FontWeight.bold)),
              pw.SizedBox(height: 6),
              pw.Container(
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  color: PdfColors.grey50,
                  border: pw.Border.all(color: PdfColors.grey300),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Column(
                  children: [
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text('Capital Restante:', style: const pw.TextStyle(fontSize: 11)),
                        pw.Text(nuevoSaldo.saldoCapital.formatBs(), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
                      ],
                    ),
                    pw.SizedBox(height: 4),
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text('Interés Pendiente:', style: const pw.TextStyle(fontSize: 11)),
                        pw.Text(nuevoSaldo.saldoInteres.formatBs(), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
                      ],
                    ),
                    pw.Divider(thickness: 0.5, color: PdfColors.grey300),
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Text('Total Deuda Vigente:', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
                        pw.Text((nuevoSaldo.saldoCapital + nuevoSaldo.saldoInteres).formatBs(), style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: PdfColors.deepPurple)),
                      ],
                    ),
                  ],
                ),
              ),

              pw.Spacer(),

              // Pie de página
              pw.Center(
                child: pw.Text(
                  '¡Gracias por su puntualidad! • Generado por PasaKi Microcréditos',
                  style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
                ),
              ),
            ],
          );
        },
      ),
    );

    return doc.save();
  }

  /// Genera el documento PDF formal para una Ficha de Cobro con QR.
  static Future<Uint8List> generarFichaCobroPdf({
    required FichaCobro ficha,
    String? nombreCliente,
    PerfilPrestamista? perfil,
  }) async {
    final doc = pw.Document();
    final fecha = DateTime.fromMillisecondsSinceEpoch(ficha.createdAt);
    final fechaStr =
        '${fecha.day.toString().padLeft(2, '0')}/${fecha.month.toString().padLeft(2, '0')}/${fecha.year}';

    // Cargar imagen QR si existe
    Uint8List? qrBytes;
    final qrData = ficha.qrData ?? perfil?.qrImageBase64;
    if (qrData != null && qrData.length > 50) {
      try {
        qrBytes = base64Decode(qrData);
      } catch (_) {}
    }

    final pw.ImageProvider? qrImage = qrBytes != null ? pw.MemoryImage(qrBytes) : null;

    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a5,
        margin: const pw.EdgeInsets.all(24),
        build: (pw.Context context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // Encabezado
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        'PASAKI',
                        style: pw.TextStyle(
                          fontSize: 22,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.deepPurple,
                        ),
                      ),
                      pw.Text(
                        'Ficha de Cobro / Solicitud de Pago',
                        style: pw.TextStyle(fontSize: 11, color: PdfColors.grey700),
                      ),
                    ],
                  ),
                  pw.Text('Fecha: $fechaStr', style: const pw.TextStyle(fontSize: 10)),
                ],
              ),

              pw.SizedBox(height: 8),
              pw.Divider(thickness: 1, color: PdfColors.grey300),
              pw.SizedBox(height: 6),

              // Cliente y Cuenta Destino
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text('CLIENTE:', style: pw.TextStyle(fontSize: 8, color: PdfColors.grey600, fontWeight: pw.FontWeight.bold)),
                        pw.Text(nombreCliente ?? 'Cliente', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
                      ],
                    ),
                  ),
                  if (perfil != null && perfil.nombreTitular.isNotEmpty)
                    pw.Expanded(
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.end,
                        children: [
                          pw.Text('DESTINATARIO:', style: pw.TextStyle(fontSize: 8, color: PdfColors.grey600, fontWeight: pw.FontWeight.bold)),
                          pw.Text(perfil.nombreTitular, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
                          if (perfil.banco != null && perfil.banco!.isNotEmpty)
                            pw.Text('Banco: ${perfil.banco}', style: const pw.TextStyle(fontSize: 9)),
                          if (perfil.numeroCuenta != null && perfil.numeroCuenta!.isNotEmpty)
                            pw.Text('Nro. Cuenta: ${perfil.numeroCuenta}', style: const pw.TextStyle(fontSize: 9)),
                        ],
                      ),
                    ),
                ],
              ),

              pw.SizedBox(height: 12),

              // Monto a Transferir
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.symmetric(vertical: 10, horizontal: 16),
                decoration: pw.BoxDecoration(
                  color: PdfColors.grey100,
                  borderRadius: pw.BorderRadius.circular(8),
                  border: pw.Border.all(color: PdfColors.deepPurple, width: 1.5),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('TOTAL A TRANSFERIR:', style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold, color: PdfColors.deepPurple)),
                    pw.Text(ficha.totalAPagar.formatBs(), style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: PdfColors.deepPurple)),
                  ],
                ),
              ),

              pw.SizedBox(height: 8),

              // Desglose
              pw.Container(
                padding: const pw.EdgeInsets.all(8),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey300),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
                  children: [
                    pw.Text('Abono Capital: ${ficha.montoCapital.formatBs()}', style: const pw.TextStyle(fontSize: 10)),
                    pw.Text('Abono Interés: ${ficha.montoInteres.formatBs()}', style: const pw.TextStyle(fontSize: 10)),
                  ],
                ),
              ),

              pw.SizedBox(height: 12),

              // Imagen QR
              if (qrImage != null) ...[
                pw.Center(
                  child: pw.Container(
                    width: 160,
                    height: 160,
                    padding: const pw.EdgeInsets.all(6),
                    decoration: pw.BoxDecoration(
                      border: pw.Border.all(color: PdfColors.grey400),
                      borderRadius: pw.BorderRadius.circular(8),
                    ),
                    child: pw.Image(qrImage),
                  ),
                ),
                pw.SizedBox(height: 4),
                pw.Center(
                  child: pw.Text(
                    'Escanee este código QR desde su aplicación bancaria móvil para transferir.',
                    style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
                    textAlign: pw.TextAlign.center,
                  ),
                ),
              ] else ...[
                pw.Container(
                  width: double.infinity,
                  padding: const pw.EdgeInsets.all(16),
                  decoration: pw.BoxDecoration(
                    color: PdfColors.grey100,
                    borderRadius: pw.BorderRadius.circular(8),
                  ),
                  child: pw.Center(
                    child: pw.Text(
                      'Sin código QR configurado.\nPuede transferir directamente a los datos de cuenta indicados.',
                      textAlign: pw.TextAlign.center,
                      style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700),
                    ),
                  ),
                ),
              ],

              pw.Spacer(),

              pw.Center(
                child: pw.Text(
                  'PasaKi Microcréditos • Una vez realizada la transferencia, envíe el comprobante al prestamista.',
                  style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600),
                  textAlign: pw.TextAlign.center,
                ),
              ),
            ],
          );
        },
      ),
    );

    return doc.save();
  }

  /// Comparte el archivo PDF usando la hoja nativa del sistema.
  static Future<void> compartirPdf({
    required Uint8List bytes,
    required String nombreArchivo,
  }) async {
    await Printing.sharePdf(bytes: bytes, filename: nombreArchivo);
  }

  /// Abre el diálogo nativo de impresión / vista previa de impresión.
  static Future<void> imprimirPdf({
    required Uint8List bytes,
    String? nombreDocumento,
  }) async {
    await Printing.layoutPdf(
      name: nombreDocumento ?? 'Documento_PasaKi',
      onLayout: (_) => bytes,
    );
  }
}

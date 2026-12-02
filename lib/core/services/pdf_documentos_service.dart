import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../domain/models/cliente.dart';
import '../../domain/models/garante.dart';
import '../../domain/models/garantia_fisica.dart';
import '../../domain/models/movimiento_financiero.dart';
import '../../domain/models/perfil_prestamista.dart';
import '../../domain/models/prestamo.dart';
import '../../domain/models/tipo_movimiento.dart';
import '../domain/money.dart';

/// Servicio para la generación y exportación formal en PDF de:
/// 1. Contrato Privado de Préstamo con Firmas (Acreedor, Deudor, Garante y Prendas).
/// 2. Estado de Cuenta / Kardex de Operaciones Históricas.
class PdfDocumentosService {
  /// Genera el Contrato Privado de Préstamo en formato PDF A4 paginado.
  static Future<Uint8List> generarContratoPrestamoPdf({
    required Prestamo prestamo,
    required Cliente deudor,
    PerfilPrestamista? acreedor,
    GaranteConCliente? garante,
    List<GarantiaFisica> garantiasFisicas = const [],
    DateTime? fechaEmision,
  }) async {
    final doc = pw.Document();
    final fecha = fechaEmision ?? DateTime.fromMillisecondsSinceEpoch(prestamo.fechaInicio);
    final fechaStr = '${fecha.day.toString().padLeft(2, '0')}/${fecha.month.toString().padLeft(2, '0')}/${fecha.year}';

    final nombreAcreedor = acreedor?.nombreTitular.trim().isNotEmpty == true
        ? acreedor!.nombreTitular
        : 'EL PRESTAMISTA';
    final cuentaAcreedor = acreedor?.numeroCuenta != null
        ? '${acreedor!.banco != null ? "${acreedor.banco} " : ""}Cta: ${acreedor.numeroCuenta}'
        : '';

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 40, vertical: 36),
        header: (pw.Context context) {
          return pw.Container(
            margin: const pw.EdgeInsets.only(bottom: 14),
            padding: const pw.EdgeInsets.only(bottom: 8),
            decoration: const pw.BoxDecoration(
              border: pw.Border(bottom: pw.BorderSide(color: PdfColors.deepPurple, width: 1.5)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'PASAKI - GESTIÓN DE MICROCRÉDITOS',
                  style: pw.TextStyle(
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.deepPurple,
                  ),
                ),
                pw.Text(
                  'Préstamo Ref: #${prestamo.id ?? "N/A"}',
                  style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
                ),
              ],
            ),
          );
        },
        footer: (pw.Context context) {
          return pw.Container(
            margin: const pw.EdgeInsets.only(top: 14),
            padding: const pw.EdgeInsets.only(top: 8),
            decoration: const pw.BoxDecoration(
              border: pw.Border(top: pw.BorderSide(color: PdfColors.grey300, width: 0.5)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Documento de validez privada entre partes - Emitido el $fechaStr',
                  style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
                ),
                pw.Text(
                  'Página ${context.pageNumber} de ${context.pagesCount}',
                  style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
                ),
              ],
            ),
          );
        },
        build: (pw.Context context) {
          return [
            // Título Principal
            pw.Center(
              child: pw.Column(
                children: [
                  pw.Text(
                    'CONTRATO PRIVADO DE PRÉSTAMO DE DINERO',
                    style: pw.TextStyle(
                      fontSize: 16,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.deepPurple900,
                    ),
                    textAlign: pw.TextAlign.center,
                  ),
                  pw.SizedBox(height: 4),
                  pw.Text(
                    garantiasFisicas.isNotEmpty || garante != null
                        ? 'CON GARANTÍA PERSONAL Y PRENDARIA EN CUSTODIA'
                        : 'CON RECONOCIMIENTO EXPRESO DE DEUDA',
                    style: pw.TextStyle(
                      fontSize: 10,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.grey700,
                    ),
                    textAlign: pw.TextAlign.center,
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 16),

            // Encabezado de Partes
            pw.Text(
              'Conste por el presente documento privado suscrito al tenor de las siguientes cláusulas y estipulaciones:',
              style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey800),
            ),
            pw.SizedBox(height: 10),

            _buildItemClausula(
              'PRIMERA (DE LAS PARTES INTERVINIENTES):',
              '1.1 EL ACREEDOR: $nombreAcreedor${cuentaAcreedor.isNotEmpty ? " ($cuentaAcreedor)" : ""}.\n'
              '1.2 EL DEUDOR: ${deudor.nombreCompleto}${deudor.ci != null && deudor.ci!.isNotEmpty ? ", con C.I. N° ${deudor.ci}" : ""}, con teléfono ${deudor.telefonoPrincipal}${deudor.direccion != null && deudor.direccion!.isNotEmpty ? " y domicilio en ${deudor.direccion}" : ""}.\n'
              '${garante != null ? "1.3 EL GARANTE Y FIADOR SOLIDARIO: ${garante.cliente.nombreCompleto}${garante.cliente.ci != null && garante.cliente.ci!.isNotEmpty ? ", con C.I. N° ${garante.cliente.ci}" : ""}, con teléfono ${garante.cliente.telefonoPrincipal}${garante.garante.relacion != null ? " (Relación: ${garante.garante.relacion})" : ""}, quien interviene de manera libre y voluntaria." : ""}',
            ),
            pw.SizedBox(height: 10),

            _buildItemClausula(
              'SEGUNDA (DEL MONTO Y OBJETO DEL PRÉSTAMO):',
              'El ACREEDOR entrega a favor del DEUDOR la suma líquida de ${prestamo.capitalInicial.formatBs()} (en moneda de curso legal) en calidad de préstamo, suma que el DEUDOR declara haber recibido a su entera satisfacción y conformidad en fecha $fechaStr.',
            ),
            pw.SizedBox(height: 10),

            _buildItemClausula(
              'TERCERA (DE LA TASA DE INTERÉS, PLAZO Y MODALIDAD):',
              '3.1 TASA: La operación devengará un interés pactado del ${prestamo.tasa.porcentaje}% (${prestamo.tasa.periodo.name.toUpperCase()}).\n'
              '3.2 MODALIDAD: Calculado bajo la modalidad ${prestamo.modalidad.etiqueta.toUpperCase()}.\n'
              '3.3 PRIMER CORTE: El cómputo y corte periódico se fija para el ${prestamo.fechaPrimerCorte != null ? DateTime.fromMillisecondsSinceEpoch(prestamo.fechaPrimerCorte!).toString().split(" ").first : "período convenido"}.\n'
              '3.4 AMORTIZACIÓN: El DEUDOR se compromete a cancelar oportunamente los intereses exigibles y abonar al capital de acuerdo a los cronogramas convenidos.',
            ),
            pw.SizedBox(height: 10),

            if (garantiasFisicas.isNotEmpty) ...[
              _buildItemClausula(
                'CUARTA (DE LAS GARANTÍAS FÍSICAS Y PRENDAS EN CUSTODIA):',
                'Como respaldo irrestricto de la presente obligación dineraria, el DEUDOR entrega en calidad de PRENDA Y CUSTODIA al ACREEDOR los siguientes bienes:\n'
                '${garantiasFisicas.map((g) => "* [${g.tipo.etiqueta.toUpperCase()}] ${g.descripcion}${g.valorEstimado != null ? " (Valor estimado: ${g.valorEstimado!.formatBs()})" : ""}${g.notas != null ? " - Detalle: ${g.notas}" : ""}").join("\n")}\n'
                'Dichos bienes permanecerán bajo custodia del ACREEDOR hasta la liquidación total de la deuda (capital e intereses acumulados), comprometiéndose el ACREEDOR a devolverlos formalmente en el mismo estado en que los recibió.',
              ),
              pw.SizedBox(height: 10),
            ],

            if (garante != null) ...[
              _buildItemClausula(
                'QUINTA (DE LA FIANZA Y RESPONSABILIDAD SOLIDARIA DEL GARANTE):',
                'EL GARANTE interviene en el presente acto y se constituye formalmente en FIADOR SOLIDARIO, MANCOMUNADO E INDIVISIBLE de todas las obligaciones contraídas por el DEUDOR, renunciando expresamente a los beneficios de orden, excusión y división. En consecuencia, ante cualquier mora o incumplimiento del DEUDOR, el ACREEDOR queda plenamente facultado para exigir el cobro total o parcial del capital, intereses y gastos indistintamente al DEUDOR o al GARANTE.',
              ),
              pw.SizedBox(height: 10),
            ],

            _buildItemClausula(
              'SEXTA (DE LA MORA Y VENCIMIENTO ANTICIPADO):',
              'El incumplimiento en el pago de los intereses o cuotas en los plazos convenidos constituirá al DEUDOR y GARANTE en mora automática, sin necesidad de requerimiento fiscal, judicial ni intimación alguna. En tal circunstancia, el ACREEDOR podrá declarar de plazo vencido la totalidad de la deuda y exigir el cobro coactivo o retener y disponer de las prendas dejadas en custodia para la satisfacción del saldo adeudado.',
            ),
            pw.SizedBox(height: 10),

            _buildItemClausula(
              'SÉPTIMA (DE LA CONFORMIDAD):',
              'Las partes intervinientes declaran que en la suscripción del presente documento no ha mediado vicio alguno del consentimiento (dolo, error, presión ni violencia), comprometiéndose a su estricto y fiel cumplimiento en toda forma de derecho.',
            ),
            pw.SizedBox(height: 35),

            // Firmas
            pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _buildLineaFirma(
                  titulo: 'EL ACREEDOR',
                  nombre: nombreAcreedor,
                  subtitulo: cuentaAcreedor.isNotEmpty ? cuentaAcreedor : 'Firma y Rúbrica',
                ),
                _buildLineaFirma(
                  titulo: 'EL DEUDOR',
                  nombre: deudor.nombreCompleto,
                  subtitulo: deudor.ci != null ? 'C.I. ${deudor.ci}' : 'Firma y Rúbrica',
                ),
                if (garante != null)
                  _buildLineaFirma(
                    titulo: 'EL GARANTE / FIADOR',
                    nombre: garante.cliente.nombreCompleto,
                    subtitulo: garante.cliente.ci != null ? 'C.I. ${garante.cliente.ci}' : 'Firma y Rúbrica',
                  ),
              ],
            ),
          ];
        },
      ),
    );

    return doc.save();
  }

  /// Genera el Estado de Cuenta / Kardex Contable Histórico en formato PDF A4.
  static Future<Uint8List> generarEstadoCuentaPdf({
    required Prestamo prestamo,
    required Cliente deudor,
    required List<MovimientoFinanciero> movimientos,
    PerfilPrestamista? acreedor,
    GaranteConCliente? garante,
    List<GarantiaFisica> garantiasFisicas = const [],
    DateTime? fechaEmision,
  }) async {
    final doc = pw.Document();
    final ahora = fechaEmision ?? DateTime.now();
    final fechaStr =
        '${ahora.day.toString().padLeft(2, '0')}/${ahora.month.toString().padLeft(2, '0')}/${ahora.year} ${ahora.hour.toString().padLeft(2, '0')}:${ahora.minute.toString().padLeft(2, '0')}';

    final saldo = prestamo.saldoActual;
    final nombreAcreedor = acreedor?.nombreTitular.trim().isNotEmpty == true
        ? acreedor!.nombreTitular
        : 'PasaKi Microcréditos';

    // Ordenar cronológicamente para el kardex (del más antiguo al más reciente)
    final movimientosOrdenados = List<MovimientoFinanciero>.from(movimientos)
      ..sort((a, b) => a.fecha.compareTo(b.fecha));

    // Cálculos consolidados
    Money totalDesembolsos = Money.zero;
    Money totalAbonosCapital = Money.zero;

    for (final m in movimientos) {
      if (m.tipo == TipoMovimiento.desembolso && m.debe != null) {
        totalDesembolsos += m.debe!;
      } else if (m.tipo == TipoMovimiento.pago && m.haber != null) {
        totalAbonosCapital += m.haber!;
      }
    }

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 32, vertical: 30),
        header: (pw.Context context) {
          return pw.Container(
            margin: const pw.EdgeInsets.only(bottom: 12),
            padding: const pw.EdgeInsets.only(bottom: 8),
            decoration: const pw.BoxDecoration(
              border: pw.Border(bottom: pw.BorderSide(color: PdfColors.deepPurple, width: 1.5)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  nombreAcreedor.toUpperCase(),
                  style: pw.TextStyle(
                    fontSize: 11,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.deepPurple900,
                  ),
                ),
                pw.Text(
                  'ESTADO DE CUENTA / EXTRACTO HISTÓRICO',
                  style: pw.TextStyle(
                    fontSize: 10,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.grey800,
                  ),
                ),
              ],
            ),
          );
        },
        footer: (pw.Context context) {
          return pw.Container(
            margin: const pw.EdgeInsets.only(top: 12),
            padding: const pw.EdgeInsets.only(top: 6),
            decoration: const pw.BoxDecoration(
              border: pw.Border(top: pw.BorderSide(color: PdfColors.grey300, width: 0.5)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Reporte oficial del libro mayor contable - Generado: $fechaStr',
                  style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
                ),
                pw.Text(
                  'Página ${context.pageNumber} de ${context.pagesCount}',
                  style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600),
                ),
              ],
            ),
          );
        },
        build: (pw.Context context) {
          return [
            // Cabecera del Cliente y Préstamo
            pw.Container(
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(
                color: PdfColors.grey100,
                borderRadius: pw.BorderRadius.circular(8),
                border: pw.Border.all(color: PdfColors.grey300),
              ),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    flex: 3,
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'CLIENTE: ${deudor.nombreCompleto.toUpperCase()}',
                          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11),
                        ),
                        pw.SizedBox(height: 2),
                        pw.Text(
                          'Teléfono: ${deudor.telefonoPrincipal}${deudor.ci != null ? " - CI: ${deudor.ci}" : ""}',
                          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey800),
                        ),
                        if (garante != null) ...[
                          pw.SizedBox(height: 2),
                          pw.Text(
                            'Garante: ${garante.cliente.nombreCompleto} (${garante.garante.relacion ?? "Garante"}) - Tel: ${garante.cliente.telefonoPrincipal}',
                            style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.deepPurple),
                          ),
                        ],
                        if (garantiasFisicas.isNotEmpty) ...[
                          pw.SizedBox(height: 2),
                          pw.Text(
                            'Prendas en Custodia: ${garantiasFisicas.map((g) => g.descripcion).join(", ")}',
                            style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.amber900),
                          ),
                        ],
                      ],
                    ),
                  ),
                  pw.Expanded(
                    flex: 2,
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text(
                          'Préstamo ID: #${prestamo.id}',
                          style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
                        ),
                        pw.Text(
                          'Inicio: ${DateTime.fromMillisecondsSinceEpoch(prestamo.fechaInicio).toString().split(" ").first}',
                          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
                        ),
                        pw.Text(
                          'Tasa: ${prestamo.tasa.porcentaje}% (${prestamo.tasa.periodo.name})',
                          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
                        ),
                        pw.Text(
                          'Modalidad: ${prestamo.modalidad.etiqueta}',
                          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            pw.SizedBox(height: 12),

            // Cuadro Resumen de Saldos al Día
            pw.Container(
              padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: pw.BoxDecoration(
                color: prestamo.isLiquidado ? PdfColors.green50 : PdfColors.deepPurple50,
                borderRadius: pw.BorderRadius.circular(8),
                border: pw.Border.all(
                  color: prestamo.isLiquidado ? PdfColors.green300 : PdfColors.deepPurple200,
                ),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
                children: [
                  _buildColumnaSaldo('CAPITAL PENDIENTE', saldo.saldoCapital.formatBs(), PdfColors.deepPurple900),
                  _buildColumnaSaldo('INTERÉS PENDIENTE', saldo.saldoInteres.formatBs(), PdfColors.amber900),
                  _buildColumnaSaldo('TOTAL DEUDA', saldo.totalDeuda.formatBs(), PdfColors.red900, esDestacado: true),
                  _buildColumnaSaldo('ESTADO', prestamo.isLiquidado ? 'LIQUIDADO' : 'ACTIVO', prestamo.isLiquidado ? PdfColors.green800 : PdfColors.blue800),
                ],
              ),
            ),
            pw.SizedBox(height: 16),

            pw.Text(
              'HISTORIAL DETALLADO DE MOVIMIENTOS CONTABLES',
              style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: PdfColors.grey800),
            ),
            pw.SizedBox(height: 6),

            // Tabla de Movimientos
            pw.Table(
              border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
              columnWidths: const {
                0: pw.FixedColumnWidth(55), // Fecha
                1: pw.FixedColumnWidth(65), // Tipo
                2: pw.FlexColumnWidth(3),   // Detalle
                3: pw.FixedColumnWidth(55), // Debe
                4: pw.FixedColumnWidth(55), // Haber
                5: pw.FixedColumnWidth(60), // Saldo Cap
                6: pw.FixedColumnWidth(60), // Saldo Int
              },
              children: [
                // Fila de encabezado
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: PdfColors.deepPurple100),
                  children: [
                    _buildCellHeader('Fecha'),
                    _buildCellHeader('Tipo'),
                    _buildCellHeader('Detalle / Concepto'),
                    _buildCellHeader('Debe', alinearDerecha: true),
                    _buildCellHeader('Haber', alinearDerecha: true),
                    _buildCellHeader('Sld Cap', alinearDerecha: true),
                    _buildCellHeader('Sld Int', alinearDerecha: true),
                  ],
                ),
                // Filas de datos
                ...movimientosOrdenados.asMap().entries.map((entry) {
                  final idx = entry.key;
                  final m = entry.value;
                  final f = DateTime.fromMillisecondsSinceEpoch(m.fecha);
                  final fStr = '${f.day.toString().padLeft(2, '0')}/${f.month.toString().padLeft(2, '0')}/${f.year.toString().substring(2)}';
                  final bg = idx % 2 == 0 ? PdfColors.white : PdfColors.grey50;

                  return pw.TableRow(
                    decoration: pw.BoxDecoration(color: bg),
                    children: [
                      _buildCellDato(fStr, fontSize: 7.5),
                      _buildCellDato(m.tipo.name.toUpperCase(), fontSize: 7.5),
                      _buildCellDato(m.detalle, fontSize: 7.5),
                      _buildCellDato(m.debe != null && m.debe!.isPositive ? m.debe!.formatBs() : '-', alinearDerecha: true, fontSize: 7.5),
                      _buildCellDato(m.haber != null && m.haber!.isPositive ? m.haber!.formatBs() : '-', alinearDerecha: true, fontSize: 7.5),
                      _buildCellDato(m.saldoCapitalResultante.formatBs(), alinearDerecha: true, fontSize: 7.5),
                      _buildCellDato(m.saldoInteresResultante.formatBs(), alinearDerecha: true, fontSize: 7.5),
                    ],
                  );
                }),
              ],
            ),
            pw.SizedBox(height: 16),

            // Nota final de conformidad y auditoría
            pw.Container(
              padding: const pw.EdgeInsets.all(8),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey300, width: 0.5),
                borderRadius: pw.BorderRadius.circular(6),
              ),
              child: pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'Desembolsos: ${totalDesembolsos.formatBs()} | Pagos: ${totalAbonosCapital.formatBs()} (${movimientos.length} movs.)',
                    style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
                  ),
                  pw.Text(
                    'Saldo a la Fecha: ${saldo.totalDeuda.formatBs()}',
                    style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.deepPurple900),
                  ),
                ],
              ),
            ),
          ];
        },
      ),
    );

    return doc.save();
  }

  // --- Helpers de Contrato ---
  static pw.Widget _buildItemClausula(String titulo, String contenido) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(
          titulo,
          style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: PdfColors.deepPurple900),
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          contenido,
          style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey900, lineSpacing: 2),
          textAlign: pw.TextAlign.justify,
        ),
      ],
    );
  }

  static pw.Widget _buildLineaFirma({
    required String titulo,
    required String nombre,
    required String subtitulo,
  }) {
    return pw.Column(
      children: [
        pw.Container(
          width: 130,
          decoration: const pw.BoxDecoration(
            border: pw.Border(top: pw.BorderSide(color: PdfColors.grey800, width: 1)),
          ),
        ),
        pw.SizedBox(height: 4),
        pw.Text(
          titulo,
          style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.deepPurple),
        ),
        pw.Text(
          nombre,
          style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey900),
          textAlign: pw.TextAlign.center,
        ),
        pw.Text(
          subtitulo,
          style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey600),
          textAlign: pw.TextAlign.center,
        ),
      ],
    );
  }

  // --- Helpers de Estado de Cuenta ---
  static pw.Widget _buildColumnaSaldo(String label, String valor, PdfColor color, {bool esDestacado = false}) {
    return pw.Column(
      children: [
        pw.Text(
          label,
          style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700),
        ),
        pw.SizedBox(height: 2),
        pw.Text(
          valor,
          style: pw.TextStyle(
            fontSize: esDestacado ? 12 : 10,
            fontWeight: pw.FontWeight.bold,
            color: color,
          ),
        ),
      ],
    );
  }

  static pw.Widget _buildCellHeader(String texto, {bool alinearDerecha = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
      child: pw.Text(
        texto,
        textAlign: alinearDerecha ? pw.TextAlign.right : pw.TextAlign.left,
        style: pw.TextStyle(fontSize: 7.5, fontWeight: pw.FontWeight.bold, color: PdfColors.deepPurple900),
      ),
    );
  }

  static pw.Widget _buildCellDato(String texto, {bool alinearDerecha = false, double fontSize = 7.5}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3),
      child: pw.Text(
        texto,
        textAlign: alinearDerecha ? pw.TextAlign.right : pw.TextAlign.left,
        style: pw.TextStyle(fontSize: fontSize, color: PdfColors.grey900),
      ),
    );
  }

  /// Imprime o abre vista previa nativa para el Contrato.
  static Future<void> imprimirOCompartirContrato({
    required Uint8List bytes,
    required String nombreCliente,
  }) async {
    await Printing.layoutPdf(
      name: 'Contrato_Prestamo_$nombreCliente',
      onLayout: (_) => bytes,
    );
  }

  /// Imprime o abre vista previa nativa para el Estado de Cuenta.
  static Future<void> imprimirOCompartirEstadoCuenta({
    required Uint8List bytes,
    required String nombreCliente,
  }) async {
    await Printing.layoutPdf(
      name: 'Estado_Cuenta_$nombreCliente',
      onLayout: (_) => bytes,
    );
  }
}

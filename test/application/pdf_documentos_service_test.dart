import 'package:flutter_test/flutter_test.dart';
import 'package:pasaki/core/domain/money.dart';
import 'package:pasaki/core/services/pdf_documentos_service.dart';
import 'package:pasaki/domain/models/cliente.dart';
import 'package:pasaki/domain/models/garante.dart';
import 'package:pasaki/domain/models/garantia_fisica.dart';
import 'package:pasaki/domain/models/movimiento_financiero.dart';
import 'package:pasaki/domain/models/perfil_prestamista.dart';
import 'package:pasaki/domain/models/periodo_tasa.dart';
import 'package:pasaki/domain/models/prestamo.dart';
import 'package:pasaki/domain/models/saldo_cuenta.dart';
import 'package:pasaki/domain/models/tasa_interes.dart';
import 'package:pasaki/domain/models/tipo_modalidad_interes.dart';
import 'package:pasaki/domain/models/tipo_movimiento.dart';

void main() {
  final now = DateTime(2026, 1, 1).millisecondsSinceEpoch;
  final cliente = Cliente(
    id: 1,
    nombre: 'René',
    apellido: 'García',
    ci: '4589214 LP',
    telefonoPrincipal: '70011223',
    direccion: 'Zona Central, Calle Murillo #450',
    createdAt: now,
    updatedAt: now,
  );

  final prestamo = Prestamo(
    id: 101,
    clienteId: 1,
    capitalInicial: Money.fromBs(4000),
    tasa: const TasaInteres(porcentaje: 20.0, periodo: PeriodoTasa.mensual),
    modalidad: TipoModalidadInteres.simple,
    saldoActual: SaldoCuenta(
      saldoCapital: Money.fromCents(400000),
      saldoInteres: Money.fromCents(80000),
    ),
    estado: 'activo',
    fechaInicio: now,
    fechaPrimerCorte: DateTime(2026, 2, 1).millisecondsSinceEpoch,
    createdAt: now,
    updatedAt: now,
  );

  final acreedor = PerfilPrestamista(
    nombreTitular: 'Carlos Prestamista',
    banco: 'Banco Unión',
    numeroCuenta: '12345678',
    updatedAt: now,
  );

  test('generarContratoPrestamoPdf genera un documento válido sin garante', () async {
    final pdfBytes = await PdfDocumentosService.generarContratoPrestamoPdf(
      prestamo: prestamo,
      deudor: cliente,
      acreedor: acreedor,
    );

    expect(pdfBytes, isNotNull);
    expect(pdfBytes.isNotEmpty, isTrue);
  });

  test('generarContratoPrestamoPdf genera documento con garante y prendas', () async {
    final garanteCliente = Cliente(
      id: 2,
      nombre: 'Hermano',
      apellido: 'García',
      ci: '7788990 LP',
      telefonoPrincipal: '71122334',
      createdAt: now,
      updatedAt: now,
    );
    final garante = GaranteConCliente(
      garante: Garante(
        id: 1,
        prestamoId: 101,
        deudorId: 1,
        garanteClienteId: 2,
        relacion: 'Hermano Mayor',
        createdAt: now,
      ),
      cliente: garanteCliente,
    );

    final prendas = [
      GarantiaFisica(
        id: 1,
        prestamoId: 101,
        tipo: TipoGarantiaFisica.tarjetaDebito,
        descripcion: 'Tarjeta Banco Unión Débito #4455',
        notas: 'Custodia con PIN bajo sobre lacrado',
        fechaRecepcion: now,
        createdAt: now,
        updatedAt: now,
      ),
      GarantiaFisica(
        id: 2,
        prestamoId: 101,
        tipo: TipoGarantiaFisica.electrodomestico,
        descripcion: 'Televisor Sony 50 pulgadas',
        valorEstimado: Money.fromBs(2500),
        fechaRecepcion: now,
        createdAt: now,
        updatedAt: now,
      ),
    ];

    final pdfBytes = await PdfDocumentosService.generarContratoPrestamoPdf(
      prestamo: prestamo,
      deudor: cliente,
      acreedor: acreedor,
      garante: garante,
      garantiasFisicas: prendas,
    );

    expect(pdfBytes, isNotNull);
    expect(pdfBytes.length, greaterThan(1000));
  });

  test('generarEstadoCuentaPdf genera un kardex histórico detallado', () async {
    final movimientos = [
      MovimientoFinanciero(
        id: 1,
        prestamoId: 101,
        fecha: now,
        tipo: TipoMovimiento.desembolso,
        detalle: 'Desembolso inicial de capital',
        debe: Money.fromBs(4000),
        saldoCapitalResultante: Money.fromBs(4000),
        saldoInteresResultante: Money.zero,
        createdAt: now,
      ),
      MovimientoFinanciero(
        id: 2,
        prestamoId: 101,
        fecha: DateTime(2026, 2, 1).millisecondsSinceEpoch,
        tipo: TipoMovimiento.interesGenerado,
        detalle: 'Interés mensual ordinario ciclo 1',
        debe: Money.fromBs(800),
        saldoCapitalResultante: Money.fromBs(4000),
        saldoInteresResultante: Money.fromBs(800),
        createdAt: DateTime(2026, 2, 1).millisecondsSinceEpoch,
      ),
      MovimientoFinanciero(
        id: 3,
        prestamoId: 101,
        fecha: DateTime(2026, 2, 5).millisecondsSinceEpoch,
        tipo: TipoMovimiento.pago,
        detalle: 'Pago cuota (Abono a Interés: 800 Bs)',
        haber: Money.fromBs(800),
        saldoCapitalResultante: Money.fromBs(4000),
        saldoInteresResultante: Money.zero,
        createdAt: DateTime(2026, 2, 5).millisecondsSinceEpoch,
      ),
      MovimientoFinanciero(
        id: 4,
        prestamoId: 101,
        fecha: DateTime(2026, 2, 10).millisecondsSinceEpoch,
        tipo: TipoMovimiento.pago,
        detalle: 'Amortización extraordinaria a capital',
        haber: Money.fromBs(1000),
        saldoCapitalResultante: Money.fromBs(3000),
        saldoInteresResultante: Money.zero,
        createdAt: DateTime(2026, 2, 10).millisecondsSinceEpoch,
      ),
    ];

    final pdfBytes = await PdfDocumentosService.generarEstadoCuentaPdf(
      prestamo: prestamo,
      deudor: cliente,
      movimientos: movimientos,
      acreedor: acreedor,
    );

    expect(pdfBytes, isNotNull);
    expect(pdfBytes.length, greaterThan(1000));
  });
}

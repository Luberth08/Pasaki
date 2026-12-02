import '../../../core/domain/money.dart';
import '../../../domain/models/periodo_tasa.dart';
import '../../../domain/models/saldo_cuenta.dart';
import '../../../domain/models/tipo_modalidad_interes.dart';
import '../../../domain/models/tipo_movimiento.dart';
import '../../../domain/repositories/prestamo_repository.dart';
import '../../../domain/services/calculador_fechas_corte.dart';
import '../../../domain/services/motor_financiero.dart';
import 'devengar_intereses_use_case.dart';

/// Datos calculados para la previsualización del corte de interés a hoy.
class PrevisualizacionCorteAHoy {
  final int diasTranscurridos;
  final int diasTotalesPeriodo;
  final DateTime fechaUltimoCorte;
  final DateTime fechaHoy;
  final DateTime proximoCorteReenganchado;
  final Money interesAGenerar;
  final Money? montoACapitalizar;
  final Money capitalActual;
  final Money capitalResultante;
  final Money saldoInteresResultante;
  final List<TramoDesembolso>? tramosProrrateo;
  final bool esInteresCompuesto;

  const PrevisualizacionCorteAHoy({
    required this.diasTranscurridos,
    required this.diasTotalesPeriodo,
    required this.fechaUltimoCorte,
    required this.fechaHoy,
    required this.proximoCorteReenganchado,
    required this.interesAGenerar,
    this.montoACapitalizar,
    required this.capitalActual,
    required this.capitalResultante,
    required this.saldoInteresResultante,
    this.tramosProrrateo,
    required this.esInteresCompuesto,
  });
}

/// Caso de Uso: Realiza un corte ad-hoc de interés prorrateado a la fecha actual ("Hoy").
/// Reengancha automáticamente el calendario regular al hito pactado originalmente.
class CortarInteresAHoyUseCase {
  final IPrestamoRepository prestamoRepository;
  final DevengarInteresesUseCase devengarInteresesUseCase;
  final MotorFinanciero motorFinanciero;

  const CortarInteresAHoyUseCase({
    required this.prestamoRepository,
    required this.devengarInteresesUseCase,
    this.motorFinanciero = const MotorFinanciero(),
  });

  /// Previsualiza el impacto del corte a hoy sin asentar cambios contables.
  Future<PrevisualizacionCorteAHoy> previsualizar({
    required int prestamoId,
    DateTime? fechaHoy,
  }) async {
    final prestamo = await prestamoRepository.obtenerPorId(prestamoId);
    if (prestamo == null) {
      throw StateError('El préstamo con ID $prestamoId no existe.');
    }
    if (!prestamo.isActivo) {
      throw StateError('El préstamo no está activo.');
    }
    if (prestamo.saldoActual.saldoCapital.isZero || prestamo.saldoActual.saldoCapital.isNegative) {
      throw StateError('El préstamo no tiene capital activo pendiente.');
    }
    if (!prestamo.prorratearInteres) {
      throw StateError('Esta opción solo está disponible para préstamos con prorrateo de interés activado.');
    }
    if (prestamo.tasa.periodo == PeriodoTasa.diario) {
      throw StateError('Los préstamos diarios devengan diariamente y no requieren cortes anticipados.');
    }

    final movimientos = await prestamoRepository.obtenerMovimientos(prestamoId);

    // Determinar último hito temporal de corte o renegociación
    int ultimaFechaMs = prestamo.fechaInicio;
    for (final m in movimientos) {
      if ((m.tipo == TipoMovimiento.interesGenerado ||
              m.tipo == TipoMovimiento.reestructuracion) &&
          m.fecha > ultimaFechaMs) {
        ultimaFechaMs = m.fecha;
      }
    }

    final hoy = fechaHoy ?? DateTime.now();
    final fechaUltimoCorte = DateTime.fromMillisecondsSinceEpoch(ultimaFechaMs);
    final ultimoCorteDia = DateTime(fechaUltimoCorte.year, fechaUltimoCorte.month, fechaUltimoCorte.day);
    final hoyDia = DateTime(hoy.year, hoy.month, hoy.day);

    if (!hoyDia.isAfter(ultimoCorteDia)) {
      if (hoyDia == ultimoCorteDia) {
        throw StateError('Ya se realizó un corte el día de hoy.');
      } else {
        throw StateError('La fecha de hoy no puede ser anterior al último corte registrado.');
      }
    }

    final diasTranscurridos = hoyDia.difference(ultimoCorteDia).inDays;
    final diasTotales = prestamo.tasa.periodo.diasReferencia;

    // Calcular próximo corte reenganchado a la referencia original
    int? diaMesRef;
    int? diaSemanaRef;
    int? mesAnualRef;

    if (prestamo.fechaPrimerCorte != null) {
      final refObj = DateTime.fromMillisecondsSinceEpoch(prestamo.fechaPrimerCorte!);
      diaMesRef = refObj.day;
      diaSemanaRef = refObj.weekday;
      mesAnualRef = refObj.month;
    } else {
      final inicioObj = DateTime.fromMillisecondsSinceEpoch(prestamo.fechaInicio);
      diaSemanaRef = inicioObj.weekday;
      diaMesRef = prestamo.tasa.periodo == PeriodoTasa.mensual ? 1 : inicioObj.day;
      mesAnualRef = inicioObj.month;
    }

    final proximoCorteReenganchado = CalculadorFechasCorte.calcularSiguienteCorte(
      cortePrevio: hoyDia,
      periodo: prestamo.tasa.periodo,
      diaMesReferencia: diaMesRef,
      diaSemanaReferencia: diaSemanaRef,
      mesAnualReferencia: mesAnualRef,
    );

    final tramosCalculados = motorFinanciero.calcularTramosPeriodo(
      fechaInicioPeriodo: ultimoCorteDia,
      fechaFinPeriodo: hoyDia,
      diasReferenciaPeriodo: diasTotales,
      movimientos: movimientos,
      capitalInicialPeriodo: prestamo.capitalInicial,
    );
    final List<TramoDesembolso>? tramos = tramosCalculados.isNotEmpty ? tramosCalculados : null;

    final esCompuesto = prestamo.modalidad == TipoModalidadInteres.compuesto;
    final saldoActual = prestamo.saldoActual;
    final Money? montoACapitalizar = (esCompuesto && saldoActual.saldoInteres.isPositive)
        ? saldoActual.saldoInteres
        : null;

    // Calcular el interés que se devengará
    int totalInteresCents = 0;
    if (tramos != null && tramos.isNotEmpty) {
      for (int i = 0; i < tramos.length; i++) {
        final tramo = tramos[i];
        Money baseTramo = tramo.monto;
        if (i == 0 && montoACapitalizar != null) {
          baseTramo = baseTramo + montoACapitalizar;
        }
        final intCompleto = prestamo.tasa.calcularInteresPeriodo(baseTramo);
        final prop = (tramo.diasActivo / diasTotales).clamp(0.0, 1.0);
        totalInteresCents += (intCompleto.cents * prop).round();
      }
    } else {
      final base = (montoACapitalizar != null)
          ? saldoActual.saldoCapital + montoACapitalizar
          : saldoActual.saldoCapital;
      final intCompleto = prestamo.tasa.calcularInteresPeriodo(base);
      final diasActivos = diasTranscurridos.clamp(1, diasTotales);
      final prop = (diasActivos / diasTotales).clamp(0.0, 1.0);
      totalInteresCents = (intCompleto.cents * prop).round();
    }

    final interesAGenerar = Money.fromCents(totalInteresCents);
    final capitalResultante = (montoACapitalizar != null)
        ? saldoActual.saldoCapital + montoACapitalizar
        : saldoActual.saldoCapital;
    final saldoInteresResultante = esCompuesto
        ? interesAGenerar
        : saldoActual.saldoInteres + interesAGenerar;

    return PrevisualizacionCorteAHoy(
      diasTranscurridos: diasTranscurridos,
      diasTotalesPeriodo: diasTotales,
      fechaUltimoCorte: fechaUltimoCorte,
      fechaHoy: hoy,
      proximoCorteReenganchado: proximoCorteReenganchado,
      interesAGenerar: interesAGenerar,
      montoACapitalizar: montoACapitalizar,
      capitalActual: saldoActual.saldoCapital,
      capitalResultante: capitalResultante,
      saldoInteresResultante: saldoInteresResultante,
      tramosProrrateo: tramos,
      esInteresCompuesto: esCompuesto,
    );
  }

  /// Ejecuta el corte ad-hoc a la fecha actual y asienta el devengamiento en el repositorio.
  Future<SaldoCuenta> execute({
    required int prestamoId,
    DateTime? fechaHoy,
  }) async {
    final preview = await previsualizar(
      prestamoId: prestamoId,
      fechaHoy: fechaHoy,
    );

    final prestamo = (await prestamoRepository.obtenerPorId(prestamoId))!;

    final glosa = (preview.tramosProrrateo != null && preview.tramosProrrateo!.isNotEmpty)
        ? 'Corte a hoy prorrateado (${preview.diasTranscurridos} días, tramos múltiples)'
        : 'Corte a hoy prorrateado (${preview.diasTranscurridos} días de ${preview.diasTotalesPeriodo})';

    final nuevoSaldo = await devengarInteresesUseCase.execute(
      prestamoId: prestamo.id!,
      diasTranscurridos: preview.diasTranscurridos,
      fecha: preview.fechaHoy.millisecondsSinceEpoch,
      detalle: glosa,
      tramosProrrateo: preview.tramosProrrateo,
    );

    return nuevoSaldo;
  }
}

import '../../../core/domain/money.dart';
import '../../../domain/models/saldo_cuenta.dart';
import '../../../domain/models/tipo_modalidad_interes.dart';
import '../../../domain/models/tramo_interes.dart';
import '../../../domain/repositories/prestamo_repository.dart';
import '../../../domain/services/motor_financiero.dart';

/// Caso de Uso: Devengar intereses periódicos en un préstamo activo (RF-12, RF-14).
class DevengarInteresesUseCase {
  final IPrestamoRepository prestamoRepository;
  final MotorFinanciero motorFinanciero;

  const DevengarInteresesUseCase({
    required this.prestamoRepository,
    this.motorFinanciero = const MotorFinanciero(),
  });

  Future<SaldoCuenta> execute({
    required int prestamoId,
    int? diasTranscurridos,
    String? detalle,
    int? fecha,
    List<TramoDesembolso>? tramosProrrateo,
    Money? capitalBase,
  }) async {
    final prestamo = await prestamoRepository.obtenerPorId(prestamoId);
    if (prestamo == null) {
      throw StateError('El préstamo con ID $prestamoId no existe.');
    }
    if (!prestamo.isActivo) {
      throw StateError('No se pueden devengar intereses en un préstamo ${prestamo.estado}.');
    }

    final fechaOperacion = fecha ?? DateTime.now().millisecondsSinceEpoch;
    final tasa = prestamo.tasa;
    final modalidad = prestamo.modalidad;
    final saldoActual = prestamo.saldoActual;

    // 1. Capitalización en modalidad compuesta si hay interés previo
    Money? montoCapitalizado;
    String? detalleCapitalizacion;
    if (modalidad == TipoModalidadInteres.compuesto && saldoActual.saldoInteres.isPositive) {
      montoCapitalizado = saldoActual.saldoInteres;
      detalleCapitalizacion =
          'Capitalización de intereses vencidos (${montoCapitalizado.formatBs()})';
    }

    // 2. Construir lista de tramos individuales de liquidación
    final List<TramoInteres> tramosGenerados = [];

    if (prestamo.prorratearInteres && tramosProrrateo != null && tramosProrrateo.isNotEmpty) {
      for (int i = 0; i < tramosProrrateo.length; i++) {
        final tramo = tramosProrrateo[i];
        if (tramo.monto.isZero || tramo.monto.isNegative) continue;

        Money montoTramoEfectivo = tramo.monto;
        Money? capitalPrevio;
        Money? montoCap;

        // Para el tramo base (índice 0): si hubo capitalización en compuesta, se le suma el interés capitalizado
        if (i == 0) {
          capitalPrevio = tramo.monto;
          if (montoCapitalizado != null) {
            montoCap = montoCapitalizado;
            montoTramoEfectivo = montoTramoEfectivo + montoCapitalizado;
          }
        }

        final intCompleto = tasa.calcularInteresPeriodo(montoTramoEfectivo);
        final prop = (tramo.diasActivo / tasa.periodo.diasReferencia).clamp(0.0, 1.0);
        final intCents = (intCompleto.cents * prop).round();
        final montoInteres = Money.fromCents(intCents);

        tramosGenerados.add(TramoInteres(
          movimientoId: 0, // Asignado por la BD al insertar
          tipo: tramo.tipo,
          descripcion: tramo.etiqueta ?? (i == 0 ? 'Capital base activo' : 'Ajuste de capital'),
          capitalBase: montoTramoEfectivo,
          capitalPrevio: tramo.capitalPrevio ?? capitalPrevio,
          montoCapitalizado: montoCap,
          tasaPorcentaje: tasa.porcentaje,
          diasActivos: tramo.diasActivo,
          diasTotales: tasa.periodo.diasReferencia,
          interesGenerado: montoInteres,
          fechaDesembolso: tramo.fechaDesembolso,
          movimientoOrigenId: tramo.movimientoOrigenId,
        ));
      }
    } else {
      // Sin desembolsos múltiples
      final capBaseEfectivo = capitalBase ?? saldoActual.saldoCapital;
      final base = (modalidad == TipoModalidadInteres.compuesto && montoCapitalizado != null)
          ? capBaseEfectivo + montoCapitalizado
          : capBaseEfectivo;

      final diasActivos = (prestamo.prorratearInteres &&
              diasTranscurridos != null &&
              diasTranscurridos < tasa.periodo.diasReferencia)
          ? diasTranscurridos
          : tasa.periodo.diasReferencia;

      final intCompleto = tasa.calcularInteresPeriodo(base);
      final prop = (diasActivos / tasa.periodo.diasReferencia).clamp(0.0, 1.0);
      final montoInteres = Money.fromCents((intCompleto.cents * prop).round());

      tramosGenerados.add(TramoInteres(
        movimientoId: 0,
        tipo: TipoTramoInteres.base,
        descripcion: 'Capital activo del ciclo',
        capitalBase: base,
        capitalPrevio: saldoActual.saldoCapital,
        montoCapitalizado: montoCapitalizado,
        tasaPorcentaje: tasa.porcentaje,
        diasActivos: diasActivos,
        diasTotales: tasa.periodo.diasReferencia,
        interesGenerado: montoInteres,
      ));
    }

    // 3. Monto total y glosa del movimiento único de interés
    int totalInteresCents = 0;
    for (final tramo in tramosGenerados) {
      totalInteresCents += tramo.interesGenerado.cents;
    }
    final totalInteres = Money.fromCents(totalInteresCents);

    String glosaInteres;
    if (tramosGenerados.length > 1) {
      glosaInteres = 'Devengamiento ${tasa.periodo.etiqueta.toLowerCase()} (${tramosGenerados.length} tramos)';
    } else if (prestamo.prorratearInteres &&
        diasTranscurridos != null &&
        diasTranscurridos < tasa.periodo.diasReferencia) {
      glosaInteres = detalle ??
          'Interés prorrateado: ${tramosGenerados.first.capitalBase.formatBs()} al ${tasa.porcentaje}% ($diasTranscurridos/${tasa.periodo.diasReferencia} días)';
    } else {
      glosaInteres = detalle ??
          'Devengamiento automático (${tasa.periodo.etiqueta.toLowerCase()})';
    }

    // 4. Registrar de forma atómica en el libro contable
    await prestamoRepository.registrarCierreCicloTransaccional(
      prestamoId: prestamoId,
      fecha: fechaOperacion,
      montoCapitalizado: montoCapitalizado,
      detalleCapitalizacion: detalleCapitalizacion,
      montoInteresTotal: totalInteres,
      detalleInteres: glosaInteres,
      tramosInteres: tramosGenerados,
    );

    // 5. Calcular y retornar el nuevo saldo resultante
    final nuevoCapital = (modalidad == TipoModalidadInteres.compuesto && montoCapitalizado != null)
        ? saldoActual.saldoCapital + montoCapitalizado
        : saldoActual.saldoCapital;

    final nuevoSaldo = SaldoCuenta(
      saldoCapital: nuevoCapital,
      saldoInteres: (modalidad == TipoModalidadInteres.simple)
          ? saldoActual.saldoInteres + totalInteres
          : totalInteres,
    );

    return nuevoSaldo;
  }
}

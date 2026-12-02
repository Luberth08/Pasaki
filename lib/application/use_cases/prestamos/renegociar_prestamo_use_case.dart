import '../../../core/domain/money.dart';
import '../../../domain/models/periodo_tasa.dart';
import '../../../domain/models/prestamo.dart';
import '../../../domain/models/saldo_cuenta.dart';
import '../../../domain/models/tasa_interes.dart';
import '../../../domain/models/tipo_modalidad_interes.dart';
import '../../../domain/models/tipo_movimiento.dart';
import '../../../domain/models/tramo_interes.dart';
import '../../../domain/repositories/prestamo_repository.dart';
import '../../../domain/services/calculador_fechas_corte.dart';

/// Resultado del cálculo previo para renegociar las condiciones de un préstamo.
class PrevisualizacionRenegociacion {
  final int diasTranscurridos;
  final int diasTotalesPeriodo;
  final DateTime fechaUltimoHito;
  final DateTime fechaHoy;
  final DateTime proximoCorteSugerido;
  final Money interesLiquidadoEstimado;
  final Money montoACapitalizarEstimado;
  final Money capitalResultante;
  final Money saldoInteresResultante;
  final bool puedeLiquidarAcumulado;

  const PrevisualizacionRenegociacion({
    required this.diasTranscurridos,
    required this.diasTotalesPeriodo,
    required this.fechaUltimoHito,
    required this.fechaHoy,
    required this.proximoCorteSugerido,
    required this.interesLiquidadoEstimado,
    required this.montoACapitalizarEstimado,
    required this.capitalResultante,
    required this.saldoInteresResultante,
    required this.puedeLiquidarAcumulado,
  });
}

/// Caso de Uso: Permite renegociar globalmente los parámetros de un préstamo en curso
/// (Tasa, Período, Modalidad, Prorrateo, Próxima fecha de corte) registrando auditoría inalterable.
class RenegociarPrestamoUseCase {
  final IPrestamoRepository prestamoRepository;

  const RenegociarPrestamoUseCase({
    required this.prestamoRepository,
  });

  /// Previsualiza el impacto financiero antes de confirmar la renegociación.
  Future<PrevisualizacionRenegociacion> previsualizar({
    required int prestamoId,
    required TasaInteres nuevaTasa,
    required TipoModalidadInteres nuevaModalidad,
    required bool nuevoProrratearInteres,
    required bool liquidarAcumulado,
    required bool capitalizarInteresExistente,
    DateTime? fechaHoy,
    int? nuevoDiaCorte,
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

    final hoy = fechaHoy ?? DateTime.now();
    final hoyDia = DateTime(hoy.year, hoy.month, hoy.day);

    final movimientos = await prestamoRepository.obtenerMovimientos(prestamoId);

    // Identificar el último hito temporal de devengamiento, reestructuración o inicio
    int ultimoHitoMs = prestamo.fechaInicio;
    for (final m in movimientos) {
      if ((m.tipo == TipoMovimiento.interesGenerado ||
              m.tipo == TipoMovimiento.reestructuracion) &&
          m.fecha > ultimoHitoMs) {
        ultimoHitoMs = m.fecha;
      }
    }

    final fechaUltimoHito = DateTime.fromMillisecondsSinceEpoch(ultimoHitoMs);
    final ultimoHitoDia = DateTime(fechaUltimoHito.year, fechaUltimoHito.month, fechaUltimoHito.day);

    if (hoyDia.isBefore(ultimoHitoDia)) {
      throw StateError('La fecha de renegociación no puede ser anterior al último movimiento del préstamo.');
    }

    final diasTranscurridos = hoyDia.difference(ultimoHitoDia).inDays;
    final diasTotalesPeriodo = prestamo.tasa.periodo.diasReferencia;

    // Calcular próximo corte sugerido según el nuevo período
    final proximoCorteSugerido = CalculadorFechasCorte.calcularSiguienteCorte(
      cortePrevio: hoyDia,
      periodo: nuevaTasa.periodo,
      diaMesReferencia: nuevoDiaCorte ?? (nuevaTasa.periodo == PeriodoTasa.mensual ? 1 : hoyDia.day),
      diaSemanaReferencia: nuevoDiaCorte ?? hoyDia.weekday,
      mesAnualReferencia: hoyDia.month,
    );

    // Liquidación proporcional preventiva solo si el préstamo actual tiene prorrateo activo
    final puedeLiquidar = prestamo.prorratearInteres &&
        diasTranscurridos > 0 &&
        prestamo.tasa.periodo != PeriodoTasa.diario;

    Money interesLiquidado = Money.zero;
    if (liquidarAcumulado && puedeLiquidar) {
      final interesPeriodoCompleto = prestamo.tasa.calcularInteresPeriodo(prestamo.saldoActual.saldoCapital);
      final prop = (diasTranscurridos / diasTotalesPeriodo).clamp(0.0, 1.0);
      final cents = (interesPeriodoCompleto.cents * prop).round();
      interesLiquidado = Money.fromCents(cents);
    }

    Money saldoInteresAcumulado = prestamo.saldoActual.saldoInteres + interesLiquidado;
    Money montoACapitalizar = Money.zero;
    Money capitalResultante = prestamo.saldoActual.saldoCapital;

    if (nuevaModalidad == TipoModalidadInteres.compuesto &&
        capitalizarInteresExistente &&
        saldoInteresAcumulado.isPositive) {
      montoACapitalizar = saldoInteresAcumulado;
      capitalResultante = capitalResultante + montoACapitalizar;
      saldoInteresAcumulado = Money.zero;
    }

    return PrevisualizacionRenegociacion(
      diasTranscurridos: diasTranscurridos,
      diasTotalesPeriodo: diasTotalesPeriodo,
      fechaUltimoHito: fechaUltimoHito,
      fechaHoy: hoy,
      proximoCorteSugerido: proximoCorteSugerido,
      interesLiquidadoEstimado: interesLiquidado,
      montoACapitalizarEstimado: montoACapitalizar,
      capitalResultante: capitalResultante,
      saldoInteresResultante: saldoInteresAcumulado,
      puedeLiquidarAcumulado: puedeLiquidar,
    );
  }

  /// Ejecuta la renegociación global y asienta los cambios en el libro contable.
  Future<Prestamo> execute({
    required int prestamoId,
    required TasaInteres nuevaTasa,
    required TipoModalidadInteres nuevaModalidad,
    required bool nuevoProrratearInteres,
    required DateTime nuevaFechaProximoCorte,
    required bool liquidarAcumulado,
    required bool capitalizarInteresExistente,
    required String motivo,
    DateTime? fechaHoy,
  }) async {
    final motivoLimpio = motivo.trim();
    if (motivoLimpio.isEmpty) {
      throw ArgumentError('El motivo de la renegociación es obligatorio para auditoría.');
    }

    final preview = await previsualizar(
      prestamoId: prestamoId,
      nuevaTasa: nuevaTasa,
      nuevaModalidad: nuevaModalidad,
      nuevoProrratearInteres: nuevoProrratearInteres,
      liquidarAcumulado: liquidarAcumulado,
      capitalizarInteresExistente: capitalizarInteresExistente,
      fechaHoy: fechaHoy,
    );

    final prestamo = (await prestamoRepository.obtenerPorId(prestamoId))!;
    final hoyMs = preview.fechaHoy.millisecondsSinceEpoch;

    // Construir tramo relacional si hubo liquidación preventiva
    List<TramoInteres>? tramos;
    if (preview.interesLiquidadoEstimado.isPositive) {
      tramos = [
        TramoInteres(
          movimientoId: 0,
          tipo: TipoTramoInteres.base,
          descripcion: 'Liquidación proporcional previa a renegociación',
          capitalBase: prestamo.saldoActual.saldoCapital,
          tasaPorcentaje: prestamo.tasa.porcentaje,
          diasActivos: preview.diasTranscurridos,
          diasTotales: preview.diasTotalesPeriodo,
          interesGenerado: preview.interesLiquidadoEstimado,
        ),
      ];
    }

    // Detalle descriptivo de auditoría
    final cambios = <String>[];
    if (prestamo.tasa != nuevaTasa) {
      cambios.add('Tasa: ${prestamo.tasa.porcentaje}% (${prestamo.tasa.periodo.name}) -> ${nuevaTasa.porcentaje}% (${nuevaTasa.periodo.name})');
    }
    if (prestamo.modalidad != nuevaModalidad) {
      cambios.add('Modalidad: ${prestamo.modalidad.etiqueta} -> ${nuevaModalidad.etiqueta}');
    }
    if (prestamo.prorratearInteres != nuevoProrratearInteres) {
      cambios.add('Prorrateo: ${prestamo.prorratearInteres ? "Activo" : "Inactivo"} -> ${nuevoProrratearInteres ? "Activo" : "Inactivo"}');
    }
    if (preview.interesLiquidadoEstimado.isPositive) {
      cambios.add('Interés liquidado a hoy: ${preview.interesLiquidadoEstimado.formatBs()}');
    } else if (preview.diasTranscurridos > 0) {
      cambios.add('Días previos no cobrados (${preview.diasTranscurridos} días perdonados)');
    }
    if (preview.montoACapitalizarEstimado.isPositive) {
      cambios.add('Interés capitalizado: ${preview.montoACapitalizarEstimado.formatBs()}');
    }

    final detalleGlosa = '$motivoLimpio. Detalle: ${cambios.join(', ')}';

    // Préstamo actualizado con nuevos parámetros y reseteo de fecha de ciclo
    final prestamoActualizado = prestamo.copyWith(
      tasa: nuevaTasa,
      modalidad: nuevaModalidad,
      prorratearInteres: nuevoProrratearInteres,
      fechaInicio: hoyMs,
      fechaPrimerCorte: nuevaFechaProximoCorte.millisecondsSinceEpoch,
      saldoActual: SaldoCuenta(
        saldoCapital: preview.capitalResultante,
        saldoInteres: preview.saldoInteresResultante,
      ),
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );

    await prestamoRepository.registrarRenegociacionTransaccional(
      prestamoId: prestamoId,
      prestamoActualizado: prestamoActualizado,
      motivo: detalleGlosa,
      fecha: hoyMs,
      montoCapitalizado: preview.montoACapitalizarEstimado.isPositive
          ? preview.montoACapitalizarEstimado
          : null,
      montoInteresLiquidado: preview.interesLiquidadoEstimado.isPositive
          ? preview.interesLiquidadoEstimado
          : null,
      detalleInteresLiquidado: 'Liquidación proporcional (${preview.diasTranscurridos} días de ${preview.diasTotalesPeriodo}) previa a renegociación',
      tramosInteres: tramos,
    );

    return (await prestamoRepository.obtenerPorId(prestamoId))!;
  }
}

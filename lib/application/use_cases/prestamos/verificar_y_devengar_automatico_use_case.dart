import '../../../core/domain/money.dart';
import '../../../domain/models/periodo_tasa.dart';
import '../../../domain/models/tipo_movimiento.dart';
import '../../../domain/repositories/prestamo_repository.dart';
import '../../../domain/services/calculador_fechas_corte.dart';
import '../../../domain/services/motor_financiero.dart';
import 'devengar_intereses_use_case.dart';

/// Caso de Uso: Verifica préstamos activos y aplica devengamientos devengados pendientes (Lazy Catch-Up).
/// Garantiza que el paso del tiempo genere los intereses automáticamente sin necesidad de daemons.
class VerificarYDevengarAutomaticoUseCase {
  final IPrestamoRepository prestamoRepository;
  final DevengarInteresesUseCase devengarInteresesUseCase;
  final MotorFinanciero motorFinanciero;

  const VerificarYDevengarAutomaticoUseCase({
    required this.prestamoRepository,
    required this.devengarInteresesUseCase,
    this.motorFinanciero = const MotorFinanciero(),
  });

  /// Ejecuta la verificación temporal. Retorna la cantidad de períodos devengados automáticamente.
  Future<int> execute({DateTime? fechaReferencia, int? prestamoId}) async {
    final now = fechaReferencia ?? DateTime.now();
    var prestamos = await prestamoRepository.obtenerActivos();
    if (prestamoId != null) {
      prestamos = prestamos.where((p) => p.id == prestamoId).toList();
    }
    int periodosDevengados = 0;

    for (final prestamo in prestamos) {
      var prestamoActual = prestamo;
      if (!prestamoActual.isActivo || prestamoActual.saldoActual.saldoCapital.isZero) {
        continue;
      }

      var movimientos = await prestamoRepository.obtenerMovimientos(prestamo.id!);

      // Buscar la última fecha de corte/hito (devengamiento, reestructuración o inicio del préstamo)
      int ultimaFechaMs = prestamo.fechaInicio;
      for (final m in movimientos) {
        if ((m.tipo == TipoMovimiento.interesGenerado ||
                m.tipo == TipoMovimiento.reestructuracion) &&
            m.fecha > ultimaFechaMs) {
          ultimaFechaMs = m.fecha;
        }
      }

      DateTime cursorFecha = DateTime.fromMillisecondsSinceEpoch(ultimaFechaMs);
      DateTime proximoCierre;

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
        // Para mensual estándar sin corte explícito, el ciclo se asienta al día 1 de cada mes
        diaMesRef = prestamo.tasa.periodo == PeriodoTasa.mensual ? 1 : inicioObj.day;
        mesAnualRef = inicioObj.month;
      }

      if (prestamo.fechaPrimerCorte != null &&
          DateTime.fromMillisecondsSinceEpoch(prestamo.fechaPrimerCorte!).isAfter(cursorFecha)) {
        proximoCierre = DateTime.fromMillisecondsSinceEpoch(prestamo.fechaPrimerCorte!);
      } else {
        proximoCierre = CalculadorFechasCorte.calcularSiguienteCorte(
          cortePrevio: cursorFecha,
          periodo: prestamo.tasa.periodo,
          diaMesReferencia: diaMesRef,
          diaSemanaReferencia: diaSemanaRef,
          mesAnualReferencia: mesAnualRef,
        );
      }

      while (!proximoCierre.isAfter(now)) {
        final cursorDia = DateTime(cursorFecha.year, cursorFecha.month, cursorFecha.day);
        final proximoCierreDia = DateTime(proximoCierre.year, proximoCierre.month, proximoCierre.day);
        final diasTranscurridos = proximoCierreDia.difference(cursorDia).inDays;

        List<TramoDesembolso>? tramos;
        if (prestamo.prorratearInteres) {
          final tramosCalculados = motorFinanciero.calcularTramosPeriodo(
            fechaInicioPeriodo: cursorDia,
            fechaFinPeriodo: proximoCierreDia,
            diasReferenciaPeriodo: prestamo.tasa.periodo.diasReferencia,
            movimientos: movimientos,
            capitalInicialPeriodo: prestamo.capitalInicial,
          );
          if (tramosCalculados.isNotEmpty) {
            tramos = tramosCalculados;
          }
        }

        final bool esCicloCompleto = CalculadorFechasCorte.esCicloCompleto(
          fechaInicio: cursorDia,
          fechaCorte: proximoCierreDia,
          periodo: prestamo.tasa.periodo,
          diaSemanaDeseado: diaSemanaRef,
          diaMesDeseado: diaMesRef,
          mesAnualDeseado: mesAnualRef,
        );

        final diasEfectivosDevengamiento = esCicloCompleto
            ? prestamo.tasa.periodo.diasReferencia
            : diasTranscurridos;

        final bool esProrrateado = prestamo.prorratearInteres &&
            ((tramos != null && tramos.isNotEmpty) || !esCicloCompleto);

        final glosa = (tramos != null && tramos.length > 1)
            ? 'Devengamiento con prorrateo por tramos (${tramos.length} tramos)'
            : (esProrrateado
                ? 'Devengamiento prorrateado ($diasTranscurridos días de ${prestamo.tasa.periodo.diasReferencia})'
                : 'Devengamiento automático (${prestamo.tasa.periodo.etiqueta.toLowerCase()})');

        Money? capitalBasePactado;
        if (!prestamo.prorratearInteres) {
          // Determinar capital al inicio del ciclo
          final movsPrevios = movimientos.where((m) {
            final mDia = DateTime.fromMillisecondsSinceEpoch(m.fecha);
            final mDiaNorm = DateTime(mDia.year, mDia.month, mDia.day);
            return !mDiaNorm.isAfter(cursorDia);
          }).toList();
          final capInicio = movsPrevios.isNotEmpty
              ? movsPrevios.last.saldoCapitalResultante
              : prestamo.capitalInicial;

          // Sumar desembolsos adicionales dentro del ciclo
          final desembolsosNuevos = movimientos.where((m) {
            if (m.tipo != TipoMovimiento.desembolso) return false;
            final mDia = DateTime.fromMillisecondsSinceEpoch(m.fecha);
            final mDiaNorm = DateTime(mDia.year, mDia.month, mDia.day);
            return mDiaNorm.isAfter(cursorDia) && !mDiaNorm.isAfter(proximoCierreDia);
          });
          int extraCents = 0;
          for (final d in desembolsosNuevos) {
            extraCents += (d.debe ?? Money.zero).cents;
          }
          final capEsperado = Money.fromCents(capInicio.cents + extraCents);
          if (capEsperado > prestamoActual.saldoActual.saldoCapital) {
            capitalBasePactado = capEsperado;
          }
        }

        final saldoNuevo = await devengarInteresesUseCase.execute(
          prestamoId: prestamoActual.id!,
          diasTranscurridos: diasEfectivosDevengamiento,
          fecha: proximoCierre.millisecondsSinceEpoch,
          detalle: glosa,
          tramosProrrateo: tramos,
          capitalBase: capitalBasePactado,
        );

        movimientos = await prestamoRepository.obtenerMovimientos(prestamo.id!);
        prestamoActual = prestamoActual.copyWith(saldoActual: saldoNuevo);
        periodosDevengados++;
        cursorFecha = proximoCierre;

        proximoCierre = CalculadorFechasCorte.calcularSiguienteCorte(
          cortePrevio: cursorFecha,
          periodo: prestamo.tasa.periodo,
          diaMesReferencia: diaMesRef,
          diaSemanaReferencia: diaSemanaRef,
          mesAnualReferencia: mesAnualRef,
        );
      }
    }

    return periodosDevengados;
  }

  /// Calcula la fecha en la que vence el próximo ciclo de interés.
  /// Para tasas mensuales, si el préstamo inició a mitad de mes, el primer corte se hace el 1 del mes siguiente.
  static DateTime calcularProximaFecha(DateTime desde, PeriodoTasa periodo) {
    switch (periodo) {
      case PeriodoTasa.diario:
        return desde.add(const Duration(days: 1));
      case PeriodoTasa.semanal:
        return desde.add(const Duration(days: 7));
      case PeriodoTasa.quincenal:
        return desde.add(const Duration(days: 15));
      case PeriodoTasa.mensual:
        int newYear = desde.year;
        int newMonth = desde.month + 1;
        if (newMonth > 12) {
          newYear++;
          newMonth = 1;
        }
        // Corte siempre al 1 de cada mes para ciclos mensuales estándar
        final day = 1;
        return DateTime(newYear, newMonth, day, desde.hour, desde.minute, desde.second);
      case PeriodoTasa.anual:
        return DateTime(desde.year + 1, desde.month, desde.day, desde.hour, desde.minute, desde.second);
    }
  }
}

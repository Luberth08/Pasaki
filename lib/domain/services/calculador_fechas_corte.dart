import 'dart:math';
import '../models/periodo_tasa.dart';

/// Servicio de dominio para el cálculo de fechas de corte y devengamiento de préstamos.
/// Resuelve de forma determinista la convención de días fijos, quincenas y fin de mes.
class CalculadorFechasCorte {
  const CalculadorFechasCorte._();

  /// Retorna la cantidad de días en un mes específico (considera años bisiestos).
  static int diasEnMes(int anio, int mes) {
    return DateTime(anio, mes + 1, 0).day;
  }

  /// Calcula la fecha en la que debe realizarse el PRIMER corte/cobro del préstamo.
  ///
  /// - [fechaDesembolso]: Fecha en que se entrega el dinero.
  /// - [periodo]: Frecuencia de la tasa (diario, semanal, quincenal, mensual, anual).
  /// - [diaSemanaDeseado]: Para semanal (1 = Lunes, ..., 7 = Domingo). Por defecto el de la fecha de desembolso.
  /// - [diaMesDeseado]: Para mensual (1 al 31). Por defecto el día de la fecha de desembolso.
  static DateTime calcularPrimerCorte({
    required DateTime fechaDesembolso,
    required PeriodoTasa periodo,
    int? diaSemanaDeseado,
    int? diaMesDeseado,
    int? mesAnualDeseado,
  }) {
    final base = DateTime(
      fechaDesembolso.year,
      fechaDesembolso.month,
      fechaDesembolso.day,
    );

    switch (periodo) {
      case PeriodoTasa.diario:
        return base.add(const Duration(days: 1));

      case PeriodoTasa.semanal:
        final diaTarget = diaSemanaDeseado ?? base.weekday;
        int diasHasta = (diaTarget - base.weekday) % 7;
        if (diasHasta <= 0) diasHasta += 7;
        return base.add(Duration(days: diasHasta));

      case PeriodoTasa.quincenal:
        // Esquema clásico fijo: Días 15 y Fin de Mes
        if (base.day < 15) {
          return DateTime(base.year, base.month, 15);
        } else {
          final ultimoDiaMes = diasEnMes(base.year, base.month);
          if (base.day < ultimoDiaMes) {
            return DateTime(base.year, base.month, ultimoDiaMes);
          } else {
            // Desembolsó el último día del mes -> primer corte el 15 del mes siguiente
            int nextMonth = base.month + 1;
            int nextYear = base.year;
            if (nextMonth > 12) {
              nextMonth = 1;
              nextYear++;
            }
            return DateTime(nextYear, nextMonth, 15);
          }
        }

      case PeriodoTasa.mensual:
        final diaTarget = diaMesDeseado ?? base.day;
        if (diaTarget > base.day) {
          // El corte cae en el mes en curso
          final maxDiasMesActual = diasEnMes(base.year, base.month);
          final diaAjustado = min(diaTarget, maxDiasMesActual);
          return DateTime(base.year, base.month, diaAjustado);
        } else {
          // El corte cae en el mes siguiente
          int nextMonth = base.month + 1;
          int nextYear = base.year;
          if (nextMonth > 12) {
            nextMonth = 1;
            nextYear++;
          }
          final maxDiasMesSig = diasEnMes(nextYear, nextMonth);
          final diaAjustado = min(diaTarget, maxDiasMesSig);
          return DateTime(nextYear, nextMonth, diaAjustado);
        }

      case PeriodoTasa.anual:
        final mesTarget = mesAnualDeseado ?? base.month;
        final diaTarget = diaMesDeseado ?? base.day;
        final maxDiasEsteAnio = diasEnMes(base.year, mesTarget);
        final fechaEsteAnio = DateTime(base.year, mesTarget, min(diaTarget, maxDiasEsteAnio));

        if (fechaEsteAnio.isAfter(base)) {
          return fechaEsteAnio;
        } else {
          final nextYear = base.year + 1;
          final maxDiasNextYear = diasEnMes(nextYear, mesTarget);
          return DateTime(nextYear, mesTarget, min(diaTarget, maxDiasNextYear));
        }
    }
  }

  /// Calcula la fecha del SIGUIENTE corte a partir de una fecha de corte previa.
  /// [diaMesReferencia]: Preserva el día original pactado para meses de distinta duración o cortes ad-hoc.
  /// [diaSemanaReferencia]: Preserva el día de la semana original para préstamos semanales (1 = Lunes, ..., 7 = Domingo).
  /// [mesAnualReferencia]: Preserva el mes del corte anual pactado.
  static DateTime calcularSiguienteCorte({
    required DateTime cortePrevio,
    required PeriodoTasa periodo,
    int? diaMesReferencia,
    int? diaSemanaReferencia,
    int? mesAnualReferencia,
  }) {
    final base = DateTime(cortePrevio.year, cortePrevio.month, cortePrevio.day);

    switch (periodo) {
      case PeriodoTasa.diario:
        return base.add(const Duration(days: 1));

      case PeriodoTasa.semanal:
        final diaTarget = diaSemanaReferencia ?? base.weekday;
        int diasHasta = (diaTarget - base.weekday) % 7;
        if (diasHasta <= 0) diasHasta += 7;
        return base.add(Duration(days: diasHasta));

      case PeriodoTasa.quincenal:
        // Quincenal estándar: día 15 y fin de mes
        if (base.day < 15) {
          return DateTime(base.year, base.month, 15);
        } else {
          final finMes = diasEnMes(base.year, base.month);
          if (base.day < finMes) {
            return DateTime(base.year, base.month, finMes);
          } else {
            // Ya es fin de mes -> día 15 del siguiente mes
            int nextMonth = base.month + 1;
            int nextYear = base.year;
            if (nextMonth > 12) {
              nextMonth = 1;
              nextYear++;
            }
            return DateTime(nextYear, nextMonth, 15);
          }
        }

      case PeriodoTasa.mensual:
        final diaDeseado = diaMesReferencia ?? base.day;
        final maxDiasMesActual = diasEnMes(base.year, base.month);
        final diaAjustadoMesActual = min(diaDeseado, maxDiasMesActual);

        // Si hoy aún no alcanzó el día deseado del mes actual, el próximo corte es en este mes
        if (base.day < diaAjustadoMesActual) {
          return DateTime(base.year, base.month, diaAjustadoMesActual);
        }

        // Si ya pasó el día deseado en este mes -> se proyecta al mes siguiente
        int nextMonth = base.month + 1;
        int nextYear = base.year;
        if (nextMonth > 12) {
          nextMonth = 1;
          nextYear++;
        }
        final maxDiasNext = diasEnMes(nextYear, nextMonth);
        final diaAjustadoNext = min(diaDeseado, maxDiasNext);
        return DateTime(nextYear, nextMonth, diaAjustadoNext);

      case PeriodoTasa.anual:
        final mesTarget = mesAnualReferencia ?? base.month;
        final diaDeseado = diaMesReferencia ?? base.day;
        final maxDiasEsteAnio = diasEnMes(base.year, mesTarget);
        final fechaEsteAnio = DateTime(base.year, mesTarget, min(diaDeseado, maxDiasEsteAnio));

        if (base.isBefore(fechaEsteAnio)) {
          return fechaEsteAnio;
        } else {
          final nextYear = base.year + 1;
          final maxDiasNext = diasEnMes(nextYear, mesTarget);
          return DateTime(nextYear, mesTarget, min(diaDeseado, maxDiasNext));
        }
    }
  }

  /// Proyecta las siguientes N fechas de corte a partir de una fecha de desembolso.
  static List<DateTime> proyectarCortes({
    required DateTime fechaDesembolso,
    required PeriodoTasa periodo,
    int? diaSemanaDeseado,
    int? diaMesDeseado,
    int? mesAnualDeseado,
    int cantidad = 3,
  }) {
    if (cantidad <= 0) return [];

    final list = <DateTime>[];
    final primer = calcularPrimerCorte(
      fechaDesembolso: fechaDesembolso,
      periodo: periodo,
      diaSemanaDeseado: diaSemanaDeseado,
      diaMesDeseado: diaMesDeseado,
      mesAnualDeseado: mesAnualDeseado,
    );
    list.add(primer);

    final diaReferencia = diaMesDeseado ?? primer.day;
    DateTime cursor = primer;

    for (int i = 1; i < cantidad; i++) {
      cursor = calcularSiguienteCorte(
        cortePrevio: cursor,
        periodo: periodo,
        diaMesReferencia: diaReferencia,
      );
      list.add(cursor);
    }

    return list;
  }

  /// Determina si el período transcurrido entre [fechaInicio] y [fechaCorte]
  /// corresponde a un ciclo completo pactado (sin fracción o corte parcial).
  static bool esCicloCompleto({
    required DateTime fechaInicio,
    required DateTime fechaCorte,
    required PeriodoTasa periodo,
    int? diaSemanaDeseado,
    int? diaMesDeseado,
    int? mesAnualDeseado,
  }) {
    final fInicio = DateTime(fechaInicio.year, fechaInicio.month, fechaInicio.day);
    final fCorte = DateTime(fechaCorte.year, fechaCorte.month, fechaCorte.day);
    final dias = fCorte.difference(fInicio).inDays;

    switch (periodo) {
      case PeriodoTasa.diario:
        return true;

      case PeriodoTasa.semanal:
        final diaTarget = diaSemanaDeseado ?? fInicio.weekday;
        return diaTarget == fInicio.weekday || dias >= 7;

      case PeriodoTasa.quincenal:
        // En esquema 15 y fin de mes:
        // - Desembolso día 15 cortando a fin de mes -> 2da quincena completa
        // - Desembolso a fin de mes cortando al 15 -> 1ra quincena completa
        // - Desembolso día 1 cortando al 15 -> 1ra quincena completa
        final finMesInicio = diasEnMes(fInicio.year, fInicio.month);
        final finMesCorte = diasEnMes(fCorte.year, fCorte.month);
        final esInicioQuincena = fInicio.day == 1 || fInicio.day == 15 || fInicio.day == finMesInicio;
        final esFinQuincena = fCorte.day == 15 || fCorte.day == finMesCorte;
        return (esInicioQuincena && esFinQuincena) || dias >= 15;

      case PeriodoTasa.mensual:
        final diaTarget = diaMesDeseado ?? fInicio.day;
        final finMesInicio = diasEnMes(fInicio.year, fInicio.month);
        final finMesCorte = diasEnMes(fCorte.year, fCorte.month);
        final esMismoDia = diaTarget == fInicio.day;
        final esAmbosFinMes = fInicio.day == finMesInicio && fCorte.day == finMesCorte;
        return esMismoDia || esAmbosFinMes || dias >= 30;

      case PeriodoTasa.anual:
        final mesTarget = mesAnualDeseado ?? fInicio.month;
        final diaTarget = diaMesDeseado ?? fInicio.day;
        final esMismaFecha = mesTarget == fInicio.month && diaTarget == fInicio.day;
        return esMismaFecha || dias >= 360;
    }
  }
}

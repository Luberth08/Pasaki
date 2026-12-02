import '../../core/domain/money.dart';

/// Tipo de tramo de capital sobre el cual se calcula el interés en un cierre de ciclo.
enum TipoTramoInteres {
  base,
  desembolso,
  amortizacion,
}

/// Representa una subtrama individual de cálculo de intereses dentro de un cierre de ciclo (RF-12, RF-13).
class TramoInteres {
  final int? id;
  final int movimientoId;
  final TipoTramoInteres tipo;
  final String? descripcion;
  final Money capitalBase;
  final Money? capitalPrevio;
  final Money? montoCapitalizado;
  final double tasaPorcentaje;
  final int diasActivos;
  final int diasTotales;
  final Money interesGenerado;
  final DateTime? fechaDesembolso;
  final int? movimientoOrigenId;

  const TramoInteres({
    this.id,
    required this.movimientoId,
    required this.tipo,
    this.descripcion,
    required this.capitalBase,
    this.capitalPrevio,
    this.montoCapitalizado,
    required this.tasaPorcentaje,
    required this.diasActivos,
    required this.diasTotales,
    required this.interesGenerado,
    this.fechaDesembolso,
    this.movimientoOrigenId,
  });

  Map<String, dynamic> toMap() {
    return {
      if (id != null) 'id': id,
      'movimiento_id': movimientoId,
      'tipo': tipo.name,
      'descripcion': descripcion,
      'capital_base_cents': capitalBase.cents,
      'capital_previo_cents': capitalPrevio?.cents,
      'monto_capitalizado_cents': montoCapitalizado?.cents,
      'tasa_porcentaje': tasaPorcentaje,
      'dias_activos': diasActivos,
      'dias_totales': diasTotales,
      'interes_generado_cents': interesGenerado.cents,
      'fecha_desembolso': fechaDesembolso?.millisecondsSinceEpoch,
      'movimiento_origen_id': movimientoOrigenId,
    };
  }

  factory TramoInteres.fromMap(Map<String, dynamic> map) {
    return TramoInteres(
      id: map['id'] as int?,
      movimientoId: map['movimiento_id'] as int,
      tipo: TipoTramoInteres.values.firstWhere(
        (e) => e.name == map['tipo'],
        orElse: () => TipoTramoInteres.base,
      ),
      descripcion: map['descripcion'] as String?,
      capitalBase: Money.fromCents(map['capital_base_cents'] as int? ?? 0),
      capitalPrevio: map['capital_previo_cents'] != null
          ? Money.fromCents(map['capital_previo_cents'] as int)
          : null,
      montoCapitalizado: map['monto_capitalizado_cents'] != null
          ? Money.fromCents(map['monto_capitalizado_cents'] as int)
          : null,
      tasaPorcentaje: (map['tasa_porcentaje'] as num?)?.toDouble() ?? 0.0,
      diasActivos: map['dias_activos'] as int? ?? 0,
      diasTotales: map['dias_totales'] as int? ?? 0,
      interesGenerado: Money.fromCents(map['interes_generado_cents'] as int? ?? 0),
      fechaDesembolso: map['fecha_desembolso'] != null
          ? DateTime.fromMillisecondsSinceEpoch(map['fecha_desembolso'] as int)
          : null,
      movimientoOrigenId: map['movimiento_origen_id'] as int?,
    );
  }
}

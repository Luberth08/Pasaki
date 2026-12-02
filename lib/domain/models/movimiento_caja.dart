import '../../core/domain/money.dart';
import 'tipo_movimiento.dart';

/// Representa un flujo de efectivo real en caja (ingreso por cobro o egreso por desembolso).
class MovimientoCaja {
  final int id;
  final int prestamoId;
  final int clienteId;
  final String clienteNombre;
  final String? clienteAlias;
  final int fecha; // Timestamp ms
  final TipoMovimiento tipo;
  final String detalle;
  final Money monto;
  final bool esIngreso;

  const MovimientoCaja({
    required this.id,
    required this.prestamoId,
    required this.clienteId,
    required this.clienteNombre,
    this.clienteAlias,
    required this.fecha,
    required this.tipo,
    required this.detalle,
    required this.monto,
    required this.esIngreso,
  });

  String get nombreVisual {
    if (clienteAlias != null && clienteAlias!.trim().isNotEmpty) {
      return '$clienteNombre (${clienteAlias!.trim()})';
    }
    return clienteNombre;
  }

  DateTime get fechaDateTime => DateTime.fromMillisecondsSinceEpoch(fecha);

  factory MovimientoCaja.fromMap(Map<String, dynamic> map) {
    final tipoStr = map['tipo'] as String;
    final tipo = TipoMovimiento.values.byName(tipoStr);
    final esIngreso = tipo == TipoMovimiento.pago;
    final debeCents = map['debe_cents'] as int?;
    final haberCents = map['haber_cents'] as int?;

    final monto = esIngreso
        ? Money.fromCents(haberCents ?? 0)
        : Money.fromCents(debeCents ?? 0);

    return MovimientoCaja(
      id: map['id'] as int,
      prestamoId: map['prestamo_id'] as int,
      clienteId: map['cliente_id'] as int,
      clienteNombre: map['cliente_nombre'] as String? ?? 'Cliente',
      clienteAlias: map['cliente_alias'] as String?,
      fecha: map['fecha'] as int,
      tipo: tipo,
      detalle: map['detalle'] as String? ?? '',
      monto: monto,
      esIngreso: esIngreso,
    );
  }
}


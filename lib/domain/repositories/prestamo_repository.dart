import '../../core/domain/money.dart';
import '../models/distribucion_pago.dart';
import '../models/movimiento_caja.dart';
import '../models/movimiento_financiero.dart';
import '../models/prestamo.dart';
import '../models/saldo_cuenta.dart';
import '../models/tasa_interes.dart';
import '../models/tramo_interes.dart';

abstract class IPrestamoRepository {
  /// Registra el préstamo y su movimiento inicial de desembolso dentro de una transacción ACID.
  Future<Prestamo> crearConDesembolso(Prestamo prestamo, {String? detalleDesembolso});

  /// Registra un desembolso adicional y actualiza el saldo de capital dentro de una transacción ACID (RF-13).
  Future<void> registrarDesembolsoAdicionalTransaccional({
    required int prestamoId,
    required Money montoAdicional,
    required String detalle,
    required int fecha,
  });

  /// Anula un desembolso adicional si y solo si es el último movimiento del préstamo.
  Future<void> anularDesembolsoAdicional({
    required int prestamoId,
    required int movimientoId,
  });

  /// Registra un pago y actualiza los saldos en una única transacción ACID.
  Future<void> registrarPagoTransaccional({
    required int prestamoId,
    required DistribucionPago distribucion,
    required String detalle,
    required int fecha,
  });

  /// Registra el devengamiento periódico de intereses de forma atómica.
  Future<void> registrarDevengamientoTransaccional({
    required int prestamoId,
    required SaldoCuenta nuevoSaldo,
    required String detalle,
    required int fecha,
  });

  /// Registra el cierre de un ciclo de devengamiento (con posible capitalización, un único movimiento
  /// consolidado de interés generado y sus tramos relacionales de liquidación) de forma atómica.
  Future<void> registrarCierreCicloTransaccional({
    required int prestamoId,
    required int fecha,
    Money? montoCapitalizado,
    String? detalleCapitalizacion,
    required Money montoInteresTotal,
    required String detalleInteres,
    required List<TramoInteres> tramosInteres,
  });

  /// Obtiene los tramos de liquidación asociados a un movimiento de interés devengado.
  Future<List<TramoInteres>> obtenerTramosInteres(int movimientoId);

  /// Registra una reestructuración o capitalización de mora de forma atómica.
  Future<void> registrarReestructuracionTransaccional({
    required int prestamoId,
    required SaldoCuenta nuevoSaldo,
    required TasaInteres nuevaTasa,
    required String motivo,
    required int fecha,
  });

  /// Registra una renegociación global de parámetros (tasa, modalidad, prorrateo, corte y capitalización opcional) de forma atómica.
  Future<void> registrarRenegociacionTransaccional({
    required int prestamoId,
    required Prestamo prestamoActualizado,
    required String motivo,
    required int fecha,
    Money? montoCapitalizado,
    String? detalleCapitalizacion,
    Money? montoInteresLiquidado,
    String? detalleInteresLiquidado,
    List<TramoInteres>? tramosInteres,
  });

  /// Registra un ajuste de balance (capital o interés, incremento o decremento) en una transacción ACID.
  Future<void> registrarAjusteTransaccional({
    required int prestamoId,
    required SaldoCuenta nuevoSaldo,
    required String detalle,
    Money? debe,
    Money? haber,
    required int fecha,
  });

  Future<Prestamo?> obtenerPorId(int id);
  Future<List<Prestamo>> obtenerPorCliente(int clienteId);
  Future<List<Prestamo>> obtenerActivos();
  Future<List<Prestamo>> obtenerTodos();
  Future<List<MovimientoFinanciero>> obtenerMovimientos(int prestamoId);

  /// Obtiene los movimientos de flujo de caja real (pagos y desembolsos) de todos los préstamos,
  /// opcionalmente acotados por un rango de fechas.
  Future<List<MovimientoCaja>> obtenerFlujoCaja({DateTime? desde, DateTime? hasta});
}

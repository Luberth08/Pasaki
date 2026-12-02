import 'package:sqflite/sqflite.dart';
import '../../core/domain/money.dart';
import '../../domain/models/distribucion_pago.dart';
import '../../domain/models/movimiento_caja.dart';
import '../../domain/models/movimiento_financiero.dart';
import '../../domain/models/prestamo.dart';
import '../../domain/models/saldo_cuenta.dart';
import '../../domain/models/tasa_interes.dart';
import '../../domain/models/tipo_movimiento.dart';
import '../../domain/models/tramo_interes.dart';
import '../../domain/repositories/prestamo_repository.dart';

class SqlitePrestamoRepository implements IPrestamoRepository {
  final Database db;

  const SqlitePrestamoRepository(this.db);

  @override
  Future<Prestamo> crearConDesembolso(Prestamo prestamo, {String? detalleDesembolso}) async {
    return await db.transaction((txn) async {
      // 1. Insertar el préstamo
      final prestamoId = await txn.insert('prestamos', prestamo.toMap());

      // 2. Registrar el movimiento inalterable de desembolso inicial
      final movimientoInicial = MovimientoFinanciero(
        prestamoId: prestamoId,
        fecha: prestamo.fechaInicio,
        tipo: TipoMovimiento.desembolso,
        detalle: detalleDesembolso ?? 'Desembolso de capital inicial',
        debe: prestamo.capitalInicial,
        haber: null,
        saldoCapitalResultante: prestamo.capitalInicial,
        saldoInteresResultante: prestamo.saldoActual.saldoInteres,
        createdAt: prestamo.createdAt,
      );

      await txn.insert('movimientos', movimientoInicial.toMap());

      return prestamo.copyWith(id: prestamoId);
    });
  }

  @override
  Future<void> registrarDesembolsoAdicionalTransaccional({
    required int prestamoId,
    required Money montoAdicional,
    required String detalle,
    required int fecha,
  }) async {
    await db.transaction((txn) async {
      final rows = await txn.query(
        'prestamos',
        where: 'id = ?',
        whereArgs: [prestamoId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('El préstamo con ID $prestamoId no existe.');
      }
      final prestamo = Prestamo.fromMap(rows.first);
      final nuevoCapital = prestamo.saldoActual.saldoCapital + montoAdicional;

      // 1. Registrar movimiento inalterable de desembolso en el libro mayor
      final movimiento = MovimientoFinanciero(
        prestamoId: prestamoId,
        fecha: fecha,
        tipo: TipoMovimiento.desembolso,
        detalle: detalle,
        debe: montoAdicional,
        haber: null,
        saldoCapitalResultante: nuevoCapital,
        saldoInteresResultante: prestamo.saldoActual.saldoInteres,
        createdAt: DateTime.now().millisecondsSinceEpoch,
      );
      await txn.insert('movimientos', movimiento.toMap());

      // 2. Actualizar el saldo de capital del préstamo
      await txn.update(
        'prestamos',
        {
          'saldo_capital_cents': nuevoCapital.cents,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [prestamoId],
      );
    });
  }

  @override
  Future<void> anularDesembolsoAdicional({
    required int prestamoId,
    required int movimientoId,
  }) async {
    await db.transaction((txn) async {
      // 1. Obtener todos los movimientos del préstamo en orden cronológico
      final movRows = await txn.query(
        'movimientos',
        where: 'prestamo_id = ?',
        whereArgs: [prestamoId],
        orderBy: 'fecha ASC, id ASC',
      );

      if (movRows.isEmpty) {
        throw StateError('El préstamo no tiene movimientos.');
      }

      final todosMovs = movRows.map((r) => MovimientoFinanciero.fromMap(r)).toList();

      // 2. Verificar que el movimiento a anular exista
      final targetIndex = todosMovs.indexWhere((m) => m.id == movimientoId);
      if (targetIndex == -1) {
        throw StateError('El movimiento con ID $movimientoId no existe en este préstamo.');
      }

      final targetMov = todosMovs[targetIndex];

      // 3. Validar que sea de tipo desembolso
      if (targetMov.tipo != TipoMovimiento.desembolso) {
        throw StateError('Solo se pueden anular movimientos de desembolso.');
      }

      // 4. Validar que no sea el desembolso inicial (índice 0)
      if (targetIndex == 0) {
        throw StateError('No se puede anular el desembolso inicial. Para eliminarlo, cancele o elimine el préstamo.');
      }

      // 5. Validar que sea estrictamente el último movimiento registrado (Rollback Inmediato)
      if (targetIndex != todosMovs.length - 1) {
        throw StateError(
          'No se puede anular el desembolso porque ya existen movimientos posteriores (pagos, cortes o ajustes).',
        );
      }

      // 6. Obtener el monto a revertir
      final montoARevertir = targetMov.debe ?? Money.zero;
      if (!montoARevertir.isPositive) {
        throw StateError('El monto del desembolso a anular debe ser mayor a cero.');
      }

      // 7. Obtener préstamo y verificar que el saldo de capital sea suficiente
      final prestamoRows = await txn.query(
        'prestamos',
        where: 'id = ?',
        whereArgs: [prestamoId],
        limit: 1,
      );
      if (prestamoRows.isEmpty) {
        throw StateError('El préstamo con ID $prestamoId no existe.');
      }
      final prestamo = Prestamo.fromMap(prestamoRows.first);

      if (prestamo.saldoActual.saldoCapital < montoARevertir) {
        throw StateError(
          'El saldo de capital actual (${prestamo.saldoActual.saldoCapital.formatBs()}) '
          'es menor al monto a revertir (${montoARevertir.formatBs()}).',
        );
      }

      final nuevoCapital = prestamo.saldoActual.saldoCapital - montoARevertir;

      // 8. Eliminar el movimiento
      await txn.delete(
        'movimientos',
        where: 'id = ?',
        whereArgs: [movimientoId],
      );

      // 9. Actualizar el saldo de capital del préstamo
      await txn.update(
        'prestamos',
        {
          'saldo_capital_cents': nuevoCapital.cents,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [prestamoId],
      );
    });
  }

  @override
  Future<void> registrarPagoTransaccional({
    required int prestamoId,
    required DistribucionPago distribucion,
    required String detalle,
    required int fecha,
  }) async {
    await db.transaction((txn) async {
      // 1. Insertar movimiento de pago en el libro
      final movimiento = MovimientoFinanciero(
        prestamoId: prestamoId,
        fecha: fecha,
        tipo: TipoMovimiento.pago,
        detalle: detalle,
        debe: null,
        haber: distribucion.montoTotalPagado,
        saldoCapitalResultante: distribucion.nuevoSaldo.saldoCapital,
        saldoInteresResultante: distribucion.nuevoSaldo.saldoInteres,
        createdAt: DateTime.now().millisecondsSinceEpoch,
      );

      await txn.insert('movimientos', movimiento.toMap());

      // 2. Actualizar saldos y estado en la tabla de préstamos
      final nuevoEstado = distribucion.nuevoSaldo.isLiquidado ? 'liquidado' : 'activo';

      await txn.update(
        'prestamos',
        {
          'saldo_capital_cents': distribucion.nuevoSaldo.saldoCapital.cents,
          'saldo_interes_cents': distribucion.nuevoSaldo.saldoInteres.cents,
          'estado': nuevoEstado,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [prestamoId],
      );
    });
  }

  @override
  Future<void> registrarDevengamientoTransaccional({
    required int prestamoId,
    required SaldoCuenta nuevoSaldo,
    required String detalle,
    required int fecha,
  }) async {
    await db.transaction((txn) async {
      final movimiento = MovimientoFinanciero(
        prestamoId: prestamoId,
        fecha: fecha,
        tipo: TipoMovimiento.interesGenerado,
        detalle: detalle,
        debe: null,
        haber: null,
        saldoCapitalResultante: nuevoSaldo.saldoCapital,
        saldoInteresResultante: nuevoSaldo.saldoInteres,
        createdAt: DateTime.now().millisecondsSinceEpoch,
      );

      await txn.insert('movimientos', movimiento.toMap());

      await txn.update(
        'prestamos',
        {
          'saldo_capital_cents': nuevoSaldo.saldoCapital.cents,
          'saldo_interes_cents': nuevoSaldo.saldoInteres.cents,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [prestamoId],
      );
    });
  }

  @override
  Future<void> registrarCierreCicloTransaccional({
    required int prestamoId,
    required int fecha,
    Money? montoCapitalizado,
    String? detalleCapitalizacion,
    required Money montoInteresTotal,
    required String detalleInteres,
    required List<TramoInteres> tramosInteres,
  }) async {
    await db.transaction((txn) async {
      final rows = await txn.query(
        'prestamos',
        where: 'id = ?',
        whereArgs: [prestamoId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('El préstamo con ID $prestamoId no existe.');
      }

      final pMap = rows.first;
      int capCents = pMap['saldo_capital_cents'] as int;
      int intCents = pMap['saldo_interes_cents'] as int;

      // 1. Si hay capitalización formal de intereses vencidos
      if (montoCapitalizado != null && montoCapitalizado.isPositive) {
        capCents += montoCapitalizado.cents;
        intCents -= montoCapitalizado.cents;
        if (intCents < 0) intCents = 0;

        final movCapitalizacion = MovimientoFinanciero(
          prestamoId: prestamoId,
          fecha: fecha,
          tipo: TipoMovimiento.capitalizacion,
          detalle: detalleCapitalizacion ??
              'Capitalización de intereses vencidos (${montoCapitalizado.formatBs()})',
          debe: montoCapitalizado,
          haber: null,
          saldoCapitalResultante: Money.fromCents(capCents),
          saldoInteresResultante: Money.fromCents(intCents),
          createdAt: DateTime.now().millisecondsSinceEpoch,
        );
        await txn.insert('movimientos', movCapitalizacion.toMap());
      }

      // 2. Insertar UN SOLO movimiento consolidado de interés generado
      intCents += montoInteresTotal.cents;
      final movInteres = MovimientoFinanciero(
        prestamoId: prestamoId,
        fecha: fecha,
        tipo: TipoMovimiento.interesGenerado,
        detalle: detalleInteres,
        debe: montoInteresTotal,
        haber: null,
        saldoCapitalResultante: Money.fromCents(capCents),
        saldoInteresResultante: Money.fromCents(intCents),
        createdAt: DateTime.now().millisecondsSinceEpoch,
      );
      final movimientoId = await txn.insert('movimientos', movInteres.toMap());

      // 3. Insertar sus subtramas relacionales en la tabla tramos_interes
      for (final tramo in tramosInteres) {
        await txn.insert('tramos_interes', {
          'movimiento_id': movimientoId,
          'tipo': tramo.tipo.name,
          'descripcion': tramo.descripcion,
          'capital_base_cents': tramo.capitalBase.cents,
          'capital_previo_cents': tramo.capitalPrevio?.cents,
          'monto_capitalizado_cents': tramo.montoCapitalizado?.cents,
          'tasa_porcentaje': tramo.tasaPorcentaje,
          'dias_activos': tramo.diasActivos,
          'dias_totales': tramo.diasTotales,
          'interes_generado_cents': tramo.interesGenerado.cents,
          'fecha_desembolso': tramo.fechaDesembolso?.millisecondsSinceEpoch,
          'movimiento_origen_id': tramo.movimientoOrigenId,
        });
      }

      // 4. Actualizar saldos finales del préstamo
      await txn.update(
        'prestamos',
        {
          'saldo_capital_cents': capCents,
          'saldo_interes_cents': intCents,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [prestamoId],
      );
    });
  }

  @override
  Future<List<TramoInteres>> obtenerTramosInteres(int movimientoId) async {
    final rows = await db.query(
      'tramos_interes',
      where: 'movimiento_id = ?',
      whereArgs: [movimientoId],
      orderBy: 'id ASC',
    );
    return rows.map((r) => TramoInteres.fromMap(r)).toList();
  }

  @override
  Future<void> registrarReestructuracionTransaccional({
    required int prestamoId,
    required SaldoCuenta nuevoSaldo,
    required TasaInteres nuevaTasa,
    required String motivo,
    required int fecha,
  }) async {
    await db.transaction((txn) async {
      final movimiento = MovimientoFinanciero(
        prestamoId: prestamoId,
        fecha: fecha,
        tipo: TipoMovimiento.reestructuracion,
        detalle: 'Reestructuración: $motivo',
        debe: null,
        haber: null,
        saldoCapitalResultante: nuevoSaldo.saldoCapital,
        saldoInteresResultante: nuevoSaldo.saldoInteres,
        createdAt: DateTime.now().millisecondsSinceEpoch,
      );

      await txn.insert('movimientos', movimiento.toMap());

      await txn.update(
        'prestamos',
        {
          'saldo_capital_cents': nuevoSaldo.saldoCapital.cents,
          'saldo_interes_cents': nuevoSaldo.saldoInteres.cents,
          'tasa_porcentaje': nuevaTasa.porcentaje,
          'tasa_periodo': nuevaTasa.periodo.name,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [prestamoId],
      );
    });
  }

  @override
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
  }) async {
    await db.transaction((txn) async {
      final rows = await txn.query(
        'prestamos',
        where: 'id = ?',
        whereArgs: [prestamoId],
        limit: 1,
      );
      if (rows.isEmpty) {
        throw StateError('El préstamo con ID $prestamoId no existe.');
      }

      final pMap = rows.first;
      int capCents = pMap['saldo_capital_cents'] as int;
      int intCents = pMap['saldo_interes_cents'] as int;

      // 1. Si hubo liquidación preventiva de interés hasta la fecha
      if (montoInteresLiquidado != null && montoInteresLiquidado.isPositive) {
        intCents += montoInteresLiquidado.cents;

        final movInteres = MovimientoFinanciero(
          prestamoId: prestamoId,
          fecha: fecha,
          tipo: TipoMovimiento.interesGenerado,
          detalle: detalleInteresLiquidado ?? 'Interés devengado previo a renegociación',
          debe: montoInteresLiquidado,
          haber: null,
          saldoCapitalResultante: Money.fromCents(capCents),
          saldoInteresResultante: Money.fromCents(intCents),
          createdAt: DateTime.now().millisecondsSinceEpoch,
        );
        final movInteresId = await txn.insert('movimientos', movInteres.toMap());

        if (tramosInteres != null && tramosInteres.isNotEmpty) {
          for (final tramo in tramosInteres) {
            final tramoMap = tramo.toMap();
            tramoMap['movimiento_id'] = movInteresId;
            await txn.insert('tramos_interes', tramoMap);
          }
        }
      }

      // 2. Si se solicitó capitalización (del saldo liquidado o existente)
      if (montoCapitalizado != null && montoCapitalizado.isPositive) {
        capCents += montoCapitalizado.cents;
        intCents -= montoCapitalizado.cents;
        if (intCents < 0) intCents = 0;

        final movCapitalizacion = MovimientoFinanciero(
          prestamoId: prestamoId,
          fecha: fecha,
          tipo: TipoMovimiento.capitalizacion,
          detalle: detalleCapitalizacion ??
              'Capitalización acordada en renegociación (${montoCapitalizado.formatBs()})',
          debe: montoCapitalizado,
          haber: null,
          saldoCapitalResultante: Money.fromCents(capCents),
          saldoInteresResultante: Money.fromCents(intCents),
          createdAt: DateTime.now().millisecondsSinceEpoch,
        );
        await txn.insert('movimientos', movCapitalizacion.toMap());
      }

      // 3. Movimiento de auditoría de renegociación/reestructuración
      final movRenegociacion = MovimientoFinanciero(
        prestamoId: prestamoId,
        fecha: fecha,
        tipo: TipoMovimiento.reestructuracion,
        detalle: 'Renegociación: $motivo',
        debe: null,
        haber: null,
        saldoCapitalResultante: Money.fromCents(capCents),
        saldoInteresResultante: Money.fromCents(intCents),
        createdAt: DateTime.now().millisecondsSinceEpoch,
      );
      await txn.insert('movimientos', movRenegociacion.toMap());

      // 4. Actualización integral de los parámetros del préstamo
      await txn.update(
        'prestamos',
        {
          'saldo_capital_cents': capCents,
          'saldo_interes_cents': intCents,
          'tasa_porcentaje': prestamoActualizado.tasa.porcentaje,
          'tasa_periodo': prestamoActualizado.tasa.periodo.name,
          'modalidad': prestamoActualizado.modalidad.name,
          'prorratear_interes': prestamoActualizado.prorratearInteres ? 1 : 0,
          'fecha_inicio': prestamoActualizado.fechaInicio,
          if (prestamoActualizado.fechaPrimerCorte != null)
            'fecha_primer_corte': prestamoActualizado.fechaPrimerCorte,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [prestamoId],
      );
    });
  }

  @override
  Future<void> registrarAjusteTransaccional({
    required int prestamoId,
    required SaldoCuenta nuevoSaldo,
    required String detalle,
    Money? debe,
    Money? haber,
    required int fecha,
  }) async {
    await db.transaction((txn) async {
      final movimiento = MovimientoFinanciero(
        prestamoId: prestamoId,
        fecha: fecha,
        tipo: TipoMovimiento.ajuste,
        detalle: detalle,
        debe: debe,
        haber: haber,
        saldoCapitalResultante: nuevoSaldo.saldoCapital,
        saldoInteresResultante: nuevoSaldo.saldoInteres,
        createdAt: DateTime.now().millisecondsSinceEpoch,
      );

      await txn.insert('movimientos', movimiento.toMap());

      final nuevoEstado = nuevoSaldo.isLiquidado ? 'liquidado' : 'activo';

      await txn.update(
        'prestamos',
        {
          'saldo_capital_cents': nuevoSaldo.saldoCapital.cents,
          'saldo_interes_cents': nuevoSaldo.saldoInteres.cents,
          'estado': nuevoEstado,
          'updated_at': DateTime.now().millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [prestamoId],
      );
    });
  }

  @override
  Future<Prestamo?> obtenerPorId(int id) async {
    final results = await db.query(
      'prestamos',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (results.isEmpty) return null;

    final movimientos = await obtenerMovimientos(id);
    return Prestamo.fromMap(results.first, movimientos: movimientos);
  }

  @override
  Future<List<Prestamo>> obtenerPorCliente(int clienteId) async {
    final results = await db.query(
      'prestamos',
      where: 'cliente_id = ?',
      whereArgs: [clienteId],
      orderBy: 'fecha_inicio DESC',
    );
    final prestamos = <Prestamo>[];
    for (final r in results) {
      final id = r['id'] as int;
      final movimientos = await obtenerMovimientos(id);
      prestamos.add(Prestamo.fromMap(r, movimientos: movimientos));
    }
    return prestamos;
  }

  @override
  Future<List<Prestamo>> obtenerActivos() async {
    final results = await db.query(
      'prestamos',
      where: 'estado = ?',
      whereArgs: ['activo'],
      orderBy: 'fecha_inicio DESC',
    );
    return results.map((r) => Prestamo.fromMap(r)).toList();
  }

  @override
  Future<List<Prestamo>> obtenerTodos() async {
    final results = await db.query(
      'prestamos',
      orderBy: 'fecha_inicio DESC',
    );
    final prestamos = <Prestamo>[];
    for (final r in results) {
      final id = r['id'] as int;
      final movimientos = await obtenerMovimientos(id);
      prestamos.add(Prestamo.fromMap(r, movimientos: movimientos));
    }
    return prestamos;
  }

  @override
  Future<List<MovimientoFinanciero>> obtenerMovimientos(int prestamoId) async {
    final results = await db.query(
      'movimientos',
      where: 'prestamo_id = ?',
      whereArgs: [prestamoId],
      orderBy: 'fecha ASC, id ASC',
    );
    return results.map((m) => MovimientoFinanciero.fromMap(m)).toList();
  }

  @override
  Future<List<MovimientoCaja>> obtenerFlujoCaja({DateTime? desde, DateTime? hasta}) async {
    final whereClauses = <String>["m.tipo IN ('pago', 'desembolso')"];
    final whereArgs = <dynamic>[];

    if (desde != null) {
      whereClauses.add('m.fecha >= ?');
      whereArgs.add(desde.millisecondsSinceEpoch);
    }
    if (hasta != null) {
      whereClauses.add('m.fecha <= ?');
      whereArgs.add(hasta.millisecondsSinceEpoch);
    }

    final whereSql = whereClauses.join(' AND ');

    final sql = '''
      SELECT 
        m.id,
        m.prestamo_id,
        m.fecha,
        m.tipo,
        m.detalle,
        m.debe_cents,
        m.haber_cents,
        p.cliente_id,
        c.nombre AS cliente_nombre,
        c.alias AS cliente_alias
      FROM movimientos m
      INNER JOIN prestamos p ON m.prestamo_id = p.id
      INNER JOIN clientes c ON p.cliente_id = c.id
      WHERE $whereSql
      ORDER BY m.fecha DESC, m.id DESC
    ''';

    final results = await db.rawQuery(sql, whereArgs);
    return results.map((r) => MovimientoCaja.fromMap(r)).toList();
  }
}

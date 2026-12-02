import 'package:sqflite/sqflite.dart';
import '../../domain/models/garantia_fisica.dart';
import '../../domain/repositories/garantia_fisica_repository.dart';

class SqliteGarantiaFisicaRepository implements IGarantiaFisicaRepository {
  final Database db;

  const SqliteGarantiaFisicaRepository(this.db);

  @override
  Future<GarantiaFisica> registrarGarantia(GarantiaFisica garantia) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = await db.insert('garantias_prendarias', {
      'prestamo_id': garantia.prestamoId,
      'tipo': garantia.tipo.codigo,
      'descripcion': garantia.descripcion.trim(),
      'valor_estimado_cents': garantia.valorEstimado?.cents,
      'estado': garantia.estado.codigo,
      'fecha_recepcion': garantia.fechaRecepcion,
      'fecha_devolucion': garantia.fechaDevolucion,
      'notas': garantia.notas?.trim().isNotEmpty == true ? garantia.notas!.trim() : null,
      'created_at': now,
      'updated_at': now,
    });

    return garantia.copyWith(id: id, createdAt: now, updatedAt: now);
  }

  @override
  Future<List<GarantiaFisica>> obtenerPorPrestamo(int prestamoId) async {
    final results = await db.query(
      'garantias_prendarias',
      where: 'prestamo_id = ?',
      whereArgs: [prestamoId],
      orderBy: 'created_at ASC',
    );

    return results.map((row) => GarantiaFisica.fromMap(row)).toList();
  }

  @override
  Future<GarantiaFisica?> obtenerPorId(int id) async {
    final results = await db.query(
      'garantias_prendarias',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (results.isEmpty) return null;
    return GarantiaFisica.fromMap(results.first);
  }

  @override
  Future<void> actualizarEstado({
    required int id,
    required EstadoGarantiaFisica estado,
    int? fechaDevolucion,
    String? notas,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final Map<String, dynamic> values = {
      'estado': estado.codigo,
      'updated_at': now,
    };

    if (fechaDevolucion != null) {
      values['fecha_devolucion'] = fechaDevolucion;
    } else if (estado == EstadoGarantiaFisica.devuelta) {
      values['fecha_devolucion'] = now;
    }

    if (notas != null) {
      values['notas'] = notas.trim().isNotEmpty ? notas.trim() : null;
    }

    await db.update(
      'garantias_prendarias',
      values,
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  @override
  Future<void> eliminarGarantia(int id) async {
    await db.delete(
      'garantias_prendarias',
      where: 'id = ?',
      whereArgs: [id],
    );
  }
}

import 'package:sqflite/sqflite.dart';
import '../../core/domain/money.dart';
import '../../domain/models/cliente.dart';
import '../../domain/models/garante.dart';
import '../../domain/models/prestamo.dart';
import '../../domain/repositories/garante_repository.dart';

class SqliteGaranteRepository implements IGaranteRepository {
  final Database db;

  const SqliteGaranteRepository(this.db);

  @override
  Future<Garante> asociarGarante({
    required int prestamoId,
    required int deudorId,
    required int garanteClienteId,
    String? relacion,
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final garante = Garante(
      prestamoId: prestamoId,
      deudorId: deudorId,
      garanteClienteId: garanteClienteId,
      relacion: relacion?.trim().isNotEmpty == true ? relacion!.trim() : null,
      createdAt: now,
    );

    final id = await db.insert('garantes', garante.toMap());
    return Garante(
      id: id,
      prestamoId: prestamoId,
      deudorId: deudorId,
      garanteClienteId: garanteClienteId,
      relacion: garante.relacion,
      createdAt: now,
    );
  }

  @override
  Future<List<GaranteConCliente>> obtenerGarantesPorPrestamo(int prestamoId) async {
    final query = '''
      SELECT g.*, 
             c.nombre AS c_nombre, 
             c.apellido AS c_apellido, 
             c.alias AS c_alias, 
             c.ci AS c_ci, 
             c.telefono_principal AS c_telefono_principal, 
             c.direccion AS c_direccion, 
             c.genero AS c_genero, 
             c.fecha_nacimiento AS c_fecha_nacimiento, 
             c.ingreso_mensual_cents AS c_ingreso_mensual_cents, 
             c.es_lista_negra AS c_es_lista_negra, 
             c.created_at AS c_created_at, 
             c.updated_at AS c_updated_at
      FROM garantes g
      INNER JOIN clientes c ON g.garante_cliente_id = c.id
      WHERE g.prestamo_id = ?
      ORDER BY g.id ASC
    ''';

    final results = await db.rawQuery(query, [prestamoId]);

    return results.map((row) {
      final garante = Garante(
        id: row['id'] as int?,
        prestamoId: row['prestamo_id'] as int?,
        deudorId: row['deudor_id'] as int,
        garanteClienteId: row['garante_cliente_id'] as int,
        relacion: row['relacion'] as String?,
        createdAt: row['created_at'] as int,
      );

      final cliente = Cliente(
        id: row['garante_cliente_id'] as int,
        nombre: row['c_nombre'] as String,
        apellido: row['c_apellido'] as String?,
        alias: row['c_alias'] as String?,
        ci: row['c_ci'] as String?,
        telefonoPrincipal: row['c_telefono_principal'] as String,
        direccion: row['c_direccion'] as String?,
        genero: row['c_genero'] as String?,
        fechaNacimiento: row['c_fecha_nacimiento'] as int?,
        ingresoMensual: row['c_ingreso_mensual_cents'] != null
            ? Money.fromCents(row['c_ingreso_mensual_cents'] as int)
            : null,
        esListaNegra: (row['c_es_lista_negra'] as int?) == 1,
        createdAt: row['c_created_at'] as int,
        updatedAt: row['c_updated_at'] as int,
      );

      return GaranteConCliente(garante: garante, cliente: cliente);
    }).toList();
  }

  @override
  Future<List<Prestamo>> obtenerPrestamosGarantizadosPorCliente(int clienteId) async {
    final query = '''
      SELECT p.*
      FROM prestamos p
      INNER JOIN garantes g ON g.prestamo_id = p.id
      WHERE g.garante_cliente_id = ?
      ORDER BY p.fecha_inicio DESC
    ''';

    final results = await db.rawQuery(query, [clienteId]);
    return results.map((row) => Prestamo.fromMap(row)).toList();
  }

  @override
  Future<void> eliminarGarante(int id) async {
    await db.delete('garantes', where: 'id = ?', whereArgs: [id]);
  }
}

import 'package:flutter_test/flutter_test.dart';
import 'package:pasaki/core/di/service_locator.dart';
import 'package:pasaki/data/datasources/app_database.dart';
import 'package:pasaki/data/datasources/dev_data_seeder.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    final inMemoryDb = await databaseFactory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON;');
        },
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE clientes (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              nombre TEXT NOT NULL,
              apellido TEXT,
              alias TEXT,
              ci TEXT,
              telefono_principal TEXT NOT NULL,
              direccion TEXT,
              genero TEXT,
              fecha_nacimiento INTEGER,
              ingreso_mensual_cents INTEGER,
              es_lista_negra INTEGER NOT NULL DEFAULT 0,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL
            );
          ''');
          await db.execute('''
            CREATE TABLE contactos (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              cliente_id INTEGER NOT NULL,
              telefono TEXT NOT NULL,
              etiqueta TEXT,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL,
              FOREIGN KEY (cliente_id) REFERENCES clientes(id) ON DELETE CASCADE
            );
          ''');
          await db.execute('''
            CREATE TABLE garantes (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              prestamo_id INTEGER,
              deudor_id INTEGER NOT NULL,
              garante_cliente_id INTEGER NOT NULL,
              relacion TEXT,
              created_at INTEGER NOT NULL,
              FOREIGN KEY (prestamo_id) REFERENCES prestamos(id) ON DELETE CASCADE,
              FOREIGN KEY (deudor_id) REFERENCES clientes(id) ON DELETE CASCADE,
              FOREIGN KEY (garante_cliente_id) REFERENCES clientes(id) ON DELETE RESTRICT
            );
          ''');
          await db.execute('''
            CREATE TABLE prestamos (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              cliente_id INTEGER NOT NULL,
              capital_inicial_cents INTEGER NOT NULL,
              tasa_porcentaje REAL NOT NULL,
              tasa_periodo TEXT NOT NULL,
              modalidad TEXT NOT NULL,
              saldo_capital_cents INTEGER NOT NULL,
              saldo_interes_cents INTEGER NOT NULL,
              estado TEXT NOT NULL DEFAULT 'activo',
              prorratear_interes INTEGER NOT NULL DEFAULT 0,
              fecha_inicio INTEGER NOT NULL,
              fecha_primer_corte INTEGER,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL,
              FOREIGN KEY (cliente_id) REFERENCES clientes(id) ON DELETE RESTRICT
            );
          ''');
          await db.execute('''
            CREATE TABLE garantias_prendarias (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              prestamo_id INTEGER NOT NULL,
              tipo TEXT NOT NULL DEFAULT 'otro',
              descripcion TEXT NOT NULL,
              valor_estimado_cents INTEGER,
              estado TEXT NOT NULL DEFAULT 'en_custodia',
              fecha_recepcion INTEGER NOT NULL,
              fecha_devolucion INTEGER,
              notas TEXT,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL,
              FOREIGN KEY (prestamo_id) REFERENCES prestamos(id) ON DELETE CASCADE
            );
          ''');
          await db.execute('''
            CREATE TABLE movimientos (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              prestamo_id INTEGER NOT NULL,
              fecha INTEGER NOT NULL,
              tipo TEXT NOT NULL,
              detalle TEXT NOT NULL,
              debe_cents INTEGER,
              haber_cents INTEGER,
              saldo_capital_cents INTEGER NOT NULL,
              saldo_interes_cents INTEGER NOT NULL,
              created_at INTEGER NOT NULL,
              FOREIGN KEY (prestamo_id) REFERENCES prestamos(id) ON DELETE CASCADE
            );
          ''');
          await db.execute('''
            CREATE TABLE tramos_interes (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              movimiento_id INTEGER NOT NULL,
              tipo TEXT NOT NULL,
              descripcion TEXT,
              capital_base_cents INTEGER NOT NULL,
              capital_previo_cents INTEGER,
              monto_capitalizado_cents INTEGER,
              tasa_porcentaje REAL NOT NULL,
              dias_activos INTEGER NOT NULL,
              dias_totales INTEGER NOT NULL,
              interes_generado_cents INTEGER NOT NULL,
              fecha_desembolso INTEGER,
              movimiento_origen_id INTEGER,
              FOREIGN KEY (movimiento_id) REFERENCES movimientos(id) ON DELETE CASCADE,
              FOREIGN KEY (movimiento_origen_id) REFERENCES movimientos(id) ON DELETE SET NULL
            );
          ''');
          await db.execute('''
            CREATE TABLE fichas_cobro (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              prestamo_id INTEGER NOT NULL,
              cliente_nombre TEXT NOT NULL,
              cliente_telefono TEXT NOT NULL,
              monto_capital_cents INTEGER NOT NULL,
              monto_interes_cents INTEGER NOT NULL,
              monto_total_cents INTEGER NOT NULL,
              estado TEXT NOT NULL DEFAULT 'pendiente',
              mensaje_whatsapp TEXT NOT NULL,
              qr_data TEXT,
              fecha_emision INTEGER NOT NULL,
              fecha_cobro INTEGER,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL,
              FOREIGN KEY (prestamo_id) REFERENCES prestamos(id) ON DELETE CASCADE
            );
          ''');
          await db.execute('''
            CREATE TABLE perfil_prestamista (
              id INTEGER PRIMARY KEY,
              nombre_titular TEXT NOT NULL,
              banco TEXT,
              numero_cuenta TEXT,
              qr_image_base64 TEXT,
              updated_at INTEGER NOT NULL
            );
          ''');
          await db.execute('''
            CREATE TABLE configuraciones (
              clave TEXT PRIMARY KEY,
              valor TEXT NOT NULL,
              updated_at INTEGER NOT NULL
            );
          ''');
        },
      ),
    );

    AppDatabase.setCustomInstance(inMemoryDb);
    await ServiceLocator.initialize();
  });

  tearDown(() async {
    await AppDatabase.close();
  });

  test('DevDataSeeder puebla clientes, prestamos, movimientos y perfil correctamente', () async {
    // 1. Verificar base vacía
    final clientesAntes = await ServiceLocator.clienteRepo.obtenerTodos();
    expect(clientesAntes.isEmpty, isTrue);

    // 2. Ejecutar Seeder
    await DevDataSeeder.poblar();

    // 3. Verificar que se poblaron 5 clientes
    final clientesDespues = await ServiceLocator.clienteRepo.obtenerTodos();
    expect(clientesDespues.length, equals(5));

    // 4. Verificar préstamos creados
    final prestamos = await ServiceLocator.prestamoRepo.obtenerTodos();
    expect(prestamos.length, equals(4));

    // 5. Verificar perfil
    final perfil = await ServiceLocator.perfilRepo.obtenerPerfil();
    expect(perfil, isNotNull);
    expect(perfil!.nombreTitular, equals('Carlos Méndez'));

    // 6. Verificar idempotencia: al llamar poblar sin forzar, no duplica
    await DevDataSeeder.poblar(forzarReinicio: false);
    final clientesRecheck = await ServiceLocator.clienteRepo.obtenerTodos();
    expect(clientesRecheck.length, equals(5));

    // 7. Verificar forzarReinicio: limpia y repuebla
    await DevDataSeeder.poblar(forzarReinicio: true);
    final clientesReinicio = await ServiceLocator.clienteRepo.obtenerTodos();
    expect(clientesReinicio.length, equals(5));
  });
}

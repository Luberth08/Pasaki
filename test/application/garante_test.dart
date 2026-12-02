import 'package:flutter_test/flutter_test.dart';
import 'package:pasaki/application/use_cases/garantes/asociar_garante_use_case.dart';
import 'package:pasaki/application/use_cases/garantes/desvincular_garante_use_case.dart';
import 'package:pasaki/application/use_cases/pagos/registrar_pago_use_case.dart';
import 'package:pasaki/application/use_cases/prestamos/crear_prestamo_use_case.dart';
import 'package:pasaki/core/domain/money.dart';
import 'package:pasaki/data/repositories/sqlite_cliente_repository.dart';
import 'package:pasaki/data/repositories/sqlite_garante_repository.dart';
import 'package:pasaki/data/repositories/sqlite_prestamo_repository.dart';
import 'package:pasaki/domain/models/cliente.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  late SqliteClienteRepository clienteRepo;
  late SqlitePrestamoRepository prestamoRepo;
  late SqliteGaranteRepository garanteRepo;
  late AsociarGaranteUseCase asociarGaranteUseCase;
  late CrearPrestamoUseCase crearPrestamoUseCase;
  late RegistrarPagoUseCase registrarPagoUseCase;

  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    db = await databaseFactory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: (database) async {
          await database.execute('PRAGMA foreign_keys = ON;');
        },
        onCreate: (database, version) async {
          await database.execute('''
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
          await database.execute('''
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
          await database.execute('''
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
          await database.execute('''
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
          await database.execute('''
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
        },
      ),
    );

    clienteRepo = SqliteClienteRepository(db);
    prestamoRepo = SqlitePrestamoRepository(db);
    garanteRepo = SqliteGaranteRepository(db);

    asociarGaranteUseCase = AsociarGaranteUseCase(
      garanteRepository: garanteRepo,
      prestamoRepository: prestamoRepo,
      clienteRepository: clienteRepo,
    );

    crearPrestamoUseCase = CrearPrestamoUseCase(
      prestamoRepository: prestamoRepo,
      clienteRepository: clienteRepo,
      garanteRepository: garanteRepo,
    );

    registrarPagoUseCase = RegistrarPagoUseCase(
      prestamoRepository: prestamoRepo,
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('Asociar garante a un préstamo vincula deudor y garante correctamente', () async {
    final now = DateTime(2026, 1, 1).millisecondsSinceEpoch;
    final deudor = await clienteRepo.crear(Cliente(
      nombre: 'Carlos',
      telefonoPrincipal: '70011111',
      createdAt: now,
      updatedAt: now,
    ));

    final garante = await clienteRepo.crear(Cliente(
      nombre: 'Pedro',
      telefonoPrincipal: '70022222',
      createdAt: now,
      updatedAt: now,
    ));

    final prestamo = await crearPrestamoUseCase.execute(
      clienteId: deudor.id!,
      capitalInicial: Money.fromBs(1000),
    );

    final vinculacion = await asociarGaranteUseCase.execute(
      prestamoId: prestamo.id!,
      garanteClienteId: garante.id!,
      relacion: 'Hermano',
    );

    expect(vinculacion.id, isNotNull);
    expect(vinculacion.prestamoId, prestamo.id);
    expect(vinculacion.deudorId, deudor.id);
    expect(vinculacion.garanteClienteId, garante.id);
    expect(vinculacion.relacion, 'Hermano');

    final garantesDelPrestamo = await garanteRepo.obtenerGarantesPorPrestamo(prestamo.id!);
    expect(garantesDelPrestamo.length, 1);
    expect(garantesDelPrestamo.first.cliente.nombre, 'Pedro');
    expect(garantesDelPrestamo.first.garante.relacion, 'Hermano');
  });

  test('Deudor no puede ser garante de sí mismo', () async {
    final now = DateTime(2026, 1, 1).millisecondsSinceEpoch;
    final deudor = await clienteRepo.crear(Cliente(
      nombre: 'Carlos',
      telefonoPrincipal: '70011111',
      createdAt: now,
      updatedAt: now,
    ));

    final prestamo = await crearPrestamoUseCase.execute(
      clienteId: deudor.id!,
      capitalInicial: Money.fromBs(1000),
    );

    expect(
      () => asociarGaranteUseCase.execute(
        prestamoId: prestamo.id!,
        garanteClienteId: deudor.id!,
      ),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('Crear préstamo con garante opcional lo asocia en el mismo acto', () async {
    final now = DateTime(2026, 1, 1).millisecondsSinceEpoch;
    final deudor = await clienteRepo.crear(Cliente(
      nombre: 'Maria',
      telefonoPrincipal: '70033333',
      createdAt: now,
      updatedAt: now,
    ));

    final garante = await clienteRepo.crear(Cliente(
      nombre: 'Juan',
      telefonoPrincipal: '70044444',
      createdAt: now,
      updatedAt: now,
    ));

    final prestamo = await crearPrestamoUseCase.execute(
      clienteId: deudor.id!,
      capitalInicial: Money.fromBs(2000),
      garanteClienteId: garante.id!,
      relacionGarante: 'Compañero de trabajo',
    );

    final listaGarantes = await garanteRepo.obtenerGarantesPorPrestamo(prestamo.id!);
    expect(listaGarantes.length, 1);
    expect(listaGarantes.first.cliente.nombre, 'Juan');
    expect(listaGarantes.first.garante.relacion, 'Compañero de trabajo');

    // Verificar consulta inversa: prestamos que garantiza Juan
    final prestamosGarantizados = await garanteRepo.obtenerPrestamosGarantizadosPorCliente(garante.id!);
    expect(prestamosGarantizados.length, 1);
    expect(prestamosGarantizados.first.id, prestamo.id);
  });

  test('Registrar pago con pagador garante registra la atribución en la glosa contable', () async {
    final now = DateTime(2026, 1, 1).millisecondsSinceEpoch;
    final deudor = await clienteRepo.crear(Cliente(
      nombre: 'Carlos',
      telefonoPrincipal: '70011111',
      createdAt: now,
      updatedAt: now,
    ));

    final prestamo = await crearPrestamoUseCase.execute(
      clienteId: deudor.id!,
      capitalInicial: Money.fromBs(1000),
    );

    await registrarPagoUseCase.execute(
      prestamoId: prestamo.id!,
      montoPagado: Money.fromBs(200),
      pagadorNombre: 'Pedro Gómez (Garante)',
    );

    final movs = await prestamoRepo.obtenerMovimientos(prestamo.id!);
    final pagoMov = movs.last;
    expect(pagoMov.detalle, contains('[Pagado por: Pedro Gómez (Garante)]'));
  });

  test('Desvincular garante elimina la vinculación del préstamo', () async {
    final now = DateTime(2026, 1, 1).millisecondsSinceEpoch;
    final deudor = await clienteRepo.crear(Cliente(
      nombre: 'Lucia',
      telefonoPrincipal: '70055555',
      createdAt: now,
      updatedAt: now,
    ));

    final garante = await clienteRepo.crear(Cliente(
      nombre: 'Mario',
      telefonoPrincipal: '70066666',
      createdAt: now,
      updatedAt: now,
    ));

    final prestamo = await crearPrestamoUseCase.execute(
      clienteId: deudor.id!,
      capitalInicial: Money.fromBs(1500),
      garanteClienteId: garante.id!,
      relacionGarante: 'Amigo',
    );

    var lista = await garanteRepo.obtenerGarantesPorPrestamo(prestamo.id!);
    expect(lista.length, 1);

    final desvincularUseCase = DesvincularGaranteUseCase(garanteRepository: garanteRepo);
    await desvincularUseCase.execute(lista.first.garante.id!);

    lista = await garanteRepo.obtenerGarantesPorPrestamo(prestamo.id!);
    expect(lista.isEmpty, isTrue);
  });
}

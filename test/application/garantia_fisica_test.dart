import 'package:flutter_test/flutter_test.dart';
import 'package:pasaki/application/use_cases/garantias/gestionar_garantia_fisica_use_case.dart';
import 'package:pasaki/application/use_cases/garantias/registrar_garantia_fisica_use_case.dart';
import 'package:pasaki/application/use_cases/prestamos/crear_prestamo_use_case.dart';
import 'package:pasaki/core/domain/money.dart';
import 'package:pasaki/data/repositories/sqlite_cliente_repository.dart';
import 'package:pasaki/data/repositories/sqlite_garantia_fisica_repository.dart';
import 'package:pasaki/data/repositories/sqlite_prestamo_repository.dart';
import 'package:pasaki/domain/models/cliente.dart';
import 'package:pasaki/domain/models/garantia_fisica.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  late SqliteClienteRepository clienteRepo;
  late SqlitePrestamoRepository prestamoRepo;
  late SqliteGarantiaFisicaRepository garantiaFisicaRepo;
  late RegistrarGarantiaFisicaUseCase registrarGarantiaUseCase;
  late GestionarGarantiaFisicaUseCase gestionarGarantiaUseCase;
  late CrearPrestamoUseCase crearPrestamoUseCase;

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
    garantiaFisicaRepo = SqliteGarantiaFisicaRepository(db);

    registrarGarantiaUseCase = RegistrarGarantiaFisicaUseCase(
      garantiaRepo: garantiaFisicaRepo,
      prestamoRepo: prestamoRepo,
    );
    gestionarGarantiaUseCase = GestionarGarantiaFisicaUseCase(
      garantiaRepo: garantiaFisicaRepo,
    );
    crearPrestamoUseCase = CrearPrestamoUseCase(
      prestamoRepository: prestamoRepo,
      clienteRepository: clienteRepo,
      garantiaFisicaRepository: garantiaFisicaRepo,
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('Registrar y listar múltiples garantías físicas en un préstamo', () async {
    final now = DateTime(2026, 1, 1).millisecondsSinceEpoch;
    final cliente = await clienteRepo.crear(
      Cliente(
        nombre: 'Carlos',
        telefonoPrincipal: '70012345',
        createdAt: now,
        updatedAt: now,
      ),
    );

    final prestamo = await crearPrestamoUseCase.execute(
      clienteId: cliente.id!,
      capitalInicial: Money.fromBs(1500),
      fechaInicio: now,
    );

    // Registramos 2 prendas distintas (1 a N)
    final g1 = await registrarGarantiaUseCase.execute(
      prestamoId: prestamo.id!,
      tipo: TipoGarantiaFisica.tarjetaDebito,
      descripcion: 'Tarjeta Banco Unión débito terminación 5542',
      notas: 'Con PIN anotado en sobre cerrado',
    );

    final g2 = await registrarGarantiaUseCase.execute(
      prestamoId: prestamo.id!,
      tipo: TipoGarantiaFisica.electrodomestico,
      descripcion: 'Televisor Samsung 43 pulgadas Smart',
      valorEstimado: Money.fromBs(2000),
      notas: 'Incluye control remoto y cable',
    );

    final garantias = await garantiaFisicaRepo.obtenerPorPrestamo(prestamo.id!);
    expect(garantias.length, equals(2));
    expect(garantias[0].id, equals(g1.id));
    expect(garantias[0].tipo, equals(TipoGarantiaFisica.tarjetaDebito));
    expect(garantias[0].estaEnCustodia, isTrue);

    expect(garantias[1].id, equals(g2.id));
    expect(garantias[1].valorEstimado?.cents, equals(200000));
    expect(garantias[1].estaEnCustodia, isTrue);
  });

  test('Devolver una garantía física registra fecha y notas de entrega', () async {
    final now = DateTime(2026, 1, 1).millisecondsSinceEpoch;
    final cliente = await clienteRepo.crear(
      Cliente(nombre: 'Ana', telefonoPrincipal: '70099999', createdAt: now, updatedAt: now),
    );
    final prestamo = await crearPrestamoUseCase.execute(
      clienteId: cliente.id!,
      capitalInicial: Money.fromBs(800),
      fechaInicio: now,
    );

    final garantia = await registrarGarantiaUseCase.execute(
      prestamoId: prestamo.id!,
      tipo: TipoGarantiaFisica.documento,
      descripcion: 'Cédula de identidad original',
    );

    final fechaDev = DateTime(2026, 1, 15).millisecondsSinceEpoch;
    await gestionarGarantiaUseCase.devolverGarantia(
      id: garantia.id!,
      fechaDevolucion: fechaDev,
      notasEntrega: 'Devuelta al titular en mano propia tras abono parcial',
    );

    final gActualizada = await garantiaFisicaRepo.obtenerPorId(garantia.id!);
    expect(gActualizada, isNotNull);
    expect(gActualizada!.estaDevuelta, isTrue);
    expect(gActualizada.fechaDevolucion, equals(fechaDev));
    expect(gActualizada.notas, contains('Devolución: Devuelta al titular'));
  });

  test('Ejecutar garantía física la marca como ejecutada por impago', () async {
    final now = DateTime(2026, 1, 1).millisecondsSinceEpoch;
    final cliente = await clienteRepo.crear(
      Cliente(nombre: 'Pedro', telefonoPrincipal: '70088888', createdAt: now, updatedAt: now),
    );
    final prestamo = await crearPrestamoUseCase.execute(
      clienteId: cliente.id!,
      capitalInicial: Money.fromBs(1000),
      fechaInicio: now,
    );

    final garantia = await registrarGarantiaUseCase.execute(
      prestamoId: prestamo.id!,
      tipo: TipoGarantiaFisica.herramienta,
      descripcion: 'Amoladora Bosch industrial',
      valorEstimado: Money.fromBs(600),
    );

    await gestionarGarantiaUseCase.ejecutarGarantia(
      id: garantia.id!,
      motivo: 'Deudor desaparecido más de 90 días',
    );

    final gActualizada = await garantiaFisicaRepo.obtenerPorId(garantia.id!);
    expect(gActualizada, isNotNull);
    expect(gActualizada!.estaEjecutada, isTrue);
    expect(gActualizada.notas, contains('Ejecución: Deudor desaparecido'));
  });

  test('Crear préstamo con prendas iniciales las asocia automáticamente', () async {
    final now = DateTime(2026, 1, 1).millisecondsSinceEpoch;
    final cliente = await clienteRepo.crear(
      Cliente(nombre: 'Lucía', telefonoPrincipal: '70077777', createdAt: now, updatedAt: now),
    );

    final prestamo = await crearPrestamoUseCase.execute(
      clienteId: cliente.id!,
      capitalInicial: Money.fromBs(2500),
      fechaInicio: now,
      garantiasFisicasIniciales: [
        const GarantiaFisicaInicialInput(
          tipo: TipoGarantiaFisica.tarjetaDebito,
          descripcion: 'Tarjeta BNB Débito',
        ),
        GarantiaFisicaInicialInput(
          tipo: TipoGarantiaFisica.joya,
          descripcion: 'Anillo de oro 18k 5 gramos',
          valorEstimado: Money.fromBs(1200),
        ),
      ],
    );

    final prendas = await garantiaFisicaRepo.obtenerPorPrestamo(prestamo.id!);
    expect(prendas.length, equals(2));
    expect(prendas.any((p) => p.tipo == TipoGarantiaFisica.tarjetaDebito), isTrue);
    expect(prendas.any((p) => p.tipo == TipoGarantiaFisica.joya), isTrue);
    expect(prendas.every((p) => p.estaEnCustodia), isTrue);
  });
}

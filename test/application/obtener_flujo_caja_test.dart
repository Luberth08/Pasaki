import 'package:flutter_test/flutter_test.dart';
import 'package:pasaki/application/use_cases/caja/obtener_flujo_caja_use_case.dart';
import 'package:pasaki/application/use_cases/pagos/registrar_pago_use_case.dart';
import 'package:pasaki/application/use_cases/prestamos/crear_prestamo_use_case.dart';
import 'package:pasaki/application/use_cases/prestamos/desembolsar_adicional_use_case.dart';
import 'package:pasaki/application/use_cases/prestamos/devengar_intereses_use_case.dart';
import 'package:pasaki/core/domain/money.dart';
import 'package:pasaki/data/repositories/sqlite_cliente_repository.dart';
import 'package:pasaki/data/repositories/sqlite_prestamo_repository.dart';
import 'package:pasaki/domain/models/cliente.dart';
import 'package:pasaki/domain/models/periodo_tasa.dart';
import 'package:pasaki/domain/models/tasa_interes.dart';
import 'package:pasaki/domain/models/tipo_modalidad_interes.dart';
import 'package:pasaki/domain/models/tipo_movimiento.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  late SqliteClienteRepository clienteRepo;
  late SqlitePrestamoRepository prestamoRepo;
  late CrearPrestamoUseCase crearPrestamoUseCase;
  late DesembolsarAdicionalUseCase desembolsarAdicionalUseCase;
  late RegistrarPagoUseCase registrarPagoUseCase;
  late DevengarInteresesUseCase devengarInteresesUseCase;
  late ObtenerFlujoCajaUseCase obtenerFlujoCajaUseCase;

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
              tipo TEXT NOT NULL,
              valor TEXT NOT NULL,
              nota TEXT,
              FOREIGN KEY (cliente_id) REFERENCES clientes(id) ON DELETE CASCADE
            );
          ''');
          await database.execute('''
            CREATE TABLE prestamos (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              cliente_id INTEGER NOT NULL,
              capital_inicial_cents INTEGER NOT NULL,
              saldo_capital_cents INTEGER NOT NULL,
              saldo_interes_cents INTEGER NOT NULL,
              tasa_porcentaje REAL NOT NULL,
              tasa_periodo TEXT NOT NULL,
              modalidad TEXT NOT NULL,
              prorratear_interes INTEGER NOT NULL DEFAULT 0,
              fecha_inicio INTEGER NOT NULL,
              fecha_primer_corte INTEGER,
              estado TEXT NOT NULL,
              nota TEXT,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL,
              FOREIGN KEY (cliente_id) REFERENCES clientes(id) ON DELETE RESTRICT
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
          await database.execute('''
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
              FOREIGN KEY (movimiento_id) REFERENCES movimientos(id) ON DELETE CASCADE
            );
          ''');
        },
      ),
    );

    clienteRepo = SqliteClienteRepository(db);
    prestamoRepo = SqlitePrestamoRepository(db);
    crearPrestamoUseCase = CrearPrestamoUseCase(
      prestamoRepository: prestamoRepo,
      clienteRepository: clienteRepo,
    );
    desembolsarAdicionalUseCase = DesembolsarAdicionalUseCase(prestamoRepo);
    registrarPagoUseCase = RegistrarPagoUseCase(prestamoRepository: prestamoRepo);
    devengarInteresesUseCase = DevengarInteresesUseCase(prestamoRepository: prestamoRepo);
    obtenerFlujoCajaUseCase = ObtenerFlujoCajaUseCase(prestamoRepo);
  });

  tearDown(() async {
    await db.close();
  });

  test('ObtenerFlujoCajaUseCase retorna solo pagos y desembolsos reales, excluyendo devengamientos', () async {
    final cliente = await clienteRepo.crear(Cliente(
      nombre: 'Juan Perez',
      alias: 'Don Juan',
      telefonoPrincipal: '70011223',
      createdAt: DateTime(2026, 11, 1).millisecondsSinceEpoch,
      updatedAt: DateTime(2026, 11, 1).millisecondsSinceEpoch,
    ));

    // 1. Desembolso inicial (1000 Bs)
    final prestamo = await crearPrestamoUseCase.execute(
      clienteId: cliente.id!,
      capitalInicial: Money.fromBs(1000),
      tasa: const TasaInteres(porcentaje: 20, periodo: PeriodoTasa.mensual),
      modalidad: TipoModalidadInteres.simple,
      fechaInicio: DateTime(2026, 11, 1, 10, 0).millisecondsSinceEpoch,
    );

    // 2. Devengamiento contable (200 Bs de interés) -> NO es efectivo
    await devengarInteresesUseCase.execute(
      prestamoId: prestamo.id!,
      diasTranscurridos: 30,
      fecha: DateTime(2026, 11, 2, 10, 0).millisecondsSinceEpoch,
      detalle: 'Devengamiento mensual',
    );

    // 3. Desembolso adicional (500 Bs) -> Salida de efectivo
    await desembolsarAdicionalUseCase.execute(
      prestamoId: prestamo.id!,
      monto: Money.fromBs(500),
      fecha: DateTime(2026, 11, 3, 11, 0),
      nota: 'Refuerzo de capital',
    );

    // 4. Pago / Cobro recibido (400 Bs) -> Entrada de efectivo
    await registrarPagoUseCase.execute(
      prestamoId: prestamo.id!,
      montoPagado: Money.fromBs(400),
      fecha: DateTime(2026, 11, 4, 15, 0).millisecondsSinceEpoch,
    );

    // Ejecutar caso de uso de Flujo de Caja
    final flujo = await obtenerFlujoCajaUseCase.execute();

    // Debe contener exactamente 3 movimientos de dinero real (excluyendo el devengamiento de interés)
    expect(flujo.length, 3);

    // Están ordenados de más reciente a más antiguo
    expect(flujo[0].tipo, TipoMovimiento.pago);
    expect(flujo[0].esIngreso, isTrue);
    expect(flujo[0].monto, Money.fromBs(400));
    expect(flujo[0].clienteNombre, 'Juan Perez');
    expect(flujo[0].clienteAlias, 'Don Juan');
    expect(flujo[0].nombreVisual, 'Juan Perez (Don Juan)');

    expect(flujo[1].tipo, TipoMovimiento.desembolso);
    expect(flujo[1].esIngreso, isFalse);
    expect(flujo[1].monto, Money.fromBs(500));

    expect(flujo[2].tipo, TipoMovimiento.desembolso);
    expect(flujo[2].esIngreso, isFalse);
    expect(flujo[2].monto, Money.fromBs(1000));

    // Filtrar por rango de fechas (ej. solo el 4 de noviembre)
    final soloHoy = await obtenerFlujoCajaUseCase.execute(
      desde: DateTime(2026, 11, 4, 0, 0, 0),
      hasta: DateTime(2026, 11, 4, 23, 59, 59),
    );
    expect(soloHoy.length, 1);
    expect(soloHoy.first.tipo, TipoMovimiento.pago);
  });
}

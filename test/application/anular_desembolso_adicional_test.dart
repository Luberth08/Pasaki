import 'package:flutter_test/flutter_test.dart';
import 'package:pasaki/application/use_cases/pagos/registrar_pago_use_case.dart';
import 'package:pasaki/application/use_cases/prestamos/anular_desembolso_adicional_use_case.dart';
import 'package:pasaki/application/use_cases/prestamos/crear_prestamo_use_case.dart';
import 'package:pasaki/application/use_cases/prestamos/desembolsar_adicional_use_case.dart';
import 'package:pasaki/application/use_cases/prestamos/devengar_intereses_use_case.dart';
import 'package:pasaki/core/domain/money.dart';
import 'package:pasaki/data/datasources/app_database.dart';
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
  late AnularDesembolsoAdicionalUseCase anularDesembolsoAdicionalUseCase;
  late RegistrarPagoUseCase registrarPagoUseCase;
  late DevengarInteresesUseCase devengarInteresesUseCase;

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
            CREATE TABLE IF NOT EXISTS tramos_interes (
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
        },
      ),
    );

    AppDatabase.setCustomInstance(db);
    clienteRepo = SqliteClienteRepository(db);
    prestamoRepo = SqlitePrestamoRepository(db);
    crearPrestamoUseCase = CrearPrestamoUseCase(
      prestamoRepository: prestamoRepo,
      clienteRepository: clienteRepo,
    );
    desembolsarAdicionalUseCase = DesembolsarAdicionalUseCase(prestamoRepo);
    anularDesembolsoAdicionalUseCase = AnularDesembolsoAdicionalUseCase(prestamoRepo);
    registrarPagoUseCase = RegistrarPagoUseCase(prestamoRepository: prestamoRepo);
    devengarInteresesUseCase = DevengarInteresesUseCase(prestamoRepository: prestamoRepo);
  });

  tearDown(() async {
    await db.close();
  });

  test('Anula exitosamente el último desembolso adicional y restaura el capital del préstamo', () async {
    final cliente = await clienteRepo.crear(
      Cliente(nombre: 'Rodrigo', telefonoPrincipal: '71122334', createdAt: 0, updatedAt: 0),
    );

    final prestamo = await crearPrestamoUseCase.execute(
      clienteId: cliente.id!,
      capitalInicial: Money.fromBs(1000),
      tasa: const TasaInteres(porcentaje: 10.0, periodo: PeriodoTasa.mensual),
      modalidad: TipoModalidadInteres.simple,
      nota: 'Desembolso inicial',
    );

    // Registra desembolso adicional de 500 Bs
    await desembolsarAdicionalUseCase.execute(
      prestamoId: prestamo.id!,
      monto: Money.fromBs(500),
      nota: 'Desembolso adicional por error de monto',
    );

    var prestamoActualizado = await prestamoRepo.obtenerPorId(prestamo.id!);
    expect(prestamoActualizado!.saldoActual.saldoCapital, equals(Money.fromBs(1500)));

    var movimientos = await prestamoRepo.obtenerMovimientos(prestamo.id!);
    expect(movimientos.length, equals(2));
    final movimientoAdicional = movimientos.last;
    expect(movimientoAdicional.tipo, equals(TipoMovimiento.desembolso));
    expect(movimientoAdicional.debe, equals(Money.fromBs(500)));

    // Anula el desembolso adicional
    await anularDesembolsoAdicionalUseCase.execute(
      prestamoId: prestamo.id!,
      movimientoId: movimientoAdicional.id!,
    );

    // El capital del préstamo debe haber vuelto a 1000 Bs
    prestamoActualizado = await prestamoRepo.obtenerPorId(prestamo.id!);
    expect(prestamoActualizado!.saldoActual.saldoCapital, equals(Money.fromBs(1000)));

    // El movimiento fue eliminado del libro mayor
    movimientos = await prestamoRepo.obtenerMovimientos(prestamo.id!);
    expect(movimientos.length, equals(1));
    expect(movimientos.first.debe, equals(Money.fromBs(1000)));
  });

  test('Bloquea la anulación del desembolso inicial con StateError', () async {
    final cliente = await clienteRepo.crear(
      Cliente(nombre: 'Mariana', telefonoPrincipal: '72233445', createdAt: 0, updatedAt: 0),
    );

    final prestamo = await crearPrestamoUseCase.execute(
      clienteId: cliente.id!,
      capitalInicial: Money.fromBs(800),
      tasa: const TasaInteres(porcentaje: 10.0, periodo: PeriodoTasa.mensual),
      modalidad: TipoModalidadInteres.simple,
    );

    final movimientos = await prestamoRepo.obtenerMovimientos(prestamo.id!);
    final movimientoInicial = movimientos.first;

    expect(
      () => anularDesembolsoAdicionalUseCase.execute(
        prestamoId: prestamo.id!,
        movimientoId: movimientoInicial.id!,
      ),
      throwsA(isA<StateError>().having(
        (e) => e.message,
        'message',
        contains('No se puede anular el desembolso inicial'),
      )),
    );
  });

  test('Bloquea anulación si ya hubo un pago posterior del cliente (Rollback Inmediato)', () async {
    final cliente = await clienteRepo.crear(
      Cliente(nombre: 'Carlos', telefonoPrincipal: '73344556', createdAt: 0, updatedAt: 0),
    );

    final prestamo = await crearPrestamoUseCase.execute(
      clienteId: cliente.id!,
      capitalInicial: Money.fromBs(1000),
      tasa: const TasaInteres(porcentaje: 10.0, periodo: PeriodoTasa.mensual),
      modalidad: TipoModalidadInteres.simple,
    );

    await desembolsarAdicionalUseCase.execute(
      prestamoId: prestamo.id!,
      monto: Money.fromBs(400),
      nota: 'Desembolso adicional',
    );

    final movimientosTrasDesembolso = await prestamoRepo.obtenerMovimientos(prestamo.id!);
    final movDesembolsoId = movimientosTrasDesembolso.last.id!;

    // El cliente realiza un pago posterior
    await registrarPagoUseCase.execute(
      prestamoId: prestamo.id!,
      montoPagado: Money.fromBs(300),
      montoACapital: Money.fromBs(300),
      montoAInteres: Money.zero,
    );

    // Intentar anular el desembolso anterior debe ser rechazado
    expect(
      () => anularDesembolsoAdicionalUseCase.execute(
        prestamoId: prestamo.id!,
        movimientoId: movDesembolsoId,
      ),
      throwsA(isA<StateError>().having(
        (e) => e.message,
        'message',
        contains('ya existen movimientos posteriores'),
      )),
    );
  });

  test('Bloquea anulación si ya hubo un corte de interés posterior', () async {
    final cliente = await clienteRepo.crear(
      Cliente(nombre: 'Fernando', telefonoPrincipal: '74455667', createdAt: 0, updatedAt: 0),
    );

    final fechaInicio = DateTime(2026, 1, 1).millisecondsSinceEpoch;
    final prestamo = await crearPrestamoUseCase.execute(
      clienteId: cliente.id!,
      capitalInicial: Money.fromBs(1000),
      tasa: const TasaInteres(porcentaje: 10.0, periodo: PeriodoTasa.mensual),
      modalidad: TipoModalidadInteres.simple,
      fechaInicio: fechaInicio,
    );

    await desembolsarAdicionalUseCase.execute(
      prestamoId: prestamo.id!,
      monto: Money.fromBs(200),
      fecha: DateTime(2026, 1, 10),
      nota: 'Desembolso adicional',
    );

    final movimientosTrasDesembolso = await prestamoRepo.obtenerMovimientos(prestamo.id!);
    final movDesembolsoId = movimientosTrasDesembolso.last.id!;

    // Se produce un corte de intereses posterior al 31 de enero
    await devengarInteresesUseCase.execute(
      prestamoId: prestamo.id!,
      fecha: DateTime(2026, 1, 31).millisecondsSinceEpoch,
    );

    // Intentar anular el desembolso debe ser bloqueado
    expect(
      () => anularDesembolsoAdicionalUseCase.execute(
        prestamoId: prestamo.id!,
        movimientoId: movDesembolsoId,
      ),
      throwsA(isA<StateError>().having(
        (e) => e.message,
        'message',
        contains('ya existen movimientos posteriores'),
      )),
    );
  });
}

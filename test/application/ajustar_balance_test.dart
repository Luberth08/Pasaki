import 'package:flutter_test/flutter_test.dart';
import 'package:pasaki/application/use_cases/prestamos/ajustar_balance_use_case.dart';
import 'package:pasaki/core/domain/money.dart';
import 'package:pasaki/data/repositories/sqlite_cliente_repository.dart';
import 'package:pasaki/data/repositories/sqlite_prestamo_repository.dart';
import 'package:pasaki/domain/models/cliente.dart';
import 'package:pasaki/domain/models/periodo_tasa.dart';
import 'package:pasaki/domain/models/prestamo.dart';
import 'package:pasaki/domain/models/saldo_cuenta.dart';
import 'package:pasaki/domain/models/tasa_interes.dart';
import 'package:pasaki/domain/models/tipo_modalidad_interes.dart';
import 'package:pasaki/domain/models/tipo_movimiento.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  late SqliteClienteRepository clienteRepo;
  late SqlitePrestamoRepository prestamoRepo;
  late AjustarBalanceUseCase ajustarBalanceUseCase;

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
        },
      ),
    );

    clienteRepo = SqliteClienteRepository(db);
    prestamoRepo = SqlitePrestamoRepository(db);
    ajustarBalanceUseCase = AjustarBalanceUseCase(prestamoRepo);
  });

  tearDown(() async {
    await db.close();
  });

  Future<Prestamo> crearPrestamoBase({
    Money? capital,
    Money? interes,
  }) async {
    final now = DateTime(2026, 1, 1).millisecondsSinceEpoch;
    final cliente = await clienteRepo.crear(Cliente(
      nombre: 'Juan',
      apellido: 'Perez',
      telefonoPrincipal: '70012345',
      createdAt: now,
      updatedAt: now,
    ));

    final prestamo = Prestamo(
      clienteId: cliente.id!,
      capitalInicial: capital ?? Money.fromBs(1000),
      tasa: const TasaInteres(porcentaje: 10, periodo: PeriodoTasa.mensual),
      modalidad: TipoModalidadInteres.simple,
      saldoActual: SaldoCuenta(
        saldoCapital: capital ?? Money.fromBs(1000),
        saldoInteres: interes ?? Money.fromBs(100),
      ),
      prorratearInteres: true,
      fechaInicio: now,
      createdAt: now,
      updatedAt: now,
    );

    return await prestamoRepo.crearConDesembolso(prestamo);
  }

  test('Ajuste positivo a Capital (+500 Bs) aumenta saldo e inserta movimiento de debe', () async {
    final prestamo = await crearPrestamoBase();

    final nuevoSaldo = await ajustarBalanceUseCase.execute(
      prestamoId: prestamo.id!,
      destino: DestinoAjuste.capital,
      sentido: SentidoAjuste.incrementar,
      monto: Money.fromBs(500),
      motivo: 'Corrección monto inicial',
    );

    expect(nuevoSaldo.saldoCapital, Money.fromBs(1500));
    expect(nuevoSaldo.saldoInteres, Money.fromBs(100));

    final pActualizado = await prestamoRepo.obtenerPorId(prestamo.id!);
    expect(pActualizado!.saldoActual.saldoCapital, Money.fromBs(1500));

    final movs = await prestamoRepo.obtenerMovimientos(prestamo.id!);
    final ultimoMov = movs.last;
    expect(ultimoMov.tipo, TipoMovimiento.ajuste);
    expect(ultimoMov.debe, Money.fromBs(500));
    expect(ultimoMov.haber, isNull);
    expect(ultimoMov.detalle, contains('Ajuste a Capital (+'));
    expect(ultimoMov.detalle, contains('Corrección monto inicial'));
  });

  test('Ajuste negativo a Capital (-300 Bs) disminuye saldo e inserta movimiento de haber', () async {
    final prestamo = await crearPrestamoBase();

    final nuevoSaldo = await ajustarBalanceUseCase.execute(
      prestamoId: prestamo.id!,
      destino: DestinoAjuste.capital,
      sentido: SentidoAjuste.disminuir,
      monto: Money.fromBs(300),
      motivo: 'Quita acordada por error',
    );

    expect(nuevoSaldo.saldoCapital, Money.fromBs(700));
    expect(nuevoSaldo.saldoInteres, Money.fromBs(100));

    final movs = await prestamoRepo.obtenerMovimientos(prestamo.id!);
    final ultimoMov = movs.last;
    expect(ultimoMov.tipo, TipoMovimiento.ajuste);
    expect(ultimoMov.haber, Money.fromBs(300));
    expect(ultimoMov.debe, isNull);
  });

  test('Ajuste negativo a Capital mayor al saldo actual arroja ArgumentError', () async {
    final prestamo = await crearPrestamoBase();

    expect(
      () => ajustarBalanceUseCase.execute(
        prestamoId: prestamo.id!,
        destino: DestinoAjuste.capital,
        sentido: SentidoAjuste.disminuir,
        monto: Money.fromBs(1500),
        motivo: 'Excesivo',
      ),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('Ajuste a Interés positivo y negativo modifica exclusivamente saldoInteres', () async {
    final prestamo = await crearPrestamoBase(interes: Money.fromBs(100));

    // +50 Bs
    var saldo = await ajustarBalanceUseCase.execute(
      prestamoId: prestamo.id!,
      destino: DestinoAjuste.interes,
      sentido: SentidoAjuste.incrementar,
      monto: Money.fromBs(50),
      motivo: 'Recargo administrativo',
    );
    expect(saldo.saldoInteres, Money.fromBs(150));
    expect(saldo.saldoCapital, Money.fromBs(1000));

    // -100 Bs
    saldo = await ajustarBalanceUseCase.execute(
      prestamoId: prestamo.id!,
      destino: DestinoAjuste.interes,
      sentido: SentidoAjuste.disminuir,
      monto: Money.fromBs(100),
      motivo: 'Descuento aplicado',
    );
    expect(saldo.saldoInteres, Money.fromBs(50));
    expect(saldo.saldoCapital, Money.fromBs(1000));
  });

  test('Ajuste negativo a Interés que supera saldoInteres arroja ArgumentError', () async {
    final prestamo = await crearPrestamoBase(interes: Money.fromBs(40));

    expect(
      () => ajustarBalanceUseCase.execute(
        prestamoId: prestamo.id!,
        destino: DestinoAjuste.interes,
        sentido: SentidoAjuste.disminuir,
        monto: Money.fromBs(50),
        motivo: 'Descuento excesivo',
      ),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('Ajuste sin motivo obligatorio arroja ArgumentError', () async {
    final prestamo = await crearPrestamoBase();

    expect(
      () => ajustarBalanceUseCase.execute(
        prestamoId: prestamo.id!,
        destino: DestinoAjuste.capital,
        sentido: SentidoAjuste.disminuir,
        monto: Money.fromBs(100),
        motivo: '   ',
      ),
      throwsA(isA<ArgumentError>()),
    );
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:pasaki/application/use_cases/prestamos/crear_prestamo_use_case.dart';
import 'package:pasaki/application/use_cases/prestamos/devengar_intereses_use_case.dart';
import 'package:pasaki/application/use_cases/prestamos/verificar_y_devengar_automatico_use_case.dart';
import 'package:pasaki/core/domain/money.dart';
import 'package:pasaki/data/datasources/app_database.dart';
import 'package:pasaki/data/repositories/sqlite_cliente_repository.dart';
import 'package:pasaki/data/repositories/sqlite_prestamo_repository.dart';
import 'package:pasaki/domain/models/cliente.dart';
import 'package:pasaki/domain/models/distribucion_pago.dart';
import 'package:pasaki/domain/models/periodo_tasa.dart';
import 'package:pasaki/domain/models/prestamo.dart';
import 'package:pasaki/domain/models/saldo_cuenta.dart';
import 'package:pasaki/domain/models/tasa_interes.dart';
import 'package:pasaki/domain/models/tipo_modalidad_interes.dart';
import 'package:pasaki/domain/models/tipo_movimiento.dart';
import 'package:pasaki/domain/models/tramo_interes.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  late SqliteClienteRepository clienteRepo;
  late SqlitePrestamoRepository prestamoRepo;
  late DevengarInteresesUseCase devengarInteresesUseCase;
  late VerificarYDevengarAutomaticoUseCase automaticoUseCase;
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
    devengarInteresesUseCase = DevengarInteresesUseCase(prestamoRepository: prestamoRepo);
    automaticoUseCase = VerificarYDevengarAutomaticoUseCase(
      prestamoRepository: prestamoRepo,
      devengarInteresesUseCase: devengarInteresesUseCase,
    );
    crearPrestamoUseCase = CrearPrestamoUseCase(
      prestamoRepository: prestamoRepo,
      clienteRepository: clienteRepo,
      verificarYDevengarAutomaticoUseCase: automaticoUseCase,
    );
  });

  tearDown(() async {
    await db.close();
  });

  test('Devengamiento automático no genera interés si el período no ha vencido', () async {
    final cliente = await clienteRepo.crear(
      Cliente(nombre: 'René', telefonoPrincipal: '70011223', createdAt: 0, updatedAt: 0),
    );

    final fechaInicio = DateTime(2026, 6, 1);
    await prestamoRepo.crearConDesembolso(
      Prestamo(
        clienteId: cliente.id!,
        capitalInicial: Money.fromBs(4000),
        saldoActual: SaldoCuenta(saldoCapital: Money.fromBs(4000), saldoInteres: Money.zero),
        tasa: const TasaInteres(porcentaje: 20.0, periodo: PeriodoTasa.mensual),
        modalidad: TipoModalidadInteres.simple,
        fechaInicio: fechaInicio.millisecondsSinceEpoch,
        createdAt: fechaInicio.millisecondsSinceEpoch,
        updatedAt: fechaInicio.millisecondsSinceEpoch,
      ),
    );

    final hoy = DateTime(2026, 6, 15);
    final devengados = await automaticoUseCase.execute(fechaReferencia: hoy);

    expect(devengados, 0);

    final prestamos = await prestamoRepo.obtenerActivos();
    expect(prestamos.first.saldoActual.saldoInteres, Money.zero);
  });

  test('Devengamiento automático genera 1 período cuando se cumple exactamente 1 mes', () async {
    final cliente = await clienteRepo.crear(
      Cliente(nombre: 'René', telefonoPrincipal: '70011223', createdAt: 0, updatedAt: 0),
    );

    final fechaInicio = DateTime(2026, 6, 1);
    final prestamo = await prestamoRepo.crearConDesembolso(
      Prestamo(
        clienteId: cliente.id!,
        capitalInicial: Money.fromBs(4000),
        saldoActual: SaldoCuenta(saldoCapital: Money.fromBs(4000), saldoInteres: Money.zero),
        tasa: const TasaInteres(porcentaje: 20.0, periodo: PeriodoTasa.mensual),
        modalidad: TipoModalidadInteres.simple,
        fechaInicio: fechaInicio.millisecondsSinceEpoch,
        createdAt: fechaInicio.millisecondsSinceEpoch,
        updatedAt: fechaInicio.millisecondsSinceEpoch,
      ),
    );

    final hoy = DateTime(2026, 7, 1);
    final devengados = await automaticoUseCase.execute(fechaReferencia: hoy);

    expect(devengados, 1);

    final prestamoActualizado = await prestamoRepo.obtenerPorId(prestamo.id!);
    expect(prestamoActualizado!.saldoActual.saldoInteres, Money.fromBs(800));
    expect(prestamoActualizado.saldoActual.saldoCapital, Money.fromBs(4000));

    final movimientos = await prestamoRepo.obtenerMovimientos(prestamo.id!);
    expect(movimientos.length, 2);
    expect(movimientos.last.tipo, TipoMovimiento.interesGenerado);
  });

  test('Devengamiento automático aplica catch-up si pasaron 2 meses sin abrir la app', () async {
    final cliente = await clienteRepo.crear(
      Cliente(nombre: 'René', telefonoPrincipal: '70011223', createdAt: 0, updatedAt: 0),
    );

    final fechaInicio = DateTime(2026, 6, 1);
    final prestamo = await prestamoRepo.crearConDesembolso(
      Prestamo(
        clienteId: cliente.id!,
        capitalInicial: Money.fromBs(4000),
        saldoActual: SaldoCuenta(saldoCapital: Money.fromBs(4000), saldoInteres: Money.zero),
        tasa: const TasaInteres(porcentaje: 20.0, periodo: PeriodoTasa.mensual),
        modalidad: TipoModalidadInteres.simple,
        fechaInicio: fechaInicio.millisecondsSinceEpoch,
        createdAt: fechaInicio.millisecondsSinceEpoch,
        updatedAt: fechaInicio.millisecondsSinceEpoch,
      ),
    );

    final hoy = DateTime(2026, 8, 2);
    final devengados = await automaticoUseCase.execute(fechaReferencia: hoy);

    expect(devengados, 2);

    final prestamoActualizado = await prestamoRepo.obtenerPorId(prestamo.id!);
    expect(prestamoActualizado!.saldoActual.saldoInteres, Money.fromBs(1600));
    expect(prestamoActualizado.saldoActual.saldoCapital, Money.fromBs(4000));
    expect(prestamoActualizado.saldoActual.totalDeuda, Money.fromBs(5600));

    final devengadosSegundaVez = await automaticoUseCase.execute(fechaReferencia: hoy);
    expect(devengadosSegundaVez, 0);
  });

  test('Prorratear activo: inicio a mitad de mes cobra días exactos (16 días de 30)', () async {
    final cliente = await clienteRepo.crear(
      Cliente(nombre: 'René', telefonoPrincipal: '70011223', createdAt: 0, updatedAt: 0),
    );

    // Préstamo creado el 15 de junio con prorratear = true
    final fechaInicio = DateTime(2026, 6, 15);
    final prestamo = await prestamoRepo.crearConDesembolso(
      Prestamo(
        clienteId: cliente.id!,
        capitalInicial: Money.fromBs(4000),
        saldoActual: SaldoCuenta(saldoCapital: Money.fromBs(4000), saldoInteres: Money.zero),
        tasa: const TasaInteres(porcentaje: 20.0, periodo: PeriodoTasa.mensual),
        modalidad: TipoModalidadInteres.simple,
        prorratearInteres: true,
        fechaInicio: fechaInicio.millisecondsSinceEpoch,
        createdAt: fechaInicio.millisecondsSinceEpoch,
        updatedAt: fechaInicio.millisecondsSinceEpoch,
      ),
    );

    // Al 1 de julio pasaron 16 días (15 de junio al 1 de julio)
    final hoy = DateTime(2026, 7, 1);
    final devengados = await automaticoUseCase.execute(fechaReferencia: hoy);

    expect(devengados, 1);

    final prestamoActualizado = await prestamoRepo.obtenerPorId(prestamo.id!);
    // 800 Bs * (16 / 30) = 426.67 Bs -> redondeado 426.67 Bs (42667 cents)
    expect(prestamoActualizado!.saldoActual.saldoInteres.cents, 42667);
  });

  test('Prorratear desactivado: inicio a mitad de mes cobra cuota completa de 800 Bs', () async {
    final cliente = await clienteRepo.crear(
      Cliente(nombre: 'René', telefonoPrincipal: '70011223', createdAt: 0, updatedAt: 0),
    );

    // Préstamo creado el 15 de junio con prorratear = false (por defecto)
    final fechaInicio = DateTime(2026, 6, 15);
    final prestamo = await prestamoRepo.crearConDesembolso(
      Prestamo(
        clienteId: cliente.id!,
        capitalInicial: Money.fromBs(4000),
        saldoActual: SaldoCuenta(saldoCapital: Money.fromBs(4000), saldoInteres: Money.zero),
        tasa: const TasaInteres(porcentaje: 20.0, periodo: PeriodoTasa.mensual),
        modalidad: TipoModalidadInteres.simple,
        prorratearInteres: false,
        fechaInicio: fechaInicio.millisecondsSinceEpoch,
        createdAt: fechaInicio.millisecondsSinceEpoch,
        updatedAt: fechaInicio.millisecondsSinceEpoch,
      ),
    );

    // Al 1 de julio pasaron 16 días
    final hoy = DateTime(2026, 7, 1);
    final devengados = await automaticoUseCase.execute(fechaReferencia: hoy);

    expect(devengados, 1);

    final prestamoActualizado = await prestamoRepo.obtenerPorId(prestamo.id!);
    // Cuota completa sin prorratear = 800 Bs
    expect(prestamoActualizado!.saldoActual.saldoInteres, Money.fromBs(800));
  });

  test('FechaPrimerCorte personalizada: devenga en la fecha elegida y ajusta prorrateo', () async {
    final cliente = await clienteRepo.crear(
      Cliente(nombre: 'René', telefonoPrincipal: '70011223', createdAt: 0, updatedAt: 0),
    );

    // Préstamo creado el 15 de junio, pactan primer corte el 25 de junio (10 días)
    final fechaInicio = DateTime(2026, 6, 15);
    final primerCorte = DateTime(2026, 6, 25);
    final prestamo = await prestamoRepo.crearConDesembolso(
      Prestamo(
        clienteId: cliente.id!,
        capitalInicial: Money.fromBs(4000),
        saldoActual: SaldoCuenta(saldoCapital: Money.fromBs(4000), saldoInteres: Money.zero),
        tasa: const TasaInteres(porcentaje: 20.0, periodo: PeriodoTasa.mensual),
        modalidad: TipoModalidadInteres.simple,
        prorratearInteres: true,
        fechaInicio: fechaInicio.millisecondsSinceEpoch,
        fechaPrimerCorte: primerCorte.millisecondsSinceEpoch,
        createdAt: fechaInicio.millisecondsSinceEpoch,
        updatedAt: fechaInicio.millisecondsSinceEpoch,
      ),
    );

    // Al 25 de junio devenga exactamente en su fecha de primer corte
    final hoy = DateTime(2026, 6, 25);
    final devengados = await automaticoUseCase.execute(fechaReferencia: hoy);

    expect(devengados, 1);

    final prestamoActualizado = await prestamoRepo.obtenerPorId(prestamo.id!);
    // 800 Bs * (10 días / 30 días) = 266.67 Bs -> 26667 cents
    expect(prestamoActualizado!.saldoActual.saldoInteres.cents, 26667);
  });

  test('Modalidad Compuesta con 3 meses de inactividad: capitaliza en orden secuencial cada mes', () async {
    final cliente = await clienteRepo.crear(
      Cliente(nombre: 'Pedro', telefonoPrincipal: '71122334', createdAt: 0, updatedAt: 0),
    );

    // Préstamo de Bs 1,000 al 20% mensual en modalidad compuesta
    final fechaInicio = DateTime(2026, 1, 1);
    final primerCorte = DateTime(2026, 2, 1);
    final prestamo = await prestamoRepo.crearConDesembolso(
      Prestamo(
        clienteId: cliente.id!,
        capitalInicial: Money.fromBs(1000),
        saldoActual: SaldoCuenta(saldoCapital: Money.fromBs(1000), saldoInteres: Money.zero),
        tasa: const TasaInteres(porcentaje: 20.0, periodo: PeriodoTasa.mensual),
        modalidad: TipoModalidadInteres.compuesto,
        prorratearInteres: false,
        fechaInicio: fechaInicio.millisecondsSinceEpoch,
        fechaPrimerCorte: primerCorte.millisecondsSinceEpoch,
        createdAt: fechaInicio.millisecondsSinceEpoch,
        updatedAt: fechaInicio.millisecondsSinceEpoch,
      ),
    );

    // Han pasado 3 meses completos sin abrir la app (15 de abril)
    final hoy = DateTime(2026, 4, 15);
    final devengados = await automaticoUseCase.execute(fechaReferencia: hoy);

    expect(devengados, 3);

    final prestamoActualizado = await prestamoRepo.obtenerPorId(prestamo.id!);
    // Mes 1: Cap 1,000 + Int 200 (Total 1,200)
    // Mes 2: Capitaliza a Cap 1,200 + Int 240 (Total 1,440)
    // Mes 3: Capitaliza a Cap 1,440 + Int 288 (Total 1,728)
    expect(prestamoActualizado!.saldoActual.saldoCapital, Money.fromBs(1440));
    expect(prestamoActualizado.saldoActual.saldoInteres, Money.fromBs(288));
    expect(prestamoActualizado.saldoActual.totalDeuda, Money.fromBs(1728));

    // Verificar que los 3 movimientos en el libro contable se guardaron con fechas y saldos secuenciales correctos
    final movimientos = await prestamoRepo.obtenerMovimientos(prestamo.id!);
    final devengamientos = movimientos.where((m) => m.tipo == TipoMovimiento.interesGenerado).toList();
    expect(devengamientos.length, 3);

    // Movimiento 1 (1 de Febrero)
    expect(devengamientos[0].fecha, DateTime(2026, 2, 1).millisecondsSinceEpoch);
    expect(devengamientos[0].saldoCapitalResultante, Money.fromBs(1000));
    expect(devengamientos[0].saldoInteresResultante, Money.fromBs(200));

    // Movimiento 2 (1 de Marzo)
    expect(devengamientos[1].fecha, DateTime(2026, 3, 1).millisecondsSinceEpoch);
    expect(devengamientos[1].saldoCapitalResultante, Money.fromBs(1200));
    expect(devengamientos[1].saldoInteresResultante, Money.fromBs(240));

    // Movimiento 3 (1 de Abril)
    expect(devengamientos[2].fecha, DateTime(2026, 4, 1).millisecondsSinceEpoch);
    expect(devengamientos[2].saldoCapitalResultante, Money.fromBs(1440));
    expect(devengamientos[2].saldoInteresResultante, Money.fromBs(288));
  });

  test('Desembolso adicional con prorrateo: calcula el interés por tramos exactos de días', () async {
    final cliente = await clienteRepo.crear(
      Cliente(nombre: 'Carlos', telefonoPrincipal: '72233445', createdAt: 0, updatedAt: 0),
    );

    // Préstamo de 2,000 Bs al 20% mensual con prorrateo activo
    // Inicia el 1 de Mayo, corte el 31 de Mayo (30 días de diferencia)
    final fechaInicio = DateTime(2026, 5, 1);
    final fechaCorte = DateTime(2026, 5, 31);

    final prestamo = await prestamoRepo.crearConDesembolso(
      Prestamo(
        clienteId: cliente.id!,
        capitalInicial: Money.fromBs(2000),
        saldoActual: SaldoCuenta(saldoCapital: Money.fromBs(2000), saldoInteres: Money.zero),
        tasa: const TasaInteres(porcentaje: 20.0, periodo: PeriodoTasa.mensual),
        modalidad: TipoModalidadInteres.simple,
        prorratearInteres: true,
        fechaInicio: fechaInicio.millisecondsSinceEpoch,
        fechaPrimerCorte: fechaCorte.millisecondsSinceEpoch,
        createdAt: fechaInicio.millisecondsSinceEpoch,
        updatedAt: fechaInicio.millisecondsSinceEpoch,
      ),
    );

    // El 16 de Mayo (faltando exactamente 15 días para el 31), se desembolsan 1,000 Bs más
    final fechaDesembolsoAdicional = DateTime(2026, 5, 16);
    await prestamoRepo.registrarDesembolsoAdicionalTransaccional(
      prestamoId: prestamo.id!,
      montoAdicional: Money.fromBs(1000),
      detalle: 'Ampliación de mercadería',
      fecha: fechaDesembolsoAdicional.millisecondsSinceEpoch,
    );

    // Llegamos al día de corte (31 de Mayo)
    final devengados = await automaticoUseCase.execute(fechaReferencia: DateTime(2026, 5, 31));
    expect(devengados, 1);

    final prestamoActualizado = await prestamoRepo.obtenerPorId(prestamo.id!);
    // Saldo Capital total debe ser 3,000 Bs
    expect(prestamoActualizado!.saldoActual.saldoCapital, Money.fromBs(3000));

    // Interés por tramos:
    // Base 2,000 Bs * 20% = 400 Bs (30 días de 30)
    // Adicional 1,000 Bs * 20% * (15 días / 30 días) = 100 Bs
    // Total interés generado = 500 Bs
    expect(prestamoActualizado.saldoActual.saldoInteres, Money.fromBs(500));
    expect(prestamoActualizado.saldoActual.totalDeuda, Money.fromBs(3500));
  });

  test('Desembolso adicional con prorrateo DESACTIVADO: calcula interés sobre el capital total consolidado', () async {
    final cliente = await clienteRepo.crear(
      Cliente(nombre: 'María', telefonoPrincipal: '73344556', createdAt: 0, updatedAt: 0),
    );

    // Préstamo de 2,000 Bs al 20% mensual SIN prorrateo
    final fechaInicio = DateTime(2026, 5, 1);
    final fechaCorte = DateTime(2026, 5, 31);

    final prestamo = await prestamoRepo.crearConDesembolso(
      Prestamo(
        clienteId: cliente.id!,
        capitalInicial: Money.fromBs(2000),
        saldoActual: SaldoCuenta(saldoCapital: Money.fromBs(2000), saldoInteres: Money.zero),
        tasa: const TasaInteres(porcentaje: 20.0, periodo: PeriodoTasa.mensual),
        modalidad: TipoModalidadInteres.simple,
        prorratearInteres: false, // SIN prorrateo
        fechaInicio: fechaInicio.millisecondsSinceEpoch,
        fechaPrimerCorte: fechaCorte.millisecondsSinceEpoch,
        createdAt: fechaInicio.millisecondsSinceEpoch,
        updatedAt: fechaInicio.millisecondsSinceEpoch,
      ),
    );

    // Desembolso adicional de 1,000 Bs el 16 de Mayo
    await prestamoRepo.registrarDesembolsoAdicionalTransaccional(
      prestamoId: prestamo.id!,
      montoAdicional: Money.fromBs(1000),
      detalle: 'Aumento de capital',
      fecha: DateTime(2026, 5, 16).millisecondsSinceEpoch,
    );

    // Devengamiento al 31 de Mayo
    final devengados = await automaticoUseCase.execute(fechaReferencia: DateTime(2026, 5, 31));
    expect(devengados, 1);

    final prestamoActualizado = await prestamoRepo.obtenerPorId(prestamo.id!);
    // Saldo Capital: 3,000 Bs
    expect(prestamoActualizado!.saldoActual.saldoCapital, Money.fromBs(3000));
    // Sin prorrateo: 20% directo de 3,000 Bs = 600 Bs
    expect(prestamoActualizado.saldoActual.saldoInteres, Money.fromBs(600));
    expect(prestamoActualizado.saldoActual.totalDeuda, Money.fromBs(3600));
  });

  test('Caso real semanal con prorrateo: 1000 Bs el 30/Sep + 200 Bs mismo día + 300 Bs el 03/Oct = 274.29 Bs al 07/Oct', () async {
    final cliente = await clienteRepo.crear(
      Cliente(nombre: 'Carlos', telefonoPrincipal: '71122334', createdAt: 0, updatedAt: 0),
    );

    // 1000 Bs el 30 de septiembre, 20% compuesto semanal, prorrateo activo
    final dtDesembolso = DateTime(2026, 9, 30, 10, 0, 0);
    final fechaPrimerCorte = DateTime(2026, 10, 7, 0, 0, 0);

    final prestamo = await prestamoRepo.crearConDesembolso(
      Prestamo(
        clienteId: cliente.id!,
        capitalInicial: Money.fromBs(1000),
        saldoActual: SaldoCuenta(saldoCapital: Money.fromBs(1000), saldoInteres: Money.zero),
        tasa: const TasaInteres(porcentaje: 20.0, periodo: PeriodoTasa.semanal),
        modalidad: TipoModalidadInteres.compuesto,
        prorratearInteres: true,
        fechaInicio: dtDesembolso.millisecondsSinceEpoch,
        fechaPrimerCorte: fechaPrimerCorte.millisecondsSinceEpoch,
        createdAt: dtDesembolso.millisecondsSinceEpoch,
        updatedAt: dtDesembolso.millisecondsSinceEpoch,
      ),
    );

    // 200 Bs el mismo día (30 de septiembre)
    await prestamoRepo.registrarDesembolsoAdicionalTransaccional(
      prestamoId: prestamo.id!,
      montoAdicional: Money.fromBs(200),
      fecha: DateTime(2026, 9, 30, 15, 0, 0).millisecondsSinceEpoch,
      detalle: 'Desembolso adicional 200',
    );

    // 300 Bs el 3 de octubre
    await prestamoRepo.registrarDesembolsoAdicionalTransaccional(
      prestamoId: prestamo.id!,
      montoAdicional: Money.fromBs(300),
      fecha: DateTime(2026, 10, 3, 10, 0, 0).millisecondsSinceEpoch,
      detalle: 'Desembolso adicional 300',
    );

    // Al 7 de octubre
    final devengados1 = await automaticoUseCase.execute(fechaReferencia: DateTime(2026, 10, 7, 10, 0, 0));
    expect(devengados1, 1);

    final prestamoSemana1 = await prestamoRepo.obtenerPorId(prestamo.id!);
    expect(prestamoSemana1!.saldoActual.saldoCapital, Money.fromBs(1500));
    // Base 1200 Bs por 7 días = 240 Bs. Extra 300 Bs por 4 días = 34.29 Bs. Total = 274.29 Bs
    expect(prestamoSemana1.saldoActual.saldoInteres, Money.fromBs(274.29));
    expect(prestamoSemana1.saldoActual.totalDeuda, Money.fromBs(1774.29));

    // Verificar que se generó un único movimiento consolidado de interés con sus tramos relacionales
    final movsSemana1 = await prestamoRepo.obtenerMovimientos(prestamo.id!);
    final interesesSemana1 = movsSemana1.where((m) => m.tipo == TipoMovimiento.interesGenerado).toList();
    expect(interesesSemana1.length, 1);
    expect(interesesSemana1[0].debe, Money.fromBs(274.29));
    expect(interesesSemana1[0].saldoInteresResultante, Money.fromBs(274.29));

    final tramosSemana1 = await prestamoRepo.obtenerTramosInteres(interesesSemana1[0].id!);
    expect(tramosSemana1.length, 3);
    expect(tramosSemana1[0].capitalBase, Money.fromBs(1000));
    expect(tramosSemana1[0].interesGenerado, Money.fromBs(200));
    expect(tramosSemana1[1].capitalBase, Money.fromBs(200));
    expect(tramosSemana1[1].interesGenerado, Money.fromBs(40));
    expect(tramosSemana1[2].capitalBase, Money.fromBs(300));
    expect(tramosSemana1[2].interesGenerado, Money.fromBs(34.29));

    // Semana 2: Al 14 de octubre (capitalización explícita + nuevo interés de 354.86 Bs)
    final devengados2 = await automaticoUseCase.execute(fechaReferencia: DateTime(2026, 10, 14, 10, 0, 0));
    expect(devengados2, 1);

    final prestamoSemana2 = await prestamoRepo.obtenerPorId(prestamo.id!);
    expect(prestamoSemana2!.saldoActual.saldoCapital, Money.fromBs(1774.29));
    expect(prestamoSemana2.saldoActual.saldoInteres, Money.fromBs(354.86));
    expect(prestamoSemana2.saldoActual.totalDeuda, Money.fromBs(2129.15));

    final movsSemana2 = await prestamoRepo.obtenerMovimientos(prestamo.id!);
    final capitalizacionesSemana2 = movsSemana2.where((m) => m.tipo == TipoMovimiento.capitalizacion).toList();
    expect(capitalizacionesSemana2.length, 1);
    expect(capitalizacionesSemana2[0].detalle, contains('Capitalización de intereses vencidos'));
    expect(capitalizacionesSemana2[0].saldoCapitalResultante, Money.fromBs(1774.29));
    expect(capitalizacionesSemana2[0].saldoInteresResultante, Money.zero);

    // Semana 3: Desembolso de 300 Bs el 17 de octubre
    await prestamoRepo.registrarDesembolsoAdicionalTransaccional(
      prestamoId: prestamo.id!,
      montoAdicional: Money.fromBs(300),
      fecha: DateTime(2026, 10, 17, 10, 0, 0).millisecondsSinceEpoch,
      detalle: 'Desembolso adicional 300 semana 3',
    );

    // Al 21 de octubre (capitalización de 354.86 Bs + interés base 425.83 Bs + interés prorrateado 34.29 Bs)
    final devengados3 = await automaticoUseCase.execute(fechaReferencia: DateTime(2026, 10, 21, 10, 0, 0));
    expect(devengados3, 1);

    final prestamoSemana3 = await prestamoRepo.obtenerPorId(prestamo.id!);
    // Capital consolidado: 1774.29 + 300 + 354.86 = 2429.15 Bs
    expect(prestamoSemana3!.saldoActual.saldoCapital, Money.fromBs(2429.15));
    // Interés total generado: 425.83 + 34.29 = 460.12 Bs
    expect(prestamoSemana3.saldoActual.saldoInteres, Money.fromBs(460.12));
    expect(prestamoSemana3.saldoActual.totalDeuda, Money.fromBs(2889.27));

    final movsSemana3 = await prestamoRepo.obtenerMovimientos(prestamo.id!);
    final capitalizacionesSemana3 = movsSemana3.where((m) => m.tipo == TipoMovimiento.capitalizacion).toList();
    expect(capitalizacionesSemana3.length, 2);
    expect(capitalizacionesSemana3[1].saldoCapitalResultante, Money.fromBs(2429.15));
    expect(capitalizacionesSemana3[1].saldoInteresResultante, Money.zero);

    final interesesSemana3 = movsSemana3.where((m) => m.tipo == TipoMovimiento.interesGenerado).toList();
    // 1 de semana 1 + 1 de semana 2 + 1 de semana 3 = 3 movimientos consolidados de interés
    expect(interesesSemana3.length, 3);
    expect(interesesSemana3.last.debe, Money.fromBs(460.12));
    expect(interesesSemana3.last.saldoInteresResultante, Money.fromBs(460.12));

    final tramosSemana3 = await prestamoRepo.obtenerTramosInteres(interesesSemana3.last.id!);
    expect(tramosSemana3.length, 2);
    expect(tramosSemana3[0].capitalBase, Money.fromBs(2129.15));
    expect(tramosSemana3[0].interesGenerado, Money.fromBs(425.83));
    expect(tramosSemana3[1].capitalBase, Money.fromBs(300.00));
    expect(tramosSemana3[1].interesGenerado, Money.fromBs(34.29));
  });

  test('Crear préstamo con nota personalizada registra glosa descriptiva en movimiento', () async {
    final cliente = await clienteRepo.crear(
      Cliente(nombre: 'Pedro', telefonoPrincipal: '71122334', createdAt: 0, updatedAt: 0),
    );

    final prestamo = await crearPrestamoUseCase.execute(
      clienteId: cliente.id!,
      capitalInicial: Money.fromBs(1500),
      tasa: const TasaInteres(porcentaje: 10.0, periodo: PeriodoTasa.mensual),
      modalidad: TipoModalidadInteres.simple,
      nota: 'Para compra de repuestos de taller',
    );

    final movimientos = await prestamoRepo.obtenerMovimientos(prestamo.id!);
    expect(movimientos.length, 1);
    expect(movimientos.first.tipo, TipoMovimiento.desembolso);
    expect(movimientos.first.detalle, equals('Desembolso inicial: Para compra de repuestos de taller'));
    expect(movimientos.first.debe, equals(Money.fromBs(1500)));
  });

  test('Crear préstamo con fecha retroactiva y corte vencido genera devengamiento inmediato', () async {
    final cliente = await clienteRepo.crear(
      Cliente(nombre: 'Lucía', telefonoPrincipal: '72233445', createdAt: 0, updatedAt: 0),
    );

    // Préstamo semanal entregado hace 10 días, con primer corte fijado hace 3 días
    final ahora = DateTime.now();
    final fechaInicio = ahora.subtract(const Duration(days: 10));
    final fechaPrimerCorte = ahora.subtract(const Duration(days: 3));

    final prestamo = await crearPrestamoUseCase.execute(
      clienteId: cliente.id!,
      capitalInicial: Money.fromBs(1000),
      tasa: const TasaInteres(porcentaje: 10.0, periodo: PeriodoTasa.semanal),
      modalidad: TipoModalidadInteres.simple,
      fechaInicio: fechaInicio.millisecondsSinceEpoch,
      fechaPrimerCorte: fechaPrimerCorte.millisecondsSinceEpoch,
      nota: 'Entrega previa en efectivo',
    );

    // El corte de hace 3 días ya venció respecto a DateTime.now().
    // Por ende, CrearPrestamoUseCase debió invocar verificarYDevengarAutomaticoUseCase
    // y devengar al menos 1 período de interés (10% de 1000 = 100 Bs).
    expect(prestamo.saldoActual.saldoCapital, equals(Money.fromBs(1000)));
    expect(prestamo.saldoActual.saldoInteres, equals(Money.fromBs(100)));
    expect(prestamo.saldoActual.totalDeuda, equals(Money.fromBs(1100)));

    final movimientos = await prestamoRepo.obtenerMovimientos(prestamo.id!);
    expect(movimientos.length, 2);
    expect(movimientos[0].tipo, TipoMovimiento.desembolso);
    expect(movimientos[0].detalle, equals('Desembolso inicial: Entrega previa en efectivo'));
    expect(movimientos[1].tipo, TipoMovimiento.interesGenerado);
    expect(movimientos[1].debe, equals(Money.fromBs(100)));
  });

  test('Amortización de capital a mitad de período con prorrateo activo calcula tramos proporcionales', () async {
    final cliente = await clienteRepo.crear(
      Cliente(nombre: 'Pedro', telefonoPrincipal: '70099887', createdAt: 0, updatedAt: 0),
    );

    // Préstamo de 1.000 Bs al 10% mensual (30 días), prorrateo ACTIVO
    // Inicia el 01/Nov/2026, corte pactado al 01/Dic/2026
    final fechaInicio = DateTime(2026, 11, 1);
    final fechaPrimerCorte = DateTime(2026, 12, 1);

    final prestamo = await prestamoRepo.crearConDesembolso(
      Prestamo(
        clienteId: cliente.id!,
        capitalInicial: Money.fromBs(1000),
        saldoActual: SaldoCuenta(saldoCapital: Money.fromBs(1000), saldoInteres: Money.zero),
        tasa: const TasaInteres(porcentaje: 10.0, periodo: PeriodoTasa.mensual),
        modalidad: TipoModalidadInteres.simple,
        prorratearInteres: true,
        fechaInicio: fechaInicio.millisecondsSinceEpoch,
        fechaPrimerCorte: fechaPrimerCorte.millisecondsSinceEpoch,
        createdAt: fechaInicio.millisecondsSinceEpoch,
        updatedAt: fechaInicio.millisecondsSinceEpoch,
      ),
    );

    // El 16/Nov (día 15), el cliente amortiza 500 Bs a capital
    final fechaPago = DateTime(2026, 11, 16);
    await prestamoRepo.registrarPagoTransaccional(
      prestamoId: prestamo.id!,
      distribucion: DistribucionPago(
        montoTotalPagado: Money.fromBs(500),
        abonadoAInteres: Money.zero,
        abonadoACapital: Money.fromBs(500),
        nuevoSaldo: SaldoCuenta(saldoCapital: Money.fromBs(500), saldoInteres: Money.zero),
      ),
      detalle: 'Abono directo a capital a mitad de mes',
      fecha: fechaPago.millisecondsSinceEpoch,
    );

    // Al 01/Dic vence el período y se devenga automáticamente
    final devengados = await automaticoUseCase.execute(fechaReferencia: fechaPrimerCorte);
    expect(devengados, 1);

    final prestamoActualizado = await prestamoRepo.obtenerPorId(prestamo.id!);
    expect(prestamoActualizado!.saldoActual.saldoCapital, equals(Money.fromBs(500)));
    // Cálculo por tramos:
    // 500 Bs base activo 30 días -> 50 Bs
    // 500 Bs amortizado activo 15 días (del 01/Nov al 16/Nov) -> 25 Bs
    // Total interés = 75 Bs
    expect(prestamoActualizado.saldoActual.saldoInteres, equals(Money.fromBs(75)));
    expect(prestamoActualizado.saldoActual.totalDeuda, equals(Money.fromBs(575)));

    final tramos = await prestamoRepo.obtenerTramosInteres(
      (await prestamoRepo.obtenerMovimientos(prestamo.id!))
          .lastWhere((m) => m.tipo == TipoMovimiento.interesGenerado)
          .id!,
    );
    expect(tramos.length, 2);
    expect(tramos[0].tipo, equals(TipoTramoInteres.base));
    expect(tramos[0].capitalBase, equals(Money.fromBs(500)));
    expect(tramos[0].diasActivos, equals(30));
    expect(tramos[0].interesGenerado, equals(Money.fromBs(50)));

    expect(tramos[1].tipo, equals(TipoTramoInteres.amortizacion));
    expect(tramos[1].capitalBase, equals(Money.fromBs(500)));
    expect(tramos[1].diasActivos, equals(15));
    expect(tramos[1].interesGenerado, equals(Money.fromBs(25)));
  });

  test('Amortización de capital con prorrateo DESACTIVADO mantiene la cuota pactada del ciclo', () async {
    final cliente = await clienteRepo.crear(
      Cliente(nombre: 'Roberto', telefonoPrincipal: '70011992', createdAt: 0, updatedAt: 0),
    );

    // Préstamo de 1.000 Bs al 10% mensual (30 días), SIN prorrateo
    final fechaInicio = DateTime(2026, 11, 1);
    final fechaPrimerCorte = DateTime(2026, 12, 1);

    final prestamo = await prestamoRepo.crearConDesembolso(
      Prestamo(
        clienteId: cliente.id!,
        capitalInicial: Money.fromBs(1000),
        saldoActual: SaldoCuenta(saldoCapital: Money.fromBs(1000), saldoInteres: Money.zero),
        tasa: const TasaInteres(porcentaje: 10.0, periodo: PeriodoTasa.mensual),
        modalidad: TipoModalidadInteres.simple,
        prorratearInteres: false, // SIN prorrateo
        fechaInicio: fechaInicio.millisecondsSinceEpoch,
        fechaPrimerCorte: fechaPrimerCorte.millisecondsSinceEpoch,
        createdAt: fechaInicio.millisecondsSinceEpoch,
        updatedAt: fechaInicio.millisecondsSinceEpoch,
      ),
    );

    // Amortiza 500 Bs a capital el 16 de Noviembre
    final fechaPago = DateTime(2026, 11, 16);
    await prestamoRepo.registrarPagoTransaccional(
      prestamoId: prestamo.id!,
      distribucion: DistribucionPago(
        montoTotalPagado: Money.fromBs(500),
        abonadoAInteres: Money.zero,
        abonadoACapital: Money.fromBs(500),
        nuevoSaldo: SaldoCuenta(saldoCapital: Money.fromBs(500), saldoInteres: Money.zero),
      ),
      detalle: 'Abono a capital',
      fecha: fechaPago.millisecondsSinceEpoch,
    );

    // Al 01/Dic devenga
    final devengados = await automaticoUseCase.execute(fechaReferencia: fechaPrimerCorte);
    expect(devengados, 1);

    final prestamoActualizado = await prestamoRepo.obtenerPorId(prestamo.id!);
    expect(prestamoActualizado!.saldoActual.saldoCapital, equals(Money.fromBs(500)));
    // Sin prorrateo: la cuota mensual pactada del ciclo completo es 10% sobre los 1.000 Bs iniciales = 100 Bs
    expect(prestamoActualizado.saldoActual.saldoInteres, equals(Money.fromBs(100)));
    expect(prestamoActualizado.saldoActual.totalDeuda, equals(Money.fromBs(600)));
  });
}

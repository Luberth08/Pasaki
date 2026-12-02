import 'package:flutter_test/flutter_test.dart';
import 'package:pasaki/application/use_cases/prestamos/cortar_interes_a_hoy_use_case.dart';
import 'package:pasaki/application/use_cases/prestamos/devengar_intereses_use_case.dart';
import 'package:pasaki/application/use_cases/prestamos/verificar_y_devengar_automatico_use_case.dart';
import 'package:pasaki/core/domain/money.dart';
import 'package:pasaki/data/datasources/app_database.dart';
import 'package:pasaki/data/repositories/sqlite_cliente_repository.dart';
import 'package:pasaki/data/repositories/sqlite_prestamo_repository.dart';
import 'package:pasaki/domain/models/cliente.dart';
import 'package:pasaki/domain/models/periodo_tasa.dart';
import 'package:pasaki/domain/models/prestamo.dart';
import 'package:pasaki/domain/models/saldo_cuenta.dart';
import 'package:pasaki/domain/models/tasa_interes.dart';
import 'package:pasaki/domain/models/tipo_modalidad_interes.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  late SqliteClienteRepository clienteRepo;
  late SqlitePrestamoRepository prestamoRepo;
  late DevengarInteresesUseCase devengarInteresesUseCase;
  late VerificarYDevengarAutomaticoUseCase automaticoUseCase;
  late CortarInteresAHoyUseCase cortarInteresAHoyUseCase;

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
    cortarInteresAHoyUseCase = CortarInteresAHoyUseCase(
      prestamoRepository: prestamoRepo,
      devengarInteresesUseCase: devengarInteresesUseCase,
    );
  });

  tearDown(() async {
    await db.close();
  });

  Future<Cliente> crearClientePrueba() async {
    return await clienteRepo.crear(
      Cliente(
        nombre: 'Carlos',
        apellido: 'Mamani',
        telefonoPrincipal: '70012345',
        createdAt: DateTime.now().millisecondsSinceEpoch,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  group('CortarInteresAHoyUseCase', () {
    test('Corte ad-hoc semanal martes a viernes (3 días) y reenganche automático al martes (4 días)', () async {
      final cliente = await crearClientePrueba();

      // Martes 06/10/2026 10:00:00 (Prestamo de Bs 1000 al 10% semanal con prorrateo)
      // Tasa completa por 7 días = Bs 100
      final fechaMartes = DateTime(2026, 10, 6, 10, 0);
      final prestamoCreado = await prestamoRepo.crearConDesembolso(
        Prestamo(
          clienteId: cliente.id!,
          capitalInicial: Money.fromBs(1000),
          saldoActual: SaldoCuenta(saldoCapital: Money.fromBs(1000), saldoInteres: Money.zero),
          tasa: const TasaInteres(porcentaje: 10.0, periodo: PeriodoTasa.semanal),
          modalidad: TipoModalidadInteres.simple,
          prorratearInteres: true,
          fechaInicio: fechaMartes.millisecondsSinceEpoch,
          createdAt: fechaMartes.millisecondsSinceEpoch,
          updatedAt: fechaMartes.millisecondsSinceEpoch,
        ),
      );

      // Viernes 09/10/2026 (Han pasado 3 días: 6 -> 9)
      final fechaViernes = DateTime(2026, 10, 9, 14, 0);

      // 1. Previsualizar corte
      final preview = await cortarInteresAHoyUseCase.previsualizar(
        prestamoId: prestamoCreado.id!,
        fechaHoy: fechaViernes,
      );

      expect(preview.diasTranscurridos, 3);
      expect(preview.diasTotalesPeriodo, 7);
      // 100 Bs * (3/7) = 42.857 -> round to cents = 4286 cents (Bs 42.86)
      expect(preview.interesAGenerar, Money.fromCents(4286));
      expect(preview.montoACapitalizar, isNull);
      expect(preview.proximoCorteReenganchado.weekday, DateTime.tuesday);
      expect(preview.proximoCorteReenganchado.day, 13); // Martes 13 de Octubre

      // 2. Ejecutar corte ad-hoc
      final saldo = await cortarInteresAHoyUseCase.execute(
        prestamoId: prestamoCreado.id!,
        fechaHoy: fechaViernes,
      );

      expect(saldo.saldoCapital, Money.fromBs(1000));
      expect(saldo.saldoInteres, Money.fromCents(4286));

      // 3. Simular que pasa el tiempo hasta el próximo martes 13/10/2026
      // El verificador automático debe devengar únicamente los 4 días restantes (9 -> 13)
      final fechaMartes13 = DateTime(2026, 10, 13, 11, 0);
      final periodosDevengados = await automaticoUseCase.execute(
        fechaReferencia: fechaMartes13,
        prestamoId: prestamoCreado.id!,
      );

      expect(periodosDevengados, 1);

      final pActualizado = (await prestamoRepo.obtenerPorId(prestamoCreado.id!))!;
      // 100 Bs * (4/7) = 57.142 -> 5714 cents (Bs 57.14)
      // Total interés acumulado = 4286 + 5714 = 10000 cents (Bs 100.00 exactamente)
      expect(pActualizado.saldoActual.saldoInteres, Money.fromBs(100));

      // 4. Verificar movimientos registrados
      final movimientos = await prestamoRepo.obtenerMovimientos(prestamoCreado.id!);
      expect(movimientos.length, 3); // Desembolso inicial + Corte Viernes + Corte Martes
    });

    test('Corte ad-hoc con interés compuesto: capitaliza intereses previos vencidos', () async {
      final cliente = await crearClientePrueba();

      // Préstamo quincenal compuesto: Capital 1000 Bs al 10%
      // Inicia el 15 de Octubre
      final fechaInicio = DateTime(2026, 10, 15, 10, 0);
      final prestamoCreado = await prestamoRepo.crearConDesembolso(
        Prestamo(
          clienteId: cliente.id!,
          capitalInicial: Money.fromBs(1000),
          saldoActual: SaldoCuenta(saldoCapital: Money.fromBs(1000), saldoInteres: Money.fromBs(50)),
          tasa: const TasaInteres(porcentaje: 10.0, periodo: PeriodoTasa.quincenal),
          modalidad: TipoModalidadInteres.compuesto,
          prorratearInteres: true,
          fechaInicio: fechaInicio.millisecondsSinceEpoch,
          createdAt: fechaInicio.millisecondsSinceEpoch,
          updatedAt: fechaInicio.millisecondsSinceEpoch,
        ),
      );

      // Corte ad-hoc el 20 de Octubre (5 días después de la fecha de inicio)
      final fechaHoy = DateTime(2026, 10, 20, 12, 0);
      final preview = await cortarInteresAHoyUseCase.previsualizar(
        prestamoId: prestamoCreado.id!,
        fechaHoy: fechaHoy,
      );

      expect(preview.esInteresCompuesto, isTrue);
      expect(preview.diasTranscurridos, 5);
      expect(preview.diasTotalesPeriodo, 15);
      // Al ser compuesto, los 50 Bs de interés se capitalizan:
      // Nuevo capital base = 1000 + 50 = 1050 Bs (105000 cents)
      expect(preview.montoACapitalizar, Money.fromBs(50));
      expect(preview.capitalResultante, Money.fromBs(1050));

      // Interés por 5 días de 15 al 10% de 1050 Bs = 105 Bs * (5/15) = 35 Bs (3500 cents)
      expect(preview.interesAGenerar, Money.fromBs(35));
      expect(preview.saldoInteresResultante, Money.fromBs(35));

      // Ejecutar corte
      final saldo = await cortarInteresAHoyUseCase.execute(
        prestamoId: prestamoCreado.id!,
        fechaHoy: fechaHoy,
      );

      expect(saldo.saldoCapital, Money.fromBs(1050));
      expect(saldo.saldoInteres, Money.fromBs(35));
    });

    test('Rechaza corte si prorratearInteres es false', () async {
      final cliente = await crearClientePrueba();
      final prestamoCreado = await prestamoRepo.crearConDesembolso(
        Prestamo(
          clienteId: cliente.id!,
          capitalInicial: Money.fromBs(1000),
          saldoActual: SaldoCuenta(saldoCapital: Money.fromBs(1000), saldoInteres: Money.zero),
          tasa: const TasaInteres(porcentaje: 10.0, periodo: PeriodoTasa.semanal),
          modalidad: TipoModalidadInteres.simple,
          prorratearInteres: false,
          fechaInicio: DateTime(2026, 10, 6).millisecondsSinceEpoch,
          createdAt: DateTime(2026, 10, 6).millisecondsSinceEpoch,
          updatedAt: DateTime(2026, 10, 6).millisecondsSinceEpoch,
        ),
      );

      expect(
        () => cortarInteresAHoyUseCase.previsualizar(
          prestamoId: prestamoCreado.id!,
          fechaHoy: DateTime(2026, 10, 9),
        ),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('prorrateo de interés activado'),
        )),
      );
    });

    test('Rechaza corte si la tasa es diaria', () async {
      final cliente = await crearClientePrueba();
      final prestamoCreado = await prestamoRepo.crearConDesembolso(
        Prestamo(
          clienteId: cliente.id!,
          capitalInicial: Money.fromBs(1000),
          saldoActual: SaldoCuenta(saldoCapital: Money.fromBs(1000), saldoInteres: Money.zero),
          tasa: const TasaInteres(porcentaje: 1.0, periodo: PeriodoTasa.diario),
          modalidad: TipoModalidadInteres.simple,
          prorratearInteres: true,
          fechaInicio: DateTime(2026, 10, 6).millisecondsSinceEpoch,
          createdAt: DateTime(2026, 10, 6).millisecondsSinceEpoch,
          updatedAt: DateTime(2026, 10, 6).millisecondsSinceEpoch,
        ),
      );

      expect(
        () => cortarInteresAHoyUseCase.previsualizar(
          prestamoId: prestamoCreado.id!,
          fechaHoy: DateTime(2026, 10, 7),
        ),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('préstamos diarios devengan diariamente'),
        )),
      );
    });

    test('Rechaza corte si hoy es el mismo día o anterior al último corte registrado (anti-tampering)', () async {
      final cliente = await crearClientePrueba();
      final fechaMartes = DateTime(2026, 10, 6, 10, 0);
      final prestamoCreado = await prestamoRepo.crearConDesembolso(
        Prestamo(
          clienteId: cliente.id!,
          capitalInicial: Money.fromBs(1000),
          saldoActual: SaldoCuenta(saldoCapital: Money.fromBs(1000), saldoInteres: Money.zero),
          tasa: const TasaInteres(porcentaje: 10.0, periodo: PeriodoTasa.semanal),
          modalidad: TipoModalidadInteres.simple,
          prorratearInteres: true,
          fechaInicio: fechaMartes.millisecondsSinceEpoch,
          createdAt: fechaMartes.millisecondsSinceEpoch,
          updatedAt: fechaMartes.millisecondsSinceEpoch,
        ),
      );

      // Mismo día del inicio
      expect(
        () => cortarInteresAHoyUseCase.previsualizar(
          prestamoId: prestamoCreado.id!,
          fechaHoy: DateTime(2026, 10, 6, 18, 0),
        ),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('Ya se realizó un corte el día de hoy'),
        )),
      );

      // Fecha en el pasado
      expect(
        () => cortarInteresAHoyUseCase.previsualizar(
          prestamoId: prestamoCreado.id!,
          fechaHoy: DateTime(2026, 10, 5),
        ),
        throwsA(isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('no puede ser anterior al último corte registrado'),
        )),
      );
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:pasaki/application/use_cases/prestamos/devengar_intereses_use_case.dart';
import 'package:pasaki/application/use_cases/prestamos/renegociar_prestamo_use_case.dart';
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
import 'package:pasaki/domain/models/tipo_movimiento.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  late SqliteClienteRepository clienteRepo;
  late SqlitePrestamoRepository prestamoRepo;
  late DevengarInteresesUseCase devengarInteresesUseCase;
  late VerificarYDevengarAutomaticoUseCase automaticoUseCase;
  late RenegociarPrestamoUseCase renegociarPrestamoUseCase;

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
    renegociarPrestamoUseCase = RenegociarPrestamoUseCase(
      prestamoRepository: prestamoRepo,
    );
  });

  tearDown(() async {
    await db.close();
  });

  Future<Prestamo> crearPrestamoBase({
    required Money capital,
    required double tasaPorcentaje,
    required PeriodoTasa periodo,
    required TipoModalidadInteres modalidad,
    required bool prorratear,
    required DateTime fechaInicio,
    DateTime? fechaPrimerCorte,
    Money? saldoInteresInicial,
  }) async {
    final cliente = await clienteRepo.crear(
      Cliente(
        nombre: 'Cliente',
        apellido: 'Test',
        telefonoPrincipal: '70000000',
        createdAt: fechaInicio.millisecondsSinceEpoch,
        updatedAt: fechaInicio.millisecondsSinceEpoch,
      ),
    );

    final prestamo = Prestamo(
      clienteId: cliente.id!,
      capitalInicial: capital,
      tasa: TasaInteres(porcentaje: tasaPorcentaje, periodo: periodo),
      modalidad: modalidad,
      saldoActual: SaldoCuenta(
        saldoCapital: capital,
        saldoInteres: saldoInteresInicial ?? Money.zero,
      ),
      prorratearInteres: prorratear,
      fechaInicio: fechaInicio.millisecondsSinceEpoch,
      fechaPrimerCorte: fechaPrimerCorte?.millisecondsSinceEpoch,
      createdAt: fechaInicio.millisecondsSinceEpoch,
      updatedAt: fechaInicio.millisecondsSinceEpoch,
    );

    return await prestamoRepo.crearConDesembolso(prestamo);
  }

  group('RenegociarPrestamoUseCase - Casos de Prueba', () {
    test('Caso 1: Cambio de Tasa con liquidación proporcional acumulada (Prorrateo activo)', () async {
      // 1.000 Bs al 10% mensual (30 días), Simple, Prorrateo activo. Inicia 01/Nov.
      final fechaInicio = DateTime(2026, 11, 1);
      final prestamo = await crearPrestamoBase(
        capital: Money.fromBs(1000),
        tasaPorcentaje: 10.0,
        periodo: PeriodoTasa.mensual,
        modalidad: TipoModalidadInteres.simple,
        prorratear: true,
        fechaInicio: fechaInicio,
      );

      // Pasan 15 días (16/Nov). Renegociamos a tasa 6% mensual.
      final fechaHoy = DateTime(2026, 11, 16);

      // Previsualizar
      final preview = await renegociarPrestamoUseCase.previsualizar(
        prestamoId: prestamo.id!,
        nuevaTasa: const TasaInteres(porcentaje: 6.0, periodo: PeriodoTasa.mensual),
        nuevaModalidad: TipoModalidadInteres.simple,
        nuevoProrratearInteres: true,
        liquidarAcumulado: true,
        capitalizarInteresExistente: false,
        fechaHoy: fechaHoy,
      );

      expect(preview.diasTranscurridos, equals(15));
      expect(preview.interesLiquidadoEstimado.cents, equals(5000)); // 50.00 Bs
      expect(preview.capitalResultante.cents, equals(100000)); // 1.000 Bs
      expect(preview.saldoInteresResultante.cents, equals(5000)); // 50 Bs

      // Ejecutar renegociación
      final nuevaFechaCorte = DateTime(2026, 12, 16);
      final actualizado = await renegociarPrestamoUseCase.execute(
        prestamoId: prestamo.id!,
        nuevaTasa: const TasaInteres(porcentaje: 6.0, periodo: PeriodoTasa.mensual),
        nuevaModalidad: TipoModalidadInteres.simple,
        nuevoProrratearInteres: true,
        nuevaFechaProximoCorte: nuevaFechaCorte,
        liquidarAcumulado: true,
        capitalizarInteresExistente: false,
        motivo: 'Acuerdo con cliente por buen historial',
        fechaHoy: fechaHoy,
      );

      expect(actualizado.tasa.porcentaje, equals(6.0));
      expect(actualizado.saldoActual.saldoCapital.cents, equals(100000));
      expect(actualizado.saldoActual.saldoInteres.cents, equals(5000));
      expect(actualizado.fechaPrimerCorte, equals(nuevaFechaCorte.millisecondsSinceEpoch));

      // Verificar ledger de movimientos
      final movs = await prestamoRepo.obtenerMovimientos(prestamo.id!);
      expect(movs.length, equals(3)); // Desembolso + Interés devengado + Reestructuración
      expect(movs[1].tipo, equals(TipoMovimiento.interesGenerado));
      expect(movs[1].debe?.cents, equals(5000));
      expect(movs[2].tipo, equals(TipoMovimiento.reestructuracion));
      expect(movs[2].detalle, contains('Acuerdo con cliente'));
    });

    test('Caso 2: Simple a Compuesto con Capitalización del saldo existente', () async {
      // 1.000 Bs capital, Simple, con 100 Bs de interés acumulado existente.
      final fechaInicio = DateTime(2026, 11, 1);
      final prestamo = await crearPrestamoBase(
        capital: Money.fromBs(1000),
        tasaPorcentaje: 10.0,
        periodo: PeriodoTasa.mensual,
        modalidad: TipoModalidadInteres.simple,
        prorratear: false,
        fechaInicio: fechaInicio,
        saldoInteresInicial: Money.fromBs(100),
      );

      final fechaHoy = DateTime(2026, 11, 10);

      final preview = await renegociarPrestamoUseCase.previsualizar(
        prestamoId: prestamo.id!,
        nuevaTasa: const TasaInteres(porcentaje: 10.0, periodo: PeriodoTasa.mensual),
        nuevaModalidad: TipoModalidadInteres.compuesto,
        nuevoProrratearInteres: false,
        liquidarAcumulado: false,
        capitalizarInteresExistente: true,
        fechaHoy: fechaHoy,
      );

      expect(preview.montoACapitalizarEstimado.cents, equals(10000)); // 100.00 Bs
      expect(preview.capitalResultante.cents, equals(110000)); // 1.100 Bs
      expect(preview.saldoInteresResultante.cents, equals(0)); // 0 Bs

      final actualizado = await renegociarPrestamoUseCase.execute(
        prestamoId: prestamo.id!,
        nuevaTasa: const TasaInteres(porcentaje: 10.0, periodo: PeriodoTasa.mensual),
        nuevaModalidad: TipoModalidadInteres.compuesto,
        nuevoProrratearInteres: false,
        nuevaFechaProximoCorte: DateTime(2026, 12, 10),
        liquidarAcumulado: false,
        capitalizarInteresExistente: true,
        motivo: 'Refinanciamiento a interés compuesto',
        fechaHoy: fechaHoy,
      );

      expect(actualizado.modalidad, equals(TipoModalidadInteres.compuesto));
      expect(actualizado.saldoActual.saldoCapital.cents, equals(110000));
      expect(actualizado.saldoActual.saldoInteres.cents, equals(0));

      final movs = await prestamoRepo.obtenerMovimientos(prestamo.id!);
      // Desembolso + Capitalización + Reestructuración
      expect(movs.length, equals(3));
      expect(movs[1].tipo, equals(TipoMovimiento.capitalizacion));
      expect(movs[1].debe?.cents, equals(10000));
      expect(movs[2].tipo, equals(TipoMovimiento.reestructuracion));
    });

    test('Caso 3: Cambio de parámetros sin cobrar (reinicio de ciclo perdonando días acumulados)', () async {
      // 1.000 Bs al 10% mensual, Prorrateo activo. Pasan 8 días.
      final fechaInicio = DateTime(2026, 11, 1);
      final prestamo = await crearPrestamoBase(
        capital: Money.fromBs(1000),
        tasaPorcentaje: 10.0,
        periodo: PeriodoTasa.mensual,
        modalidad: TipoModalidadInteres.simple,
        prorratear: true,
        fechaInicio: fechaInicio,
      );

      final fechaHoy = DateTime(2026, 11, 9); // 8 días después

      final preview = await renegociarPrestamoUseCase.previsualizar(
        prestamoId: prestamo.id!,
        nuevaTasa: const TasaInteres(porcentaje: 12.0, periodo: PeriodoTasa.mensual),
        nuevaModalidad: TipoModalidadInteres.simple,
        nuevoProrratearInteres: true,
        liquidarAcumulado: false, // NO cobrar días previos
        capitalizarInteresExistente: false,
        fechaHoy: fechaHoy,
      );

      expect(preview.interesLiquidadoEstimado.cents, equals(0));
      expect(preview.capitalResultante.cents, equals(100000));
      expect(preview.saldoInteresResultante.cents, equals(0));

      final actualizado = await renegociarPrestamoUseCase.execute(
        prestamoId: prestamo.id!,
        nuevaTasa: const TasaInteres(porcentaje: 12.0, periodo: PeriodoTasa.mensual),
        nuevaModalidad: TipoModalidadInteres.simple,
        nuevoProrratearInteres: true,
        nuevaFechaProximoCorte: DateTime(2026, 12, 9),
        liquidarAcumulado: false,
        capitalizarInteresExistente: false,
        motivo: 'Acuerdo de cambio de tasa sin penalidad de días',
        fechaHoy: fechaHoy,
      );

      expect(actualizado.tasa.porcentaje, equals(12.0));
      expect(actualizado.saldoActual.saldoInteres.cents, equals(0));

      final movs = await prestamoRepo.obtenerMovimientos(prestamo.id!);
      expect(movs.length, equals(2)); // Desembolso + Reestructuración
      expect(movs[1].tipo, equals(TipoMovimiento.reestructuracion));
      expect(movs[1].detalle, contains('8 días perdonados'));

      // Comprobar que el devengamiento automático posterior arranca desde fechaHoy y no desde fechaInicio
      // Al 09/Dic (1 mes después de renegociación), debe devengar con la nueva tasa (12% sobre 1000 = 120 Bs)
      final periodos = await automaticoUseCase.execute(
        prestamoId: prestamo.id!,
        fechaReferencia: DateTime(2026, 12, 9),
      );
      expect(periodos, equals(1));
      final prestamoPostDevengo = (await prestamoRepo.obtenerPorId(prestamo.id!))!;
      expect(prestamoPostDevengo.saldoActual.saldoInteres.cents, equals(12000)); // 120 Bs
    });

    test('Validación: Rechaza motivo vacío por auditoría contable', () async {
      final fechaInicio = DateTime(2026, 11, 1);
      final prestamo = await crearPrestamoBase(
        capital: Money.fromBs(1000),
        tasaPorcentaje: 10.0,
        periodo: PeriodoTasa.mensual,
        modalidad: TipoModalidadInteres.simple,
        prorratear: true,
        fechaInicio: fechaInicio,
      );

      expect(
        () => renegociarPrestamoUseCase.execute(
          prestamoId: prestamo.id!,
          nuevaTasa: const TasaInteres(porcentaje: 8.0, periodo: PeriodoTasa.mensual),
          nuevaModalidad: TipoModalidadInteres.simple,
          nuevoProrratearInteres: true,
          nuevaFechaProximoCorte: DateTime(2026, 12, 1),
          liquidarAcumulado: false,
          capitalizarInteresExistente: false,
          motivo: '   ',
        ),
        throwsA(isA<ArgumentError>()),
      );
    });
  });
}

import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:pasaki/application/use_cases/clientes/eliminar_cliente_use_case.dart';
import 'package:pasaki/application/use_cases/clientes/registrar_cliente_use_case.dart';
import 'package:pasaki/application/use_cases/pagos/registrar_pago_use_case.dart';
import 'package:pasaki/application/use_cases/prestamos/ajustar_balance_use_case.dart';
import 'package:pasaki/application/use_cases/prestamos/cortar_interes_a_hoy_use_case.dart';
import 'package:pasaki/application/use_cases/prestamos/crear_prestamo_use_case.dart';
import 'package:pasaki/application/use_cases/prestamos/desembolsar_adicional_use_case.dart';
import 'package:pasaki/application/use_cases/prestamos/devengar_intereses_use_case.dart';
import 'package:pasaki/application/use_cases/prestamos/renegociar_prestamo_use_case.dart';
import 'package:pasaki/application/use_cases/prestamos/verificar_y_devengar_automatico_use_case.dart';
import 'package:pasaki/core/domain/money.dart';
import 'package:pasaki/core/services/pdf_documentos_service.dart';
import 'package:pasaki/data/repositories/sqlite_cliente_repository.dart';
import 'package:pasaki/data/repositories/sqlite_configuracion_repository.dart';
import 'package:pasaki/data/repositories/sqlite_ficha_cobro_repository.dart';
import 'package:pasaki/data/repositories/sqlite_garante_repository.dart';
import 'package:pasaki/data/repositories/sqlite_garantia_fisica_repository.dart';
import 'package:pasaki/data/repositories/sqlite_perfil_repository.dart';
import 'package:pasaki/data/repositories/sqlite_prestamo_repository.dart';
import 'package:pasaki/domain/models/garantia_fisica.dart';
import 'package:pasaki/domain/models/perfil_prestamista.dart';
import 'package:pasaki/domain/models/periodo_tasa.dart';
import 'package:pasaki/domain/models/tasa_interes.dart';
import 'package:pasaki/domain/models/tipo_modalidad_interes.dart';
import 'package:pasaki/domain/services/motor_financiero.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Database db;
  late SqliteClienteRepository clienteRepo;
  late SqlitePrestamoRepository prestamoRepo;
  late SqliteGaranteRepository garanteRepo;
  late SqliteGarantiaFisicaRepository garantiaRepo;
  late SqlitePerfilRepository perfilRepo;

  late RegistrarClienteUseCase registrarCliente;
  late EliminarClienteUseCase eliminarCliente;
  late CrearPrestamoUseCase crearPrestamo;
  late DesembolsarAdicionalUseCase desembolsarAdicional;
  late DevengarInteresesUseCase devengarIntereses;
  late VerificarYDevengarAutomaticoUseCase verificarYDevengar;
  late RegistrarPagoUseCase registrarPago;
  late AjustarBalanceUseCase ajustarBalance;
  late RenegociarPrestamoUseCase renegociarPrestamo;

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
          final batch = database.batch();
          batch.execute('''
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
          batch.execute('''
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
          batch.execute('''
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
          batch.execute('''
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
          batch.execute('''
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
          batch.execute('''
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
          batch.execute('''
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
          batch.execute('''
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
          batch.execute('''
            CREATE TABLE perfil_prestamista (
              id INTEGER PRIMARY KEY,
              nombre_titular TEXT NOT NULL,
              banco TEXT,
              numero_cuenta TEXT,
              qr_image_base64 TEXT,
              updated_at INTEGER NOT NULL
            );
          ''');
          batch.execute('''
            CREATE TABLE configuraciones (
              clave TEXT PRIMARY KEY,
              valor TEXT NOT NULL,
              updated_at INTEGER NOT NULL
            );
          ''');
          await batch.commit(noResult: true);
        },
      ),
    );

    clienteRepo = SqliteClienteRepository(db);
    prestamoRepo = SqlitePrestamoRepository(db);
    garanteRepo = SqliteGaranteRepository(db);
    garantiaRepo = SqliteGarantiaFisicaRepository(db);
    perfilRepo = SqlitePerfilRepository(db);

    registrarCliente = RegistrarClienteUseCase(clienteRepo);
    eliminarCliente = EliminarClienteUseCase(
      clienteRepository: clienteRepo,
      prestamoRepository: prestamoRepo,
    );
    crearPrestamo = CrearPrestamoUseCase(
      prestamoRepository: prestamoRepo,
      clienteRepository: clienteRepo,
    );
    desembolsarAdicional = DesembolsarAdicionalUseCase(prestamoRepo);
    devengarIntereses = DevengarInteresesUseCase(
      prestamoRepository: prestamoRepo,
      motorFinanciero: const MotorFinanciero(),
    );
    verificarYDevengar = VerificarYDevengarAutomaticoUseCase(
      prestamoRepository: prestamoRepo,
      devengarInteresesUseCase: devengarIntereses,
      motorFinanciero: const MotorFinanciero(),
    );
    registrarPago = RegistrarPagoUseCase(
      prestamoRepository: prestamoRepo,
      motorFinanciero: const MotorFinanciero(),
    );
    ajustarBalance = AjustarBalanceUseCase(prestamoRepo);
    renegociarPrestamo = RenegociarPrestamoUseCase(
      prestamoRepository: prestamoRepo,
    );
  });

  tearDown(() async {
    await db.close();
  });

  group('Suite de Integración y Stress E2E - Ciclo Completo de Vida Contable', () {
    test('Ejecuta el ciclo de vida completo de punta a punta con todas las invariantes', () async {
      // =========================================================================
      // PASO 1: Onboarding y Clientes
      // =========================================================================
      final carlos = await registrarCliente.execute(
        nombre: 'Carlos',
        apellido: 'Mamani',
        alias: 'El Charly',
        ci: '8839201 LP',
        telefonoPrincipal: '71002233',
        direccion: 'Av. Buenos Aires #120',
      );
      expect(carlos.id, isNotNull);

      final maria = await registrarCliente.execute(
        nombre: 'María',
        apellido: 'Flores',
        alias: 'Doña Mary',
        ci: '4938201 LP',
        telefonoPrincipal: '68004455',
        direccion: 'Calle Sagárnaga #45',
      );
      expect(maria.id, isNotNull);

      // Guardar perfil del prestamista acreedor
      final perfilAcreedor = PerfilPrestamista(
        nombreTitular: 'Prestamos Rápidos PasaKi',
        banco: 'Banco Unión',
        numeroCuenta: '100000492819',
        updatedAt: DateTime(2026, 1, 1).millisecondsSinceEpoch,
      );
      await perfilRepo.guardarPerfil(perfilAcreedor);

      // =========================================================================
      // PASO 2: Apertura de Préstamo con Garante y 2 Prendas Físicas
      // =========================================================================
      final fechaInicio = DateTime(2026, 1, 1, 9, 0);
      final fechaCorte1 = DateTime(2026, 2, 1, 9, 0); // 31 días o 1 mes

      final prestamoInicial = await crearPrestamo.execute(
        clienteId: carlos.id!,
        capitalInicial: Money.fromBs(5000),
        tasa: const TasaInteres(porcentaje: 20.0, periodo: PeriodoTasa.mensual),
        modalidad: TipoModalidadInteres.compuesto,
        prorratearInteres: true,
        fechaInicio: fechaInicio.millisecondsSinceEpoch,
        fechaPrimerCorte: fechaCorte1.millisecondsSinceEpoch,
      );
      expect(prestamoInicial.id, isNotNull);
      final prestamoId = prestamoInicial.id!;
      expect(prestamoInicial.saldoActual.saldoCapital.toBs(), 5000.0);
      expect(prestamoInicial.saldoActual.saldoInteres.toBs(), 0.0);

      // Asociar a María como Garante Formal
      final garanteAsociado = await garanteRepo.asociarGarante(
        prestamoId: prestamoId,
        deudorId: carlos.id!,
        garanteClienteId: maria.id!,
        relacion: 'Hermana',
      );
      expect(garanteAsociado.id, isNotNull);

      // Registrar 2 Garantías Físicas en Custodia
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final prenda1 = await garantiaRepo.registrarGarantia(
        GarantiaFisica(
          prestamoId: prestamoId,
          tipo: TipoGarantiaFisica.tarjetaDebito,
          descripcion: 'Tarjeta de débito con PIN bancario',
          valorEstimado: Money.fromBs(500),
          estado: EstadoGarantiaFisica.enCustodia,
          fechaRecepcion: fechaInicio.millisecondsSinceEpoch,
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
      );
      final prenda2 = await garantiaRepo.registrarGarantia(
        GarantiaFisica(
          prestamoId: prestamoId,
          tipo: TipoGarantiaFisica.electrodomestico,
          descripcion: 'Laptop Lenovo ThinkPad T480 Core i7',
          valorEstimado: Money.fromBs(3200),
          estado: EstadoGarantiaFisica.enCustodia,
          fechaRecepcion: fechaInicio.millisecondsSinceEpoch,
          createdAt: nowMs,
          updatedAt: nowMs,
        ),
      );
      expect(prenda1.id, isNotNull);
      expect(prenda2.id, isNotNull);

      // Verificar que el contrato PDF se genere sin errores con deudor, acreedor, garante y prendas
      final listaGarantes = await garanteRepo.obtenerGarantesPorPrestamo(prestamoId);
      final listaPrendas = await garantiaRepo.obtenerPorPrestamo(prestamoId);
      expect(listaGarantes.length, 1);
      expect(listaPrendas.length, 2);

      final pdfContratoBytes = await PdfDocumentosService.generarContratoPrestamoPdf(
        prestamo: prestamoInicial,
        deudor: carlos,
        acreedor: perfilAcreedor,
        garante: listaGarantes.first,
        garantiasFisicas: listaPrendas,
      );
      expect(pdfContratoBytes, isA<Uint8List>());
      expect(pdfContratoBytes.length, greaterThan(1000));

      // =========================================================================
      // PASO 3: Desembolso Adicional a los 10 días (Prorrateo de tramos)
      // =========================================================================
      final fechaDesembolso2 = DateTime(2026, 1, 11, 14, 0); // 10 días después
      await desembolsarAdicional.execute(
        prestamoId: prestamoId,
        monto: Money.fromBs(1000),
        fecha: fechaDesembolso2,
        nota: 'Ampliación de mercadería solicitada por Carlos',
      );

      final prestamoPostDesembolso = (await prestamoRepo.obtenerPorId(prestamoId))!;
      expect(prestamoPostDesembolso.saldoActual.saldoCapital.toBs(), 6000.0);

      // =========================================================================
      // PASO 4: Devengamiento Automático al Vencimiento del Ciclo 1 (Catch-up)
      // =========================================================================
      // Tramo 1: 5.000 Bs por 31 días (mes completo) al 20% = 1.000 Bs
      // Tramo 2: 1.000 Bs activo del 11 al 31 (21 días / 30 días base) = (200 Bs) * (21/30) = 140 Bs
      // Total interés esperado: 1.140 Bs
      final periodosDevengados = await verificarYDevengar.execute(
        fechaReferencia: fechaCorte1,
        prestamoId: prestamoId,
      );
      expect(periodosDevengados, 1);

      final prestamoPostCorte1 = (await prestamoRepo.obtenerPorId(prestamoId))!;
      expect(prestamoPostCorte1.saldoActual.saldoCapital.toBs(), 6000.0);
      expect(prestamoPostCorte1.saldoActual.saldoInteres.toBs(), 1140.0);

      // =========================================================================
      // PASO 5: Pagos con Atribución Diferenciada (Titular y Garante)
      // =========================================================================
      // 5.1 Carlos paga exactamente el interés generado (1.140 Bs)
      final fechaPagoCarlos = DateTime(2026, 2, 2, 10, 0).millisecondsSinceEpoch;
      final distPago1 = await registrarPago.execute(
        prestamoId: prestamoId,
        montoPagado: Money.fromBs(1140),
        pagadorNombre: 'Carlos Mamani (Titular)',
        fecha: fechaPagoCarlos,
      );
      expect(distPago1.abonadoAInteres.toBs(), 1140.0);
      expect(distPago1.abonadoACapital.toBs(), 0.0);

      var prestamoActual = (await prestamoRepo.obtenerPorId(prestamoId))!;
      expect(prestamoActual.saldoActual.saldoInteres.isZero, isTrue);
      expect(prestamoActual.saldoActual.saldoCapital.toBs(), 6000.0);

      // 5.2 María (Garante) abona directo a Capital 2.000 Bs
      final fechaPagoMaria = DateTime(2026, 2, 5, 11, 0).millisecondsSinceEpoch;
      final distPagoGarante = await registrarPago.execute(
        prestamoId: prestamoId,
        montoPagado: Money.fromBs(2000),
        montoACapital: Money.fromBs(2000),
        montoAInteres: Money.zero,
        pagadorNombre: 'María Flores (Garante)',
        fecha: fechaPagoMaria,
      );
      expect(distPagoGarante.abonadoACapital.toBs(), 2000.0);

      prestamoActual = (await prestamoRepo.obtenerPorId(prestamoId))!;
      expect(prestamoActual.saldoActual.saldoCapital.toBs(), 4000.0);

      // Verificar que el movimiento en SQLite tenga asentada la auditoría del garante
      final movimientos = await prestamoRepo.obtenerMovimientos(prestamoId);
      final movPagoGarante = movimientos.firstWhere(
        (m) => m.detalle.contains('María Flores (Garante)'),
      );
      expect(movPagoGarante.haber?.toBs(), 2000.0);
      expect(movPagoGarante.saldoCapitalResultante.toBs(), 4000.0);

      // =========================================================================
      // PASO 6: Modificación Dinámica (Ajuste de Balance y Renegociación)
      // =========================================================================
      // 6.1 Ajuste Contable: Bonificación/Descuento de 100 Bs a capital por pronto pago
      final saldoPostAjuste = await ajustarBalance.execute(
        prestamoId: prestamoId,
        destino: DestinoAjuste.capital,
        sentido: SentidoAjuste.disminuir,
        monto: Money.fromBs(100),
        motivo: 'Bonificación comercial acordada con el cliente',
        fecha: DateTime(2026, 2, 6, 12, 0),
      );
      expect(saldoPostAjuste.saldoCapital.toBs(), 3900.0);

      prestamoActual = (await prestamoRepo.obtenerPorId(prestamoId))!;
      expect(prestamoActual.saldoActual.saldoCapital.toBs(), 3900.0);

      // 6.2 Renegociación: Se reduce la tasa del 20% al 15% mensual, modalidad simple
      final fechaRenegociacion = DateTime(2026, 2, 10, 10, 0);
      final fechaNuevoCorte = DateTime(2026, 3, 1, 9, 0);

      final prestamoRenegociado = await renegociarPrestamo.execute(
        prestamoId: prestamoId,
        nuevaTasa: const TasaInteres(porcentaje: 15.0, periodo: PeriodoTasa.mensual),
        nuevaModalidad: TipoModalidadInteres.simple,
        nuevoProrratearInteres: true,
        nuevaFechaProximoCorte: fechaNuevoCorte,
        liquidarAcumulado: false,
        capitalizarInteresExistente: false,
        motivo: 'Acuerdo de reestructuración con tasa preferencial del 15%',
        fechaHoy: fechaRenegociacion,
      );
      expect(prestamoRenegociado.tasa.porcentaje, 15.0);
      expect(prestamoRenegociado.modalidad, TipoModalidadInteres.simple);

      // =========================================================================
      // PASO 7: Pruebas Negativas y Defensivas (Invariantes de Integridad)
      // =========================================================================
      // 7.1 Intento de eliminar al deudor Carlos mientras tiene préstamo activo
      expect(
        () => eliminarCliente.execute(carlos.id!),
        throwsA(isA<StateError>()),
      );

      // 7.2 Intento de desembolso inválido con monto cero o negativo
      expect(
        () => desembolsarAdicional.execute(
          prestamoId: prestamoId,
          monto: Money.zero,
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        () => desembolsarAdicional.execute(
          prestamoId: prestamoId,
          monto: Money.fromBs(-100),
        ),
        throwsA(isA<ArgumentError>()),
      );

      // 7.3 Intento de registrar pago con monto cero o negativo
      expect(
        () => registrarPago.execute(
          prestamoId: prestamoId,
          montoPagado: Money.zero,
        ),
        throwsA(isA<ArgumentError>()),
      );

      // 7.4 Intento de sobrepago masivo: El motor imputa el saldo total y devuelve excedente sin saldo negativo
      final sobrepagoDist = await registrarPago.execute(
        prestamoId: prestamoId,
        montoPagado: Money.fromBs(5000), // Deuda es 3900 Bs
      );
      expect(sobrepagoDist.abonadoACapital.toBs(), 3900.0);
      expect(sobrepagoDist.excedente!.toBs(), 1100.0);
      expect(sobrepagoDist.nuevoSaldo.isLiquidado, isTrue);

      // =========================================================================
      // PASO 8: Liquidación Total, Custodias y Kardex Final
      // =========================================================================
      // 8.1 Verificar que el préstamo ahora figura formalmente como 'liquidado'
      final prestamoLiquidado = (await prestamoRepo.obtenerPorId(prestamoId))!;
      expect(prestamoLiquidado.estado, 'liquidado');
      expect(prestamoLiquidado.saldoActual.saldoCapital.isZero, isTrue);
      expect(prestamoLiquidado.saldoActual.saldoInteres.isZero, isTrue);

      // 8.2 Verificar que una vez liquidado, el sistema rechaza nuevos pagos o desembolsos
      expect(
        () => desembolsarAdicional.execute(
          prestamoId: prestamoId,
          monto: Money.fromBs(500),
        ),
        throwsA(isA<StateError>()),
      );
      expect(
        () => registrarPago.execute(
          prestamoId: prestamoId,
          montoPagado: Money.fromBs(100),
        ),
        throwsA(isA<StateError>()),
      );

      // 8.3 Devolución formal de las prendas físicas al cliente
      final fechaDevolucionPrendas = DateTime(2026, 2, 11, 15, 0).millisecondsSinceEpoch;
      await garantiaRepo.actualizarEstado(
        id: prenda1.id!,
        estado: EstadoGarantiaFisica.devuelta,
        fechaDevolucion: fechaDevolucionPrendas,
        notas: 'Devuelta al deudor tras liquidación total de la deuda',
      );
      await garantiaRepo.actualizarEstado(
        id: prenda2.id!,
        estado: EstadoGarantiaFisica.devuelta,
        fechaDevolucion: fechaDevolucionPrendas,
        notas: 'Laptop entregada en perfecto estado',
      );

      final prendasFinales = await garantiaRepo.obtenerPorPrestamo(prestamoId);
      expect(prendasFinales.every((p) => p.estado == EstadoGarantiaFisica.devuelta), isTrue);

      // 8.4 Generación y Validación de Auditoría del Kardex Contable en PDF
      final movimientosFinales = await prestamoRepo.obtenerMovimientos(prestamoId);
      expect(movimientosFinales.length, greaterThanOrEqualTo(6));

      final pdfKardexBytes = await PdfDocumentosService.generarEstadoCuentaPdf(
        prestamo: prestamoLiquidado,
        deudor: carlos,
        acreedor: perfilAcreedor,
        movimientos: movimientosFinales,
      );
      expect(pdfKardexBytes, isA<Uint8List>());
      expect(pdfKardexBytes.length, greaterThan(1000));

      // Verificación de balance contable estricto:
      // El último movimiento debe registrar saldo capital 0 y saldo interés 0
      final ultimoMov = movimientosFinales.last;
      expect(ultimoMov.saldoCapitalResultante.isZero, isTrue);
      expect(ultimoMov.saldoInteresResultante.isZero, isTrue);
    });
  });
}

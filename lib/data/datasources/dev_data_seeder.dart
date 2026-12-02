import 'package:flutter/foundation.dart';
import '../../core/di/service_locator.dart';
import '../../core/domain/money.dart';
import '../../domain/models/contacto.dart';
import '../../domain/models/garantia_fisica.dart';
import '../../domain/models/perfil_prestamista.dart';
import '../../domain/models/periodo_tasa.dart';
import '../../domain/models/tasa_interes.dart';
import '../../domain/models/tipo_modalidad_interes.dart';

/// Seeder de desarrollo para poblar la base de datos con un conjunto representativo
/// y consistente de clientes, préstamos, movimientos, garantes y garantías físicas.
///
/// Diseñado para pruebas en Flutter Web (Chrome), Emuladores o Escritorio sin
/// necesidad de cargar datos manualmente en cada inicio.
class DevDataSeeder {
  /// Puebla la base de datos.
  ///
  /// - [forzarReinicio]: Si es `true`, vacía primero las tablas operativas y
  ///   reconstruye el dataset de cero. Si es `false`, únicamente puebla si no
  ///   existen clientes registrados.
  static Future<void> poblar({bool forzarReinicio = false}) async {
    if (forzarReinicio) {
      debugPrint('[DevDataSeeder] Limpiando base de datos para reinicio de pruebas...');
      await limpiarBaseDatos();
    }

    final clientesExistentes = await ServiceLocator.clienteRepo.obtenerTodos();
    if (!forzarReinicio && clientesExistentes.isNotEmpty) {
      debugPrint('[DevDataSeeder] Base de datos ya cuenta con ${clientesExistentes.length} clientes. Omitiendo seeder.');
      return;
    }

    debugPrint('[DevDataSeeder] Iniciando carga de datos de prueba...');

    final ahora = DateTime.now();
    final ahoraMs = ahora.millisecondsSinceEpoch;

    // 1. Perfil del Prestamista
    final perfilActual = await ServiceLocator.perfilRepo.obtenerPerfil();
    if (perfilActual == null || perfilActual.nombreTitular.isEmpty) {
      await ServiceLocator.perfilRepo.guardarPerfil(
        PerfilPrestamista(
          id: 1,
          nombreTitular: 'Carlos Méndez',
          banco: 'Banco Unión',
          numeroCuenta: '100000458921',
          updatedAt: ahoraMs,
        ),
      );
    }

    // 2. Registro de Clientes representativos
    // Cliente 1: Al día, excelente historial
    final c1 = await ServiceLocator.registrarCliente.execute(
      nombre: 'Mario Roberto',
      apellido: 'Flores Paz',
      ci: '4829104-1A LP',
      telefonoPrincipal: '+59171234567',
      direccion: 'Av. Buenos Aires #1240, Zona Central, La Paz',
      contactosAdicionales: [
        Contacto(
          clienteId: 0,
          telefono: '+59178901234',
          etiqueta: 'Esposa',
          createdAt: ahoraMs,
          updatedAt: ahoraMs,
        ),
      ],
    );

    // Cliente 2: Atrasado (para verificar pestañas, contadores y devengamiento)
    final c2 = await ServiceLocator.registrarCliente.execute(
      nombre: 'Ana Patricia',
      apellido: 'Quispe Mamani',
      ci: '6194820 SC',
      telefonoPrincipal: '+59172345678',
      direccion: 'Calle Murillo #450, El Alto',
    );

    // Cliente 3: Préstamo quincenal con desembolso adicional y prenda vehicular
    final c3 = await ServiceLocator.registrarCliente.execute(
      nombre: 'Carlos Eduardo',
      apellido: 'Mendoza Vaca',
      ci: '5938102 CB',
      telefonoPrincipal: '+59173456789',
      direccion: 'Barrio Equipetrol, Calle 5, Santa Cruz',
    );

    // Cliente 4: Modalidad compuesta con garante social y prenda tecnológica
    final c4 = await ServiceLocator.registrarCliente.execute(
      nombre: 'Lucía Elena',
      apellido: 'Fernández Gómez',
      ci: '7284910 OR',
      telefonoPrincipal: '+59174567890',
      direccion: 'Zona Sud, Calle Ballivián, Oruro',
    );

    // Cliente 5: Prospecto limpio (sin préstamos activos)
    await ServiceLocator.registrarCliente.execute(
      nombre: 'Rodrigo',
      apellido: 'Salinas Morales',
      ci: '3849102 TJ',
      telefonoPrincipal: '+59175678901',
      direccion: 'Av. Las Américas #89, Tarija',
    );

    // 3. Creación de Préstamos y Movimientos Contables Coherentes

    // Préstamo 1: Mario Flores (Mensual, 2,500 Bs, Al día, amortización parcial)
    final fechaP1 = ahora.subtract(const Duration(days: 10)).millisecondsSinceEpoch;
    final p1 = await ServiceLocator.crearPrestamo.execute(
      clienteId: c1.id!,
      capitalInicial: Money.fromBs(2500),
      tasa: const TasaInteres(porcentaje: 20, periodo: PeriodoTasa.mensual),
      modalidad: TipoModalidadInteres.simple,
      prorratearInteres: true,
      fechaInicio: fechaP1,
      nota: 'Crédito comercial inicial',
    );

    // Registrar amortización a capital en Préstamo 1 (500 Bs hace 3 días)
    await ServiceLocator.registrarPago.execute(
      prestamoId: p1.id!,
      montoPagado: Money.fromBs(500),
      montoACapital: Money.fromBs(500),
      montoAInteres: Money.zero,
      detalle: 'Abono extraordinario a capital pactado',
      pagadorNombre: 'Mario Flores',
      fecha: ahora.subtract(const Duration(days: 3)).millisecondsSinceEpoch,
    );

    // Préstamo 2: Ana Quispe (Semanal, 1,200 Bs, con 3 semanas en el pasado => Atrasado)
    final fechaP2 = ahora.subtract(const Duration(days: 21)).millisecondsSinceEpoch;
    final corteP2 = ahora.subtract(const Duration(days: 14)).millisecondsSinceEpoch;
    await ServiceLocator.crearPrestamo.execute(
      clienteId: c2.id!,
      capitalInicial: Money.fromBs(1200),
      tasa: const TasaInteres(porcentaje: 10, periodo: PeriodoTasa.semanal),
      modalidad: TipoModalidadInteres.simple,
      fechaInicio: fechaP2,
      fechaPrimerCorte: corteP2,
      nota: 'Préstamo rápido mercadería feria',
    );

    // Préstamo 3: Carlos Mendoza (Quincenal, 4,000 Bs + ampliación de 1,000 Bs + garantía)
    final fechaP3 = ahora.subtract(const Duration(days: 6)).millisecondsSinceEpoch;
    final p3 = await ServiceLocator.crearPrestamo.execute(
      clienteId: c3.id!,
      capitalInicial: Money.fromBs(4000),
      tasa: const TasaInteres(porcentaje: 15, periodo: PeriodoTasa.quincenal),
      modalidad: TipoModalidadInteres.simple,
      prorratearInteres: true,
      fechaInicio: fechaP3,
      nota: 'Capital de trabajo taller mecánico',
    );

    // Desembolso adicional en Préstamo 3 (1,000 Bs hace 2 días)
    await ServiceLocator.desembolsarAdicional.execute(
      prestamoId: p3.id!,
      monto: Money.fromBs(1000),
      fecha: ahora.subtract(const Duration(days: 2)),
      nota: 'Ampliación de capital para repuestos',
    );

    // Garantía física en Préstamo 3
    await ServiceLocator.registrarGarantiaFisica.execute(
      prestamoId: p3.id!,
      tipo: TipoGarantiaFisica.vehiculo,
      descripcion: 'Motocicleta Honda Wave 110 Mod. 2022 Placa 4589-XYL',
      valorEstimado: Money.fromBs(8500),
      notas: 'En custodia en depósito, con llaves y documentación original',
    );

    // Préstamo 4: Lucía Fernández (Mensual, 3,000 Bs, Compuesto + Garante Social + Laptop)
    final fechaP4 = ahora.subtract(const Duration(days: 8)).millisecondsSinceEpoch;
    final p4 = await ServiceLocator.crearPrestamo.execute(
      clienteId: c4.id!,
      capitalInicial: Money.fromBs(3000),
      tasa: const TasaInteres(porcentaje: 10, periodo: PeriodoTasa.mensual),
      modalidad: TipoModalidadInteres.compuesto,
      prorratearInteres: false,
      fechaInicio: fechaP4,
      nota: 'Equipamiento consultorio dental',
    );

    // Garante social en Préstamo 4 (Mario Flores respalda a Lucía)
    await ServiceLocator.asociarGarante.execute(
      prestamoId: p4.id!,
      garanteClienteId: c1.id!,
      relacion: 'Hermano / Familiar directo',
    );

    // Garantía física en Préstamo 4
    await ServiceLocator.registrarGarantiaFisica.execute(
      prestamoId: p4.id!,
      tipo: TipoGarantiaFisica.electrodomestico,
      descripcion: 'Laptop Lenovo ThinkPad T14 Gen 2 Core i7 16GB RAM',
      valorEstimado: Money.fromBs(4500),
      notas: 'Equipo en perfecto estado con cargador original',
    );

    // 4. Sincronización automática de devengamientos vencidos (Mora / Intereses)
    await ServiceLocator.verificarYDevengarAutomatico.execute();

    debugPrint('[DevDataSeeder] Carga de datos de prueba completada exitosamente.');
  }

  /// Limpia todas las tablas operativas de la base de datos de manera transaccional.
  static Future<void> limpiarBaseDatos() async {
    final db = ServiceLocator.db;
    await db.transaction((txn) async {
      await txn.delete('fichas_cobro');
      await txn.delete('tramos_interes');
      await txn.delete('movimientos');
      await txn.delete('garantias_prendarias');
      await txn.delete('garantes');
      await txn.delete('prestamos');
      await txn.delete('contactos');
      await txn.delete('clientes');
    });
  }
}

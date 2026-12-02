import 'package:sqflite/sqflite.dart';
import '../../application/use_cases/caja/obtener_flujo_caja_use_case.dart';
import '../../application/use_cases/clientes/actualizar_cliente_use_case.dart';
import '../../application/use_cases/clientes/buscar_clientes_use_case.dart';
import '../../application/use_cases/clientes/eliminar_cliente_use_case.dart';
import '../../application/use_cases/clientes/importar_clientes_use_case.dart';
import '../../application/use_cases/clientes/registrar_cliente_use_case.dart';
import '../../application/use_cases/cobro/anular_ficha_cobro_use_case.dart';
import '../../application/use_cases/cobro/confirmar_ficha_cobro_use_case.dart';
import '../../application/use_cases/cobro/generar_ficha_cobro_use_case.dart';
import '../../application/use_cases/garantes/asociar_garante_use_case.dart';
import '../../application/use_cases/garantes/desvincular_garante_use_case.dart';
import '../../application/use_cases/garantias/gestionar_garantia_fisica_use_case.dart';
import '../../application/use_cases/garantias/registrar_garantia_fisica_use_case.dart';
import '../../application/use_cases/pagos/registrar_pago_use_case.dart';
import '../../application/use_cases/prestamos/ajustar_balance_use_case.dart';
import '../../application/use_cases/prestamos/anular_desembolso_adicional_use_case.dart';
import '../../application/use_cases/prestamos/cortar_interes_a_hoy_use_case.dart';
import '../../application/use_cases/prestamos/crear_prestamo_use_case.dart';
import '../../application/use_cases/prestamos/desembolsar_adicional_use_case.dart';
import '../../application/use_cases/prestamos/devengar_intereses_use_case.dart';
import '../../application/use_cases/prestamos/renegociar_prestamo_use_case.dart';
import '../../application/use_cases/prestamos/verificar_y_devengar_automatico_use_case.dart';
import '../../data/datasources/app_database.dart';
import '../../data/repositories/sqlite_cliente_repository.dart';
import '../../data/repositories/sqlite_configuracion_repository.dart';
import '../../data/repositories/sqlite_ficha_cobro_repository.dart';
import '../../data/repositories/sqlite_garante_repository.dart';
import '../../data/repositories/sqlite_garantia_fisica_repository.dart';
import '../../data/repositories/sqlite_perfil_repository.dart';
import '../../data/repositories/sqlite_prestamo_repository.dart';
import '../../domain/repositories/cliente_repository.dart';
import '../../domain/repositories/configuracion_repository.dart';
import '../../domain/repositories/ficha_cobro_repository.dart';
import '../../domain/repositories/garante_repository.dart';
import '../../domain/repositories/garantia_fisica_repository.dart';
import '../../domain/repositories/perfil_repository.dart';
import '../../domain/repositories/prestamo_repository.dart';

/// Contenedor de dependencias centralizado y desacoplado (Service Locator).
class ServiceLocator {
  static late final Database db;

  // Repositorios
  static late final IClienteRepository clienteRepo;
  static late final IPrestamoRepository prestamoRepo;
  static late final IFichaCobroRepository fichaCobroRepo;
  static late final IGaranteRepository garanteRepo;
  static late final IGarantiaFisicaRepository garantiaFisicaRepo;
  static late final PerfilRepository perfilRepo;
  static late final IConfiguracionRepository configuracionRepo;

  // Casos de Uso
  static late final RegistrarClienteUseCase registrarCliente;
  static late final ActualizarClienteUseCase actualizarCliente;
  static late final EliminarClienteUseCase eliminarCliente;
  static late final BuscarClientesUseCase buscarClientes;
  static late final ImportarClientesUseCase importarClientes;
  static late final CrearPrestamoUseCase crearPrestamo;
  static late final DesembolsarAdicionalUseCase desembolsarAdicional;
  static late final DevengarInteresesUseCase devengarIntereses;
  static late final VerificarYDevengarAutomaticoUseCase verificarYDevengarAutomatico;
  static late final RegistrarPagoUseCase registrarPago;
  static late final GenerarFichaCobroUseCase generarFichaCobro;
  static late final ConfirmarFichaCobroUseCase confirmarFichaCobro;
  static late final AnularFichaCobroUseCase anularFichaCobro;
  static late final AnularDesembolsoAdicionalUseCase anularDesembolsoAdicional;
  static late final CortarInteresAHoyUseCase cortarInteresAHoy;
  static late final RenegociarPrestamoUseCase renegociarPrestamo;
  static late final AjustarBalanceUseCase ajustarBalance;
  static late final AsociarGaranteUseCase asociarGarante;
  static late final DesvincularGaranteUseCase desvincularGarante;
  static late final RegistrarGarantiaFisicaUseCase registrarGarantiaFisica;
  static late final GestionarGarantiaFisicaUseCase gestionarGarantiaFisica;
  static late final ObtenerFlujoCajaUseCase obtenerFlujoCaja;

  /// Inicializa la base de datos y todas las capas de aplicación.
  static Future<void> initialize() async {
    db = await AppDatabase.instance;

    clienteRepo = SqliteClienteRepository(db);
    prestamoRepo = SqlitePrestamoRepository(db);
    fichaCobroRepo = SqliteFichaCobroRepository(db);
    garanteRepo = SqliteGaranteRepository(db);
    garantiaFisicaRepo = SqliteGarantiaFisicaRepository(db);
    perfilRepo = SqlitePerfilRepository(db);
    configuracionRepo = SqliteConfiguracionRepository(db);

    registrarCliente = RegistrarClienteUseCase(clienteRepo);
    actualizarCliente = ActualizarClienteUseCase(clienteRepo);
    eliminarCliente = EliminarClienteUseCase(
      clienteRepository: clienteRepo,
      prestamoRepository: prestamoRepo,
      garanteRepository: garanteRepo,
    );
    buscarClientes = BuscarClientesUseCase(clienteRepo);
    importarClientes = ImportarClientesUseCase(clienteRepo);
    devengarIntereses = DevengarInteresesUseCase(
      prestamoRepository: prestamoRepo,
    );
    verificarYDevengarAutomatico = VerificarYDevengarAutomaticoUseCase(
      prestamoRepository: prestamoRepo,
      devengarInteresesUseCase: devengarIntereses,
    );
    crearPrestamo = CrearPrestamoUseCase(
      prestamoRepository: prestamoRepo,
      clienteRepository: clienteRepo,
      garanteRepository: garanteRepo,
      garantiaFisicaRepository: garantiaFisicaRepo,
      verificarYDevengarAutomaticoUseCase: verificarYDevengarAutomatico,
    );
    desembolsarAdicional = DesembolsarAdicionalUseCase(prestamoRepo);
    registrarPago = RegistrarPagoUseCase(
      prestamoRepository: prestamoRepo,
    );
    generarFichaCobro = GenerarFichaCobroUseCase(
      prestamoRepository: prestamoRepo,
      clienteRepository: clienteRepo,
      fichaCobroRepository: fichaCobroRepo,
    );
    confirmarFichaCobro = ConfirmarFichaCobroUseCase(
      fichaCobroRepository: fichaCobroRepo,
      registrarPagoUseCase: registrarPago,
    );
    anularFichaCobro = AnularFichaCobroUseCase(fichaCobroRepo);
    anularDesembolsoAdicional = AnularDesembolsoAdicionalUseCase(prestamoRepo);
    cortarInteresAHoy = CortarInteresAHoyUseCase(
      prestamoRepository: prestamoRepo,
      devengarInteresesUseCase: devengarIntereses,
    );
    renegociarPrestamo = RenegociarPrestamoUseCase(
      prestamoRepository: prestamoRepo,
    );
    ajustarBalance = AjustarBalanceUseCase(prestamoRepo);
    asociarGarante = AsociarGaranteUseCase(
      garanteRepository: garanteRepo,
      prestamoRepository: prestamoRepo,
      clienteRepository: clienteRepo,
    );
    desvincularGarante = DesvincularGaranteUseCase(
      garanteRepository: garanteRepo,
    );
    registrarGarantiaFisica = RegistrarGarantiaFisicaUseCase(
      garantiaRepo: garantiaFisicaRepo,
      prestamoRepo: prestamoRepo,
    );
    gestionarGarantiaFisica = GestionarGarantiaFisicaUseCase(
      garantiaRepo: garantiaFisicaRepo,
    );
    obtenerFlujoCaja = ObtenerFlujoCajaUseCase(prestamoRepo);
  }
}

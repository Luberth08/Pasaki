import '../../../core/domain/money.dart';
import '../../../domain/models/prestamo.dart';
import '../../../domain/models/saldo_cuenta.dart';
import '../../../domain/models/tasa_interes.dart';
import '../../../domain/models/tipo_modalidad_interes.dart';
import '../../../domain/repositories/cliente_repository.dart';
import '../../../domain/repositories/garante_repository.dart';
import '../../../domain/repositories/garantia_fisica_repository.dart';
import '../../../domain/repositories/prestamo_repository.dart';
import '../../../domain/models/garantia_fisica.dart';
import 'verificar_y_devengar_automatico_use_case.dart';

class GarantiaFisicaInicialInput {
  final TipoGarantiaFisica tipo;
  final String descripcion;
  final Money? valorEstimado;
  final DateTime? fechaRecepcion;
  final String? notas;

  const GarantiaFisicaInicialInput({
    required this.tipo,
    required this.descripcion,
    this.valorEstimado,
    this.fechaRecepcion,
    this.notas,
  });
}

/// Caso de Uso: Registrar y desembolsar un nuevo préstamo (CU-04 / RF-07, RF-08, RF-10, RF-11).
class CrearPrestamoUseCase {
  final IPrestamoRepository prestamoRepository;
  final IClienteRepository clienteRepository;
  final IGaranteRepository? garanteRepository;
  final IGarantiaFisicaRepository? garantiaFisicaRepository;
  final VerificarYDevengarAutomaticoUseCase? verificarYDevengarAutomaticoUseCase;

  const CrearPrestamoUseCase({
    required this.prestamoRepository,
    required this.clienteRepository,
    this.garanteRepository,
    this.garantiaFisicaRepository,
    this.verificarYDevengarAutomaticoUseCase,
  });

  Future<Prestamo> execute({
    required int clienteId,
    required Money capitalInicial,
    TasaInteres tasa = TasaInteres.estandarDefecto,
    TipoModalidadInteres modalidad = TipoModalidadInteres.simple,
    bool prorratearInteres = false,
    int? fechaInicio,
    int? fechaPrimerCorte,
    String? nota,
    int? garanteClienteId,
    String? relacionGarante,
    List<GarantiaFisicaInicialInput>? garantiasFisicasIniciales,
  }) async {
    // 1. Validar existencia del cliente
    final cliente = await clienteRepository.obtenerPorId(clienteId);
    if (cliente == null) {
      throw StateError('El cliente especificado no existe.');
    }

    // 2. Validar que no esté en Lista Negra (RF-04)
    if (cliente.esListaNegra) {
      throw StateError(
        'El cliente "${cliente.nombreVisual}" se encuentra en Lista Negra. No se permiten nuevos préstamos.',
      );
    }

    // 3. Validar monto de capital
    if (!capitalInicial.isPositive) {
      throw ArgumentError('El monto de capital inicial debe ser mayor a cero.');
    }
    if (capitalInicial.cents > 1000000000) {
      throw ArgumentError('El capital inicial no puede superar los Bs 10,000,000.00.');
    }

    // 4. Validar tasa de interés
    if (tasa.porcentaje < 0 || tasa.porcentaje > 500) {
      throw ArgumentError('La tasa de interés debe estar entre 0% y 500%.');
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final fechaOperacion = fechaInicio ?? now;

    // 5. Construir la entidad con saldos iniciales separados (RF-11)
    final nuevoPrestamo = Prestamo(
      clienteId: clienteId,
      capitalInicial: capitalInicial,
      tasa: tasa,
      modalidad: modalidad,
      prorratearInteres: prorratearInteres,
      saldoActual: SaldoCuenta(
        saldoCapital: capitalInicial,
        saldoInteres: Money.zero,
      ),
      fechaInicio: fechaOperacion,
      fechaPrimerCorte: fechaPrimerCorte,
      createdAt: now,
      updatedAt: now,
    );

    final detalleDesembolso = (nota != null && nota.trim().isNotEmpty)
        ? 'Desembolso inicial: ${nota.trim()}'
        : 'Desembolso de capital inicial';

    // 6. Persistir atómicamente con el movimiento de desembolso
    final prestamoCreado = await prestamoRepository.crearConDesembolso(
      nuevoPrestamo,
      detalleDesembolso: detalleDesembolso,
    );

    // 6.1 Si se especificó garante, asociarlo a la operación
    if (garanteClienteId != null) {
      if (garanteClienteId == clienteId) {
        throw ArgumentError('El cliente deudor no puede ser su propio garante.');
      }
      if (garanteRepository != null) {
        await garanteRepository!.asociarGarante(
          prestamoId: prestamoCreado.id!,
          deudorId: clienteId,
          garanteClienteId: garanteClienteId,
          relacion: relacionGarante,
        );
      }
    }

    // 6.2 Si se especificaron garantías físicas iniciales, registrarlas
    if (garantiasFisicasIniciales != null && garantiasFisicasIniciales.isNotEmpty) {
      if (garantiaFisicaRepository != null) {
        for (final item in garantiasFisicasIniciales) {
          if (item.descripcion.trim().isNotEmpty) {
            await garantiaFisicaRepository!.registrarGarantia(
              GarantiaFisica(
                prestamoId: prestamoCreado.id!,
                tipo: item.tipo,
                descripcion: item.descripcion.trim(),
                valorEstimado: item.valorEstimado,
                estado: EstadoGarantiaFisica.enCustodia,
                fechaRecepcion: item.fechaRecepcion?.millisecondsSinceEpoch ?? fechaInicio ?? now,
                notas: item.notas,
                createdAt: now,
                updatedAt: now,
              ),
            );
          }
        }
      }
    }

    // 7. Si hubo cortes que cayeron en el pasado respecto a now, liquidar retroactivamente
    if (verificarYDevengarAutomaticoUseCase != null) {
      await verificarYDevengarAutomaticoUseCase!.execute(
        fechaReferencia: DateTime.fromMillisecondsSinceEpoch(now),
        prestamoId: prestamoCreado.id,
      );
      final prestamoActualizado = await prestamoRepository.obtenerPorId(prestamoCreado.id!);
      if (prestamoActualizado != null) {
        return prestamoActualizado;
      }
    }

    return prestamoCreado;
  }
}

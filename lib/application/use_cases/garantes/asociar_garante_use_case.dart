import '../../../domain/models/garante.dart';
import '../../../domain/repositories/cliente_repository.dart';
import '../../../domain/repositories/garante_repository.dart';
import '../../../domain/repositories/prestamo_repository.dart';

/// Caso de Uso: Asociar un garante a un préstamo específico (Garantía Social / Aval).
class AsociarGaranteUseCase {
  final IGaranteRepository garanteRepository;
  final IPrestamoRepository prestamoRepository;
  final IClienteRepository clienteRepository;

  const AsociarGaranteUseCase({
    required this.garanteRepository,
    required this.prestamoRepository,
    required this.clienteRepository,
  });

  Future<Garante> execute({
    required int prestamoId,
    required int garanteClienteId,
    String? relacion,
  }) async {
    final prestamo = await prestamoRepository.obtenerPorId(prestamoId);
    if (prestamo == null) {
      throw StateError('El préstamo con ID $prestamoId no existe.');
    }

    if (prestamo.clienteId == garanteClienteId) {
      throw ArgumentError('El cliente deudor no puede ser su propio garante.');
    }

    final garanteCliente = await clienteRepository.obtenerPorId(garanteClienteId);
    if (garanteCliente == null) {
      throw StateError('El cliente seleccionado como garante no existe.');
    }

    // Validar que no esté ya asociado como garante a este mismo préstamo
    final garantesActuales = await garanteRepository.obtenerGarantesPorPrestamo(prestamoId);
    final yaEsGarante = garantesActuales.any((g) => g.garante.garanteClienteId == garanteClienteId);
    if (yaEsGarante) {
      throw StateError('${garanteCliente.nombreCompleto} ya está registrado como garante en este préstamo.');
    }

    return await garanteRepository.asociarGarante(
      prestamoId: prestamoId,
      deudorId: prestamo.clienteId,
      garanteClienteId: garanteClienteId,
      relacion: relacion,
    );
  }
}

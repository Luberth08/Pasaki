import '../../../domain/repositories/garante_repository.dart';

/// Caso de Uso: Desvincular un garante de un préstamo.
class DesvincularGaranteUseCase {
  final IGaranteRepository garanteRepository;

  const DesvincularGaranteUseCase({
    required this.garanteRepository,
  });

  Future<void> execute(int garanteId) async {
    await garanteRepository.eliminarGarante(garanteId);
  }
}


import '../../../domain/repositories/prestamo_repository.dart';

/// Caso de Uso: Anula un desembolso adicional si y solo si es el último movimiento del préstamo.
class AnularDesembolsoAdicionalUseCase {
  final IPrestamoRepository prestamoRepository;

  const AnularDesembolsoAdicionalUseCase(this.prestamoRepository);

  Future<void> execute({
    required int prestamoId,
    required int movimientoId,
  }) async {
    await prestamoRepository.anularDesembolsoAdicional(
      prestamoId: prestamoId,
      movimientoId: movimientoId,
    );
  }
}

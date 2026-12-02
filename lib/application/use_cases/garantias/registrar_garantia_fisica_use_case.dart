import '../../../core/domain/money.dart';
import '../../../domain/models/garantia_fisica.dart';
import '../../../domain/repositories/garantia_fisica_repository.dart';
import '../../../domain/repositories/prestamo_repository.dart';

class RegistrarGarantiaFisicaUseCase {
  final IGarantiaFisicaRepository garantiaRepo;
  final IPrestamoRepository prestamoRepo;

  const RegistrarGarantiaFisicaUseCase({
    required this.garantiaRepo,
    required this.prestamoRepo,
  });

  Future<GarantiaFisica> execute({
    required int prestamoId,
    required TipoGarantiaFisica tipo,
    required String descripcion,
    Money? valorEstimado,
    int? fechaRecepcion,
    String? notas,
  }) async {
    final descTrim = descripcion.trim();
    if (descTrim.isEmpty) {
      throw ArgumentError('La descripción de la prenda o garantía física es obligatoria.');
    }

    final prestamo = await prestamoRepo.obtenerPorId(prestamoId);
    if (prestamo == null) {
      throw ArgumentError('El préstamo especificado (ID $prestamoId) no existe.');
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final garantia = GarantiaFisica(
      prestamoId: prestamoId,
      tipo: tipo,
      descripcion: descTrim,
      valorEstimado: valorEstimado,
      estado: EstadoGarantiaFisica.enCustodia,
      fechaRecepcion: fechaRecepcion ?? now,
      notas: notas?.trim().isNotEmpty == true ? notas!.trim() : null,
      createdAt: now,
      updatedAt: now,
    );

    return await garantiaRepo.registrarGarantia(garantia);
  }
}

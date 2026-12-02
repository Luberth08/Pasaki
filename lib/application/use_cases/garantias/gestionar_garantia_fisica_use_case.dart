import '../../../domain/models/garantia_fisica.dart';
import '../../../domain/repositories/garantia_fisica_repository.dart';

class GestionarGarantiaFisicaUseCase {
  final IGarantiaFisicaRepository garantiaRepo;

  const GestionarGarantiaFisicaUseCase({
    required this.garantiaRepo,
  });

  /// Marca una garantía como devuelta al deudor.
  Future<void> devolverGarantia({
    required int id,
    int? fechaDevolucion,
    String? notasEntrega,
  }) async {
    final garantia = await garantiaRepo.obtenerPorId(id);
    if (garantia == null) {
      throw ArgumentError('La garantía física con ID $id no existe.');
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final notasFinales = notasEntrega?.trim().isNotEmpty == true
        ? (garantia.notas != null ? '${garantia.notas} | Devolución: ${notasEntrega!.trim()}' : 'Devolución: ${notasEntrega!.trim()}')
        : garantia.notas;

    await garantiaRepo.actualizarEstado(
      id: id,
      estado: EstadoGarantiaFisica.devuelta,
      fechaDevolucion: fechaDevolucion ?? now,
      notas: notasFinales,
    );
  }

  /// Marca una garantía como ejecutada (retenida definitivamente por impago).
  Future<void> ejecutarGarantia({
    required int id,
    String? motivo,
  }) async {
    final garantia = await garantiaRepo.obtenerPorId(id);
    if (garantia == null) {
      throw ArgumentError('La garantía física con ID $id no existe.');
    }

    final notasFinales = motivo?.trim().isNotEmpty == true
        ? (garantia.notas != null ? '${garantia.notas} | Ejecución: ${motivo!.trim()}' : 'Ejecución: ${motivo!.trim()}')
        : garantia.notas;

    await garantiaRepo.actualizarEstado(
      id: id,
      estado: EstadoGarantiaFisica.ejecutada,
      notas: notasFinales,
    );
  }

  /// Reactiva una garantía de vuelta a custodia.
  Future<void> reactivarCustodia({
    required int id,
  }) async {
    final garantia = await garantiaRepo.obtenerPorId(id);
    if (garantia == null) {
      throw ArgumentError('La garantía física con ID $id no existe.');
    }

    await garantiaRepo.actualizarEstado(
      id: id,
      estado: EstadoGarantiaFisica.enCustodia,
      fechaDevolucion: null,
    );
  }

  /// Elimina una garantía física del registro.
  Future<void> eliminarGarantia(int id) async {
    await garantiaRepo.eliminarGarantia(id);
  }
}

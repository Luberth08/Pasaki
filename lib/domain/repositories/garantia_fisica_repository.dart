import '../models/garantia_fisica.dart';

abstract class IGarantiaFisicaRepository {
  /// Registra una nueva garantía física para un préstamo.
  Future<GarantiaFisica> registrarGarantia(GarantiaFisica garantia);

  /// Obtiene todas las garantías físicas asociadas a un préstamo.
  Future<List<GarantiaFisica>> obtenerPorPrestamo(int prestamoId);

  /// Obtiene una garantía física por su ID.
  Future<GarantiaFisica?> obtenerPorId(int id);

  /// Actualiza el estado de una garantía (ej. de enCustodia a devuelta o ejecutada).
  Future<void> actualizarEstado({
    required int id,
    required EstadoGarantiaFisica estado,
    int? fechaDevolucion,
    String? notas,
  });

  /// Elimina una garantía física.
  Future<void> eliminarGarantia(int id);
}

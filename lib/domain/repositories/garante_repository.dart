import '../models/garante.dart';
import '../models/prestamo.dart';

abstract class IGaranteRepository {
  /// Asocia un garante a un préstamo
  Future<Garante> asociarGarante({
    required int prestamoId,
    required int deudorId,
    required int garanteClienteId,
    String? relacion,
  });

  /// Obtiene los garantes asociados a un préstamo junto con la información del cliente garante
  Future<List<GaranteConCliente>> obtenerGarantesPorPrestamo(int prestamoId);

  /// Obtiene todos los préstamos respaldados/garantizados por un cliente
  Future<List<Prestamo>> obtenerPrestamosGarantizadosPorCliente(int clienteId);

  /// Elimina una vinculación de garante
  Future<void> eliminarGarante(int id);
}

import '../../../domain/repositories/cliente_repository.dart';
import '../../../domain/repositories/garante_repository.dart';
import '../../../domain/repositories/prestamo_repository.dart';

/// Caso de Uso: Eliminar cliente físicamente solo si no tiene préstamos ni garantías vinculadas (CU-01 / Integridad Contable).
class EliminarClienteUseCase {
  final IClienteRepository clienteRepository;
  final IPrestamoRepository prestamoRepository;
  final IGaranteRepository? garanteRepository;

  const EliminarClienteUseCase({
    required this.clienteRepository,
    required this.prestamoRepository,
    this.garanteRepository,
  });

  Future<void> execute(int clienteId) async {
    // 1. Verificar si tiene préstamos asociados en el historial contable
    final prestamos = await prestamoRepository.obtenerPorCliente(clienteId);
    if (prestamos.isNotEmpty) {
      throw StateError(
        'No es posible eliminar el cliente porque tiene préstamos registrados en su historial.',
      );
    }

    // 2. Verificar si figura como garante en préstamos activos o registrados
    if (garanteRepository != null) {
      final prestamosGarantizados = await garanteRepository!.obtenerPrestamosGarantizadosPorCliente(clienteId);
      if (prestamosGarantizados.isNotEmpty) {
        throw StateError(
          'No es posible eliminar el cliente porque figura como garante en préstamos registrados.',
        );
      }
    }

    // 3. Borrado físico (los contactos se eliminan en cascada por ON DELETE CASCADE en SQLite)
    await clienteRepository.eliminar(clienteId);
  }
}

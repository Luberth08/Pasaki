import '../../../domain/models/movimiento_caja.dart';
import '../../../domain/repositories/prestamo_repository.dart';

/// Caso de Uso: Obtiene los movimientos de flujo de caja real (pagos y desembolsos)
/// dentro de un rango opcional de fechas.
class ObtenerFlujoCajaUseCase {
  final IPrestamoRepository prestamoRepository;

  const ObtenerFlujoCajaUseCase(this.prestamoRepository);

  Future<List<MovimientoCaja>> execute({DateTime? desde, DateTime? hasta}) async {
    return await prestamoRepository.obtenerFlujoCaja(desde: desde, hasta: hasta);
  }
}


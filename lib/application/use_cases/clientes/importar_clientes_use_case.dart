import '../../../core/services/excel_cliente_service.dart';
import '../../../domain/models/cliente.dart';
import '../../../domain/repositories/cliente_repository.dart';

class ResultadoImportacionLote {
  final int totalImportados;
  final int totalOmitidosDuplicados;
  final int totalOmitidosErrores;

  const ResultadoImportacionLote({
    required this.totalImportados,
    required this.totalOmitidosDuplicados,
    required this.totalOmitidosErrores,
  });
}

/// Caso de Uso: Importar un conjunto de clientes previamente validados (RF-01 / Lote).
class ImportarClientesUseCase {
  final IClienteRepository clienteRepository;

  const ImportarClientesUseCase(this.clienteRepository);

  Future<ResultadoImportacionLote> execute(ResultadoAnalisisImportacion analisis) async {
    if (!analisis.puedeImportar) {
      return ResultadoImportacionLote(
        totalImportados: 0,
        totalOmitidosDuplicados: analisis.filasDuplicadas.length,
        totalOmitidosErrores: analisis.filasConError.length,
      );
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final clientesACrear = analisis.filasValidas.map((f) {
      return Cliente(
        nombre: f.nombre.trim(),
        apellido: f.apellido?.trim().isNotEmpty == true ? f.apellido!.trim() : null,
        alias: f.alias?.trim().isNotEmpty == true ? f.alias!.trim() : null,
        ci: f.ci?.trim().isNotEmpty == true ? f.ci!.trim() : null,
        telefonoPrincipal: f.telefonoPrincipal.trim(),
        direccion: f.direccion?.trim().isNotEmpty == true ? f.direccion!.trim() : null,
        createdAt: now,
        updatedAt: now,
      );
    }).toList();

    final count = await clienteRepository.crearLote(clientesACrear);

    return ResultadoImportacionLote(
      totalImportados: count,
      totalOmitidosDuplicados: analisis.filasDuplicadas.length,
      totalOmitidosErrores: analisis.filasConError.length,
    );
  }
}


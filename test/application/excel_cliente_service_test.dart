import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:pasaki/core/services/excel_cliente_service.dart';

void main() {
  group('ExcelClienteService - Importación y Análisis', () {
    test('Parsea CSV correctamente con cabeceras y separador por comas', () async {
      const csv = '''Nombre,Apellido,Alias,CI,Telefono,Direccion
Juan,Perez,Don Juan,1234567 LP,59171234567,Calle 1
Maria,Gomez,,7654321 SC,72345678,Calle 2
''';
      final bytes = utf8.encode(csv);
      final resultado = await ExcelClienteService.analizarArchivo(
        nombreArchivo: 'clientes.csv',
        bytes: bytes,
      );

      expect(resultado.totalFilasLeidas, equals(2));
      expect(resultado.filasValidas.length, equals(2));
      expect(resultado.filasConError.length, equals(0));
      expect(resultado.filasValidas[0].nombre, equals('Juan'));
      expect(resultado.filasValidas[0].apellido, equals('Perez'));
      expect(resultado.filasValidas[0].alias, equals('Don Juan'));
      expect(resultado.filasValidas[0].ci, equals('1234567 LP'));
      expect(resultado.filasValidas[0].telefonoPrincipal, equals('59171234567'));
      expect(resultado.filasValidas[0].direccion, equals('Calle 1'));
    });

    test('Parsea CSV con punto y coma (formato Excel Latinoamérica)', () async {
      const csv = '''Nombre;Apellido;Alias;CI;Telefono;Direccion
Pedro;Alvarez;Pepe;4567890;59173456789;Av Central
''';
      final bytes = utf8.encode(csv);
      final resultado = await ExcelClienteService.analizarArchivo(
        nombreArchivo: 'clientes_es.csv',
        bytes: bytes,
      );

      expect(resultado.totalFilasLeidas, equals(1));
      expect(resultado.filasValidas.length, equals(1));
      expect(resultado.filasValidas[0].nombre, equals('Pedro'));
      expect(resultado.filasValidas[0].telefonoPrincipal, equals('59173456789'));
    });

    test('Detecta errores de validación por fila en campos obligatorios o excedidos', () async {
      const csv = '''Nombre,Apellido,Alias,CI,Telefono,Direccion
,Perez,,1234567,71234567,Dir 1
Valido,Cliente,,1234568,123,Dir 2
Largo,Nombre,,123456789012345,71234569,Dir 3
ConDecimal,Cliente,,1234567,55819.72,Dir 4
ConMas,Cliente,,1234567,+59171234567,Dir 5
''';
      final bytes = utf8.encode(csv);
      final resultado = await ExcelClienteService.analizarArchivo(
        nombreArchivo: 'errores.csv',
        bytes: bytes,
      );

      expect(resultado.filasConError.length, equals(5));
      expect(resultado.filasConError[0].errores, contains('El nombre es obligatorio'));
      expect(resultado.filasConError[1].errores, contains('El teléfono debe tener al menos 7 dígitos'));
      expect(resultado.filasConError[2].errores, contains('La cédula supera los 14 caracteres (máx 14)'));
      expect(resultado.filasConError[3].errores, contains('El teléfono no debe contener decimales ni puntos'));
      expect(resultado.filasConError[4].errores, contains('El teléfono no debe contener el signo "+" (solo números)'));
    });

    test('Detecta clientes duplicados contra la base de datos y contra el mismo archivo solo por Nombre + Teléfono (sin importar apellido)', () async {
      const csv = '''Nombre,Apellido,Alias,CI,Telefono,Direccion
Mario,Perez,,1111111,59171234567,Dir 1
DiferentePersona,Flores,,2222222,59171234567,Dir 2
Mario,Gomez,Apodo,3333333,59171234567,Dir 3
''';
      final bytes = utf8.encode(csv);
      final claveMarioDb = ExcelClienteService.generarClaveCliente(
        nombre: 'Mario',
        telefono: '59171234567',
      );

      final resultado = await ExcelClienteService.analizarArchivo(
        nombreArchivo: 'duplicados.csv',
        bytes: bytes,
        clientesExistentesClaves: {claveMarioDb},
      );

      // Fila 1: Mario Perez (59171234567) -> Mismo nombre "Mario" y teléfono que en DB -> Duplicado
      // Fila 2: DiferentePersona Flores (59171234567) -> Distinto nombre con mismo teléfono -> Válido
      // Fila 3: Mario Gomez (59171234567) -> Mismo nombre "Mario" y teléfono que fila 1 -> Duplicado interno
      expect(resultado.filasValidas.length, equals(1));
      expect(resultado.filasValidas.first.nombre, equals('DiferentePersona'));
      expect(resultado.filasDuplicadas.length, equals(2));
      expect(resultado.filasDuplicadas[0].nombre, equals('Mario'));
      expect(resultado.filasDuplicadas[1].nombre, equals('Mario'));
    });

    test('Genera y re-lee la plantilla XLSX generada internamente', () async {
      final xlsxBytes = ExcelClienteService.generarPlantillaXlsx();
      expect(xlsxBytes.isNotEmpty, isTrue);

      final resultado = await ExcelClienteService.analizarArchivo(
        nombreArchivo: 'plantilla.xlsx',
        bytes: xlsxBytes,
      );

      expect(resultado.totalFilasLeidas, equals(3));
      expect(resultado.filasValidas.length, equals(3));
      expect(resultado.filasValidas[0].nombre, equals('Mario Roberto'));
      expect(resultado.filasValidas[1].nombre, equals('Ana Patricia'));
      expect(resultado.filasValidas[2].nombre, equals('Carlos Eduardo'));
    });

    test('Documento con solo una fila y múltiples filas vacías cuenta solo la fila real', () async {
      const csv = '''Nombre,Apellido,Alias,CI,Telefono,Direccion
Juan,Perez,,1234567,59171234567,Dir 1
,,,,,
,,,,,
,,,,,
''';
      final bytes = utf8.encode(csv);
      final resultado = await ExcelClienteService.analizarArchivo(
        nombreArchivo: 'una_fila.csv',
        bytes: bytes,
      );

      expect(resultado.totalFilasLeidas, equals(1));
      expect(resultado.filasValidas.length, equals(1));
      expect(resultado.filasConError.length, equals(0));
    });

    test('Rechaza defensivamente archivos con extensiones no soportadas o binarios sin generar filas falsas', () async {
      final resultadoExt = await ExcelClienteService.analizarArchivo(
        nombreArchivo: 'foto.png',
        bytes: Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x00, 0x00]),
      );
      expect(resultadoExt.totalFilasLeidas, equals(0));
      expect(resultadoExt.filasConError, isEmpty);
      expect(resultadoExt.errorArchivo, contains('Formato no compatible'));

      final resultadoBinario = await ExcelClienteService.analizarArchivo(
        nombreArchivo: 'archivo_falso.csv',
        bytes: Uint8List.fromList([0x89, 0x50, 0x00, 0x00, 0x01, 0x02]),
      );
      expect(resultadoBinario.totalFilasLeidas, equals(0));
      expect(resultadoBinario.filasConError, isEmpty);
      expect(resultadoBinario.errorArchivo, isNotNull);
    });

    test('Archivo vacío o solo con encabezados reporta errorArchivo sin crear filas artificiales', () async {
      final resVacio = await ExcelClienteService.analizarArchivo(
        nombreArchivo: 'vacio.csv',
        bytes: Uint8List.fromList([]),
      );
      expect(resVacio.totalFilasLeidas, equals(0));
      expect(resVacio.filasValidas, isEmpty);
      expect(resVacio.filasConError, isEmpty);
      expect(resVacio.errorArchivo, contains('vacío'));

      const csvSoloCabecera = 'Nombre,Apellido,Alias,CI,Telefono,Direccion\n';
      final resSoloCabecera = await ExcelClienteService.analizarArchivo(
        nombreArchivo: 'solo_cabecera.csv',
        bytes: utf8.encode(csvSoloCabecera),
      );
      expect(resSoloCabecera.totalFilasLeidas, equals(0));
      expect(resSoloCabecera.filasValidas, isEmpty);
      expect(resSoloCabecera.filasConError, isEmpty);
      expect(resSoloCabecera.errorArchivo, contains('no contiene registros'));
    });

    test('reevaluarFilas promueve fila duplicada a válida si la fila original es eliminada', () {
      final filas = [
        const ClienteImportadoFila(
          numeroFila: 2,
          nombre: 'Carlos',
          telefonoPrincipal: '71234567',
        ),
        const ClienteImportadoFila(
          numeroFila: 3,
          nombre: 'Carlos',
          telefonoPrincipal: '71234567',
        ),
      ];

      // Inicialmente la segunda es duplicada
      final resInicial = ExcelClienteService.reevaluarFilas(
        nombreArchivo: 'test.csv',
        filas: filas,
      );
      expect(resInicial.filasValidas.length, equals(1));
      expect(resInicial.filasDuplicadas.length, equals(1));
      expect(resInicial.filasDuplicadas.first.numeroFila, equals(3));

      // Si se elimina la fila 2 del lote y se reevalúa:
      final filasTrasEliminar = [filas[1]];
      final resFinal = ExcelClienteService.reevaluarFilas(
        nombreArchivo: 'test.csv',
        filas: filasTrasEliminar,
      );
      expect(resFinal.filasValidas.length, equals(1));
      expect(resFinal.filasDuplicadas.length, equals(0));
      expect(resFinal.filasValidas.first.numeroFila, equals(3));
    });

    test('reevaluarFilas corrige fila con error cuando se edita con datos válidos', () {
      final filaInvalida = const ClienteImportadoFila(
        numeroFila: 2,
        nombre: 'Pedro',
        telefonoPrincipal: '123', // Teléfono muy corto
      );

      final resInicial = ExcelClienteService.reevaluarFilas(
        nombreArchivo: 'test.csv',
        filas: [filaInvalida],
      );
      expect(resInicial.filasConError.length, equals(1));
      expect(resInicial.filasValidas.length, equals(0));

      // Simulamos la edición
      final filaCorregida = filaInvalida.copyWith(
        telefonoPrincipal: '71234567',
      );
      final resCorregido = ExcelClienteService.reevaluarFilas(
        nombreArchivo: 'test.csv',
        filas: [filaCorregida],
      );
      expect(resCorregido.filasValidas.length, equals(1));
      expect(resCorregido.filasConError.length, equals(0));
      expect(resCorregido.filasValidas.first.telefonoPrincipal, equals('71234567'));
    });
  });
}


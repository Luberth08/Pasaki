import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

class ClienteImportadoFila {
  final int numeroFila;
  final String nombre;
  final String? apellido;
  final String? alias;
  final String? ci;
  final String telefonoPrincipal;
  final String? direccion;
  final List<String> errores;
  final bool esValido;
  final bool esDuplicado;

  const ClienteImportadoFila({
    required this.numeroFila,
    required this.nombre,
    this.apellido,
    this.alias,
    this.ci,
    required this.telefonoPrincipal,
    this.direccion,
    this.errores = const [],
    this.esValido = true,
    this.esDuplicado = false,
  });

  ClienteImportadoFila copyWith({
    int? numeroFila,
    String? nombre,
    String? apellido,
    String? alias,
    String? ci,
    String? telefonoPrincipal,
    String? direccion,
    bool? esDuplicado,
    List<String>? errores,
    bool? esValido,
  }) {
    return ClienteImportadoFila(
      numeroFila: numeroFila ?? this.numeroFila,
      nombre: nombre ?? this.nombre,
      apellido: apellido ?? this.apellido,
      alias: alias ?? this.alias,
      ci: ci ?? this.ci,
      telefonoPrincipal: telefonoPrincipal ?? this.telefonoPrincipal,
      direccion: direccion ?? this.direccion,
      errores: errores ?? this.errores,
      esValido: esValido ?? this.esValido,
      esDuplicado: esDuplicado ?? this.esDuplicado,
    );
  }

  String get nombreCompleto {
    if (apellido != null && apellido!.trim().isNotEmpty) {
      return '$nombre $apellido'.trim();
    }
    return nombre.trim();
  }
}

class ResultadoAnalisisImportacion {
  final String nombreArchivo;
  final int totalFilasLeidas;
  final List<ClienteImportadoFila> filasValidas;
  final List<ClienteImportadoFila> filasConError;
  final List<ClienteImportadoFila> filasDuplicadas;
  final String? errorArchivo;

  int get totalImportables => filasValidas.length;
  bool get tieneErrores => filasConError.isNotEmpty;
  bool get tieneDuplicados => filasDuplicadas.isNotEmpty;
  bool get puedeImportar => filasValidas.isNotEmpty && errorArchivo == null;

  const ResultadoAnalisisImportacion({
    required this.nombreArchivo,
    required this.totalFilasLeidas,
    required this.filasValidas,
    required this.filasConError,
    required this.filasDuplicadas,
    this.errorArchivo,
  });
}

class ExcelClienteService {
  /// Procesa bytes de un archivo (.xlsx o .csv) y analiza cada fila.
  static Future<ResultadoAnalisisImportacion> analizarArchivo({
    required String nombreArchivo,
    required Uint8List bytes,
    Set<String> clientesExistentesClaves = const {},
    Set<String>? telefonosExistentes,
    Set<String>? cisExistentes,
  }) async {
    final lowerName = nombreArchivo.toLowerCase();
    final bool esXlsx = lowerName.endsWith('.xlsx');
    final bool esCsv = lowerName.endsWith('.csv');

    if (!esXlsx && !esCsv) {
      return ResultadoAnalisisImportacion(
        nombreArchivo: nombreArchivo,
        totalFilasLeidas: 0,
        filasValidas: const [],
        filasConError: const [],
        filasDuplicadas: const [],
        errorArchivo: 'Formato no compatible. Solo se admiten archivos .xlsx o .csv.',
      );
    }

    if (bytes.isEmpty) {
      return ResultadoAnalisisImportacion(
        nombreArchivo: nombreArchivo,
        totalFilasLeidas: 0,
        filasValidas: const [],
        filasConError: const [],
        filasDuplicadas: const [],
        errorArchivo: 'El archivo seleccionado está vacío.',
      );
    }

    List<List<String>> matriz;
    try {
      if (esXlsx) {
        matriz = _parsearXlsx(bytes);
      } else {
        matriz = _parsearCsv(bytes);
      }
    } catch (e) {
      return ResultadoAnalisisImportacion(
        nombreArchivo: nombreArchivo,
        totalFilasLeidas: 0,
        filasValidas: const [],
        filasConError: const [],
        filasDuplicadas: const [],
        errorArchivo: 'El archivo no tiene una estructura válida o está dañado: $e',
      );
    }

    if (matriz.isEmpty) {
      return ResultadoAnalisisImportacion(
        nombreArchivo: nombreArchivo,
        totalFilasLeidas: 0,
        filasValidas: const [],
        filasConError: const [],
        filasDuplicadas: const [],
        errorArchivo: 'El archivo seleccionado está vacío o no contiene filas con datos.',
      );
    }

    // Identificar mapeo de columnas a partir de la cabecera
    final primeraFila = matriz.first;
    final mapaColumnas = _detectarColumnas(primeraFila);

    int filaInicio = 0;
    if (mapaColumnas.tieneCabecera) {
      filaInicio = 1; // Saltear la fila de encabezado
    }

    final List<ClienteImportadoFila> validas = [];
    final List<ClienteImportadoFila> errores = [];
    final List<ClienteImportadoFila> duplicadas = [];

    // Rastrear duplicados dentro del mismo archivo por Nombre Completo + Teléfono
    final Set<String> clavesEnArchivo = {};

    for (int i = filaInicio; i < matriz.length; i++) {
      final fila = matriz[i];
      // Ignorar filas totalmente vacías
      if (fila.every((celda) => celda.trim().isEmpty)) continue;

      final numeroFilaVisual = i + 1;
      final filaAnalizada = _extraerYValidarFila(
        fila: fila,
        numeroFila: numeroFilaVisual,
        mapa: mapaColumnas,
        clientesExistentesClaves: clientesExistentesClaves,
        clavesEnArchivo: clavesEnArchivo,
      );

      if (!filaAnalizada.esValido) {
        errores.add(filaAnalizada);
      } else if (filaAnalizada.esDuplicado) {
        duplicadas.add(filaAnalizada);
      } else {
        validas.add(filaAnalizada);
        // Registrar la clave única (nombre + teléfono) del cliente aceptado
        final clave = generarClaveCliente(
          nombre: filaAnalizada.nombre,
          telefono: filaAnalizada.telefonoPrincipal,
        );
        clavesEnArchivo.add(clave);
      }
    }

    final int totalFilasLeidas = validas.length + errores.length + duplicadas.length;

    if (totalFilasLeidas == 0) {
      return ResultadoAnalisisImportacion(
        nombreArchivo: nombreArchivo,
        totalFilasLeidas: 0,
        filasValidas: const [],
        filasConError: const [],
        filasDuplicadas: const [],
        errorArchivo: 'El archivo no contiene registros de clientes para importar.',
      );
    }

    return ResultadoAnalisisImportacion(
      nombreArchivo: nombreArchivo,
      totalFilasLeidas: totalFilasLeidas,
      filasValidas: validas,
      filasConError: errores,
      filasDuplicadas: duplicadas,
    );
  }

  /// Reevalúa una lista de filas en memoria (por ejemplo, tras editar o eliminar una fila),
  /// recalculando errores de formato y duplicados en cascada con respecto a la base de datos
  /// y a las demás filas del lote en orden secuencial.
  static ResultadoAnalisisImportacion reevaluarFilas({
    required String nombreArchivo,
    required List<ClienteImportadoFila> filas,
    Set<String> clientesExistentesClaves = const {},
  }) {
    final List<ClienteImportadoFila> validas = [];
    final List<ClienteImportadoFila> errores = [];
    final List<ClienteImportadoFila> duplicadas = [];

    // Rastrear duplicados dentro del lote por Nombre + Teléfono
    final Set<String> clavesEnArchivo = {};

    for (final fila in filas) {
      final nombre = fila.nombre.trim();
      final apellido = fila.apellido?.trim();
      final alias = fila.alias?.trim();
      final ci = fila.ci?.trim();
      final telefono = fila.telefonoPrincipal.trim();
      final direccion = fila.direccion?.trim();

      final erroresFila = <String>[];

      // Validación Nombre
      if (nombre.isEmpty) {
        erroresFila.add('El nombre es obligatorio');
      } else if (nombre.length > 50) {
        erroresFila.add('El nombre supera los 50 caracteres');
      }

      // Validación Apellido
      if (apellido != null && apellido.isNotEmpty && apellido.length > 50) {
        erroresFila.add('El apellido supera los 50 caracteres');
      }

      // Validación Alias
      if (alias != null && alias.isNotEmpty && alias.length > 40) {
        erroresFila.add('El alias supera los 40 caracteres');
      }

      // Validación CI
      if (ci != null && ci.isNotEmpty && ci.length > 14) {
        erroresFila.add('La cédula supera los 14 caracteres (máx 14)');
      }

      // Validación Teléfono
      if (telefono.isEmpty) {
        erroresFila.add('El teléfono es obligatorio');
      } else if (telefono.contains('.') || telefono.contains(',')) {
        erroresFila.add('El teléfono no debe contener decimales ni puntos');
      } else if (telefono.contains('+')) {
        erroresFila.add('El teléfono no debe contener el signo "+" (solo números)');
      } else if (!RegExp(r'^[0-9]+$').hasMatch(telefono)) {
        erroresFila.add('El teléfono solo debe contener números');
      } else if (telefono.length < 7) {
        erroresFila.add('El teléfono debe tener al menos 7 dígitos');
      } else if (telefono.length > 15) {
        erroresFila.add('El teléfono no debe superar 15 dígitos');
      }

      // Validación Dirección
      if (direccion != null && direccion.isNotEmpty && direccion.length > 120) {
        erroresFila.add('La dirección supera los 120 caracteres');
      }

      bool esDuplicado = false;
      if (erroresFila.isEmpty) {
        final clave = generarClaveCliente(
          nombre: nombre,
          telefono: telefono,
        );
        final existeEnDb = clientesExistentesClaves.contains(clave);
        final existeEnArchivo = clavesEnArchivo.contains(clave);

        if (existeEnDb || existeEnArchivo) {
          esDuplicado = true;
        } else {
          clavesEnArchivo.add(clave);
        }
      }

      final filaActualizada = ClienteImportadoFila(
        numeroFila: fila.numeroFila,
        nombre: nombre,
        apellido: (apellido != null && apellido.isNotEmpty) ? apellido : null,
        alias: (alias != null && alias.isNotEmpty) ? alias : null,
        ci: (ci != null && ci.isNotEmpty) ? ci : null,
        telefonoPrincipal: telefono,
        direccion: (direccion != null && direccion.isNotEmpty) ? direccion : null,
        errores: erroresFila,
        esValido: erroresFila.isEmpty,
        esDuplicado: esDuplicado,
      );

      if (!filaActualizada.esValido) {
        errores.add(filaActualizada);
      } else if (filaActualizada.esDuplicado) {
        duplicadas.add(filaActualizada);
      } else {
        validas.add(filaActualizada);
      }
    }

    return ResultadoAnalisisImportacion(
      nombreArchivo: nombreArchivo,
      totalFilasLeidas: validas.length + errores.length + duplicadas.length,
      filasValidas: validas,
      filasConError: errores,
      filasDuplicadas: duplicadas,
    );
  }

  /// Genera el contenido de una plantilla de ejemplo en CSV compatible con Excel.
  static Uint8List generarPlantillaCsv() {
    const csvContent = '\uFEFFNombre,Apellido,Alias,CI,Telefono,Direccion\n'
        'Mario Roberto,Flores Paz,Don Mario,4829104-1A LP,59171234567,"Av. Buenos Aires #1240, La Paz"\n'
        'Ana Patricia,Quispe Mamani,,6194820 SC,59172345678,"Calle Murillo #450, El Alto"\n'
        'Carlos Eduardo,Mendoza Vaca,Charly,5938102 CB,59173456789,"Barrio Equipetrol, Santa Cruz"\n'
        'Lucía Elena,Fernández Gómez,,7284910 OR,59174567890,"Zona Sud, Calle Ballivián, Oruro"\n';
    return Uint8List.fromList(utf8.encode(csvContent));
  }

  /// Genera un archivo binario XLSX nativo con la plantilla de ejemplo.
  static Uint8List generarPlantillaXlsx() {
    final archive = Archive();

    // 1. [Content_Types].xml
    const contentTypes = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">\n'
        '  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>\n'
        '  <Default Extension="xml" ContentType="application/xml"/>\n'
        '  <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>\n'
        '  <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>\n'
        '  <Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>\n'
        '</Types>';
    archive.addFile(ArchiveFile('[Content_Types].xml', contentTypes.length, utf8.encode(contentTypes)));

    // 2. _rels/.rels
    const rels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\n'
        '  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>\n'
        '</Relationships>';
    archive.addFile(ArchiveFile('_rels/.rels', rels.length, utf8.encode(rels)));

    // 3. xl/_rels/workbook.xml.rels
    const wbRels = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\n'
        '  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>\n'
        '  <Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" Target="sharedStrings.xml"/>\n'
        '</Relationships>';
    archive.addFile(ArchiveFile('xl/_rels/workbook.xml.rels', wbRels.length, utf8.encode(wbRels)));

    // 4. xl/workbook.xml
    const workbook = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">\n'
        '  <sheets>\n'
        '    <sheet name="Clientes" sheetId="1" r:id="rId1"/>\n'
        '  </sheets>\n'
        '</workbook>';
    archive.addFile(ArchiveFile('xl/workbook.xml', workbook.length, utf8.encode(workbook)));

    // Shared strings para la plantilla
    final strings = [
      'Nombre', 'Apellido', 'Alias', 'CI', 'Telefono', 'Direccion',
      'Mario Roberto', 'Flores Paz', 'Don Mario', '4829104-1A LP', '59171234567', 'Av. Buenos Aires #1240, La Paz',
      'Ana Patricia', 'Quispe Mamani', '', '6194820 SC', '59172345678', 'Calle Murillo #450, El Alto',
      'Carlos Eduardo', 'Mendoza Vaca', 'Charly', '5938102 CB', '59173456789', 'Barrio Equipetrol, Santa Cruz',
    ];

    final sstXml = StringBuffer();
    sstXml.write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n');
    sstXml.write('<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="${strings.length}" uniqueCount="${strings.length}">\n');
    for (final s in strings) {
      sstXml.write('  <si><t>${_escaparXml(s)}</t></si>\n');
    }
    sstXml.write('</sst>');
    final sstBytes = utf8.encode(sstXml.toString());
    archive.addFile(ArchiveFile('xl/sharedStrings.xml', sstBytes.length, sstBytes));

    // xl/worksheets/sheet1.xml
    const cols = ['A', 'B', 'C', 'D', 'E', 'F'];
    final sheetXml = StringBuffer();
    sheetXml.write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n');
    sheetXml.write('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">\n');
    sheetXml.write('  <sheetData>\n');

    int strIndex = 0;
    for (int r = 1; r <= 4; r++) {
      sheetXml.write('    <row r="$r">\n');
      for (int c = 0; c < cols.length; c++) {
        sheetXml.write('      <c r="${cols[c]}$r" t="s"><v>$strIndex</v></c>\n');
        strIndex++;
      }
      sheetXml.write('    </row>\n');
    }

    sheetXml.write('  </sheetData>\n');
    sheetXml.write('</worksheet>');
    final sheetBytes = utf8.encode(sheetXml.toString());
    archive.addFile(ArchiveFile('xl/worksheets/sheet1.xml', sheetBytes.length, sheetBytes));

    final zipData = ZipEncoder().encode(archive);
    return Uint8List.fromList(zipData ?? []);
  }

  // --- PARSERS INTERNOS ---

  static List<List<String>> _parsearCsv(Uint8List bytes) {
    if (bytes.isEmpty) return [];

    // Verificación defensiva contra archivos binarios (ej. imágenes PNG/JPG, ejecutables, etc.)
    // Un archivo de texto plano no contiene bytes nulos (0x00) en sus primeros bloques.
    final bytesToCheck = bytes.take(1024);
    if (bytesToCheck.contains(0)) {
      return [];
    }

    String contenido;
    try {
      contenido = utf8.decode(bytes);
    } catch (_) {
      try {
        contenido = latin1.decode(bytes);
      } catch (_) {
        return [];
      }
    }

    // Remover BOM
    if (contenido.startsWith('\uFEFF')) {
      contenido = contenido.substring(1);
    }

    final lineas = contenido.split(RegExp(r'\r\n|\r|\n'));
    if (lineas.isEmpty) return [];

    final primeraLinea = lineas.firstWhere((l) => l.trim().isNotEmpty, orElse: () => '');
    if (primeraLinea.isEmpty) return [];

    // Detección automática del separador
    final countPuntoComa = ';'.allMatches(primeraLinea).length;
    final countComa = ','.allMatches(primeraLinea).length;
    final countTab = '\t'.allMatches(primeraLinea).length;

    String delimiter = ',';
    if (countPuntoComa > countComa && countPuntoComa >= countTab) {
      delimiter = ';';
    } else if (countTab > countComa && countTab > countPuntoComa) {
      delimiter = '\t';
    }

    final result = <List<String>>[];
    for (final linea in lineas) {
      if (linea.trim().isEmpty) continue;
      final row = <String>[];
      final buffer = StringBuffer();
      bool insideQuotes = false;
      for (int i = 0; i < linea.length; i++) {
        final char = linea[i];
        if (char == '"') {
          if (insideQuotes && i + 1 < linea.length && linea[i + 1] == '"') {
            buffer.write('"');
            i++;
          } else {
            insideQuotes = !insideQuotes;
          }
        } else if (char == delimiter && !insideQuotes) {
          row.add(buffer.toString().trim());
          buffer.clear();
        } else {
          buffer.write(char);
        }
      }
      row.add(buffer.toString().trim());
      result.add(row);
    }

    return result;
  }

  static List<List<String>> _parsearXlsx(Uint8List bytes) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);

      // 1. Extraer sharedStrings.xml
      final sharedStrings = <String>[];
      final sharedFile = archive.findFile('xl/sharedStrings.xml');
      if (sharedFile != null) {
        final content = utf8.decode(sharedFile.content as List<int>, allowMalformed: true);
        final doc = XmlDocument.parse(content);
        for (final si in doc.findAllElements('si')) {
          final tElements = si.findAllElements('t');
          final texto = tElements.map((e) => e.innerText).join();
          sharedStrings.add(texto);
        }
      }

      // 2. Extraer primera hoja de cálculo
      ArchiveFile? sheetFile;
      for (final file in archive) {
        if (file.name.startsWith('xl/worksheets/sheet') && file.name.endsWith('.xml')) {
          sheetFile = file;
          break;
        }
      }

      if (sheetFile == null) return [];

      final sheetXml = utf8.decode(sheetFile.content as List<int>, allowMalformed: true);
      final doc = XmlDocument.parse(sheetXml);

      final rowsData = <List<String>>[];

      for (final row in doc.findAllElements('row')) {
        final cells = row.findAllElements('c');
        if (cells.isEmpty) continue;

        final rowValues = <String>[];
        int lastColIndex = -1;

        for (final c in cells) {
          final ref = c.getAttribute('r') ?? '';
          final colLetters = ref.replaceAll(RegExp(r'\d'), '');
          final colIndex = _letrasAIndiceColumna(colLetters);

          // Rellenar celdas intermedias vacías si hay salto de columna
          if (colIndex > lastColIndex + 1) {
            for (int k = lastColIndex + 1; k < colIndex; k++) {
              rowValues.add('');
            }
          }
          lastColIndex = colIndex;

          final type = c.getAttribute('t');
          final vElement = c.findElements('v').firstOrNull;
          String valor = '';

          if (type == 's' && vElement != null) {
            final sIndex = int.tryParse(vElement.innerText.trim());
            if (sIndex != null && sIndex >= 0 && sIndex < sharedStrings.length) {
              valor = sharedStrings[sIndex];
            }
          } else if (type == 'inlineStr') {
            final tEl = c.findAllElements('t').firstOrNull;
            valor = tEl?.innerText ?? '';
          } else if (vElement != null) {
            valor = vElement.innerText.trim();
            // Si Excel almacenó un número entero como flotante con .0 (ej: 71234567.0), descartar el .0
            if (valor.endsWith('.0') && double.tryParse(valor) != null) {
              valor = valor.substring(0, valor.length - 2);
            }
          }

          rowValues.add(valor);
        }

        if (rowValues.isNotEmpty && rowValues.any((v) => v.trim().isNotEmpty)) {
          rowsData.add(rowValues);
        }
      }

      return rowsData;
    } catch (_) {
      return [];
    }
  }

  static int _letrasAIndiceColumna(String colLetters) {
    if (colLetters.isEmpty) return 0;
    int index = 0;
    for (int i = 0; i < colLetters.length; i++) {
      index = index * 26 + (colLetters.codeUnitAt(i) - 64);
    }
    return index - 1; // 0-based
  }

  static _MapaColumnas _detectarColumnas(List<String> encabezados) {
    int colNombre = -1;
    int colApellido = -1;
    int colAlias = -1;
    int colCi = -1;
    int colTelefono = -1;
    int colDireccion = -1;

    for (int i = 0; i < encabezados.length; i++) {
      final h = encabezados[i].trim().toLowerCase();
      if (h == 'nombre' || h == 'nombres' || h == 'nombre completo' || h == 'cliente') {
        if (colNombre == -1) colNombre = i;
      } else if (h == 'apellido' || h == 'apellidos') {
        if (colApellido == -1) colApellido = i;
      } else if (h == 'alias' || h == 'apodo') {
        if (colAlias == -1) colAlias = i;
      } else if (h == 'ci' || h == 'c.i.' || h == 'c.i' || h == 'cedula' || h == 'cédula' || h == 'documento') {
        if (colCi == -1) colCi = i;
      } else if (h == 'telefono' || h == 'teléfono' || h == 'celular' || h == 'cel' || h == 'contacto' || h == 'fono') {
        if (colTelefono == -1) colTelefono = i;
      } else if (h == 'direccion' || h == 'dirección' || h == 'domicilio' || h == 'ubicacion' || h == 'ubicación') {
        if (colDireccion == -1) colDireccion = i;
      }
    }

    final bool tieneCabecera = colNombre != -1 || colTelefono != -1;

    // Si no reconoció encabezados, usamos el orden posicional estándar:
    // [0: Nombre, 1: Apellido, 2: Alias, 3: CI, 4: Teléfono, 5: Dirección]
    if (!tieneCabecera) {
      colNombre = 0;
      colApellido = encabezados.length > 1 ? 1 : -1;
      colAlias = encabezados.length > 2 ? 2 : -1;
      colCi = encabezados.length > 3 ? 3 : -1;
      colTelefono = encabezados.length > 4 ? 4 : -1;
      colDireccion = encabezados.length > 5 ? 5 : -1;
    }

    return _MapaColumnas(
      tieneCabecera: tieneCabecera,
      colNombre: colNombre,
      colApellido: colApellido,
      colAlias: colAlias,
      colCi: colCi,
      colTelefono: colTelefono,
      colDireccion: colDireccion,
    );
  }

  static ClienteImportadoFila _extraerYValidarFila({
    required List<String> fila,
    required int numeroFila,
    required _MapaColumnas mapa,
    required Set<String> clientesExistentesClaves,
    required Set<String> clavesEnArchivo,
  }) {
    String getVal(int col) {
      if (col >= 0 && col < fila.length) return fila[col].trim();
      return '';
    }

    final nombre = getVal(mapa.colNombre);
    final apellido = mapa.colApellido >= 0 ? getVal(mapa.colApellido) : null;
    final alias = mapa.colAlias >= 0 ? getVal(mapa.colAlias) : null;
    final ci = mapa.colCi >= 0 ? getVal(mapa.colCi) : null;
    final telefono = getVal(mapa.colTelefono);
    final direccion = mapa.colDireccion >= 0 ? getVal(mapa.colDireccion) : null;

    final errores = <String>[];

    // Validación Nombre
    if (nombre.isEmpty) {
      errores.add('El nombre es obligatorio');
    } else if (nombre.length > 50) {
      errores.add('El nombre supera los 50 caracteres');
    }

    // Validación Apellido
    if (apellido != null && apellido.length > 50) {
      errores.add('El apellido supera los 50 caracteres');
    }

    // Validación Alias
    if (alias != null && alias.length > 40) {
      errores.add('El alias supera los 40 caracteres');
    }

    // Validación CI
    if (ci != null && ci.isNotEmpty && ci.length > 14) {
      errores.add('La cédula supera los 14 caracteres (máx 14)');
    }

    // Validación Teléfono
    if (telefono.isEmpty) {
      errores.add('El teléfono es obligatorio');
    } else if (telefono.contains('.') || telefono.contains(',')) {
      errores.add('El teléfono no debe contener decimales ni puntos');
    } else if (telefono.contains('+')) {
      errores.add('El teléfono no debe contener el signo "+" (solo números)');
    } else if (!RegExp(r'^[0-9]+$').hasMatch(telefono)) {
      errores.add('El teléfono solo debe contener números');
    } else if (telefono.length < 7) {
      errores.add('El teléfono debe tener al menos 7 dígitos');
    } else if (telefono.length > 15) {
      errores.add('El teléfono no debe superar 15 dígitos');
    }

    // Validación Dirección
    if (direccion != null && direccion.length > 120) {
      errores.add('La dirección supera los 120 caracteres');
    }

    // Regla de duplicados: Se considera duplicado ÚNICAMENTE si coinciden
    // simultáneamente el Nombre Y el Teléfono (sin tomar en cuenta el apellido).
    // Esto permite que distintos clientes compartan el mismo teléfono (ej. familiares/socios).
    bool esDuplicado = false;
    if (errores.isEmpty) {
      final clave = generarClaveCliente(
        nombre: nombre,
        telefono: telefono,
      );
      final existeEnDb = clientesExistentesClaves.contains(clave);
      final existeEnArchivo = clavesEnArchivo.contains(clave);

      if (existeEnDb || existeEnArchivo) {
        esDuplicado = true;
      }
    }

    return ClienteImportadoFila(
      numeroFila: numeroFila,
      nombre: nombre,
      apellido: apellido?.isNotEmpty == true ? apellido : null,
      alias: alias?.isNotEmpty == true ? alias : null,
      ci: ci?.isNotEmpty == true ? ci : null,
      telefonoPrincipal: telefono,
      direccion: direccion?.isNotEmpty == true ? direccion : null,
      errores: errores,
      esValido: errores.isEmpty,
      esDuplicado: esDuplicado,
    );
  }

  static String normalizarTelefono(String tel) {
    return tel.replaceAll(RegExp(r'\D'), '');
  }

  /// Clave única normalizada: "nombre|telefono_digitos".
  /// Compara únicamente el nombre (sin considerar el apellido) junto al teléfono normalizado.
  static String generarClaveCliente({
    required String nombre,
    String? apellido,
    required String telefono,
  }) {
    final nombreLimpio = nombre.trim().toLowerCase();
    final telLimpio = normalizarTelefono(telefono);
    return '$nombreLimpio|$telLimpio';
  }

  static String _escaparXml(String text) {
    return text
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }
}

class _MapaColumnas {
  final bool tieneCabecera;
  final int colNombre;
  final int colApellido;
  final int colAlias;
  final int colCi;
  final int colTelefono;
  final int colDireccion;

  const _MapaColumnas({
    required this.tieneCabecera,
    required this.colNombre,
    required this.colApellido,
    required this.colAlias,
    required this.colCi,
    required this.colTelefono,
    required this.colDireccion,
  });
}

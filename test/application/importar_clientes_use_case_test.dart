import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:pasaki/application/use_cases/clientes/importar_clientes_use_case.dart';
import 'package:pasaki/core/di/service_locator.dart';
import 'package:pasaki/core/services/excel_cliente_service.dart';
import 'package:pasaki/data/datasources/app_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  setUp(() async {
    final inMemoryDb = await databaseFactory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE clientes (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              nombre TEXT NOT NULL,
              apellido TEXT,
              alias TEXT,
              ci TEXT,
              telefono_principal TEXT NOT NULL,
              direccion TEXT,
              genero TEXT,
              fecha_nacimiento INTEGER,
              ingreso_mensual_cents INTEGER,
              es_lista_negra INTEGER NOT NULL DEFAULT 0,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL
            );
          ''');
          await db.execute('''
            CREATE TABLE contactos (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              cliente_id INTEGER NOT NULL,
              telefono TEXT NOT NULL,
              etiqueta TEXT,
              created_at INTEGER NOT NULL,
              updated_at INTEGER NOT NULL
            );
          ''');
          await db.execute('''
            CREATE TABLE prestamos (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              cliente_id INTEGER NOT NULL
            );
          ''');
          await db.execute('''
            CREATE TABLE garantes (
              id INTEGER PRIMARY KEY AUTOINCREMENT
            );
          ''');
          await db.execute('''
            CREATE TABLE garantias_prendarias (
              id INTEGER PRIMARY KEY AUTOINCREMENT
            );
          ''');
          await db.execute('''
            CREATE TABLE movimientos (
              id INTEGER PRIMARY KEY AUTOINCREMENT
            );
          ''');
          await db.execute('''
            CREATE TABLE tramos_interes (
              id INTEGER PRIMARY KEY AUTOINCREMENT
            );
          ''');
          await db.execute('''
            CREATE TABLE fichas_cobro (
              id INTEGER PRIMARY KEY AUTOINCREMENT
            );
          ''');
          await db.execute('''
            CREATE TABLE perfil_prestamista (
              id INTEGER PRIMARY KEY,
              nombre_titular TEXT NOT NULL,
              updated_at INTEGER NOT NULL
            );
          ''');
          await db.execute('''
            CREATE TABLE configuraciones (
              clave TEXT PRIMARY KEY,
              valor TEXT NOT NULL,
              updated_at INTEGER NOT NULL
            );
          ''');
        },
      ),
    );

    AppDatabase.setCustomInstance(inMemoryDb);
    await ServiceLocator.initialize();
  });

  tearDown(() async {
    await AppDatabase.close();
  });

  test('ImportarClientesUseCase inserta clientes válidos y omite duplicados o errores', () async {
    const csvContent = '''Nombre,Apellido,Alias,CI,Telefono,Direccion
Carlos,Vaca,Carlitos,1234567 LP,59171234567,Calle 1
Maria,Rios,,2345678 SC,59172345678,Calle 2
Invalido,,,9999999,12,Calle 3
''';

    final bytes = utf8.encode(csvContent);
    final analisis = await ExcelClienteService.analizarArchivo(
      nombreArchivo: 'test_clientes.csv',
      bytes: bytes,
    );

    expect(analisis.totalImportables, equals(2));
    expect(analisis.filasConError.length, equals(1));

    final resultado = await ServiceLocator.importarClientes.execute(analisis);

    expect(resultado.totalImportados, equals(2));
    expect(resultado.totalOmitidosErrores, equals(1));

    final clientesDb = await ServiceLocator.clienteRepo.obtenerTodos();
    expect(clientesDb.length, equals(2));
    expect(clientesDb[0].nombre, equals('Carlos'));
    expect(clientesDb[0].apellido, equals('Vaca'));
    expect(clientesDb[0].telefonoPrincipal, equals('59171234567'));
  });
}


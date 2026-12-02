import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi_web/sqflite_ffi_web.dart';
import 'core/di/service_locator.dart';
import 'core/theme/app_theme.dart';
import 'data/datasources/dev_data_seeder.dart';
import 'presentation/screens/home/home_screen.dart';
import 'presentation/widgets/app_toast.dart';

// =============================================================================
// CONFIGURACIÓN DE DESARROLLO / PRUEBAS LOCALES (CHROME / EMULADOR)
// =============================================================================
/// true = Carga automáticamente datos de prueba realistas (clientes, préstamos,
///        movimientos de caja, garantes y prendas) para testear UI/UX.
/// false = Inicia con la base de datos limpia como en producción.
const bool kPoblarDatosDePrueba = false;

/// true = Limpia la base de datos y vuelve a cargar los datos de prueba en cada inicio.
/// false = Solo puebla si la base de datos está vacía (evita sobreescribir tus cambios).
const bool kForzarReinicioDatos = true;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Habilitar soporte de SQLite en Web (Chrome) vía WebAssembly / IndexedDB
  if (kIsWeb) {
    databaseFactory = databaseFactoryFfiWeb;
  }

  // Inicialización de la base de datos local SQLite y casos de uso
  await ServiceLocator.initialize();

  // Poblado de datos de prueba en entorno de depuración
  if (kDebugMode && kPoblarDatosDePrueba) {
    await DevDataSeeder.poblar(forzarReinicio: kForzarReinicioDatos);
  }

  // Configurar Edge-to-Edge nativo y barras de sistema 100% transparentes
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      statusBarBrightness: Brightness.dark,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: Brightness.dark,
    ),
  );

  runApp(const PasakiApp());
}

class PasakiApp extends StatelessWidget {
  const PasakiApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: AppToast.navigatorKey,
      title: 'PasaKi - Microcréditos',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      home: const HomeScreen(),
    );
  }
}

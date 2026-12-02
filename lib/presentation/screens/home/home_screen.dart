import 'package:flutter/material.dart';
import '../../../core/di/service_locator.dart';
import '../../../core/domain/money.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_typography.dart';
import '../../../domain/models/cliente.dart';
import '../../../domain/models/perfil_prestamista.dart';
import '../../../domain/models/prestamo.dart';
import '../caja/movimientos_caja_screen.dart';
import '../clientes/detalle_cliente_screen.dart';
import '../clientes/lista_clientes_screen.dart';
import '../clientes/registro_cliente_screen.dart';
import '../configuracion/configuracion_screen.dart';
import '../perfil/perfil_screen.dart';
import '../prestamos/crear_prestamo_screen.dart';
import '../prestamos/detalle_prestamo_screen.dart';
import '../prestamos/lista_prestamos_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with SingleTickerProviderStateMixin {
  bool _ocultarSaldos = true;
  bool _cargando = true;
  bool _primerArranque = true;

  late final AnimationController _shimmerController;
  late final Animation<double> _shimmerAnimation;

  List<Cliente> _clientes = [];
  List<Prestamo> _prestamosActivos = [];
  PerfilPrestamista? _perfil;

  Money _totalCapitalPrestado = Money.zero;
  Money _totalInteresPendiente = Money.zero;

  @override
  void initState() {
    super.initState();
    _shimmerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);
    _shimmerAnimation = Tween<double>(begin: 0.35, end: 0.85).animate(
      CurvedAnimation(parent: _shimmerController, curve: Curves.easeInOut),
    );
    _cargarDatos(primerArranque: true);
  }

  @override
  void dispose() {
    _shimmerController.dispose();
    super.dispose();
  }

  Future<void> _cargarDatos({bool primerArranque = false}) async {
    if (primerArranque) {
      setState(() => _cargando = true);
    }


    // Evaluación perezosa (Lazy Catch-Up): Devenga intereses de ciclos vencidos automáticamente
    await ServiceLocator.verificarYDevengarAutomatico.execute();

    final clientes = await ServiceLocator.clienteRepo.obtenerTodos();
    final prestamos = await ServiceLocator.prestamoRepo.obtenerActivos();
    final perfil = await ServiceLocator.perfilRepo.obtenerPerfil();

    Money capTotal = Money.zero;
    Money intTotal = Money.zero;

    for (final p in prestamos) {
      capTotal = capTotal + p.saldoActual.saldoCapital;
      intTotal = intTotal + p.saldoActual.saldoInteres;
    }

    if (mounted) {
      setState(() {
        _clientes = clientes;
        _prestamosActivos = prestamos;
        _perfil = perfil;
        _totalCapitalPrestado = capTotal;
        _totalInteresPendiente = intTotal;
        _cargando = false;
        _primerArranque = false;
      });
    }
  }

  List<Prestamo> get _prestamosPrioritarios {
    // Ordenar con prioridad: primero los que tienen mora/interés acumulado, luego por monto
    final lista = List<Prestamo>.from(_prestamosActivos);
    lista.sort((a, b) {
      final moraA = a.saldoActual.saldoInteres.isPositive;
      final moraB = b.saldoActual.saldoInteres.isPositive;
      if (moraA && !moraB) return -1;
      if (!moraA && moraB) return 1;
      return b.saldoActual.totalDeuda.cents.compareTo(a.saldoActual.totalDeuda.cents);
    });
    return lista;
  }

  void _mostrarMenuAccionRapida() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 18),
                    decoration: BoxDecoration(
                      color: AppColors.borderStrong,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.only(left: 8, right: 8, bottom: 12),
                  child: Text(
                    'Acciones Rápidas',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppColors.primaryDark,
                    ),
                  ),
                ),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: const BoxDecoration(
                      color: AppColors.accentLight,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.person_add_alt_1_outlined,
                      color: AppColors.primary,
                    ),
                  ),
                  title: const Text(
                    'Registrar Nuevo Cliente',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                  ),
                  subtitle: const Text('Crear ficha con teléfonos y contacto'),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final res = await Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const RegistroClienteScreen()),
                    );
                    if (res != null) _cargarDatos();
                  },
                ),
                const Divider(height: 16),
                ListTile(
                  leading: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: const BoxDecoration(
                      color: AppColors.desembolsoContainer,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.add_card_outlined,
                      color: AppColors.desembolso,
                    ),
                  ),
                  title: const Text(
                    'Desembolsar Nuevo Préstamo',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15),
                  ),
                  subtitle: const Text('Definir capital, tasa, modalidad y garantías'),
                  onTap: () async {
                    Navigator.pop(ctx);
                    final res = await Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const CrearPrestamoScreen()),
                    );
                    if (res != null) _cargarDatos();
                  },
                ),
                const SizedBox(height: 8),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final totalCartera = _totalCapitalPrestado + _totalInteresPendiente;

    return Scaffold(
      drawer: _buildDrawer(),
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        flexibleSpace: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [AppColors.primaryDark, AppColors.primary],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
          ),
        ),
        leading: Builder(
          builder: (ctx) => IconButton(
            icon: const Icon(Icons.menu_rounded),
            tooltip: null,
            hoverColor: Colors.transparent,
            focusColor: Colors.transparent,
            splashColor: Colors.white24,
            highlightColor: Colors.white12,
            onPressed: () => Scaffold.of(ctx).openDrawer(),
          ),
        ),
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.account_balance_wallet_outlined, size: 22, color: AppColors.accentLight),
            SizedBox(width: 8),
            Text(
              'PasaKi',
              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20, letterSpacing: 0.5),
            ),
          ],
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon: Icon(
              _ocultarSaldos ? Icons.visibility_off_outlined : Icons.visibility_outlined,
              color: Colors.white,
            ),
            tooltip: null,
            hoverColor: Colors.transparent,
            focusColor: Colors.transparent,
            splashColor: Colors.white24,
            highlightColor: Colors.white12,
            onPressed: () {
              setState(() {
                _ocultarSaldos = !_ocultarSaldos;
              });
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _cargarDatos(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          children: [
            // 1. HERO DE CARTERA (Tarjetas Esmeralda Ejecutivas)
            _buildHeroCartera(totalCartera),
            const SizedBox(height: 20),

            // 2. TRES ACCESOS RÁPIDOS PRINCIPALES
            _buildAccesosRapidos(),
            const SizedBox(height: 24),

            // 3. CABECERA DE COBROS Y PRÉSTAMOS PRIORITARIOS
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Cobros Prioritarios',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryDark,
                  ),
                ),
                Text(
                  (_cargando && _primerArranque)
                      ? 'Cargando...'
                      : '${_prestamosActivos.length} activos',
                  style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // 4. LISTA DE COBROS / PRÉSTAMOS PRIORITARIOS
            _buildListaPrioritarios(),
            const SizedBox(height: 80), // Margen para el FAB
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _mostrarMenuAccionRapida,
        backgroundColor: AppColors.primary,
        elevation: 4,
        hoverElevation: 4,
        focusElevation: 4,
        highlightElevation: 6,
        tooltip: null,
        child: const Icon(Icons.add, size: 28, color: Colors.white),
      ),
    );
  }

  /// Menú lateral (Drawer) para opciones secundarias
  Widget _buildDrawer() {
    final nombrePrestamista = _perfil?.nombreTitular.trim().isNotEmpty == true
        ? _perfil!.nombreTitular
        : 'Administrador';

    return Drawer(
      backgroundColor: Colors.white,
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          DrawerHeader(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                colors: [AppColors.primaryDark, AppColors.primary],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: const BoxDecoration(
                    color: Colors.white24,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.account_balance_wallet_outlined,
                    color: Colors.white,
                    size: 28,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  nombrePrestamista,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                const Text(
                  'PasaKi · Microcréditos',
                  style: TextStyle(
                    color: AppColors.accentLight,
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          ListTile(
            leading: const Icon(Icons.account_circle_outlined, color: AppColors.primary),
            title: const Text('Mi Perfil y Cobro QR'),
            subtitle: const Text('Datos bancarios e imagen QR'),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const PerfilScreen()),
              ).then((_) => _cargarDatos());
            },
          ),
          ListTile(
            leading: const Icon(Icons.settings_outlined, color: AppColors.primary),
            title: const Text('Configuración General'),
            subtitle: const Text('Tasa predeterminada y preferencias'),
            onTap: () {
              Navigator.pop(context);
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ConfiguracionScreen()),
              );
            },
          ),
          const Divider(),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(
              'INFORMACIÓN',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.bold,
                color: AppColors.textMuted,
                letterSpacing: 0.8,
              ),
            ),
          ),
          ListTile(
            leading: const Icon(Icons.info_outline, color: AppColors.textSecondary),
            title: const Text('Acerca de PasaKi'),
            subtitle: const Text('Versión 1.0.0 · Offline-First'),
            onTap: () {
              Navigator.pop(context);
              showAboutDialog(
                context: context,
                applicationName: 'PasaKi',
                applicationVersion: '1.0.0',
                applicationIcon: const Icon(Icons.account_balance_wallet, color: AppColors.primary, size: 40),
                children: const [
                  Text('Sistema financiero local para gestión integral de microcréditos personales y comerciales.'),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  /// Hero Card con el resumen general de cartera
  Widget _buildHeroCartera(Money totalCartera) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primaryDark, AppColors.primary],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.25),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'CARTERA TOTAL ACTIVA',
            style: TextStyle(
              color: AppColors.accentLight,
              fontSize: 11,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.8,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _ocultarSaldos ? '••••••••' : totalCartera.formatBs(),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 28,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 16),
          Container(height: 1, color: Colors.white24),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Capital Prestado',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _ocultarSaldos ? '••••••' : _totalCapitalPrestado.formatBs(),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              Container(width: 1, height: 32, color: Colors.white24),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Interés por Cobrar',
                      style: TextStyle(color: Colors.white70, fontSize: 12),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _ocultarSaldos ? '••••••' : _totalInteresPendiente.formatBs(),
                      style: const TextStyle(
                        color: AppColors.accentLight,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Tríada de accesos rápidos: Clientes, Préstamos y Movimientos de Caja
  Widget _buildAccesosRapidos() {
    return Row(
      children: [
        // 1. Clientes
        Expanded(
          child: _buildBotonAcceso(
            titulo: 'Clientes',
            subtitulo: '${_clientes.length}',
            icono: Icons.people_alt_outlined,
            colorIcono: AppColors.primary,
            colorFondo: AppColors.primaryContainer,
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ListaClientesScreen()),
              ).then((_) => _cargarDatos());
            },
          ),
        ),
        const SizedBox(width: 10),

        // 2. Préstamos
        Expanded(
          child: _buildBotonAcceso(
            titulo: 'Préstamos',
            subtitulo: '${_prestamosActivos.length} activos',
            icono: Icons.assignment_outlined,
            colorIcono: AppColors.desembolso,
            colorFondo: AppColors.desembolsoContainer,
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ListaPrestamosScreen()),
              ).then((_) => _cargarDatos());
            },
          ),
        ),
        const SizedBox(width: 10),

        // 3. Movimientos / Caja
        Expanded(
          child: _buildBotonAcceso(
            titulo: 'Movimientos',
            subtitulo: 'Caja',
            icono: Icons.receipt_long_outlined,
            colorIcono: AppColors.pago,
            colorFondo: AppColors.pagoContainer,
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const MovimientosCajaScreen()),
              ).then((_) => _cargarDatos());
            },
          ),
        ),
      ],
    );
  }

  Widget _buildBotonAcceso({
    required String titulo,
    required String subtitulo,
    required IconData icono,
    required Color colorIcono,
    required Color colorFondo,
    required VoidCallback onTap,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          splashColor: colorIcono.withValues(alpha: 0.16),
          highlightColor: colorIcono.withValues(alpha: 0.08),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colorFondo,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icono, color: colorIcono, size: 22),
                ),
                const SizedBox(height: 8),
                Text(
                  titulo,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitulo,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Lista de préstamos prioritarios para cobranza
  Widget _buildListaPrioritarios() {
    if (_cargando && _primerArranque) {
      return _buildSkeletonPrioritarios();
    }

    final prioritarios = _prestamosPrioritarios;

    if (prioritarios.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(32),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
        ),
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: const BoxDecoration(
                color: AppColors.accentLight,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.check_circle_outline,
                size: 36,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              '¡Todo al día!',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: AppColors.primaryDark,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'No hay préstamos pendientes de cobro en este momento.',
              style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: prioritarios.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (ctx, i) {
        final p = prioritarios[i];
        final saldo = p.saldoActual;
        final cliente = _clientes.firstWhere(
          (c) => c.id == p.clienteId,
          orElse: () => Cliente(
            id: p.clienteId,
            nombre: 'Cliente #${p.clienteId}',
            telefonoPrincipal: '',
            createdAt: 0,
            updatedAt: 0,
          ),
        );

        final bool tieneMora = saldo.saldoInteres.isPositive;

        return InkWell(
          onTap: () async {
            await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => DetallePrestamoScreen(prestamoId: p.id!),
              ),
            );
            _cargarDatos();
          },
          borderRadius: BorderRadius.circular(16),
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          splashColor: (tieneMora ? AppColors.mora : AppColors.primary).withValues(alpha: 0.12),
          highlightColor: (tieneMora ? AppColors.mora : AppColors.primary).withValues(alpha: 0.06),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: tieneMora
                    ? AppColors.mora.withValues(alpha: 0.35)
                    : AppColors.border,
                width: tieneMora ? 1.5 : 1,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.02),
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Fila superior: Avatar, Nombre/Tasa y Badge MORA fijo a la derecha
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: tieneMora ? AppColors.moraLight : AppColors.accentLight,
                      child: Icon(
                        tieneMora ? Icons.warning_amber_rounded : Icons.monetization_on_outlined,
                        color: tieneMora ? AppColors.mora : AppColors.primary,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            cliente.nombreVisual,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Tasa: ${p.tasa.porcentaje.toStringAsFixed(0)}% ${p.tasa.periodo.etiqueta.toLowerCase()} · ${p.modalidad.etiqueta}',
                            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                    if (tieneMora)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: AppColors.mora,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: const Text(
                          'MORA',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.5,
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                const Divider(height: 1, color: AppColors.border),
                const SizedBox(height: 10),
                // Fila inferior: Desglose en líneas separadas a la izquierda, Total y botón a la derecha
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              const Text(
                                'Capital: ',
                                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                              ),
                              Text(
                                _ocultarSaldos ? '••••••' : saldo.saldoCapital.formatBs(),
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Row(
                            children: [
                              Text(
                                'Interés: ',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: tieneMora ? AppColors.mora : AppColors.textSecondary,
                                ),
                              ),
                              Text(
                                _ocultarSaldos ? '••••••' : saldo.saldoInteres.formatBs(),
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: tieneMora ? AppColors.mora : AppColors.primaryDark,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          _ocultarSaldos ? '••••••••' : saldo.totalDeuda.formatBs(),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: tieneMora ? AppColors.mora : AppColors.primaryDark,
                          ),
                        ),
                        const SizedBox(height: 3),
                        const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Ver detalle',
                              style: TextStyle(
                                fontSize: 11,
                                color: AppColors.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Icon(Icons.chevron_right, size: 14, color: AppColors.primary),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// Tarjetas esqueleto (Skeleton Loading) con efecto pulsante suave para el arranque en frío
  Widget _buildSkeletonPrioritarios() {
    return AnimatedBuilder(
      animation: _shimmerAnimation,
      builder: (context, child) {
        return Opacity(
          opacity: _shimmerAnimation.value,
          child: Column(
            children: List.generate(2, (index) => _buildSkeletonCard()),
          ),
        );
      },
    );
  }

  Widget _buildSkeletonCard() {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: const BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 130,
                      height: 14,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSubtle,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      width: 85,
                      height: 10,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSubtle,
                        borderRadius: BorderRadius.circular(4),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                width: 44,
                height: 20,
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1, color: AppColors.border),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 110,
                    height: 11,
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: 90,
                    height: 11,
                    decoration: BoxDecoration(
                      color: AppColors.surfaceSubtle,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ],
              ),
              Container(
                width: 80,
                height: 18,
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

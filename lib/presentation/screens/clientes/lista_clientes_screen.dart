import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/di/service_locator.dart';
import '../../../core/domain/money.dart';
import '../../../core/services/comunicacion_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/models/cliente.dart';
import '../../../domain/models/prestamo.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/whatsapp_icon.dart';
import 'detalle_cliente_screen.dart';
import 'registro_cliente_screen.dart';

enum FiltroCliente { todos, alDia, atrasados }

class ListaClientesScreen extends StatefulWidget {
  const ListaClientesScreen({super.key});

  @override
  State<ListaClientesScreen> createState() => _ListaClientesScreenState();
}

class _ListaClientesScreenState extends State<ListaClientesScreen>
    with SingleTickerProviderStateMixin {
  final _searchCtrl = TextEditingController();
  String _searchQuery = '';
  bool _buscando = false;
  Timer? _debounceTimer;

  FiltroCliente _filtroSeleccionado = FiltroCliente.todos;

  List<Cliente> _clientes = [];
  Map<int, List<Prestamo>> _prestamosPorCliente = {};
  bool _cargando = true;

  late final AnimationController _shimmerController;
  late final Animation<double> _shimmerAnimation;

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

    _cargarDatos();
  }

  @override
  void dispose() {
    _shimmerController.dispose();
    _debounceTimer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String val) {
    _debounceTimer?.cancel();
    final queryLimpia = val.trim().toLowerCase();

    if (queryLimpia.isEmpty) {
      setState(() {
        _searchQuery = '';
        _buscando = false;
      });
      return;
    }

    setState(() {
      _buscando = true;
    });

    _debounceTimer = Timer(const Duration(milliseconds: 250), () {
      if (mounted) {
        setState(() {
          _searchQuery = queryLimpia;
          _buscando = false;
        });
      }
    });
  }

  Future<void> _cargarDatos() async {
    setState(() => _cargando = true);

    final clientes = await ServiceLocator.clienteRepo.obtenerTodos();
    final prestamosActivos = await ServiceLocator.prestamoRepo.obtenerActivos();

    final Map<int, List<Prestamo>> prestamosMap = {};
    for (final p in prestamosActivos) {
      prestamosMap.putIfAbsent(p.clienteId, () => []).add(p);
    }

    if (mounted) {
      setState(() {
        _clientes = clientes;
        _prestamosPorCliente = prestamosMap;
        _cargando = false;
      });
    }
  }

  int get _totalAtrasados {
    return _clientes.where((c) {
      final prestamos = _prestamosPorCliente[c.id] ?? [];
      return prestamos.any((p) => p.saldoActual.saldoInteres.isPositive);
    }).length;
  }

  int get _totalAlDia {
    return _clientes.where((c) {
      final prestamos = _prestamosPorCliente[c.id] ?? [];
      final bool tienePrestamosActivos = prestamos.isNotEmpty;
      final bool tieneMora = prestamos.any((p) => p.saldoActual.saldoInteres.isPositive);
      return tienePrestamosActivos && !tieneMora;
    }).length;
  }

  List<Cliente> get _clientesFiltrados {
    return _clientes.where((c) {
      final matchesSearch = _searchQuery.isEmpty ||
          c.nombreCompleto.toLowerCase().contains(_searchQuery) ||
          (c.alias != null && c.alias!.toLowerCase().contains(_searchQuery)) ||
          c.telefonoPrincipal.contains(_searchQuery);

      if (!matchesSearch) return false;

      final prestamos = _prestamosPorCliente[c.id] ?? [];
      final bool tienePrestamosActivos = prestamos.isNotEmpty;
      final bool tieneMora = prestamos.any((p) => p.saldoActual.saldoInteres.isPositive);

      switch (_filtroSeleccionado) {
        case FiltroCliente.todos:
          return true;
        case FiltroCliente.alDia:
          return tienePrestamosActivos && !tieneMora;
        case FiltroCliente.atrasados:
          return tieneMora;
      }
    }).toList();
  }

  Future<void> _abrirRegistroCliente() async {
    final res = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const RegistroClienteScreen()),
    );
    if (res != null) {
      _cargarDatos();
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtrados = _clientesFiltrados;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Clientes',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _abrirRegistroCliente,
        backgroundColor: AppColors.primary,
        tooltip: 'Nuevo Cliente',
        child: const Icon(Icons.add, size: 28, color: Colors.white),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Controles de Búsqueda y Filtros
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              children: [
                _buildSearchBar(),
                const SizedBox(height: 12),
                _buildSegmentedFilter(),
              ],
            ),
          ),

          // Lista de Clientes o Skeletons
          Expanded(
            child: RefreshIndicator(
              onRefresh: _cargarDatos,
              color: AppColors.primary,
              child: _cargando
                  ? _buildSkeletonList()
                  : (filtrados.isEmpty
                      ? _buildEmptyState()
                      : ListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                          itemCount: filtrados.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (ctx, i) => _buildClienteCard(filtrados[i]),
                        )),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: TextField(
        controller: _searchCtrl,
        maxLength: 60,
        onChanged: _onSearchChanged,
        style: const TextStyle(fontSize: 14.5, color: AppColors.primaryDark),
        decoration: InputDecoration(
          counterText: '',
          hintText: 'Buscar por nombre, alias o teléfono...',
          hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 14),
          prefixIcon: const Icon(Icons.search_rounded, color: AppColors.primary, size: 22),
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          suffixIcon: _buscando
              ? const Padding(
                  padding: EdgeInsets.all(13),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: AppColors.primary,
                    ),
                  ),
                )
              : (_searchCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.textSecondary),
                      onPressed: () {
                        _debounceTimer?.cancel();
                        _searchCtrl.clear();
                        setState(() {
                          _searchQuery = '';
                          _buscando = false;
                        });
                      },
                    )
                  : null),
        ),
      ),
    );
  }

  Widget _buildSegmentedFilter() {
    final total = _clientes.length;
    final alDia = _totalAlDia;
    final atrasados = _totalAtrasados;

    return Row(
      children: [
        Expanded(
          child: _buildFilterTab(
            label: 'Todos ($total)',
            selected: _filtroSeleccionado == FiltroCliente.todos,
            onTap: () => setState(() => _filtroSeleccionado = FiltroCliente.todos),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildFilterTab(
            label: 'Al día ($alDia)',
            selected: _filtroSeleccionado == FiltroCliente.alDia,
            onTap: () => setState(() => _filtroSeleccionado = FiltroCliente.alDia),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildFilterTab(
            label: 'Atrasados ($atrasados)',
            selected: _filtroSeleccionado == FiltroCliente.atrasados,
            isAtrasados: true,
            hasAtrasadosAlert: atrasados > 0,
            onTap: () => setState(() => _filtroSeleccionado = FiltroCliente.atrasados),
          ),
        ),
      ],
    );
  }

  Widget _buildFilterTab({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    bool isAtrasados = false,
    bool hasAtrasadosAlert = false,
  }) {
    Color backgroundColor = Colors.white;
    Color borderColor = AppColors.border;
    Color textColor = AppColors.textSecondary;
    FontWeight fontWeight = FontWeight.normal;

    if (selected) {
      fontWeight = FontWeight.bold;
      if (isAtrasados) {
        backgroundColor = AppColors.moraLight;
        borderColor = AppColors.mora;
        textColor = AppColors.mora;
      } else {
        backgroundColor = AppColors.accentLight;
        borderColor = AppColors.primary;
        textColor = AppColors.primaryDark;
      }
    } else if (isAtrasados && hasAtrasadosAlert) {
      textColor = AppColors.mora;
      borderColor = AppColors.mora.withValues(alpha: 0.35);
    }

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
        decoration: BoxDecoration(
          color: backgroundColor,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor, width: selected ? 1.5 : 1),
        ),
        child: Center(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: fontWeight,
              color: textColor,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildClienteCard(Cliente cliente) {
    final prestamosCliente = _prestamosPorCliente[cliente.id] ?? [];
    final tienePrestamoActivo = prestamosCliente.isNotEmpty;

    Money deudaTotal = Money.zero;
    bool tieneMora = false;

    for (final p in prestamosCliente) {
      deudaTotal = deudaTotal + p.saldoActual.totalDeuda;
      if (p.saldoActual.saldoInteres.isPositive) {
        tieneMora = true;
      }
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tieneMora ? AppColors.mora.withValues(alpha: 0.35) : AppColors.border,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () async {
            await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => DetalleClienteScreen(clienteId: cliente.id!),
              ),
            );
            _cargarDatos();
          },
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Row(
              children: [
                // Avatar con inicial
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: tieneMora
                        ? AppColors.moraLight
                        : (tienePrestamoActivo
                            ? AppColors.accentLight
                            : AppColors.surfaceSubtle),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Text(
                      cliente.nombre[0].toUpperCase(),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                        color: tieneMora
                            ? AppColors.mora
                            : (tienePrestamoActivo
                                ? AppColors.primary
                                : AppColors.textSecondary),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 14),

                // Datos del cliente
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cliente.nombreCompleto,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15.5,
                          color: AppColors.primaryDark,
                        ),
                      ),
                      if (cliente.alias != null) ...[
                        const SizedBox(height: 1),
                        Text(
                          '"${cliente.alias}"',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primary,
                          ),
                        ),
                      ],
                      const SizedBox(height: 4),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          InkWell(
                            onTap: () => ComunicacionService.copiarTelefono(
                              telefono: cliente.telefonoPrincipal,
                              nombreVisual: cliente.nombreVisual,
                            ),
                            borderRadius: BorderRadius.circular(6),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.phone_outlined,
                                    size: 13,
                                    color: AppColors.textSecondary,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    cliente.telefonoPrincipal,
                                    style: const TextStyle(
                                      color: AppColors.textSecondary,
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _buildMiniAccionContacto(
                            child: WhatsAppIcon(
                              size: 14,
                              color: tieneMora ? AppColors.mora : AppColors.primary,
                            ),
                            backgroundColor: tieneMora ? AppColors.moraLight : AppColors.accentLight,
                            tooltip: 'WhatsApp a ${cliente.nombreVisual}',
                            onTap: () => ComunicacionService.abrirWhatsApp(
                              telefono: cliente.telefonoPrincipal,
                              nombreVisual: cliente.nombreVisual,
                            ),
                          ),
                          const SizedBox(width: 6),
                          _buildMiniAccionContacto(
                            child: Icon(
                              Icons.call_outlined,
                              size: 14,
                              color: tieneMora ? AppColors.mora : AppColors.primary,
                            ),
                            backgroundColor: tieneMora ? AppColors.moraLight : AppColors.accentLight,
                            tooltip: 'Llamar a ${cliente.nombreVisual}',
                            onTap: () => ComunicacionService.llamarTelefono(
                              telefono: cliente.telefonoPrincipal,
                              nombreVisual: cliente.nombreVisual,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),

                // Saldo y Estado
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (tieneMora) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                        decoration: BoxDecoration(
                          color: AppColors.moraLight,
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: AppColors.mora.withValues(alpha: 0.3),
                          ),
                        ),
                        child: const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              size: 11,
                              color: AppColors.mora,
                            ),
                            SizedBox(width: 3),
                            Text(
                              'MORA',
                              style: TextStyle(
                                color: AppColors.mora,
                                fontSize: 9.5,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                    ],
                    Text(
                      deudaTotal.formatBs(),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: tieneMora ? AppColors.mora : AppColors.primaryDark,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      tienePrestamoActivo
                          ? '${prestamosCliente.length} activo(s)'
                          : 'Sin préstamos',
                      style: TextStyle(
                        fontSize: 11,
                        color: tienePrestamoActivo
                            ? AppColors.primary
                            : AppColors.textMuted,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMiniAccionContacto({
    required Widget child,
    required Color backgroundColor,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.all(5.5),
            child: child,
          ),
        ),
      ),
    );
  }

  Widget _buildSkeletonList() {
    return AnimatedBuilder(
      animation: _shimmerAnimation,
      builder: (context, child) {
        return Opacity(
          opacity: _shimmerAnimation.value,
          child: ListView.separated(
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
            itemCount: 5,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (_, _) => _buildSkeletonCard(),
          ),
        );
      },
    );
  }

  Widget _buildSkeletonCard() {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: const BoxDecoration(
              color: AppColors.surfaceSubtle,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 140,
                  height: 14,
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
                const SizedBox(height: 6),
                Container(
                  width: 110,
                  height: 11,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Container(
                width: 75,
                height: 16,
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 6),
              Container(
                width: 50,
                height: 11,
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

  Widget _buildEmptyState() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 60),
      children: [
        Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(20),
                decoration: const BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  _searchQuery.isNotEmpty
                      ? Icons.search_off_rounded
                      : (_filtroSeleccionado == FiltroCliente.atrasados
                          ? Icons.verified_outlined
                          : Icons.people_outline_rounded),
                  size: 48,
                  color: _filtroSeleccionado == FiltroCliente.atrasados && _searchQuery.isEmpty
                      ? AppColors.primary
                      : AppColors.textMuted,
                ),
              ),
              const SizedBox(height: 18),
              Text(
                _searchQuery.isNotEmpty
                    ? 'Sin resultados'
                    : (_filtroSeleccionado == FiltroCliente.atrasados
                        ? '¡Excelente noticia!'
                        : (_filtroSeleccionado == FiltroCliente.alDia
                            ? 'Sin clientes al día'
                            : (_clientes.isEmpty
                                ? 'No tenés clientes registrados'
                                : 'No hay clientes en esta categoría'))),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primaryDark,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                _searchQuery.isNotEmpty
                    ? 'No se encontraron clientes para "$_searchQuery".'
                    : (_filtroSeleccionado == FiltroCliente.atrasados
                        ? 'No tenés clientes con pagos o intereses atrasados.'
                        : (_filtroSeleccionado == FiltroCliente.alDia
                            ? 'No tenés clientes con préstamos activos al día en este momento.'
                            : (_clientes.isEmpty
                                ? 'Creá tu primer cliente para comenzar a registrar préstamos y cuotas.'
                                : 'Seleccioná otro filtro para ver el resto de tu cartera.'))),
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13.5,
                  height: 1.4,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              if (_searchQuery.isNotEmpty)
                OutlinedButton.icon(
                  icon: const Icon(Icons.close_rounded, size: 16),
                  label: const Text('Limpiar búsqueda'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primaryDark,
                    side: const BorderSide(color: AppColors.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  ),
                  onPressed: () {
                    _debounceTimer?.cancel();
                    _searchCtrl.clear();
                    setState(() {
                      _searchQuery = '';
                      _buscando = false;
                    });
                  },
                )
              else if (_clientes.isEmpty)
                ElevatedButton.icon(
                  icon: const Icon(Icons.person_add_alt_1_outlined, size: 18, color: Colors.white),
                  label: const Text(
                    'Registrar Primer Cliente',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                    elevation: 2,
                  ),
                  onPressed: _abrirRegistroCliente,
                ),
            ],
          ),
        ),
      ],
    );
  }
}

import 'dart:async';
import 'package:flutter/material.dart';
import '../../../core/di/service_locator.dart';
import '../../../core/domain/money.dart';
import '../../../core/services/comunicacion_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/models/cliente.dart';
import '../../../domain/models/movimiento_financiero.dart';
import '../../../domain/models/prestamo.dart';
import '../../../domain/models/tipo_movimiento.dart';
import '../../widgets/whatsapp_icon.dart';
import 'crear_prestamo_screen.dart';
import 'detalle_prestamo_screen.dart';

enum FiltroPrestamoGeneral {
  todos,
  mora,
  alDia,
  liquidados,
}

class ListaPrestamosScreen extends StatefulWidget {
  const ListaPrestamosScreen({super.key});

  @override
  State<ListaPrestamosScreen> createState() => _ListaPrestamosScreenState();
}

class _ListaPrestamosScreenState extends State<ListaPrestamosScreen>
    with SingleTickerProviderStateMixin {
  final _searchCtrl = TextEditingController();
  String _searchQuery = '';
  bool _buscando = false;
  Timer? _debounceTimer;

  FiltroPrestamoGeneral _filtroSeleccionado = FiltroPrestamoGeneral.todos;

  List<Prestamo> _prestamos = [];
  Map<int, Cliente> _clientesMap = {};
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

    final prestamos = await ServiceLocator.prestamoRepo.obtenerTodos();
    final clientes = await ServiceLocator.clienteRepo.obtenerTodos();

    final Map<int, Cliente> mapa = {for (final c in clientes) if (c.id != null) c.id!: c};

    // Ordenamiento por Urgencia Operativa (Criterio 1):
    // 1º Préstamos en mora
    // 2º Préstamos al día (activos)
    // 3º Préstamos liquidados
    // A igualdad de estado, del más reciente al más antiguo
    prestamos.sort((a, b) {
      final aMora = a.isActivo && a.saldoActual.saldoInteres.isPositive;
      final bMora = b.isActivo && b.saldoActual.saldoInteres.isPositive;

      if (aMora && !bMora) return -1;
      if (!aMora && bMora) return 1;

      final aActivo = a.isActivo;
      final bActivo = b.isActivo;
      if (aActivo && !bActivo) return -1;
      if (!aActivo && bActivo) return 1;

      final cmp = b.fechaInicio.compareTo(a.fechaInicio);
      if (cmp != 0) return cmp;
      return (b.id ?? 0).compareTo(a.id ?? 0);
    });

    if (mounted) {
      setState(() {
        _prestamos = prestamos;
        _clientesMap = mapa;
        _cargando = false;
      });
    }
  }

  int get _totalMora =>
      _prestamos.where((p) => p.isActivo && p.saldoActual.saldoInteres.isPositive).length;

  int get _totalAlDia =>
      _prestamos.where((p) => p.isActivo && !p.saldoActual.saldoInteres.isPositive).length;

  int get _totalLiquidados => _prestamos.where((p) => p.isLiquidado).length;

  List<Prestamo> get _prestamosFiltrados {
    return _prestamos.where((p) {
      final cliente = _clientesMap[p.clienteId];
      final clienteNombre = cliente?.nombreCompleto.toLowerCase() ?? '';
      final clienteAlias = cliente?.alias?.toLowerCase() ?? '';
      final clienteTelefono = cliente?.telefonoPrincipal ?? '';

      String notaDesembolso = '';
      for (final m in p.movimientos) {
        if (m.tipo == TipoMovimiento.desembolso) {
          notaDesembolso = m.detalle.toLowerCase();
          break;
        }
      }

      final matchesSearch = _searchQuery.isEmpty ||
          clienteNombre.contains(_searchQuery) ||
          clienteAlias.contains(_searchQuery) ||
          clienteTelefono.contains(_searchQuery) ||
          notaDesembolso.contains(_searchQuery) ||
          '#${p.id}'.contains(_searchQuery) ||
          '${p.id}'.contains(_searchQuery);

      if (!matchesSearch) return false;

      final tieneMora = p.isActivo && p.saldoActual.saldoInteres.isPositive;

      switch (_filtroSeleccionado) {
        case FiltroPrestamoGeneral.todos:
          return true;
        case FiltroPrestamoGeneral.mora:
          return tieneMora;
        case FiltroPrestamoGeneral.alDia:
          return p.isActivo && !tieneMora;
        case FiltroPrestamoGeneral.liquidados:
          return p.isLiquidado;
      }
    }).toList();
  }

  String _formatearFechaHora(int fechaMs, int createdAtMs) {
    var dt = DateTime.fromMillisecondsSinceEpoch(fechaMs);
    if (dt.hour == 0 && dt.minute == 0 && dt.second == 0 && createdAtMs > 0) {
      final createdDt = DateTime.fromMillisecondsSinceEpoch(createdAtMs);
      dt = DateTime(dt.year, dt.month, dt.day, createdDt.hour, createdDt.minute);
    }
    final dia = dt.day.toString().padLeft(2, '0');
    final mes = dt.month.toString().padLeft(2, '0');
    final anio = dt.year;
    final hora = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$dia/$mes/$anio • $hora:$min';
  }

  Future<void> _abrirCrearPrestamo() async {
    final res = await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const CrearPrestamoScreen()),
    );
    if (res != null) {
      _cargarDatos();
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtrados = _prestamosFiltrados;

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Préstamos',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _abrirCrearPrestamo,
        backgroundColor: AppColors.primary,
        tooltip: 'Nuevo Préstamo',
        child: const Icon(Icons.add, size: 28, color: Colors.white),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Controles de Búsqueda y Filtros
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              children: [
                _buildSearchBar(),
                const SizedBox(height: 12),
                _buildSegmentedFilter(),
              ],
            ),
          ),

          // Lista de Préstamos o Skeletons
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
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
                          itemCount: filtrados.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 10),
                          itemBuilder: (ctx, i) => _buildPrestamoCard(filtrados[i]),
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
          hoverColor: Colors.transparent,
          counterText: '',
          hintText: 'Buscar por cliente, alias o nota',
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
                      hoverColor: Colors.transparent,
                      focusColor: Colors.transparent,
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
    final total = _prestamos.length;
    final mora = _totalMora;
    final alDia = _totalAlDia;
    final liquidados = _totalLiquidados;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: [
          _buildFilterTab(
            label: 'Todos ($total)',
            selected: _filtroSeleccionado == FiltroPrestamoGeneral.todos,
            onTap: () => setState(() => _filtroSeleccionado = FiltroPrestamoGeneral.todos),
          ),
          const SizedBox(width: 8),
          _buildFilterTab(
            label: 'En Mora ($mora)',
            selected: _filtroSeleccionado == FiltroPrestamoGeneral.mora,
            isMora: true,
            hasMoraAlert: mora > 0,
            onTap: () => setState(() => _filtroSeleccionado = FiltroPrestamoGeneral.mora),
          ),
          const SizedBox(width: 8),
          _buildFilterTab(
            label: 'Al día ($alDia)',
            selected: _filtroSeleccionado == FiltroPrestamoGeneral.alDia,
            onTap: () => setState(() => _filtroSeleccionado = FiltroPrestamoGeneral.alDia),
          ),
          const SizedBox(width: 8),
          _buildFilterTab(
            label: 'Liquidados ($liquidados)',
            selected: _filtroSeleccionado == FiltroPrestamoGeneral.liquidados,
            onTap: () => setState(() => _filtroSeleccionado = FiltroPrestamoGeneral.liquidados),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterTab({
    required String label,
    required bool selected,
    required VoidCallback onTap,
    bool isMora = false,
    bool hasMoraAlert = false,
  }) {
    Color backgroundColor = Colors.white;
    Color borderColor = AppColors.border;
    Color textColor = AppColors.textSecondary;
    FontWeight fontWeight = FontWeight.w500;

    if (selected) {
      fontWeight = FontWeight.bold;
      if (isMora) {
        backgroundColor = AppColors.moraLight;
        borderColor = AppColors.mora;
        textColor = AppColors.mora;
      } else {
        backgroundColor = AppColors.accentLight;
        borderColor = AppColors.primary;
        textColor = AppColors.primaryDark;
      }
    } else if (isMora && hasMoraAlert) {
      textColor = AppColors.mora;
      borderColor = AppColors.mora.withValues(alpha: 0.35);
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: backgroundColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor, width: selected ? 1.5 : 1),
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: fontWeight,
                color: textColor,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPrestamoCard(Prestamo p) {
    final cliente = _clientesMap[p.clienteId];
    final saldo = p.saldoActual;
    final tieneMora = p.isActivo && saldo.saldoInteres.isPositive;

    // Buscar nota de desembolso inicial
    String? notaDesembolso;
    for (final m in p.movimientos) {
      if (m.tipo == TipoMovimiento.desembolso) {
        if (m.detalle.startsWith('Desembolso inicial: ')) {
          notaDesembolso = m.detalle.replaceFirst('Desembolso inicial: ', '').trim();
        } else if (m.detalle != 'Desembolso de capital inicial') {
          notaDesembolso = m.detalle.trim();
        }
        break;
      }
    }

    final nombreCliente = cliente?.nombreCompleto ?? 'Cliente #${p.clienteId}';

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
                builder: (_) => DetallePrestamoScreen(prestamoId: p.id!),
              ),
            );
            _cargarDatos();
          },
          borderRadius: BorderRadius.circular(16),
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Cabecera: Cliente Deudor + Badge de Estado
                Row(
                  children: [
                    CircleAvatar(
                      radius: 17,
                      backgroundColor: p.isLiquidado
                          ? AppColors.surfaceSubtle
                          : (tieneMora ? AppColors.moraLight : AppColors.accentLight),
                      child: Text(
                        nombreCliente.isNotEmpty ? nombreCliente[0].toUpperCase() : '?',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: p.isLiquidado
                              ? AppColors.textSecondary
                              : (tieneMora ? AppColors.mora : AppColors.primary),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            nombreCliente,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.bold,
                              color: AppColors.primaryDark,
                            ),
                          ),
                          if (cliente?.alias != null && cliente!.alias!.isNotEmpty)
                            Text(
                              'Alias: ${cliente.alias}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                      decoration: BoxDecoration(
                        color: p.isLiquidado
                            ? AppColors.surfaceSubtle
                            : (tieneMora ? AppColors.moraLight : AppColors.accentLight),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: p.isLiquidado
                              ? AppColors.border
                              : (tieneMora
                                  ? AppColors.mora.withValues(alpha: 0.3)
                                  : AppColors.primary.withValues(alpha: 0.3)),
                        ),
                      ),
                      child: Text(
                        p.isLiquidado ? 'LIQUIDADO' : (tieneMora ? 'MORA' : 'AL DÍA'),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                          color: p.isLiquidado
                              ? AppColors.textSecondary
                              : (tieneMora ? AppColors.mora : AppColors.primaryDark),
                        ),
                      ),
                    ),
                  ],
                ),

                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 9),
                  child: Divider(height: 1, color: AppColors.border),
                ),

                // Nota/Glosa del Préstamo y Fecha/Hora
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (notaDesembolso != null && notaDesembolso.isNotEmpty) ...[
                            Text(
                              notaDesembolso,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            const SizedBox(height: 3),
                          ],
                          Row(
                            children: [
                              const Icon(Icons.access_time_rounded, size: 12, color: AppColors.textMuted),
                              const SizedBox(width: 4),
                              Text(
                                _formatearFechaHora(p.fechaInicio, p.createdAt),
                                style: const TextStyle(
                                  color: AppColors.textMuted,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            'Cap Inicial: ${p.capitalInicial.formatBs()} • ${p.tasa.porcentaje}% ${p.tasa.periodo.etiqueta.toLowerCase()}',
                            style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Cap: ${saldo.saldoCapital.formatBs()} • Int: ${saldo.saldoInteres.formatBs()}',
                            style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),

                    // Monto Adeudado + Botones Directos de Comunicación
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          saldo.totalDeuda.formatBs(),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16.5,
                            color: p.isLiquidado
                                ? AppColors.textSecondary
                                : (tieneMora ? AppColors.mora : AppColors.primaryDark),
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (cliente != null && cliente.telefonoPrincipal.isNotEmpty)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _buildMiniAccion(
                                child: WhatsAppIcon(
                                  size: 13,
                                  color: tieneMora ? AppColors.mora : AppColors.primaryDark,
                                ),
                                backgroundColor: tieneMora
                                    ? AppColors.moraLight
                                    : AppColors.primaryContainer.withValues(alpha: 0.5),
                                tooltip: 'WhatsApp a $nombreCliente',
                                onTap: () => ComunicacionService.abrirWhatsApp(
                                  telefono: cliente.telefonoPrincipal,
                                  nombreVisual: nombreCliente,
                                ),
                              ),
                              const SizedBox(width: 6),
                              _buildMiniAccion(
                                child: Icon(
                                  Icons.call_outlined,
                                  size: 13,
                                  color: tieneMora ? AppColors.mora : AppColors.primaryDark,
                                ),
                                backgroundColor: tieneMora
                                    ? AppColors.moraLight
                                    : AppColors.primaryContainer.withValues(alpha: 0.5),
                                tooltip: 'Llamar a $nombreCliente',
                                onTap: () => ComunicacionService.llamarTelefono(
                                  telefono: cliente.telefonoPrincipal,
                                  nombreVisual: nombreCliente,
                                ),
                              ),
                            ],
                          ),
                      ],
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

  Widget _buildMiniAccion({
    required Widget child,
    required Color backgroundColor,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: Tooltip(
        message: tooltip,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: backgroundColor,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Center(child: child),
          ),
        ),
      ),
    );
  }

  Widget _buildSkeletonList() {
    return AnimatedBuilder(
      animation: _shimmerAnimation,
      builder: (context, child) {
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 96),
          itemCount: 5,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (_, _) => Container(
            height: 120,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: _shimmerAnimation.value),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border.withValues(alpha: 0.5)),
            ),
          ),
        );
      },
    );
  }

  Widget _buildEmptyState() {
    final bool esBusqueda = _searchQuery.isNotEmpty || _filtroSeleccionado != FiltroPrestamoGeneral.todos;

    return Center(
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: const BoxDecoration(
                color: AppColors.surfaceSubtle,
                shape: BoxShape.circle,
              ),
              child: Icon(
                esBusqueda ? Icons.search_off_rounded : Icons.assignment_outlined,
                size: 42,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              esBusqueda ? 'Sin resultados' : 'No hay préstamos aún',
              style: const TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: AppColors.primaryDark,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              esBusqueda
                  ? 'No se encontraron préstamos que coincidan con la búsqueda o filtro aplicado.'
                  : 'Registra tu primer préstamo utilizando el botón flotante (+) para empezar a gestionar tu cartera.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textSecondary, fontSize: 13.5),
            ),
            if (esBusqueda) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () {
                  _debounceTimer?.cancel();
                  _searchCtrl.clear();
                  setState(() {
                    _searchQuery = '';
                    _buscando = false;
                    _filtroSeleccionado = FiltroPrestamoGeneral.todos;
                  });
                },
                icon: const Icon(Icons.clear_all_rounded, size: 18),
                label: const Text('Limpiar filtros'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  side: const BorderSide(color: AppColors.primary),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

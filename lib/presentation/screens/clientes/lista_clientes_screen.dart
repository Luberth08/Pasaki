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
import 'importar_app_screen.dart';
import 'importar_clientes_screen.dart';
import 'registro_cliente_screen.dart';

enum FiltroCliente { todos, alDia, atrasados }
enum CriterioOrdenCliente { nombre, fechaRegistro, montoDeuda }
enum FiltroCarteraCliente { todos, conPrestamosActivos, sinPrestamosActivos }

class ListaClientesScreen extends StatefulWidget {
  const ListaClientesScreen({super.key});

  @override
  State<ListaClientesScreen> createState() => _ListaClientesScreenState();
}

class _ListaClientesScreenState extends State<ListaClientesScreen>
    with SingleTickerProviderStateMixin {
  final _searchCtrl = TextEditingController();
  final _searchFocusNode = FocusNode();
  final _scrollController = ScrollController();
  final GlobalKey _paginacionKey = GlobalKey();
  String _searchQuery = '';
  bool _buscando = false;
  Timer? _debounceTimer;

  FiltroCliente _filtroSeleccionado = FiltroCliente.todos;
  CriterioOrdenCliente _criterioOrden = CriterioOrdenCliente.nombre;
  bool _ordenAscendente = true;
  FiltroCarteraCliente _filtroCartera = FiltroCarteraCliente.todos;

  int _paginaActual = 1;
  static const int _tamanoPagina = 30;
  bool _transicionandoPagina = false;
  double _opacidadLista = 1.0;

  bool get _hayFiltrosActivos =>
      _criterioOrden != CriterioOrdenCliente.nombre ||
      !_ordenAscendente ||
      _filtroCartera != FiltroCarteraCliente.todos;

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

    _searchFocusNode.addListener(() {
      if (mounted) setState(() {});
    });

    _cargarDatos();
  }

  @override
  void dispose() {
    _shimmerController.dispose();
    _debounceTimer?.cancel();
    _searchCtrl.dispose();
    _searchFocusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String val) {
    _debounceTimer?.cancel();
    final queryLimpia = val.trim().toLowerCase();

    if (queryLimpia.isEmpty) {
      setState(() {
        _searchQuery = '';
        _buscando = false;
        _paginaActual = 1;
      });
      return;
    }

    setState(() {
      _buscando = true;
    });

    _debounceTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) {
        setState(() {
          _searchQuery = queryLimpia;
          _buscando = false;
          _paginaActual = 1;
        });
      }
    });
  }

  void _cambiarPagina(int nuevaPagina) {
    if (_transicionandoPagina || _paginaActual == nuevaPagina) return;

    // 1. Medir la posición vertical en pantalla de la tarjeta de paginación antes del cambio
    final RenderBox? box =
        _paginacionKey.currentContext?.findRenderObject() as RenderBox?;
    final double? posicionPrevia = box?.localToGlobal(Offset.zero).dy;

    // 2. Bloquear interacciones y ocultar momentáneamente los clientes durante el recálculo
    setState(() {
      _transicionandoPagina = true;
      _opacidadLista = 0.0;
      _paginaActual = nuevaPagina;
    });

    // 3. En el frame post-layout, compensar el scroll ANTES de que se revelen los clientes
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      if (_scrollController.hasClients && posicionPrevia != null) {
        final RenderBox? nuevoBox =
            _paginacionKey.currentContext?.findRenderObject() as RenderBox?;
        if (nuevoBox != null) {
          final double nuevaPosicion = nuevoBox.localToGlobal(Offset.zero).dy;
          final double delta = nuevaPosicion - posicionPrevia;
          if (delta.abs() > 0.5) {
            final double nuevoOffset = (_scrollController.offset + delta)
                .clamp(0.0, _scrollController.position.maxScrollExtent);
            _scrollController.jumpTo(nuevoOffset);
          }
        }
      }

      // 4. Con el scroll enganchado en la posición exacta, revelar los clientes con transición suave
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            _opacidadLista = 1.0;
          });
        }
      });
    });

    // Seguro de desborde temporal: garantizar que el bloqueo de toque nunca quede congelado
    Future.delayed(const Duration(milliseconds: 320), () {
      if (mounted && _transicionandoPagina) {
        setState(() {
          _transicionandoPagina = false;
          _opacidadLista = 1.0;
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

  Money _obtenerDeudaTotalCliente(int? clienteId) {
    if (clienteId == null) return Money.zero;
    final prestamos = _prestamosPorCliente[clienteId] ?? [];
    Money total = Money.zero;
    for (final p in prestamos) {
      total = total + p.saldoActual.totalDeuda;
    }
    return total;
  }

  List<Cliente> get _clientesFiltrados {
    final filtrados = _clientes.where((c) {
      final matchesSearch = _searchQuery.isEmpty ||
          c.nombreCompleto.toLowerCase().contains(_searchQuery) ||
          (c.alias != null && c.alias!.toLowerCase().contains(_searchQuery)) ||
          c.telefonoPrincipal.contains(_searchQuery);

      if (!matchesSearch) return false;

      final prestamos = _prestamosPorCliente[c.id] ?? [];
      final bool tienePrestamosActivos = prestamos.isNotEmpty;
      final bool tieneMora = prestamos.any((p) => p.saldoActual.saldoInteres.isPositive);

      // 1. Filtro avanzado de estado de cartera
      switch (_filtroCartera) {
        case FiltroCarteraCliente.todos:
          break;
        case FiltroCarteraCliente.conPrestamosActivos:
          if (!tienePrestamosActivos) return false;
          break;
        case FiltroCarteraCliente.sinPrestamosActivos:
          if (tienePrestamosActivos) return false;
          break;
      }

      // 2. Filtro rápido de pestañas
      switch (_filtroSeleccionado) {
        case FiltroCliente.todos:
          return true;
        case FiltroCliente.alDia:
          return tienePrestamosActivos && !tieneMora;
        case FiltroCliente.atrasados:
          return tieneMora;
      }
    }).toList();

    // 3. Criterio y dirección de ordenamiento
    filtrados.sort((a, b) {
      int comp;
      switch (_criterioOrden) {
        case CriterioOrdenCliente.nombre:
          comp = a.nombreCompleto.toLowerCase().compareTo(b.nombreCompleto.toLowerCase());
          break;
        case CriterioOrdenCliente.fechaRegistro:
          comp = a.createdAt.compareTo(b.createdAt);
          break;
        case CriterioOrdenCliente.montoDeuda:
          final deudaA = _obtenerDeudaTotalCliente(a.id);
          final deudaB = _obtenerDeudaTotalCliente(b.id);
          comp = deudaA.compareTo(deudaB);
          break;
      }
      return _ordenAscendente ? comp : -comp;
    });

    return filtrados;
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

  Future<void> _mostrarMenuOpciones(BuildContext btnContext) async {
    final RenderBox? button = btnContext.findRenderObject() as RenderBox?;
    final RenderBox? overlay = Overlay.of(btnContext).context.findRenderObject() as RenderBox?;
    if (button == null || overlay == null) return;

    final RelativeRect position = RelativeRect.fromRect(
      Rect.fromPoints(
        button.localToGlobal(Offset.zero, ancestor: overlay),
        button.localToGlobal(button.size.bottomRight(Offset.zero), ancestor: overlay),
      ),
      Offset.zero & overlay.size,
    );

    final valor = await showMenu<String>(
      context: context,
      position: position,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      items: [
        const PopupMenuItem(
          value: 'excel',
          child: Row(
            children: [
              Icon(Icons.file_upload_outlined, color: AppColors.primary, size: 20),
              SizedBox(width: 12),
              Text(
                'Importar desde Excel',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.primaryDark),
              ),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'app',
          child: Row(
            children: [
              Icon(Icons.add_task_rounded, color: AppColors.primary, size: 20),
              SizedBox(width: 12),
              Text(
                'Importar desde la App',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: AppColors.primaryDark),
              ),
            ],
          ),
        ),
      ],
    );

    if (valor == 'excel' && mounted) {
      final res = await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const ImportarClientesScreen()),
      );
      if (res == true) {
        _cargarDatos();
      }
    } else if (valor == 'app' && mounted) {
      final res = await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => const ImportarDesdeAppScreen()),
      );
      if (res == true) {
        _cargarDatos();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final filtrados = _clientesFiltrados;
    final int totalItems = filtrados.length;
    final int totalPaginas = (totalItems / _tamanoPagina).ceil();
    final int paginaValida = _paginaActual.clamp(1, totalPaginas > 0 ? totalPaginas : 1);
    final int indiceInicio = (paginaValida - 1) * _tamanoPagina;
    final int indiceFin = (indiceInicio + _tamanoPagina > totalItems)
        ? totalItems
        : indiceInicio + _tamanoPagina;
    final List<Cliente> clientesPagina =
        totalItems > 0 ? filtrados.sublist(indiceInicio, indiceFin) : [];

    return Scaffold(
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
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          tooltip: null,
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          splashColor: Colors.white24,
          highlightColor: Colors.white12,
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Clientes',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        actions: [
          Builder(
            builder: (btnContext) => IconButton(
              icon: const Icon(Icons.more_vert_rounded, color: Colors.white),
              tooltip: null,
              hoverColor: Colors.transparent,
              focusColor: Colors.transparent,
              splashColor: Colors.white24,
              highlightColor: Colors.white12,
              onPressed: () => _mostrarMenuOpciones(btnContext),
            ),
          ),
          const SizedBox(width: 4),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _abrirRegistroCliente,
        backgroundColor: AppColors.primary,
        elevation: 4,
        hoverElevation: 4,
        focusElevation: 4,
        highlightElevation: 6,
        tooltip: null,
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
                Row(
                  children: [
                    Expanded(child: _buildSearchBar()),
                    const SizedBox(width: 8),
                    _buildBotonFiltros(),
                  ],
                ),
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
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                child: (_cargando || _buscando)
                    ? KeyedSubtree(
                        key: const ValueKey('skeleton_lista_clientes'),
                        child: _buildSkeletonList(),
                      )
                    : (filtrados.isEmpty
                        ? KeyedSubtree(
                            key: const ValueKey('empty_state_clientes'),
                            child: _buildEmptyState(),
                          )
                        : KeyedSubtree(
                            key: ValueKey('lista_clientes_${_filtroSeleccionado.name}'),
                            child: AbsorbPointer(
                              absorbing: _transicionandoPagina,
                              child: AnimatedOpacity(
                                duration: const Duration(milliseconds: 140),
                                curve: Curves.easeOut,
                                opacity: _opacidadLista,
                                onEnd: () {
                                  if (mounted && _transicionandoPagina && _opacidadLista == 1.0) {
                                    setState(() {
                                      _transicionandoPagina = false;
                                    });
                                  }
                                },
                                child: ListView.separated(
                                  controller: _scrollController,
                                  physics: const AlwaysScrollableScrollPhysics(),
                                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                                  itemCount: clientesPagina.length + (totalPaginas > 1 ? 1 : 0),
                                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                                  itemBuilder: (ctx, i) {
                                    if (i == clientesPagina.length) {
                                      return _buildCardPaginacion(
                                        totalItems: totalItems,
                                        totalPaginas: totalPaginas,
                                        paginaValida: paginaValida,
                                        indiceInicio: indiceInicio,
                                        indiceFin: indiceFin,
                                      );
                                    }
                                    return _buildClienteCard(clientesPagina[i]);
                                  },
                                ),
                              ),
                            ),
                          )),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSearchBar() {
    final bool enfocado = _searchFocusNode.hasFocus;

    return Container(
      height: 48,
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: enfocado ? AppColors.primary : AppColors.border,
          width: enfocado ? 1.5 : 1.0,
        ),
      ),
      child: Center(
        child: TextField(
          controller: _searchCtrl,
          focusNode: _searchFocusNode,
          maxLength: 60,
          onChanged: _onSearchChanged,
          style: const TextStyle(fontSize: 14.5, color: AppColors.primaryDark),
          decoration: InputDecoration(
            isDense: true,
            filled: false,
            fillColor: Colors.transparent,
            hoverColor: Colors.transparent,
            counterText: '',
            hintText: 'Buscar por nombre, alias o teléfono...',
            hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 14),
            prefixIcon: const Icon(Icons.search_rounded, color: AppColors.primary, size: 22),
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            disabledBorder: InputBorder.none,
            errorBorder: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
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
                            _paginaActual = 1;
                          });
                        },
                      )
                    : null),
          ),
        ),
      ),
    );
  }

  Widget _buildBotonFiltros() {
    final bool activo = _hayFiltrosActivos;

    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: activo ? AppColors.accentLight : AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: activo ? AppColors.primary : AppColors.border,
          width: activo ? 1.5 : 1.0,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: _abrirModalFiltros,
          borderRadius: BorderRadius.circular(14),
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          splashColor: AppColors.primary.withValues(alpha: 0.15),
          highlightColor: AppColors.primary.withValues(alpha: 0.08),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Icon(
                Icons.tune_rounded,
                color: activo ? AppColors.primary : AppColors.textSecondary,
                size: 22,
              ),
              if (activo)
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: AppColors.primary,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _abrirModalFiltros() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (modalCtx) {
        return _ModalFiltrosSheet(
          criterioActual: _criterioOrden,
          ascendenteActual: _ordenAscendente,
          carteraActual: _filtroCartera,
          onAplicar: (nuevoCriterio, nuevoAscendente, nuevaCartera) {
            setState(() {
              _criterioOrden = nuevoCriterio;
              _ordenAscendente = nuevoAscendente;
              _filtroCartera = nuevaCartera;
              if (_filtroCartera == FiltroCarteraCliente.sinPrestamosActivos &&
                  _filtroSeleccionado != FiltroCliente.todos) {
                _filtroSeleccionado = FiltroCliente.todos;
              }
              _paginaActual = 1;
            });
            if (_scrollController.hasClients) {
              _scrollController.jumpTo(0.0);
            }
          },
          onRestablecer: () {
            setState(() {
              _criterioOrden = CriterioOrdenCliente.nombre;
              _ordenAscendente = true;
              _filtroCartera = FiltroCarteraCliente.todos;
              _paginaActual = 1;
            });
            if (_scrollController.hasClients) {
              _scrollController.jumpTo(0.0);
            }
          },
        );
      },
    );
  }

  String _formatearContador(int count) {
    if (count > 99) return '+99';
    return '$count';
  }

  String _formatearTextoPrestamosCliente(int count) {
    if (count <= 0) return 'Sin préstamos';
    final countStr = count > 99 ? '+99' : '$count';
    return count == 1 ? '$countStr préstamo' : '$countStr préstamos';
  }

  Widget _buildSegmentedFilter() {
    final total = _clientes.length;
    final alDia = _totalAlDia;
    final atrasados = _totalAtrasados;

    return Row(
      children: [
        Expanded(
          child: _buildFilterTab(
            label: 'Todos (${_formatearContador(total)})',
            selected: _filtroSeleccionado == FiltroCliente.todos,
            onTap: () => setState(() {
              _filtroSeleccionado = FiltroCliente.todos;
              _paginaActual = 1;
            }),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildFilterTab(
            label: 'Al día (${_formatearContador(alDia)})',
            selected: _filtroSeleccionado == FiltroCliente.alDia,
            onTap: () => setState(() {
              _filtroSeleccionado = FiltroCliente.alDia;
              if (_filtroCartera == FiltroCarteraCliente.sinPrestamosActivos) {
                _filtroCartera = FiltroCarteraCliente.todos;
              }
              _paginaActual = 1;
            }),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildFilterTab(
            label: 'Atrasados (${_formatearContador(atrasados)})',
            selected: _filtroSeleccionado == FiltroCliente.atrasados,
            isAtrasados: true,
            hasAtrasadosAlert: atrasados > 0,
            onTap: () => setState(() {
              _filtroSeleccionado = FiltroCliente.atrasados;
              if (_filtroCartera == FiltroCarteraCliente.sinPrestamosActivos) {
                _filtroCartera = FiltroCarteraCliente.todos;
              }
              _paginaActual = 1;
            }),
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

    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        splashColor: (isAtrasados ? AppColors.mora : AppColors.primary).withValues(alpha: 0.16),
        highlightColor: (isAtrasados ? AppColors.mora : AppColors.primary).withValues(alpha: 0.08),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
          decoration: BoxDecoration(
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
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          splashColor: (tieneMora ? AppColors.mora : AppColors.primary).withValues(alpha: 0.12),
          highlightColor: (tieneMora ? AppColors.mora : AppColors.primary).withValues(alpha: 0.06),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Fila Superior: Avatar + Nombre / Alias + Saldo y Mora
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Avatar con inicial
                    Container(
                      width: 44,
                      height: 44,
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
                            fontSize: 17,
                            color: tieneMora
                                ? AppColors.mora
                                : (tienePrestamoActivo
                                    ? AppColors.primary
                                    : AppColors.textSecondary),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),

                    // Datos del cliente: Nombre y Alias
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
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),

                    // Saldo y Estado Mora
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        if (tieneMora) ...[
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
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
                          const SizedBox(height: 3),
                        ],
                        Text(
                          deudaTotal.formatBs(),
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 15.5,
                            color: tieneMora ? AppColors.mora : AppColors.primaryDark,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),

                const SizedBox(height: 10),
                const Divider(height: 1, thickness: 0.6, color: AppColors.border),
                const SizedBox(height: 8),

                // Fila Inferior: Teléfono + Acciones rápidas (WA / Llamar) <---> Contador de Préstamos
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: InkWell(
                              onTap: () => ComunicacionService.copiarTelefono(
                                telefono: cliente.telefonoPrincipal,
                                nombreVisual: cliente.nombreVisual,
                              ),
                              borderRadius: BorderRadius.circular(6),
                              hoverColor: Colors.transparent,
                              focusColor: Colors.transparent,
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
                                    Flexible(
                                      child: Text(
                                        cliente.telefonoPrincipal,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: AppColors.textSecondary,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          _buildMiniAccionContacto(
                            child: WhatsAppIcon(
                              size: 14,
                              color: tieneMora ? AppColors.mora : AppColors.primaryDark,
                            ),
                            backgroundColor: tieneMora
                                ? AppColors.moraLight
                                : AppColors.primaryContainer.withValues(alpha: 0.5),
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
                              color: tieneMora ? AppColors.mora : AppColors.primaryDark,
                            ),
                            backgroundColor: tieneMora
                                ? AppColors.moraLight
                                : AppColors.primaryContainer.withValues(alpha: 0.5),
                            onTap: () => ComunicacionService.llamarTelefono(
                              telefono: cliente.telefonoPrincipal,
                              nombreVisual: cliente.nombreVisual,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      _formatearTextoPrestamosCliente(prestamosCliente.length),
                      style: TextStyle(
                        fontSize: 11.5,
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
    required VoidCallback onTap,
  }) {
    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        child: Padding(
          padding: const EdgeInsets.all(5.5),
          child: child,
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
                    : (_hayFiltrosActivos && _clientes.isNotEmpty
                        ? 'Sin coincidencias'
                        : (_filtroSeleccionado == FiltroCliente.atrasados
                            ? '¡Excelente noticia!'
                            : (_filtroSeleccionado == FiltroCliente.alDia
                                ? 'Sin clientes al día'
                                : (_clientes.isEmpty
                                    ? 'No tenés clientes registrados'
                                    : 'No hay clientes en esta categoría')))),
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
                    : (_hayFiltrosActivos && _clientes.isNotEmpty
                        ? 'No hay clientes que cumplan con la combinación de filtros y orden seleccionada.'
                        : (_filtroSeleccionado == FiltroCliente.atrasados
                            ? 'No tenés clientes con pagos o intereses atrasados.'
                            : (_filtroSeleccionado == FiltroCliente.alDia
                                ? 'No tenés clientes con préstamos activos al día en este momento.'
                                : (_clientes.isEmpty
                                    ? 'Creá tu primer cliente para comenzar a registrar préstamos y cuotas.'
                                    : 'Seleccioná otro filtro para ver el resto de tu cartera.')))),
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
                      _paginaActual = 1;
                    });
                  },
                )
              else if (_hayFiltrosActivos && _clientes.isNotEmpty)
                OutlinedButton.icon(
                  icon: const Icon(Icons.restart_alt_rounded, size: 16),
                  label: const Text('Restablecer filtros'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.primaryDark,
                    side: const BorderSide(color: AppColors.border),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  ),
                  onPressed: () {
                    setState(() {
                      _criterioOrden = CriterioOrdenCliente.nombre;
                      _ordenAscendente = true;
                      _filtroCartera = FiltroCarteraCliente.todos;
                      _paginaActual = 1;
                    });
                    if (_scrollController.hasClients) {
                      _scrollController.jumpTo(0.0);
                    }
                  },
                )
              else if (_clientes.isEmpty)
                Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.primary.withValues(alpha: 0.35),
                        blurRadius: 10,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Material(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      onTap: _abrirRegistroCliente,
                      borderRadius: BorderRadius.circular(14),
                      hoverColor: Colors.transparent,
                      focusColor: Colors.transparent,
                      splashColor: Colors.white24,
                      highlightColor: Colors.white12,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 24, vertical: 13),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.person_add_alt_1_rounded, size: 20, color: Colors.white),
                            SizedBox(width: 8),
                            Text(
                              'Registrar Primer Cliente',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Tarjeta para los controles de paginación (idéntica en diseño a Importar desde Excel)
  Widget _buildCardPaginacion({
    required int totalItems,
    required int totalPaginas,
    required int paginaValida,
    required int indiceInicio,
    required int indiceFin,
  }) {
    if (totalPaginas <= 1) return const SizedBox.shrink();

    return Container(
      key: _paginacionKey,
      margin: const EdgeInsets.only(top: 8, bottom: 20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
      child: Column(
        children: [
          // Línea 1: Página actual y total
          Text(
            'Página $paginaValida de $totalPaginas',
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.bold,
              color: AppColors.primaryDark,
            ),
          ),
          const SizedBox(height: 2),
          // Línea 2: Rango de clientes mostrados
          Text(
            'Clientes ${indiceInicio + 1} a $indiceFin de $totalItems',
            style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),

          // Botones de navegación Anterior / Siguiente
          Row(
            children: [
              Expanded(
                child: _buildBotonNavegacionPagina(
                  label: 'Anterior',
                  icono: Icons.chevron_left_rounded,
                  esAnterior: true,
                  habilitado: paginaValida > 1,
                  onTap: () => _cambiarPagina(paginaValida - 1),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildBotonNavegacionPagina(
                  label: 'Siguiente',
                  icono: Icons.chevron_right_rounded,
                  esAnterior: false,
                  habilitado: paginaValida < totalPaginas,
                  onTap: () => _cambiarPagina(paginaValida + 1),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBotonNavegacionPagina({
    required String label,
    required IconData icono,
    required bool esAnterior,
    required bool habilitado,
    required VoidCallback onTap,
  }) {
    final Color bgColor = habilitado
        ? AppColors.primaryContainer.withValues(alpha: 0.5)
        : AppColors.surfaceSubtle;
    final Color textColor = habilitado ? AppColors.primaryDark : AppColors.textMuted;
    final Color iconColor = habilitado ? AppColors.primaryDark : AppColors.textMuted;

    return SizedBox(
      height: 38,
      child: Material(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: habilitado ? onTap : null,
          borderRadius: BorderRadius.circular(10),
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          splashColor: AppColors.primary.withValues(alpha: 0.15),
          highlightColor: AppColors.primary.withValues(alpha: 0.08),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (esAnterior) ...[
                  Icon(icono, size: 18, color: iconColor),
                  const SizedBox(width: 4),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: textColor,
                  ),
                ),
                if (!esAnterior) ...[
                  const SizedBox(width: 4),
                  Icon(icono, size: 18, color: iconColor),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ModalFiltrosSheet extends StatefulWidget {
  final CriterioOrdenCliente criterioActual;
  final bool ascendenteActual;
  final FiltroCarteraCliente carteraActual;
  final void Function(
    CriterioOrdenCliente criterio,
    bool ascendente,
    FiltroCarteraCliente cartera,
  ) onAplicar;
  final VoidCallback onRestablecer;

  const _ModalFiltrosSheet({
    required this.criterioActual,
    required this.ascendenteActual,
    required this.carteraActual,
    required this.onAplicar,
    required this.onRestablecer,
  });

  @override
  State<_ModalFiltrosSheet> createState() => _ModalFiltrosSheetState();
}

class _ModalFiltrosSheetState extends State<_ModalFiltrosSheet> {
  late CriterioOrdenCliente _criterio;
  late bool _ascendente;
  late FiltroCarteraCliente _cartera;

  @override
  void initState() {
    super.initState();
    _criterio = widget.criterioActual;
    _ascendente = widget.ascendenteActual;
    _cartera = widget.carteraActual;
  }

  bool get _esDefault =>
      _criterio == CriterioOrdenCliente.nombre &&
      _ascendente == true &&
      _cartera == FiltroCarteraCliente.todos;

  bool get _huboCambios =>
      _criterio != widget.criterioActual ||
      _ascendente != widget.ascendenteActual ||
      _cartera != widget.carteraActual;

  String _obtenerTextoExplicativoDireccion() {
    switch (_criterio) {
      case CriterioOrdenCliente.nombre:
        return _ascendente
            ? 'De la A a la Z'
            : 'De la Z a la A';
      case CriterioOrdenCliente.fechaRegistro:
        return _ascendente
            ? 'Clientes más antiguos primero'
            : 'Clientes más recientes primero';
      case CriterioOrdenCliente.montoDeuda:
        return _ascendente
            ? 'Menor deuda primero'
            : 'Mayor deuda primero';
    }
  }

  Widget _buildChipOpcion({
    required String label,
    required IconData icono,
    required bool seleccionado,
    required VoidCallback onTap,
  }) {
    final Color bgColor = seleccionado
        ? AppColors.primaryContainer.withValues(alpha: 0.45)
        : Colors.white;
    final Color borderColor = seleccionado ? AppColors.primary : AppColors.border;
    final Color textColor = seleccionado ? AppColors.primaryDark : AppColors.textSecondary;
    final Color iconColor = seleccionado ? AppColors.primary : AppColors.textSecondary;

    return Material(
      color: bgColor,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        splashColor: AppColors.primary.withValues(alpha: 0.15),
        highlightColor: AppColors.primary.withValues(alpha: 0.08),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: borderColor,
              width: seleccionado ? 1.5 : 1.0,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icono, size: 17, color: iconColor),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: seleccionado ? FontWeight.bold : FontWeight.w500,
                  color: textColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMitadToggle({
    required String label,
    required IconData icono,
    required bool esIzquierda,
    required bool seleccionado,
    required VoidCallback onTap,
  }) {
    final BorderRadius borderRadius = esIzquierda
        ? const BorderRadius.horizontal(left: Radius.circular(12))
        : const BorderRadius.horizontal(right: Radius.circular(12));

    final BoxBorder border;
    if (seleccionado) {
      border = Border.all(color: AppColors.primary, width: 1.5);
    } else {
      if (esIzquierda) {
        border = const Border(
          top: BorderSide(color: AppColors.border, width: 1.0),
          bottom: BorderSide(color: AppColors.border, width: 1.0),
          left: BorderSide(color: AppColors.border, width: 1.0),
        );
      } else {
        border = const Border(
          top: BorderSide(color: AppColors.border, width: 1.0),
          bottom: BorderSide(color: AppColors.border, width: 1.0),
          right: BorderSide(color: AppColors.border, width: 1.0),
        );
      }
    }

    final Color bgColor = seleccionado
        ? AppColors.primaryContainer.withValues(alpha: 0.45)
        : Colors.white;
    final Color textColor = seleccionado ? AppColors.primaryDark : AppColors.textSecondary;
    final Color iconColor = seleccionado ? AppColors.primary : AppColors.textSecondary;

    return Material(
      color: bgColor,
      borderRadius: borderRadius,
      child: InkWell(
        onTap: onTap,
        borderRadius: borderRadius,
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        splashColor: AppColors.primary.withValues(alpha: 0.15),
        highlightColor: AppColors.primary.withValues(alpha: 0.08),
        child: Container(
          height: 42,
          decoration: BoxDecoration(
            borderRadius: borderRadius,
            border: border,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icono, size: 17, color: iconColor),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: seleccionado ? FontWeight.bold : FontWeight.w500,
                  color: textColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final double bottomPadding = (mq.viewInsets.bottom > mq.viewPadding.bottom
            ? mq.viewInsets.bottom
            : mq.viewPadding.bottom) +
        20.0;

    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 16,
        bottom: bottomPadding,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: mq.size.height * 0.88,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Manija superior
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Cabecera con icono, título y botón circular de Restablecer (solo si fue modificado)
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: const BoxDecoration(
                      color: AppColors.primaryContainer,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.tune_rounded,
                      size: 22,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Filtros y Orden',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16.5,
                            color: AppColors.primaryDark,
                          ),
                        ),
                        Text(
                          'Personalizá la visualización de clientes',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (!_esDefault) ...[
                    const SizedBox(width: 8),
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: AppColors.primaryContainer.withValues(alpha: 0.5),
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: AppColors.primary.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Material(
                        color: Colors.transparent,
                        shape: const CircleBorder(),
                        child: InkWell(
                          onTap: () {
                            setState(() {
                              _criterio = CriterioOrdenCliente.nombre;
                              _ascendente = true;
                              _cartera = FiltroCarteraCliente.todos;
                            });
                          },
                          customBorder: const CircleBorder(),
                          hoverColor: Colors.transparent,
                          focusColor: Colors.transparent,
                          splashColor: AppColors.primary.withValues(alpha: 0.2),
                          highlightColor: AppColors.primary.withValues(alpha: 0.1),
                          child: const Icon(
                            Icons.restart_alt_rounded,
                            size: 19,
                            color: AppColors.primaryDark,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 20),

              // Sección 1: Criterio de Ordenamiento
              const Text(
                'Ordenar por',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _buildChipOpcion(
                    label: 'Alfabético',
                    icono: Icons.sort_by_alpha_rounded,
                    seleccionado: _criterio == CriterioOrdenCliente.nombre,
                    onTap: () {
                      setState(() {
                        _criterio = CriterioOrdenCliente.nombre;
                        _ascendente = true;
                      });
                    },
                  ),
                  _buildChipOpcion(
                    label: 'Fecha de Registro',
                    icono: Icons.calendar_today_rounded,
                    seleccionado: _criterio == CriterioOrdenCliente.fechaRegistro,
                    onTap: () {
                      setState(() {
                        _criterio = CriterioOrdenCliente.fechaRegistro;
                        _ascendente = false; // Más recientes por defecto
                      });
                    },
                  ),
                  _buildChipOpcion(
                    label: 'Monto de Deuda',
                    icono: Icons.payments_outlined,
                    seleccionado: _criterio == CriterioOrdenCliente.montoDeuda,
                    onTap: () {
                      setState(() {
                        _criterio = CriterioOrdenCliente.montoDeuda;
                        _ascendente = false; // Mayor deuda por defecto
                      });
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Alternador de Dirección Ascendente / Descendente (Píldora unificada continua)
              SizedBox(
                height: 42,
                child: Row(
                  children: [
                    Expanded(
                      child: _buildMitadToggle(
                        label: 'Ascendente',
                        icono: Icons.arrow_upward_rounded,
                        esIzquierda: true,
                        seleccionado: _ascendente,
                        onTap: () => setState(() => _ascendente = true),
                      ),
                    ),
                    Expanded(
                      child: _buildMitadToggle(
                        label: 'Descendente',
                        icono: Icons.arrow_downward_rounded,
                        esIzquierda: false,
                        seleccionado: !_ascendente,
                        onTap: () => setState(() => _ascendente = false),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),

              // Mensaje explicativo contextual con fondo gris
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.border.withValues(alpha: 0.6)),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.info_outline_rounded,
                      size: 15,
                      color: AppColors.textSecondary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _obtenerTextoExplicativoDireccion(),
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Sección 2: Estado de Cartera
              const Text(
                'Estado de Cartera',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _buildChipOpcion(
                    label: 'Todos los clientes',
                    icono: Icons.people_outline_rounded,
                    seleccionado: _cartera == FiltroCarteraCliente.todos,
                    onTap: () => setState(() => _cartera = FiltroCarteraCliente.todos),
                  ),
                  _buildChipOpcion(
                    label: 'Con préstamos activos',
                    icono: Icons.check_circle_outline_rounded,
                    seleccionado: _cartera == FiltroCarteraCliente.conPrestamosActivos,
                    onTap: () => setState(() => _cartera = FiltroCarteraCliente.conPrestamosActivos),
                  ),
                  _buildChipOpcion(
                    label: 'Sin préstamos activos',
                    icono: Icons.pause_circle_outline_rounded,
                    seleccionado: _cartera == FiltroCarteraCliente.sinPrestamosActivos,
                    onTap: () => setState(() => _cartera = FiltroCarteraCliente.sinPrestamosActivos),
                  ),
                ],
              ),
              const SizedBox(height: 24),

              // Botón primario: Aplicar Filtros (deshabilitado si no hubo cambios)
              Container(
                height: 48,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(14),
                  boxShadow: _huboCambios
                      ? [
                          BoxShadow(
                            color: AppColors.primary.withValues(alpha: 0.35),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ]
                      : null,
                ),
                child: Material(
                  color: _huboCambios
                      ? AppColors.primary
                      : AppColors.border.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(14),
                  child: InkWell(
                    onTap: _huboCambios
                        ? () {
                            widget.onAplicar(_criterio, _ascendente, _cartera);
                            Navigator.pop(context);
                          }
                        : null,
                    borderRadius: BorderRadius.circular(14),
                    hoverColor: Colors.transparent,
                    focusColor: Colors.transparent,
                    splashColor: Colors.white24,
                    highlightColor: Colors.white12,
                    child: Center(
                      child: Text(
                        'Aplicar Filtros',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.bold,
                          color: _huboCambios ? Colors.white : AppColors.textMuted,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

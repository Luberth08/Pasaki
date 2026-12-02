import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/di/service_locator.dart';
import '../../../core/domain/money.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/models/movimiento_caja.dart';
import '../../../domain/models/tipo_movimiento.dart';
import '../../widgets/app_toast.dart';
import '../prestamos/detalle_prestamo_screen.dart';

enum PeriodoCaja { hoy, ayer, estaSemana, esteMes }
enum FiltroTipoCaja { todos, cobros, desembolsos }

class MovimientosCajaScreen extends StatefulWidget {
  const MovimientosCajaScreen({super.key});

  @override
  State<MovimientosCajaScreen> createState() => _MovimientosCajaScreenState();
}

class _MovimientosCajaScreenState extends State<MovimientosCajaScreen> {
  PeriodoCaja _periodoSeleccionado = PeriodoCaja.hoy;
  FiltroTipoCaja _filtroTipo = FiltroTipoCaja.todos;

  bool _cargando = true;
  List<MovimientoCaja> _movimientos = [];

  @override
  void initState() {
    super.initState();
    _cargarMovimientos();
  }

  (DateTime desde, DateTime hasta) _calcularRangoFechas() {
    final now = DateTime.now();
    switch (_periodoSeleccionado) {
      case PeriodoCaja.hoy:
        return (
          DateTime(now.year, now.month, now.day, 0, 0, 0),
          DateTime(now.year, now.month, now.day, 23, 59, 59),
        );
      case PeriodoCaja.ayer:
        final ayer = now.subtract(const Duration(days: 1));
        return (
          DateTime(ayer.year, ayer.month, ayer.day, 0, 0, 0),
          DateTime(ayer.year, ayer.month, ayer.day, 23, 59, 59),
        );
      case PeriodoCaja.estaSemana:
        final diasDesdeLunes = now.weekday - 1;
        final lunes = now.subtract(Duration(days: diasDesdeLunes));
        return (
          DateTime(lunes.year, lunes.month, lunes.day, 0, 0, 0),
          DateTime(now.year, now.month, now.day, 23, 59, 59),
        );
      case PeriodoCaja.esteMes:
        return (
          DateTime(now.year, now.month, 1, 0, 0, 0),
          DateTime(now.year, now.month, now.day, 23, 59, 59),
        );
    }
  }

  Future<void> _cargarMovimientos() async {
    setState(() => _cargando = true);
    try {
      final (desde, hasta) = _calcularRangoFechas();
      final resultados = await ServiceLocator.obtenerFlujoCaja.execute(
        desde: desde,
        hasta: hasta,
      );
      if (mounted) {
        setState(() {
          _movimientos = resultados;
          _cargando = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => _cargando = false);
        AppToast.mostrarError(
          context: context,
          titulo: 'Error al cargar caja',
          mensaje: 'No se pudo obtener el flujo de caja: $e',
        );
      }
    }
  }

  Money get _totalIngresos {
    int totalCents = 0;
    for (final m in _movimientos) {
      if (m.esIngreso) totalCents += m.monto.cents;
    }
    return Money.fromCents(totalCents);
  }

  Money get _totalEgresos {
    int totalCents = 0;
    for (final m in _movimientos) {
      if (!m.esIngreso) totalCents += m.monto.cents;
    }
    return Money.fromCents(totalCents);
  }

  Money get _balanceNeto => Money.fromCents(_totalIngresos.cents - _totalEgresos.cents);

  int get _conteoCobros => _movimientos.where((m) => m.esIngreso).length;
  int get _conteoDesembolsos => _movimientos.where((m) => !m.esIngreso).length;

  List<MovimientoCaja> get _movimientosFiltrados {
    switch (_filtroTipo) {
      case FiltroTipoCaja.todos:
        return _movimientos;
      case FiltroTipoCaja.cobros:
        return _movimientos.where((m) => m.esIngreso).toList();
      case FiltroTipoCaja.desembolsos:
        return _movimientos.where((m) => !m.esIngreso).toList();
    }
  }

  String _etiquetaPeriodoActual() {
    switch (_periodoSeleccionado) {
      case PeriodoCaja.hoy:
        return 'Hoy';
      case PeriodoCaja.ayer:
        return 'Ayer';
      case PeriodoCaja.estaSemana:
        return 'Esta Semana';
      case PeriodoCaja.esteMes:
        return 'Este Mes';
    }
  }

  Future<void> _compartirArqueo() async {
    final (desde, hasta) = _calcularRangoFechas();
    final fechaStr = '${desde.day.toString().padLeft(2, '0')}/${desde.month.toString().padLeft(2, '0')}/${desde.year}';
    final balanceSigno = _balanceNeto.cents >= 0 ? '+' : '';

    final buffer = StringBuffer();
    buffer.writeln('📊 *ARQUEO DE CAJA - PASAKI*');
    buffer.writeln('📅 Período: ${_etiquetaPeriodoActual()} ($fechaStr)');
    buffer.writeln('━━━━━━━━━━━━━━━━━━━━');
    buffer.writeln('🟢 *Cobros recibidos:* ${_totalIngresos.formatBs()} ($_conteoCobros)');
    buffer.writeln('🔴 *Desembolsos:* ${_totalEgresos.formatBs()} ($_conteoDesembolsos)');
    buffer.writeln('━━━━━━━━━━━━━━━━━━━━');
    buffer.writeln('💰 *BALANCE NETO:* $balanceSigno${_balanceNeto.formatBs()}');
    buffer.writeln('━━━━━━━━━━━━━━━━━━━━');
    buffer.writeln('_Reporte de flujo de efectivo generado por PasaKi_');

    final texto = buffer.toString();
    try {
      await SharePlus.instance.share(ShareParams(text: texto));
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: texto));
      if (mounted) {
        AppToast.mostrarExito(
          context: context,
          titulo: 'Copiado al Portapapeles',
          mensaje: 'El arqueo de caja fue copiado para compartir.',
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        title: const Text(
          'Flujo de Caja',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        actions: [
          IconButton(
            tooltip: 'Compartir Arqueo',
            icon: const Icon(Icons.share_outlined),
            onPressed: _movimientos.isEmpty ? null : _compartirArqueo,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _cargarMovimientos,
        color: AppColors.primary,
        child: _cargando
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.primary),
              )
            : CustomScrollView(
                slivers: [
                  // 1. Selector rápido de períodos
                  SliverToBoxAdapter(
                    child: _buildSelectorPeriodos(),
                  ),

                  // 2. Tarjeta Hero de Arqueo en Tiempo Real
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: _buildHeroTarjetaArqueo(),
                    ),
                  ),

                  // 3. Filtros por Tipo (Todos, Cobros, Desembolsos)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      child: _buildFiltrosTipo(),
                    ),
                  ),

                  // 4. Lista de Movimientos agrupados por día o Empty State
                  if (_movimientosFiltrados.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _buildEmptyState(),
                    )
                  else
                    ..._buildSliversMovimientosAgrupados(),

                  const SliverToBoxAdapter(
                    child: SizedBox(height: 32),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildSelectorPeriodos() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      child: Row(
        children: [
          _buildChipPeriodo(PeriodoCaja.hoy, 'Hoy'),
          const SizedBox(width: 8),
          _buildChipPeriodo(PeriodoCaja.ayer, 'Ayer'),
          const SizedBox(width: 8),
          _buildChipPeriodo(PeriodoCaja.estaSemana, 'Esta Semana'),
          const SizedBox(width: 8),
          _buildChipPeriodo(PeriodoCaja.esteMes, 'Este Mes'),
        ],
      ),
    );
  }

  Widget _buildChipPeriodo(PeriodoCaja periodo, String etiqueta) {
    final esActivo = _periodoSeleccionado == periodo;
    return ChoiceChip(
      label: Text(etiqueta),
      selected: esActivo,
      onSelected: (val) {
        if (val) {
          setState(() => _periodoSeleccionado = periodo);
          _cargarMovimientos();
        }
      },
      selectedColor: AppColors.primary,
      backgroundColor: AppColors.surfaceSubtle,
      labelStyle: TextStyle(
        color: esActivo ? Colors.white : AppColors.textPrimary,
        fontWeight: esActivo ? FontWeight.bold : FontWeight.w500,
        fontSize: 13,
      ),
      side: BorderSide(
        color: esActivo ? AppColors.primary : AppColors.border,
      ),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
    );
  }

  Widget _buildHeroTarjetaArqueo() {
    final esPositivo = _balanceNeto.cents >= 0;
    final balanceSigno = esPositivo ? '+' : '';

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
            color: AppColors.primaryDark.withValues(alpha: 0.22),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'BALANCE NETO EN CAJA',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.8,
                  color: Colors.white.withValues(alpha: 0.8),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  _etiquetaPeriodoActual(),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '$balanceSigno${_balanceNeto.formatBs()}',
            style: TextStyle(
              fontSize: 30,
              fontWeight: FontWeight.w900,
              color: esPositivo ? const Color(0xFF34D399) : const Color(0xFFF87171),
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.2),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                // Cobros
                Expanded(
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: AppColors.pago.withValues(alpha: 0.25),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.south_west_rounded,
                          size: 16,
                          color: Color(0xFF34D399),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Cobros ($_conteoCobros)',
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.white.withValues(alpha: 0.75),
                              ),
                            ),
                            Text(
                              _totalIngresos.formatBs(),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Container(
                  height: 30,
                  width: 1,
                  color: Colors.white.withValues(alpha: 0.18),
                  margin: const EdgeInsets.symmetric(horizontal: 8),
                ),
                // Desembolsos
                Expanded(
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: const Color(0xFFEF4444).withValues(alpha: 0.25),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.north_east_rounded,
                          size: 16,
                          color: Color(0xFFF87171),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Desembolsos ($_conteoDesembolsos)',
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.white.withValues(alpha: 0.75),
                              ),
                            ),
                            Text(
                              _totalEgresos.formatBs(),
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFiltrosTipo() {
    return Row(
      children: [
        _buildSegmentoTipo(FiltroTipoCaja.todos, 'Todos (${_movimientos.length})'),
        const SizedBox(width: 8),
        _buildSegmentoTipo(FiltroTipoCaja.cobros, 'Cobros ($_conteoCobros)'),
        const SizedBox(width: 8),
        _buildSegmentoTipo(FiltroTipoCaja.desembolsos, 'Desembolsos ($_conteoDesembolsos)'),
      ],
    );
  }

  Widget _buildSegmentoTipo(FiltroTipoCaja tipo, String label) {
    final esActivo = _filtroTipo == tipo;
    return Expanded(
      child: InkWell(
        onTap: () => setState(() => _filtroTipo = tipo),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            color: esActivo ? AppColors.primaryContainer : AppColors.surfaceSubtle,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: esActivo ? AppColors.primary : AppColors.border,
            ),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: esActivo ? FontWeight.bold : FontWeight.w500,
              color: esActivo ? AppColors.onPrimaryContainer : AppColors.textSecondary,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }

  List<Widget> _buildSliversMovimientosAgrupados() {
    // Agrupar movimientos por día calendario
    final Map<DateTime, List<MovimientoCaja>> grupos = {};
    for (final m in _movimientosFiltrados) {
      final diaKey = DateTime(m.fechaDateTime.year, m.fechaDateTime.month, m.fechaDateTime.day);
      grupos.putIfAbsent(diaKey, () => []).add(m);
    }

    final keysOrdenadas = grupos.keys.toList()..sort((a, b) => b.compareTo(a));

    final slivers = <Widget>[];

    for (final dia in keysOrdenadas) {
      final itemsDia = grupos[dia]!;

      // Header del día con neto diario
      int netoDiaCents = 0;
      for (final it in itemsDia) {
        netoDiaCents += it.esIngreso ? it.monto.cents : -it.monto.cents;
      }
      final netoDia = Money.fromCents(netoDiaCents);
      final signo = netoDia.cents >= 0 ? '+' : '';

      slivers.add(
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _formatearEncabezadoFecha(dia),
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: AppColors.textSecondary,
                    letterSpacing: 0.2,
                  ),
                ),
                Text(
                  'Neto: $signo${netoDia.formatBs()}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: netoDia.cents >= 0 ? AppColors.pago : const Color(0xFFE11D48),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      // Tarjetas de movimientos del día
      slivers.add(
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                final mov = itemsDia[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _buildTarjetaMovimientoCaja(mov),
                );
              },
              childCount: itemsDia.length,
            ),
          ),
        ),
      );
    }

    return slivers;
  }

  Widget _buildTarjetaMovimientoCaja(MovimientoCaja m) {
    final esCobro = m.esIngreso;
    final colorPrincipal = esCobro ? AppColors.pago : const Color(0xFFE11D48);
    final colorFondoIcono = esCobro ? AppColors.pagoContainer : const Color(0xFFFFE4E6);
    final icono = esCobro ? Icons.south_west_rounded : Icons.north_east_rounded;
    final signo = esCobro ? '+' : '-';

    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: () {
            Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => DetallePrestamoScreen(prestamoId: m.prestamoId),
              ),
            ).then((_) => _cargarMovimientos());
          },
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Ícono circular semántico
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: colorFondoIcono,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icono, color: colorPrincipal, size: 22),
                ),
                const SizedBox(width: 12),

                // Contenido central: Cliente + detalle
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              m.nombreVisual,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceSubtle,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: AppColors.border),
                            ),
                            child: Text(
                              '#${m.prestamoId}',
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        m.detalle.isNotEmpty
                            ? m.detalle
                            : (esCobro ? 'Cobro registrado' : 'Desembolso entregado'),
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),

                // Monto prominente y hora
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '$signo${m.monto.formatBs()}',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w900,
                        color: colorPrincipal,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _formatearHora(m.fechaDateTime),
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.textSecondary,
                        fontWeight: FontWeight.w500,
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

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(22),
              decoration: const BoxDecoration(
                color: AppColors.surfaceSubtle,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.account_balance_wallet_outlined,
                size: 48,
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'Sin movimientos en este período',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.bold,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'No se registraron cobros ni desembolsos de efectivo en las fechas seleccionadas.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }

  String _formatearEncabezadoFecha(DateTime dt) {
    final now = DateTime.now();
    final hoy = DateTime(now.year, now.month, now.day);
    final ayer = hoy.subtract(const Duration(days: 1));

    const meses = ['Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun', 'Jul', 'Ago', 'Sep', 'Oct', 'Nov', 'Dic'];
    const diasSemana = ['Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo'];

    if (dt == hoy) {
      return 'Hoy, ${dt.day} de ${meses[dt.month - 1]}';
    } else if (dt == ayer) {
      return 'Ayer, ${dt.day} de ${meses[dt.month - 1]}';
    } else {
      final diaNom = diasSemana[dt.weekday - 1];
      return '$diaNom, ${dt.day} de ${meses[dt.month - 1]} ${dt.year}';
    }
  }

  String _formatearHora(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }
}

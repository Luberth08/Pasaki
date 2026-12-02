import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/di/service_locator.dart';
import '../../../core/domain/money.dart';
import '../../../core/services/comunicacion_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/models/cliente.dart';
import '../../../domain/models/prestamo.dart';
import '../../../domain/models/tipo_movimiento.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/whatsapp_icon.dart';
import '../prestamos/crear_prestamo_screen.dart';
import '../prestamos/detalle_prestamo_screen.dart';
import 'editar_cliente_screen.dart';

enum FiltroPrestamosFicha {
  todos,
  enMora,
  alDia,
  activos,
  liquidados,
}

class DetalleClienteScreen extends StatefulWidget {
  final int clienteId;

  const DetalleClienteScreen({super.key, required this.clienteId});

  @override
  State<DetalleClienteScreen> createState() => _DetalleClienteScreenState();
}

class _DetalleClienteScreenState extends State<DetalleClienteScreen>
    with SingleTickerProviderStateMixin {
  Cliente? _cliente;
  List<Prestamo> _prestamos = [];
  List<Prestamo> _prestamosGarantizados = [];
  bool _cargando = true;
  bool _mostrarTodosContactos = false;
  bool _mostrarDetallesCompletos = false;
  FiltroPrestamosFicha _filtroPrestamos = FiltroPrestamosFicha.todos;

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
    super.dispose();
  }

  Future<void> _cargarDatos() async {
    final cliente = await ServiceLocator.clienteRepo.obtenerPorId(widget.clienteId);
    final prestamos = await ServiceLocator.prestamoRepo.obtenerPorCliente(widget.clienteId);
    final prestamosGarantizados = await ServiceLocator.garanteRepo.obtenerPrestamosGarantizadosPorCliente(widget.clienteId);

    if (mounted) {
      setState(() {
        _cliente = cliente;
        _prestamos = prestamos;
        _prestamosGarantizados = prestamosGarantizados;
        _cargando = false;
        if (_filtroPrestamos == FiltroPrestamosFicha.enMora) {
          final hayMora = prestamos.any((p) => p.isActivo && p.saldoActual.saldoInteres.isPositive);
          if (!hayMora) {
            _filtroPrestamos = FiltroPrestamosFicha.todos;
          }
        }
      });
    }
  }

  String _formatearFechaHora(int millis, [int? fallbackCreatedAt]) {
    final dt = DateTime.fromMillisecondsSinceEpoch(millis);
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = dt.year.toString();

    DateTime dtHora = dt;
    if (dt.hour == 0 && dt.minute == 0 && fallbackCreatedAt != null) {
      dtHora = DateTime.fromMillisecondsSinceEpoch(fallbackCreatedAt);
    }

    final h = dtHora.hour.toString().padLeft(2, '0');
    final min = dtHora.minute.toString().padLeft(2, '0');
    return '$d/$m/$y • $h:$min';
  }

  Future<void> _editarCliente() async {
    if (_cliente == null) return;
    final modificado = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => EditarClienteScreen(cliente: _cliente!),
      ),
    );
    if (modificado == true) {
      _cargarDatos();
    }
  }

  Future<void> _confirmarEliminarCliente() async {
    if (_cliente == null) return;
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: AppColors.mora),
            SizedBox(width: 8),
            Text('¿Eliminar Cliente?', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
          ],
        ),
        content: Text(
          'Esta acción eliminará definitivamente a "${_cliente!.nombreVisual}" del sistema. Solo es posible si no tiene préstamos ni historial asociado.',
          style: const TextStyle(fontSize: 14, color: AppColors.textSecondary, height: 1.4),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        actions: [
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              side: const BorderSide(color: AppColors.border),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar', style: TextStyle(color: AppColors.textSecondary)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.mora,
              foregroundColor: Colors.white,
              elevation: 2,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );

    if (confirmar != true) return;

    try {
      await ServiceLocator.eliminarCliente.execute(_cliente!.id!);
      if (mounted) {
        AppToast.mostrarExito(
          context: context,
          titulo: 'Cliente eliminado',
          mensaje: 'Se eliminó la ficha de ${_cliente!.nombreVisual}.',
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        AppToast.mostrarError(
          context: context,
          titulo: 'No se pudo eliminar',
          mensaje: e.toString().replaceAll("Exception: ", "").replaceAll("StateError: ", ""),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_cargando) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Ficha de Cliente', style: TextStyle(fontWeight: FontWeight.bold)),
          centerTitle: true,
        ),
        body: _buildSkeleton(),
      );
    }

    if (_cliente == null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Ficha de Cliente', style: TextStyle(fontWeight: FontWeight.bold)),
          centerTitle: true,
        ),
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.person_off_outlined, size: 54, color: AppColors.textMuted),
              const SizedBox(height: 12),
              const Text('Cliente no encontrado', style: TextStyle(color: AppColors.textMuted, fontSize: 16)),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => Navigator.pop(context),
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: const Text('Volver', style: TextStyle(color: Colors.white)),
              ),
            ],
          ),
        ),
      );
    }

    final prestamosActivos = _prestamos.where((p) => p.isActivo).toList();
    Money totalCapital = Money.zero;
    Money totalInteres = Money.zero;
    bool tieneMoraGlobal = false;

    for (final p in prestamosActivos) {
      totalCapital = totalCapital + p.saldoActual.saldoCapital;
      totalInteres = totalInteres + p.saldoActual.saldoInteres;
      if (p.saldoActual.saldoInteres.isPositive) {
        tieneMoraGlobal = true;
      }
    }
    final Money deudaTotal = totalCapital + totalInteres;
    final bool puedeEliminar = _prestamos.isEmpty && _prestamosGarantizados.isEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Ficha de Cliente', style: TextStyle(fontWeight: FontWeight.bold)),
        centerTitle: true,
        actions: [
          IconButton(
            icon: const Icon(Icons.edit_outlined),
            tooltip: 'Editar cliente',
            onPressed: _editarCliente,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _cargarDatos,
        color: AppColors.primary,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Tarjeta de Perfil e Identidad
              _buildPerfilCard(tieneMoraGlobal, prestamosActivos.isNotEmpty),
              const SizedBox(height: 14),

              // 2. Tarjeta de Resumen Financiero Consolidado
              _buildResumenFinancieroCard(
                deudaTotal: deudaTotal,
                totalCapital: totalCapital,
                totalInteres: totalInteres,
                activosCount: prestamosActivos.length,
                tieneMoraGlobal: tieneMoraGlobal,
              ),
              const SizedBox(height: 20),

              // 3. Sección de Préstamos del Cliente
              _buildPrestamosSection(),

              // 4. Botón de Eliminar al fondo (solo si es eliminable)
              if (puedeEliminar) ...[
                const SizedBox(height: 28),
                Center(
                  child: TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.mora,
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    ),
                    icon: const Icon(Icons.delete_outline, size: 20),
                    label: const Text(
                      'Eliminar Ficha de Cliente',
                      style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
                    ),
                    onPressed: _confirmarEliminarCliente,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPerfilCard(bool tieneMoraGlobal, bool tienePrestamosActivos) {
    final bool tieneDatosAdicionales = (_cliente!.ci != null && _cliente!.ci!.isNotEmpty) ||
        (_cliente!.direccion != null && _cliente!.direccion!.isNotEmpty) ||
        _cliente!.ingresoMensual != null ||
        _cliente!.contactos.isNotEmpty;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tieneMoraGlobal ? AppColors.mora.withValues(alpha: 0.35) : AppColors.border,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Fila principal: Avatar + Nombre + Contacto Principal
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: tieneMoraGlobal
                      ? AppColors.moraLight
                      : (tienePrestamosActivos ? AppColors.accentLight : AppColors.surfaceSubtle),
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Text(
                    _cliente!.nombre[0].toUpperCase(),
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                      color: tieneMoraGlobal
                          ? AppColors.mora
                          : (tienePrestamosActivos ? AppColors.primary : AppColors.textSecondary),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _cliente!.nombreCompleto,
                      style: const TextStyle(
                        fontSize: 17.5,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primaryDark,
                      ),
                    ),
                    if (_cliente!.alias != null && _cliente!.alias!.isNotEmpty) ...[
                      const SizedBox(height: 1),
                      Text(
                        '"${_cliente!.alias}"',
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),

                    // Fila de Teléfono Principal con WhatsApp y Llamada directa
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          onTap: () => ComunicacionService.copiarTelefono(
                            telefono: _cliente!.telefonoPrincipal,
                            nombreVisual: _cliente!.nombreVisual,
                          ),
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.phone_outlined, size: 14, color: AppColors.textSecondary),
                                const SizedBox(width: 4),
                                Text(
                                  _cliente!.telefonoPrincipal,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _buildMiniAccion(
                          child: WhatsAppIcon(
                            size: 14,
                            color: tieneMoraGlobal ? AppColors.mora : AppColors.primaryDark,
                          ),
                          backgroundColor: tieneMoraGlobal
                              ? AppColors.moraLight
                              : AppColors.primaryContainer.withValues(alpha: 0.5),
                          tooltip: 'WhatsApp a ${_cliente!.nombreVisual}',
                          onTap: () => ComunicacionService.abrirWhatsApp(
                            telefono: _cliente!.telefonoPrincipal,
                            nombreVisual: _cliente!.nombreVisual,
                          ),
                        ),
                        const SizedBox(width: 6),
                        _buildMiniAccion(
                          child: Icon(
                            Icons.call_outlined,
                            size: 14,
                            color: tieneMoraGlobal ? AppColors.mora : AppColors.primaryDark,
                          ),
                          backgroundColor: tieneMoraGlobal
                              ? AppColors.moraLight
                              : AppColors.primaryContainer.withValues(alpha: 0.5),
                          tooltip: 'Llamar a ${_cliente!.nombreVisual}',
                          onTap: () => ComunicacionService.llamarTelefono(
                            telefono: _cliente!.telefonoPrincipal,
                            nombreVisual: _cliente!.nombreVisual,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Botón sutil para ver/ocultar información secundaria
          if (tieneDatosAdicionales) ...[
            const SizedBox(height: 10),
            InkWell(
              onTap: () => setState(() => _mostrarDetallesCompletos = !_mostrarDetallesCompletos),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _mostrarDetallesCompletos ? 'Ocultar información adicional' : 'Ver más información',
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      _mostrarDetallesCompletos ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: AppColors.primary,
                    ),
                  ],
                ),
              ),
            ),
          ],

          // Bloque expandible de detalles
          if (_mostrarDetallesCompletos) ...[
            // Metadatos adicionales (CI, Dirección, Ingreso)
            if (_cliente!.ci != null || _cliente!.direccion != null || _cliente!.ingresoMensual != null) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1, color: AppColors.border),
              ),
              Wrap(
                spacing: 16,
                runSpacing: 8,
                children: [
                  if (_cliente!.ci != null && _cliente!.ci!.isNotEmpty)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.badge_outlined, size: 14, color: AppColors.textMuted),
                        const SizedBox(width: 4),
                        Text(
                          'CI: ${_cliente!.ci}',
                          style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  if (_cliente!.direccion != null && _cliente!.direccion!.isNotEmpty)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.location_on_outlined, size: 14, color: AppColors.textMuted),
                        const SizedBox(width: 4),
                        Text(
                          _cliente!.direccion!,
                          style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  if (_cliente!.ingresoMensual != null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.attach_money_rounded, size: 14, color: AppColors.textMuted),
                        const SizedBox(width: 4),
                        Text(
                          'Ingreso: ${_cliente!.ingresoMensual!.formatBs()}',
                          style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                ],
              ),
            ],

            // Contactos Secundarios (Garantes, familiares, etc.)
            if (_cliente!.contactos.isNotEmpty) ...[
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1, color: AppColors.border),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Teléfonos Secundarios (${_cliente!.contactos.length})',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                  ),
                  if (_cliente!.contactos.length > 2)
                    InkWell(
                      onTap: () => setState(() => _mostrarTodosContactos = !_mostrarTodosContactos),
                      borderRadius: BorderRadius.circular(4),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                        child: Text(
                          _mostrarTodosContactos ? 'Ver menos' : '+ Ver ${_cliente!.contactos.length - 2} más',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              ...(_mostrarTodosContactos ? _cliente!.contactos : _cliente!.contactos.take(2)).map((c) {
                final nombreContacto = c.etiqueta != null && c.etiqueta!.isNotEmpty
                    ? '${_cliente!.nombreVisual} (${c.etiqueta})'
                    : _cliente!.nombreVisual;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    children: [
                      const Icon(Icons.phone_outlined, size: 13, color: AppColors.textSecondary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: InkWell(
                          onTap: () => ComunicacionService.copiarTelefono(
                            telefono: c.telefono,
                            nombreVisual: nombreContacto,
                          ),
                          child: Text(
                            '${c.telefono} ${c.etiqueta != null && c.etiqueta!.isNotEmpty ? "(${c.etiqueta})" : ""}',
                            style: const TextStyle(fontSize: 12.5, color: AppColors.textPrimary, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ),
                      _buildMiniAccion(
                        child: WhatsAppIcon(
                          size: 13,
                          color: tieneMoraGlobal ? AppColors.mora : AppColors.primaryDark,
                        ),
                        backgroundColor: tieneMoraGlobal
                            ? AppColors.moraLight
                            : AppColors.primaryContainer.withValues(alpha: 0.5),
                        tooltip: 'WhatsApp a $nombreContacto',
                        onTap: () => ComunicacionService.abrirWhatsApp(
                          telefono: c.telefono,
                          nombreVisual: nombreContacto,
                        ),
                      ),
                      const SizedBox(width: 6),
                      _buildMiniAccion(
                        child: Icon(
                          Icons.call_outlined,
                          size: 13,
                          color: tieneMoraGlobal ? AppColors.mora : AppColors.primaryDark,
                        ),
                        backgroundColor: tieneMoraGlobal
                            ? AppColors.moraLight
                            : AppColors.primaryContainer.withValues(alpha: 0.5),
                        tooltip: 'Llamar a $nombreContacto',
                        onTap: () => ComunicacionService.llamarTelefono(
                          telefono: c.telefono,
                          nombreVisual: nombreContacto,
                        ),
                      ),
                    ],
                  ),
                );
              }),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildResumenFinancieroCard({
    required Money deudaTotal,
    required Money totalCapital,
    required Money totalInteres,
    required int activosCount,
    required bool tieneMoraGlobal,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tieneMoraGlobal ? AppColors.mora.withValues(alpha: 0.35) : AppColors.border,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Estado Financiero Consolidado',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textSecondary,
                  letterSpacing: 0.2,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: tieneMoraGlobal
                      ? AppColors.moraLight
                      : (activosCount > 0 ? AppColors.accentLight : AppColors.surfaceSubtle),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: tieneMoraGlobal
                        ? AppColors.mora.withValues(alpha: 0.3)
                        : (activosCount > 0 ? AppColors.primary.withValues(alpha: 0.3) : AppColors.border),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      tieneMoraGlobal
                          ? Icons.warning_amber_rounded
                          : (activosCount > 0 ? Icons.check_circle_outline_rounded : Icons.check_rounded),
                      size: 11,
                      color: tieneMoraGlobal
                          ? AppColors.mora
                          : (activosCount > 0 ? AppColors.primary : AppColors.textSecondary),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      tieneMoraGlobal ? 'EN MORA' : (activosCount > 0 ? 'AL DÍA' : 'SIN DEUDA'),
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.bold,
                        color: tieneMoraGlobal
                            ? AppColors.mora
                            : (activosCount > 0 ? AppColors.primary : AppColors.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            deudaTotal.formatBs(),
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.bold,
              color: tieneMoraGlobal ? AppColors.mora : AppColors.primaryDark,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Capital Pendiente',
                        style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        totalCapital.formatBs(),
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primaryDark,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(width: 1, height: 28, color: AppColors.border),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Interés por Cobrar',
                        style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        totalInteres.formatBs(),
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: tieneMoraGlobal ? AppColors.mora : AppColors.primaryDark,
                        ),
                      ),
                    ],
                  ),
                ),
                Container(width: 1, height: 28, color: AppColors.border),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Préstamos Activos',
                        style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '$activosCount',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primaryDark,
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

  Widget _buildPrestamosSection() {
    final moraCount = _prestamos.where((p) => p.isActivo && p.saldoActual.saldoInteres.isPositive).length;
    final alDiaCount = _prestamos.where((p) => p.isActivo && !p.saldoActual.saldoInteres.isPositive).length;
    final activosCount = _prestamos.where((p) => p.isActivo).length;
    final liquidadosCount = _prestamos.where((p) => p.isLiquidado).length;

    final prestamosFiltrados = _prestamos.where((p) {
      switch (_filtroPrestamos) {
        case FiltroPrestamosFicha.todos:
          return true;
        case FiltroPrestamosFicha.enMora:
          return p.isActivo && p.saldoActual.saldoInteres.isPositive;
        case FiltroPrestamosFicha.alDia:
          return p.isActivo && !p.saldoActual.saldoInteres.isPositive;
        case FiltroPrestamosFicha.activos:
          return p.isActivo;
        case FiltroPrestamosFicha.liquidados:
          return p.isLiquidado;
      }
    }).toList()
      ..sort((a, b) {
        // Criterio 1: Urgencia Operativa
        int prioridad(Prestamo p) {
          if (p.isLiquidado) return 3;
          if (p.saldoActual.saldoInteres.isPositive) return 1; // En mora
          return 2; // Al día
        }

        final prioA = prioridad(a);
        final prioB = prioridad(b);

        if (prioA != prioB) {
          return prioA.compareTo(prioB);
        }

        return b.fechaInicio.compareTo(a.fechaInicio);
      });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Préstamos del Cliente (${_prestamos.length})',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
            ),
            ElevatedButton.icon(
              onPressed: () async {
                final nuevo = await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => CrearPrestamoScreen(clientePreseleccionado: _cliente),
                  ),
                );
                if (nuevo != null) {
                  _cargarDatos();
                }
              },
              icon: const Icon(Icons.add, size: 16, color: Colors.white),
              label: const Text('Nuevo Préstamo', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13)),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                elevation: 1,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        if (_prestamos.isNotEmpty) ...[
          _buildCapsulasFiltro(
            moraCount: moraCount,
            alDiaCount: alDiaCount,
            activosCount: activosCount,
            liquidadosCount: liquidadosCount,
          ),
          const SizedBox(height: 12),
        ],

        if (_prestamos.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: const Center(
              child: Text(
                'Este cliente no tiene préstamos registrados aún.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 13.5),
              ),
            ),
          )
        else if (prestamosFiltrados.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: AppColors.border),
            ),
            child: const Center(
              child: Text(
                'No hay préstamos en esta categoría.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 13.5),
              ),
            ),
          )
        else
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: prestamosFiltrados.length,
            separatorBuilder: (_, _) => const SizedBox(height: 10),
            itemBuilder: (ctx, i) => _buildPrestamoCard(prestamosFiltrados[i]),
          ),
      ],
    );
  }

  Widget _buildCapsulasFiltro({
    required int moraCount,
    required int alDiaCount,
    required int activosCount,
    required int liquidadosCount,
  }) {
    if (moraCount > 0) {
      return SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        child: Row(
          children: [
            _buildFilterTab(
              label: 'Todos (${_prestamos.length})',
              selected: _filtroPrestamos == FiltroPrestamosFicha.todos,
              onTap: () => setState(() => _filtroPrestamos = FiltroPrestamosFicha.todos),
            ),
            const SizedBox(width: 8),
            _buildFilterTab(
              label: 'En Mora ($moraCount)',
              selected: _filtroPrestamos == FiltroPrestamosFicha.enMora,
              isMora: true,
              hasMoraAlert: true,
              onTap: () => setState(() => _filtroPrestamos = FiltroPrestamosFicha.enMora),
            ),
            const SizedBox(width: 8),
            _buildFilterTab(
              label: 'Al día ($alDiaCount)',
              selected: _filtroPrestamos == FiltroPrestamosFicha.alDia,
              onTap: () => setState(() => _filtroPrestamos = FiltroPrestamosFicha.alDia),
            ),
            const SizedBox(width: 8),
            _buildFilterTab(
              label: 'Liquidados ($liquidadosCount)',
              selected: _filtroPrestamos == FiltroPrestamosFicha.liquidados,
              onTap: () => setState(() => _filtroPrestamos = FiltroPrestamosFicha.liquidados),
            ),
          ],
        ),
      );
    }

    return Row(
      children: [
        Expanded(
          child: _buildFilterTab(
            label: 'Todos (${_prestamos.length})',
            selected: _filtroPrestamos == FiltroPrestamosFicha.todos,
            onTap: () => setState(() => _filtroPrestamos = FiltroPrestamosFicha.todos),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildFilterTab(
            label: 'Activos ($activosCount)',
            selected: _filtroPrestamos == FiltroPrestamosFicha.activos,
            onTap: () => setState(() => _filtroPrestamos = FiltroPrestamosFicha.activos),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _buildFilterTab(
            label: 'Liquidados ($liquidadosCount)',
            selected: _filtroPrestamos == FiltroPrestamosFicha.liquidados,
            onTap: () => setState(() => _filtroPrestamos = FiltroPrestamosFicha.liquidados),
          ),
        ),
      ],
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
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: backgroundColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor),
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
    final saldo = p.saldoActual;
    final tieneMora = saldo.saldoInteres.isPositive;

    // Buscar nota de desembolso inicial en los movimientos contables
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

    final tituloPrestamo = (notaDesembolso != null && notaDesembolso.isNotEmpty)
        ? notaDesembolso
        : 'Préstamo #${p.id ?? ''} • ${p.capitalInicial.formatBs()}';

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
          child: Padding(
            padding: const EdgeInsets.all(15),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: p.isLiquidado
                        ? AppColors.surfaceSubtle
                        : (tieneMora ? AppColors.moraLight : AppColors.accentLight),
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: Icon(
                      p.isLiquidado ? Icons.check_circle_outline_rounded : Icons.monetization_on_outlined,
                      size: 22,
                      color: p.isLiquidado
                          ? AppColors.textSecondary
                          : (tieneMora ? AppColors.mora : AppColors.primary),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tituloPrestamo,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14.5,
                          color: AppColors.primaryDark,
                        ),
                      ),
                      const SizedBox(height: 2),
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
                        'Capital: ${p.capitalInicial.formatBs()} • ${p.tasa.porcentaje}% ${p.tasa.periodo.etiqueta.toLowerCase()}',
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
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      saldo.totalDeuda.formatBs(),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                        color: p.isLiquidado
                            ? AppColors.textSecondary
                            : (tieneMora ? AppColors.mora : AppColors.primaryDark),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: p.isLiquidado
                            ? AppColors.surfaceSubtle
                            : (tieneMora ? AppColors.moraLight : AppColors.accentLight),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: p.isLiquidado
                              ? AppColors.border
                              : (tieneMora ? AppColors.mora.withValues(alpha: 0.3) : AppColors.primary.withValues(alpha: 0.3)),
                        ),
                      ),
                      child: Text(
                        p.isLiquidado ? 'LIQUIDADO' : (tieneMora ? 'MORA' : 'AL DÍA'),
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.bold,
                          color: p.isLiquidado
                              ? AppColors.textSecondary
                              : (tieneMora ? AppColors.mora : AppColors.primary),
                        ),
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

  Widget _buildMiniAccion({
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

  Widget _buildSkeleton() {
    return AnimatedBuilder(
      animation: _shimmerAnimation,
      builder: (context, child) {
        return Opacity(
          opacity: _shimmerAnimation.value,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Skeleton Perfil
                Container(
                  height: 140,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.border),
                  ),
                ),
                const SizedBox(height: 14),

                // Skeleton Resumen
                Container(
                  height: 120,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.border),
                  ),
                ),
                const SizedBox(height: 20),

                // Skeleton Prestamo
                Container(
                  height: 80,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: AppColors.border),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

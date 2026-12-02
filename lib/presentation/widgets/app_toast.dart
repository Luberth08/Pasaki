import 'dart:async';
import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';

/// Servicio y widget unificado para notificaciones flotantes con animación fluida.
/// Ofrece diseño Fintech consistente (tarjeta blanca pulida, acentos semánticos, CTA y cierre suave).
class AppToast {
  /// Clave global de navegación para garantizar que el Toast se muestre
  /// incluso inmediatamente después de un Navigator.pop().
  static final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  static OverlayEntry? _currentEntry;
  static _ToastAnimationWidgetState? _currentState;

  /// Muestra una notificación de éxito con opción a CTA (ej: Desembolsar)
  static void mostrarExito({
    BuildContext? context,
    required String titulo,
    required String mensaje,
    String? accionTexto,
    VoidCallback? onAccion,
    Duration duracion = const Duration(seconds: 4),
  }) {
    _mostrar(
      context: context,
      titulo: titulo,
      mensaje: mensaje,
      tipo: _TipoToast.exito,
      accionTexto: accionTexto,
      onAccion: onAccion,
      duracion: duracion,
    );
  }

  /// Muestra una notificación de error consistente (ej: cliente duplicado)
  static void mostrarError({
    BuildContext? context,
    required String titulo,
    required String mensaje,
    Duration duracion = const Duration(seconds: 4),
  }) {
    _mostrar(
      context: context,
      titulo: titulo,
      mensaje: mensaje,
      tipo: _TipoToast.error,
      duracion: duracion,
    );
  }

  /// Muestra una notificación informativa (ej: copiado al portapapeles)
  static void mostrarInfo({
    BuildContext? context,
    required String titulo,
    required String mensaje,
    Duration duracion = const Duration(seconds: 3),
  }) {
    _mostrar(
      context: context,
      titulo: titulo,
      mensaje: mensaje,
      tipo: _TipoToast.info,
      duracion: duracion,
    );
  }

  /// Cierra inmediatamente la notificación activa con su animación suave
  static void cerrar() {
    _currentState?.cerrar();
  }

  static void _mostrar({
    BuildContext? context,
    required String titulo,
    required String mensaje,
    required _TipoToast tipo,
    String? accionTexto,
    VoidCallback? onAccion,
    required Duration duracion,
  }) {
    // Si ya hay una visible, cerrarla primero
    if (_currentEntry != null) {
      _currentState?.cerrar(inmediato: true);
      _currentEntry?.remove();
      _currentEntry = null;
      _currentState = null;
    }

    // Priorizar navigatorKey global para no depender de un context desmontado
    final overlay = navigatorKey.currentState?.overlay ??
        (context != null ? Overlay.maybeOf(context, rootOverlay: true) : null);

    if (overlay == null) return;

    late final OverlayEntry entry;

    entry = OverlayEntry(
      builder: (ctx) {
        return _ToastAnimationWidget(
          titulo: titulo,
          mensaje: mensaje,
          tipo: tipo,
          accionTexto: accionTexto,
          onAccion: onAccion,
          duracion: duracion,
          onStateCreated: (state) => _currentState = state,
          onDismissed: () {
            if (_currentEntry == entry) {
              entry.remove();
              _currentEntry = null;
              _currentState = null;
            }
          },
        );
      },
    );

    _currentEntry = entry;
    overlay.insert(entry);
  }
}

enum _TipoToast { exito, error, info }

class _ToastAnimationWidget extends StatefulWidget {
  final String titulo;
  final String mensaje;
  final _TipoToast tipo;
  final String? accionTexto;
  final VoidCallback? onAccion;
  final Duration duracion;
  final ValueChanged<_ToastAnimationWidgetState> onStateCreated;
  final VoidCallback onDismissed;

  const _ToastAnimationWidget({
    required this.titulo,
    required this.mensaje,
    required this.tipo,
    this.accionTexto,
    this.onAccion,
    required this.duracion,
    required this.onStateCreated,
    required this.onDismissed,
  });

  @override
  State<_ToastAnimationWidget> createState() => _ToastAnimationWidgetState();
}

class _ToastAnimationWidgetState extends State<_ToastAnimationWidget>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _fadeAnimation;
  late final Animation<Offset> _slideAnimation;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    widget.onStateCreated(this);

    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
      reverseDuration: const Duration(milliseconds: 260),
    );

    _fadeAnimation = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );

    _slideAnimation = Tween<Offset>(
      begin: const Offset(0, 0.35),
      end: Offset.zero,
    ).animate(CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    ));

    _controller.forward();

    _timer = Timer(widget.duracion, () {
      cerrar();
    });
  }

  void cerrar({bool inmediato = false}) {
    _timer?.cancel();
    if (!mounted) return;

    if (inmediato) {
      widget.onDismissed();
      return;
    }

    _controller.reverse().then((_) {
      if (mounted) {
        widget.onDismissed();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final esExito = widget.tipo == _TipoToast.exito;
    final esError = widget.tipo == _TipoToast.error;

    final colorBorde = esExito
        ? AppColors.primary.withValues(alpha: 0.35)
        : (esError
            ? AppColors.mora.withValues(alpha: 0.35)
            : AppColors.primaryDark.withValues(alpha: 0.25));

    final colorIcono = esExito
        ? AppColors.primary
        : (esError ? AppColors.mora : AppColors.primary);
    final colorFondoIcono = esExito
        ? AppColors.primaryContainer
        : (esError ? AppColors.moraLight : AppColors.surfaceSubtle);
    final icono = esExito
        ? Icons.check_circle_rounded
        : (esError ? Icons.error_outline_rounded : Icons.info_outline_rounded);

    return Positioned(
      bottom: 24,
      left: 16,
      right: 16,
      child: SafeArea(
        child: SlideTransition(
          position: _slideAnimation,
          child: FadeTransition(
            opacity: _fadeAnimation,
            child: Dismissible(
              key: UniqueKey(),
              direction: DismissDirection.horizontal,
              onDismissed: (_) {
                _timer?.cancel();
                widget.onDismissed();
              },
              child: Material(
                color: Colors.transparent,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: colorBorde, width: 1.2),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.08),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Row(
                    children: [
                      // 1. Icono de estado
                      Container(
                        padding: const EdgeInsets.all(6),
                        decoration: BoxDecoration(
                          color: colorFondoIcono,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(icono, color: colorIcono, size: 20),
                      ),
                      const SizedBox(width: 12),

                      // 2. Título y mensaje
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              widget.titulo,
                              style: const TextStyle(
                                color: AppColors.textPrimary,
                                fontWeight: FontWeight.bold,
                                fontSize: 13,
                              ),
                            ),
                            Text(
                              widget.mensaje,
                              style: TextStyle(
                                color: esExito ? AppColors.primaryDark : AppColors.mora,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),

                      // 3. CTA si aplica (Estilo consistente con botón primario)
                      if (widget.accionTexto != null && widget.onAccion != null) ...[
                        const SizedBox(width: 8),
                        InkWell(
                          onTap: () {
                            cerrar();
                            widget.onAccion!();
                          },
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              borderRadius: BorderRadius.circular(10),
                              boxShadow: [
                                BoxShadow(
                                  color: AppColors.primary.withValues(alpha: 0.3),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Text(
                              widget.accionTexto!,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold,
                                fontSize: 11,
                                letterSpacing: 0.3,
                              ),
                            ),
                          ),
                        ),
                      ],

                      // 4. Botón X de cierre suave
                      const SizedBox(width: 4),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18, color: AppColors.textMuted),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                        tooltip: 'Cerrar',
                        onPressed: () => cerrar(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

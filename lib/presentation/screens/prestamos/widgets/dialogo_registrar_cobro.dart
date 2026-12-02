import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/domain/money.dart';
import '../../../../core/services/compartir_ficha_service.dart';
import '../../../../core/services/pdf_recibo_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../domain/models/cliente.dart';
import '../../../../domain/models/distribucion_pago.dart';
import '../../../../domain/models/garante.dart';
import '../../../../domain/models/garantia_fisica.dart';
import '../../../../domain/models/perfil_prestamista.dart';
import '../../../../domain/models/prestamo.dart';
import '../../../widgets/app_toast.dart';

/// Modal bottom sheet para registrar un cobro presencial o recibido,
/// imputando capital e interés de forma ágil y consistente.
class DialogoRegistrarCobro extends StatefulWidget {
  final Prestamo prestamo;

  const DialogoRegistrarCobro({super.key, required this.prestamo});

  static Future<bool?> mostrar(BuildContext context, Prestamo prestamo) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DialogoRegistrarCobro(prestamo: prestamo),
    );
  }

  @override
  State<DialogoRegistrarCobro> createState() => _DialogoRegistrarCobroState();
}

class _DialogoRegistrarCobroState extends State<DialogoRegistrarCobro> {
  final _formKey = GlobalKey<FormState>();
  final _montoCapitalCtrl = TextEditingController();
  final _montoInteresCtrl = TextEditingController();
  final _detalleCtrl = TextEditingController();

  PerfilPrestamista? _perfil;
  Cliente? _cliente;
  List<GaranteConCliente> _garantes = [];
  GaranteConCliente? _garantePagador;
  List<GarantiaFisica> _prendas = [];
  bool _cargando = true;
  bool _procesando = false;

  String _formatearMontoInput(Money money) {
    final bs = money.toBs();
    if (bs == bs.truncateToDouble()) {
      return bs.toStringAsFixed(0);
    }
    final str = bs.toStringAsFixed(2);
    if (str.endsWith('0')) {
      return str.substring(0, str.length - 1);
    }
    return str;
  }

  @override
  void initState() {
    super.initState();
    final saldo = widget.prestamo.saldoActual;
    if (saldo.saldoInteres.isPositive) {
      _montoInteresCtrl.text = _formatearMontoInput(saldo.saldoInteres);
      _montoCapitalCtrl.text = '0';
    } else {
      _montoInteresCtrl.text = '0';
      _montoCapitalCtrl.text = _formatearMontoInput(saldo.saldoCapital);
    }
    _cargarDatos();
  }

  @override
  void dispose() {
    _montoCapitalCtrl.dispose();
    _montoInteresCtrl.dispose();
    _detalleCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargarDatos() async {
    try {
      final perfil = await ServiceLocator.perfilRepo.obtenerPerfil();
      final cliente = await ServiceLocator.clienteRepo.obtenerPorId(widget.prestamo.clienteId);
      final garantes = await ServiceLocator.garanteRepo.obtenerGarantesPorPrestamo(widget.prestamo.id!);
      final prendas = await ServiceLocator.garantiaFisicaRepo.obtenerPorPrestamo(widget.prestamo.id!);
      if (mounted) {
        setState(() {
          _perfil = perfil;
          _cliente = cliente;
          _garantes = garantes;
          _prendas = prendas;
          _cargando = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _cargando = false);
    }
  }

  String? get _nombrePagadorEfectivo {
    if (_garantePagador != null) {
      return '${_garantePagador!.cliente.nombreCompleto} (Garante)';
    }
    return null;
  }

  double get _capNum => double.tryParse(_montoCapitalCtrl.text.trim()) ?? 0.0;
  double get _intNum => double.tryParse(_montoInteresCtrl.text.trim()) ?? 0.0;
  double get _totalNum => _capNum + _intNum;

  bool get _esCapitalExcesivo {
    final saldoCap = widget.prestamo.saldoActual.saldoCapital.toBs();
    return _capNum > saldoCap;
  }

  bool get _esInteresExcesivo {
    final saldoInt = widget.prestamo.saldoActual.saldoInteres.toBs();
    return _intNum > saldoInt;
  }

  bool get _formularioValido => _totalNum > 0 && !_esCapitalExcesivo && !_esInteresExcesivo;

  InputDecoration _buildInputDecoration({
    required String hintText,
    required IconData prefixIcon,
    String? prefixText,
    String? errorText,
  }) {
    final tieneError = errorText != null;
    final borderStyle = BorderSide(
      color: tieneError ? AppColors.mora : AppColors.border,
      width: tieneError ? 1.5 : 1.0,
    );
    return InputDecoration(
      counterText: '',
      hintText: hintText,
      hintStyle: TextStyle(
        color: AppColors.textMuted.withValues(alpha: 0.65),
        fontSize: 14,
      ),
      prefixText: prefixText,
      prefixStyle: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.bold,
        color: AppColors.primary,
      ),
      prefixIcon: Icon(
        prefixIcon,
        size: 20,
        color: tieneError ? AppColors.mora : AppColors.textSecondary,
      ),
      errorText: errorText,
      errorStyle: const TextStyle(
        fontSize: 11,
        color: AppColors.mora,
        fontWeight: FontWeight.w500,
      ),
      filled: true,
      fillColor: tieneError
          ? AppColors.mora.withValues(alpha: 0.05)
          : AppColors.surfaceSubtle,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: borderStyle),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: borderStyle),
      errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: borderStyle),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.mora, width: 1.5),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
      ),
    );
  }

  Widget _buildLabel(String texto) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text(
        texto,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: AppColors.textPrimary,
        ),
      ),
    );
  }

  Future<void> _confirmarCobro() async {
    final saldo = widget.prestamo.saldoActual;

    if (_totalNum <= 0) {
      AppToast.mostrarInfo(
        context: context,
        titulo: 'Monto Requerido',
        mensaje: 'Ingresá un monto a cobrar (en Capital o Interés).',
      );
      return;
    }

    if (_esCapitalExcesivo) {
      AppToast.mostrarError(
        context: context,
        titulo: 'Abono Mayor a la Deuda',
        mensaje: 'El abono a capital (${Money.fromBs(_capNum).formatBs()}) no puede superar la deuda de capital pendiente (${saldo.saldoCapital.formatBs()}).',
      );
      return;
    }

    if (_esInteresExcesivo) {
      AppToast.mostrarError(
        context: context,
        titulo: 'Interés Excesivo',
        mensaje: 'El abono a interés (${Money.fromBs(_intNum).formatBs()}) no puede superar el interés pendiente (${saldo.saldoInteres.formatBs()}).',
      );
      return;
    }

    setState(() => _procesando = true);
    try {
      final montoCap = Money.fromBs(_capNum);
      final montoInt = Money.fromBs(_intNum);
      final montoTotal = Money.fromBs(_totalNum);
      final detalle = _detalleCtrl.text.trim().isNotEmpty ? _detalleCtrl.text.trim() : null;

      final distribucion = await ServiceLocator.registrarPago.execute(
        prestamoId: widget.prestamo.id!,
        montoPagado: montoTotal,
        montoACapital: montoCap,
        montoAInteres: montoInt,
        pagadorNombre: _nombrePagadorEfectivo,
        detalle: detalle,
      );

      if (mounted) {
        setState(() => _procesando = false);
        Navigator.pop(context, true);
        _mostrarModalReciboCobro(distribucion, montoTotal);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _procesando = false);
        String mensaje = e.toString()
            .replaceAll("Exception: ", "")
            .replaceAll("StateError: ", "")
            .replaceAll("ArgumentError: ", "");
        if (mensaje.contains('capital') && mensaje.contains('supera')) {
          mensaje = 'El abono a capital no puede ser mayor al saldo actual de la deuda.';
        } else if (mensaje.contains('interés') && mensaje.contains('supera')) {
          mensaje = 'El abono a interés no puede ser mayor al interés pendiente.';
        } else if (mensaje.contains('mayor a cero')) {
          mensaje = 'Ingresá un monto válido mayor a 0 Bs.';
        }
        AppToast.mostrarError(
          context: context,
          titulo: 'No se Pudo Registrar el Cobro',
          mensaje: mensaje,
        );
      }
    }
  }

  void _mostrarModalReciboCobro(DistribucionPago distribucion, Money totalCobrado) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final nuevoSaldo = distribucion.nuevoSaldo;
        final prendasCustodia = _prendas.where((p) => p.estaEnCustodia).toList();

        return StatefulBuilder(
          builder: (bottomSheetCtx, setSheetState) {
            return Container(
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
              ),
              padding: const EdgeInsets.all(24),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: AppColors.divider,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(height: 16),
                    const Icon(Icons.check_circle_rounded, color: AppColors.accent, size: 54),
                    const SizedBox(height: 8),
                    const Text(
                      '¡Cobro Asentado con Éxito!',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Se asentó el pago de ${totalCobrado.formatBs()} en el libro mayor.',
                      style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
                    ),
                    const SizedBox(height: 18),

                    // Tarjeta Resumen
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: AppColors.divider),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Abonado a Interés:', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                              Text(distribucion.abonadoAInteres.formatBs(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.mora)),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Abonado a Capital:', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                              Text(distribucion.abonadoACapital.formatBs(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primary)),
                            ],
                          ),
                          const Divider(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Capital Restante:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                              Text(nuevoSaldo.saldoCapital.formatBs(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Interés Restante:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                              Text(nuevoSaldo.saldoInteres.formatBs(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                            ],
                          ),
                        ],
                      ),
                    ),

                    // Alerta de prendas en custodia si el préstamo quedó liquidado
                    if (nuevoSaldo.totalDeuda.isZero && prendasCustodia.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.amber.shade50,
                          border: Border.all(color: Colors.amber.shade400, width: 1.5),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Icon(Icons.inventory_2_outlined, color: Colors.amber.shade900, size: 24),
                                const SizedBox(width: 10),
                                const Expanded(
                                  child: Text(
                                    '¡Préstamo Liquidado! Prendas por Devolver',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF78350F)),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Recordá devolver al cliente las prendas que dejó como garantía física:',
                              style: TextStyle(fontSize: 12, color: Color(0xFF92400E)),
                            ),
                            const SizedBox(height: 8),
                            ...prendasCustodia.map((p) {
                              final estaDevuelta = !p.estaEnCustodia;
                              return Container(
                                margin: const EdgeInsets.only(bottom: 6),
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(10),
                                  border: Border.all(color: Colors.amber.shade200),
                                ),
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            p.descripcion,
                                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                                          ),
                                          Text(
                                            '${p.tipo.etiqueta}${p.valorEstimado != null ? " • Bs ${p.valorEstimado!.toBs().toStringAsFixed(0)}" : ""}',
                                            style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (!estaDevuelta)
                                      TextButton.icon(
                                        style: TextButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          foregroundColor: Colors.green.shade800,
                                        ),
                                        onPressed: () async {
                                          await ServiceLocator.gestionarGarantiaFisica.devolverGarantia(
                                            id: p.id!,
                                            fechaDevolucion: DateTime.now().millisecondsSinceEpoch,
                                          );
                                          final prendasActualizadas = await ServiceLocator.garantiaFisicaRepo.obtenerPorPrestamo(widget.prestamo.id!);
                                          if (mounted) {
                                            setState(() => _prendas = prendasActualizadas);
                                          }
                                          setSheetState(() {});
                                          if (bottomSheetCtx.mounted) {
                                            AppToast.mostrarExito(
                                              titulo: 'Prenda Devuelta',
                                              mensaje: 'Garantía marcada como devuelta al cliente.',
                                            );
                                          }
                                        },
                                        icon: const Icon(Icons.check_circle_outline, size: 16),
                                        label: const Text('Devolver', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                      )
                                    else
                                      const Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(Icons.check, size: 14, color: Colors.green),
                                          SizedBox(width: 4),
                                          Text('Devuelta', style: TextStyle(fontSize: 11, color: Colors.green, fontWeight: FontWeight.bold)),
                                        ],
                                      ),
                                  ],
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),

                    // Botón Compartir Recibo por WhatsApp
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF25D366),
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () async {
                        await CompartirFichaService.compartirRecibo(
                          nombreCliente: _cliente?.nombreCompleto ?? 'Cliente',
                          montoTotal: totalCobrado,
                          montoCapital: distribucion.abonadoACapital,
                          montoInteres: distribucion.abonadoAInteres,
                          saldoCapitalRestante: nuevoSaldo.saldoCapital,
                          saldoInteresRestante: nuevoSaldo.saldoInteres,
                          fecha: DateTime.now(),
                          nombrePrestamista: _perfil?.nombreTitular,
                          nombrePagador: _nombrePagadorEfectivo,
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                      icon: const Icon(Icons.share_rounded, size: 20),
                      label: const Text('Compartir Recibo por WhatsApp', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 10),

                    // Botón Exportar Recibo en PDF
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.primary,
                        minimumSize: const Size.fromHeight(48),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () async {
                        try {
                          final bytes = await PdfReciboService.generarReciboCobroPdf(
                            nombreCliente: _cliente?.nombreCompleto ?? 'Cliente',
                            totalCobrado: totalCobrado,
                            distribucion: distribucion,
                            fecha: DateTime.now(),
                            perfil: _perfil,
                            pagadorNombre: _nombrePagadorEfectivo,
                          );
                          await PdfReciboService.compartirPdf(
                            bytes: bytes,
                            nombreArchivo: 'recibo_cobro_${_cliente?.nombre ?? "pago"}.pdf',
                          );
                        } catch (e) {
                          if (ctx.mounted) {
                            AppToast.mostrarError(
                              context: ctx,
                              titulo: 'Error al Generar PDF',
                              mensaje: e.toString(),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 20),
                      label: const Text('Descargar / Compartir Recibo en PDF', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    const SizedBox(height: 8),

                    TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cerrar'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final saldo = widget.prestamo.saldoActual;
    final totalCobro = Money.fromBs(_totalNum);
    final capAbonar = Money.fromBs(_capNum);
    final intAbonar = Money.fromBs(_intNum);

    // Cálculos proyectados
    final capRestanteBs = (saldo.saldoCapital.toBs() - _capNum).clamp(0.0, double.infinity);
    final intRestanteBs = (saldo.saldoInteres.toBs() - _intNum).clamp(0.0, double.infinity);
    final nuevoCapProyectado = Money.fromBs(capRestanteBs);
    final nuevoIntProyectado = Money.fromBs(intRestanteBs);
    final quedaraLiquidado = nuevoCapProyectado.isZero && nuevoIntProyectado.isZero && _totalNum > 0;

    return Container(
      padding: EdgeInsets.only(
        top: 20,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primaryLight.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                      Icons.payments_outlined,
                      size: 20,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Registrar Cobro',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primaryDark,
                          ),
                        ),
                        Text(
                          'Asentá el pago recibido en el libro mayor contable.',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Tarjeta Resumen Deuda Actual
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.divider),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'DEUDA EXIGIBLE ACTUAL',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: saldo.saldoInteres.isPositive
                                ? AppColors.mora.withValues(alpha: 0.12)
                                : AppColors.accent.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            saldo.saldoInteres.isPositive ? 'CON INTERÉS PENDIENTE' : 'AL DÍA',
                            style: TextStyle(
                              color: saldo.saldoInteres.isPositive ? AppColors.mora : AppColors.accent,
                              fontSize: 10,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Saldo Capital', style: TextStyle(color: AppColors.textSecondary, fontSize: 11)),
                              Text(
                                saldo.saldoCapital.formatBs(),
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.primary),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Interés Pendiente', style: TextStyle(color: AppColors.textSecondary, fontSize: 11)),
                              Text(
                                saldo.saldoInteres.formatBs(),
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: saldo.saldoInteres.isPositive ? AppColors.mora : AppColors.textPrimary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Accesos Rápidos
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    if (saldo.saldoInteres.isPositive) ...[
                      ActionChip(
                        avatar: const Icon(Icons.trending_up, size: 15, color: AppColors.mora),
                        label: Text('Solo Interés (${saldo.saldoInteres.formatBs()})', style: const TextStyle(fontSize: 12)),
                        onPressed: () {
                          setState(() {
                            _montoInteresCtrl.text = _formatearMontoInput(saldo.saldoInteres);
                            _montoCapitalCtrl.text = '0';
                          });
                        },
                      ),
                      const SizedBox(width: 8),
                    ],
                    ActionChip(
                      avatar: const Icon(Icons.check_circle_outline, size: 15, color: AppColors.primary),
                      label: Text('Liquidar Todo (${saldo.totalDeuda.formatBs()})', style: const TextStyle(fontSize: 12)),
                      onPressed: () {
                        setState(() {
                          _montoInteresCtrl.text = _formatearMontoInput(saldo.saldoInteres);
                          _montoCapitalCtrl.text = _formatearMontoInput(saldo.saldoCapital);
                        });
                      },
                    ),
                    const SizedBox(width: 8),
                    ActionChip(
                      avatar: const Icon(Icons.payments_outlined, size: 15, color: AppColors.accent),
                      label: const Text('Solo Capital', style: TextStyle(fontSize: 12)),
                      onPressed: () {
                        setState(() {
                          _montoInteresCtrl.text = '0';
                          _montoCapitalCtrl.text = _formatearMontoInput(saldo.saldoCapital);
                        });
                      },
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Inputs de Imputación (Capital e Interés)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildLabel('Abono a Capital'),
                        TextFormField(
                          controller: _montoCapitalCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(RegExp(r'^\d*[\.,]?\d{0,2}')),
                          ],
                          decoration: _buildInputDecoration(
                            hintText: '0.00',
                            prefixIcon: Icons.payments_outlined,
                            prefixText: _montoCapitalCtrl.text.isNotEmpty ? 'Bs  ' : null,
                            errorText: _esCapitalExcesivo
                                ? 'Supera deuda (${saldo.saldoCapital.formatBs()})'
                                : null,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildLabel('Abono a Interés'),
                        TextFormField(
                          controller: _montoInteresCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(RegExp(r'^\d*[\.,]?\d{0,2}')),
                          ],
                          decoration: _buildInputDecoration(
                            hintText: '0.00',
                            prefixIcon: Icons.trending_up,
                            prefixText: _montoInteresCtrl.text.isNotEmpty ? 'Bs  ' : null,
                            errorText: _esInteresExcesivo
                                ? 'Supera interés (${saldo.saldoInteres.formatBs()})'
                                : null,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Selector de Pagador (si hay garantes)
              if (_garantes.isNotEmpty) ...[
                _buildLabel('¿Quién realiza el pago?'),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      avatar: const Icon(Icons.person, size: 15),
                      label: Text('${_cliente?.nombreVisual ?? "Deudor"} (Deudor)', style: const TextStyle(fontSize: 12)),
                      selected: _garantePagador == null,
                      onSelected: (val) {
                        if (val) setState(() => _garantePagador = null);
                      },
                    ),
                    ..._garantes.map((g) {
                      final esSel = _garantePagador?.garante.id == g.garante.id;
                      return ChoiceChip(
                        avatar: const Icon(Icons.shield_outlined, size: 15),
                        label: Text('${g.cliente.nombreVisual} (Garante)', style: const TextStyle(fontSize: 12)),
                        selected: esSel,
                        onSelected: (val) {
                          setState(() => _garantePagador = val ? g : null);
                        },
                      );
                    }),
                  ],
                ),
                const SizedBox(height: 14),
              ],

              // Detalle opcional
              _buildLabel('Detalle o Nota (Opcional)'),
              TextFormField(
                controller: _detalleCtrl,
                maxLength: 100,
                textCapitalization: TextCapitalization.sentences,
                decoration: _buildInputDecoration(
                  hintText: 'Ej. Efectivo entregado en oficina, transferencia...',
                  prefixIcon: Icons.edit_note_rounded,
                ),
              ),
              const SizedBox(height: 14),

              // Resumen de Impacto
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.divider),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Total a Cobrar:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primaryDark)),
                        Text(
                          totalCobro.formatBs(),
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: AppColors.primary),
                        ),
                      ],
                    ),
                    const Divider(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Nuevo Saldo Capital:', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                        Text(nuevoCapProyectado.formatBs(), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Nuevo Interés Pendiente:', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                        Text(nuevoIntProyectado.formatBs(), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                      ],
                    ),
                    if (quedaraLiquidado) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AppColors.accent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.accent.withValues(alpha: 0.3)),
                        ),
                        child: const Row(
                          children: [
                            Icon(Icons.stars_rounded, size: 16, color: AppColors.accent),
                            SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '¡Con este cobro el préstamo quedará 100% liquidado!',
                                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.accent),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 20),

              // Botones de Acción
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: (_formularioValido && !_procesando) ? _confirmarCobro : null,
                icon: _procesando
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                      )
                    : const Icon(Icons.check_circle_outline, size: 20),
                label: Text(
                  _procesando ? 'Procesando...' : 'Confirmar Cobro',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _procesando ? null : () => Navigator.pop(context, false),
                child: const Text('Cancelar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


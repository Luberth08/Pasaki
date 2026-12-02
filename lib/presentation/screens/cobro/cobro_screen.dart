import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/di/service_locator.dart';
import '../../../core/domain/money.dart';
import '../../../core/services/compartir_ficha_service.dart';
import '../../../core/services/pdf_recibo_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/models/cliente.dart';
import '../../../domain/models/distribucion_pago.dart';
import '../../../domain/models/ficha_cobro.dart';
import '../../../domain/models/garante.dart';
import '../../../domain/models/garantia_fisica.dart';
import '../../../domain/models/perfil_prestamista.dart';
import '../../../domain/models/prestamo.dart';
import '../../widgets/app_toast.dart';
import '../perfil/perfil_screen.dart';

/// Pantalla centralizada para Registrar Cobro (Inmediato o Guardar Ficha QR).
class CobroScreen extends StatefulWidget {
  final Prestamo prestamo;

  const CobroScreen({super.key, required this.prestamo});

  @override
  State<CobroScreen> createState() => _CobroScreenState();
}

class _CobroScreenState extends State<CobroScreen> {
  late Prestamo _prestamo;
  PerfilPrestamista? _perfil;
  Cliente? _cliente;
  List<GaranteConCliente> _garantes = [];
  GaranteConCliente? _garantePagador;
  List<GarantiaFisica> _prendas = [];
  bool _cargando = true;

  final _montoTotalCtrl = TextEditingController();
  final _montoCapitalCtrl = TextEditingController();
  final _montoInteresCtrl = TextEditingController();

  bool _procesando = false;
  int _prendasEnCustodiaCount = 0;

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
    _prestamo = widget.prestamo;
    final saldo = _prestamo.saldoActual;
    // Precarga sugerida: Si hay interés exigible acumulado, se sugiere abonar el interés
    if (saldo.saldoInteres.isPositive) {
      _montoInteresCtrl.text = _formatearMontoInput(saldo.saldoInteres);
      _montoCapitalCtrl.text = '0';
    } else {
      _montoInteresCtrl.text = '0';
      _montoCapitalCtrl.text = _formatearMontoInput(saldo.saldoCapital);
    }
    _recalcularTotal();
    _cargarDatos();
  }

  void _recalcularTotal() {
    final cap = double.tryParse(_montoCapitalCtrl.text) ?? 0.0;
    final inte = double.tryParse(_montoInteresCtrl.text) ?? 0.0;
    _montoTotalCtrl.text = (cap + inte).toStringAsFixed(0);
  }

  Future<void> _cargarDatos() async {
    try {
      final perfil = await ServiceLocator.perfilRepo.obtenerPerfil();
      final cliente = await ServiceLocator.clienteRepo.obtenerPorId(_prestamo.clienteId);
      final garantes = await ServiceLocator.garanteRepo.obtenerGarantesPorPrestamo(_prestamo.id!);
      final prendas = await ServiceLocator.garantiaFisicaRepo.obtenerPorPrestamo(_prestamo.id!);
      final prendasEnCustodia = prendas.where((p) => p.estaEnCustodia).length;
      if (mounted) {
        setState(() {
          _perfil = perfil;
          _cliente = cliente;
          _garantes = garantes;
          _prendas = prendas;
          _prendasEnCustodiaCount = prendasEnCustodia;
          _cargando = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _cargando = false);
      }
    }
  }

  String? get _nombrePagadorEfectivo {
    if (_garantePagador != null) {
      return '${_garantePagador!.cliente.nombreCompleto} (Garante)';
    }
    return null;
  }

  @override
  void dispose() {
    _montoTotalCtrl.dispose();
    _montoCapitalCtrl.dispose();
    _montoInteresCtrl.dispose();
    super.dispose();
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

  InputDecoration _buildInputDecoration({
    required String hintText,
    required IconData prefixIcon,
    String? prefixText,
  }) {
    final borderStyle = BorderSide(color: AppColors.border, width: 1.0);
    return InputDecoration(
      counterText: '',
      hintText: hintText,
      hintStyle: TextStyle(
        color: AppColors.textMuted.withValues(alpha: 0.65),
        fontSize: 14,
      ),
      prefixText: prefixText,
      prefixStyle: const TextStyle(
        fontSize: 16,
        fontWeight: FontWeight.bold,
        color: AppColors.primary,
      ),
      prefixIcon: Icon(prefixIcon, size: 20, color: AppColors.textSecondary),
      filled: true,
      fillColor: AppColors.surfaceSubtle,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: borderStyle),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: borderStyle),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
      ),
    );
  }

  String _generarMensajePreview(Money cap, Money inte, Money total) {
    final buffer = StringBuffer();
    buffer.writeln('*ESTADO DE CUENTA Y COBRO - PASAKI*');
    if (_cliente != null) {
      buffer.writeln('*Cliente:* ${_cliente!.nombreCompleto}');
    }
    if (_perfil != null && _perfil!.nombreTitular.isNotEmpty) {
      buffer.writeln('*De:* ${_perfil!.nombreTitular}');
    }
    if (_perfil?.banco != null && _perfil!.banco!.isNotEmpty) {
      buffer.writeln('*Banco:* ${_perfil!.banco}');
    }
    if (_perfil?.numeroCuenta != null && _perfil!.numeroCuenta!.isNotEmpty) {
      buffer.writeln('*Cuenta:* ${_perfil!.numeroCuenta}');
    }
    buffer.writeln('--------------------------------');
    buffer.writeln('*Abono a Capital:* ${cap.formatBs()}');
    buffer.writeln('*Abono a Interés:* ${inte.formatBs()}');
    buffer.writeln('*TOTAL A TRANSFERIR:* ${total.formatBs()}');
    buffer.writeln('--------------------------------');
    buffer.writeln('*Podés transferir escaneando el código QR adjunto.*');
    return buffer.toString();
  }

  /// Acción principal: Cobrar y asentar inmediatamente en el libro contable
  Future<void> _cobrar() async {
    final montoCapVal = double.tryParse(_montoCapitalCtrl.text) ?? 0.0;
    final montoIntVal = double.tryParse(_montoInteresCtrl.text) ?? 0.0;
    final totalVal = montoCapVal + montoIntVal;

    if (totalVal <= 0) {
      AppToast.mostrarError(
        context: context,
        titulo: 'Monto Requerido',
        mensaje: 'Ingresá un monto a cobrar (en Capital o Interés).',
      );
      return;
    }

    setState(() => _procesando = true);
    try {
      final montoCap = Money.fromBs(montoCapVal);
      final montoInt = Money.fromBs(montoIntVal);
      final montoTotal = Money.fromBs(totalVal);

      final distribucion = await ServiceLocator.registrarPago.execute(
        prestamoId: _prestamo.id!,
        montoPagado: montoTotal,
        montoACapital: montoCap,
        montoAInteres: montoInt,
        pagadorNombre: _nombrePagadorEfectivo,
      );

      if (mounted) {
        setState(() => _procesando = false);
        _mostrarModalReciboCobro(distribucion, montoTotal);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _procesando = false);
        AppToast.mostrarError(
          context: context,
          titulo: 'Error al Registrar Cobro',
          mensaje: e.toString().replaceAll("Exception: ", "").replaceAll("StateError: ", ""),
        );
      }
    }
  }

  /// Modal con el recibo formal tras cobrar exitosamente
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
                    if (nuevoSaldo.totalDeuda.isZero && _prendasEnCustodiaCount > 0) ...[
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
                                Expanded(
                                  child: Text(
                                    '¡Préstamo Liquidado! Prendas por Devolver',
                                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.amber.shade900),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(
                              'Recordá devolver al cliente las prendas que dejó como garantía física:',
                              style: TextStyle(fontSize: 12, color: Colors.brown.shade800),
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
                                          await _cargarDatos();
                                          setSheetState(() {});
                                          if (mounted) {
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
                        if (mounted) Navigator.pop(context, true);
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
                      onPressed: () {
                        Navigator.pop(ctx);
                        Navigator.pop(context, true);
                      },
                      child: const Text('Finalizar y Volver'),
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

  /// Acción secundaria: Guardar la ficha como pendiente para confirmarla después
  Future<void> _guardarCobro() async {
    final montoCapVal = double.tryParse(_montoCapitalCtrl.text) ?? 0.0;
    final montoIntVal = double.tryParse(_montoInteresCtrl.text) ?? 0.0;
    final totalVal = montoCapVal + montoIntVal;

    if (totalVal <= 0) {
      AppToast.mostrarError(
        context: context,
        titulo: 'Monto Requerido',
        mensaje: 'Ingresá un monto a cobrar (en Capital o Interés).',
      );
      return;
    }

    setState(() => _procesando = true);
    try {
      final fichaGuardada = await ServiceLocator.generarFichaCobro.execute(
        prestamoId: _prestamo.id!,
        montoCapital: Money.fromBs(montoCapVal),
        montoInteres: Money.fromBs(montoIntVal),
        guardarEnHistorial: true,
        nombrePrestamista: _perfil?.nombreTitular,
        bancoPrestamista: _perfil?.banco,
        cuentaPrestamista: _perfil?.numeroCuenta,
        qrDataPrestamista: _perfil?.qrImageBase64,
      );

      if (mounted) {
        setState(() => _procesando = false);
        AppToast.mostrarExito(
          titulo: 'Ficha Guardada',
          mensaje: 'Cobro guardado como ficha pendiente.',
        );
        _mostrarModalFichaGuardada(fichaGuardada);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _procesando = false);
        AppToast.mostrarError(
          context: context,
          titulo: 'Error al Guardar Cobro',
          mensaje: e.toString(),
        );
      }
    }
  }

  /// Compartir QR por WhatsApp directamente sin guardar ficha
  Future<void> _compartirQrWhatsAppDirecto() async {
    final montoCapVal = double.tryParse(_montoCapitalCtrl.text) ?? 0.0;
    final montoIntVal = double.tryParse(_montoInteresCtrl.text) ?? 0.0;
    final totalVal = montoCapVal + montoIntVal;

    if (totalVal <= 0) {
      AppToast.mostrarError(
        context: context,
        titulo: 'Monto Requerido',
        mensaje: 'Ingresá un monto a cobrar (en Capital o Interés).',
      );
      return;
    }

    setState(() => _procesando = true);
    try {
      final ficha = await ServiceLocator.generarFichaCobro.execute(
        prestamoId: _prestamo.id!,
        montoCapital: Money.fromBs(montoCapVal),
        montoInteres: Money.fromBs(montoIntVal),
        guardarEnHistorial: false,
        nombrePrestamista: _perfil?.nombreTitular,
        bancoPrestamista: _perfil?.banco,
        cuentaPrestamista: _perfil?.numeroCuenta,
        qrDataPrestamista: _perfil?.qrImageBase64,
      );
      if (mounted) setState(() => _procesando = false);
      await CompartirFichaService.compartir(ficha);
    } catch (e) {
      if (mounted) {
        setState(() => _procesando = false);
        AppToast.mostrarError(
          context: context,
          titulo: 'Error al Compartir QR',
          mensaje: e.toString(),
        );
      }
    }
  }

  /// Generar y exportar comprobante de cobro QR a PDF directamente
  Future<void> _exportarPdfDirecto() async {
    final montoCapVal = double.tryParse(_montoCapitalCtrl.text) ?? 0.0;
    final montoIntVal = double.tryParse(_montoInteresCtrl.text) ?? 0.0;
    final totalVal = montoCapVal + montoIntVal;

    if (totalVal <= 0) {
      AppToast.mostrarError(
        context: context,
        titulo: 'Monto Requerido',
        mensaje: 'Ingresá un monto a cobrar (en Capital o Interés).',
      );
      return;
    }

    setState(() => _procesando = true);
    try {
      final ficha = await ServiceLocator.generarFichaCobro.execute(
        prestamoId: _prestamo.id!,
        montoCapital: Money.fromBs(montoCapVal),
        montoInteres: Money.fromBs(montoIntVal),
        guardarEnHistorial: false,
        nombrePrestamista: _perfil?.nombreTitular,
        bancoPrestamista: _perfil?.banco,
        cuentaPrestamista: _perfil?.numeroCuenta,
        qrDataPrestamista: _perfil?.qrImageBase64,
      );
      final bytes = await PdfReciboService.generarFichaCobroPdf(
        ficha: ficha,
        nombreCliente: _cliente?.nombreCompleto,
        perfil: _perfil,
      );
      if (mounted) setState(() => _procesando = false);
      await PdfReciboService.compartirPdf(
        bytes: bytes,
        nombreArchivo: 'ficha_cobro_${_cliente?.nombre ?? "pago"}.pdf',
      );
    } catch (e) {
      if (mounted) {
        setState(() => _procesando = false);
        AppToast.mostrarError(
          context: context,
          titulo: 'Error al Generar PDF',
          mensaje: e.toString(),
        );
      }
    }
  }

  void _mostrarModalFichaGuardada(FichaCobro ficha) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: const EdgeInsets.all(24),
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
              const Icon(Icons.bookmark_added_rounded, color: AppColors.primary, size: 48),
              const SizedBox(height: 8),
              const Text(
                'Cobro Guardado como Pendiente',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
              ),
              const SizedBox(height: 6),
              Text(
                'Se guardó la ficha por ${ficha.totalAPagar.formatBs()}. Podés enviarla a tu deudor para que realice la transferencia.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
              ),
              const SizedBox(height: 20),
              if (_perfil?.tieneQr == true) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    color: Colors.white,
                    padding: const EdgeInsets.all(8),
                    child: Image.memory(
                      base64Decode(_perfil!.qrImageBase64!),
                      height: 160,
                      width: 160,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () async {
                  Navigator.pop(ctx);
                  await CompartirFichaService.compartir(ficha);
                  if (mounted) {
                    Navigator.pop(context, true);
                  }
                },
                icon: const Icon(Icons.share_rounded, size: 20),
                label: const Text('Enviar Ficha y QR por WhatsApp', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 10),

              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.primary,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: () async {
                  try {
                    final bytes = await PdfReciboService.generarFichaCobroPdf(
                      ficha: ficha,
                      nombreCliente: _cliente?.nombreCompleto,
                      perfil: _perfil,
                    );
                    await PdfReciboService.compartirPdf(
                      bytes: bytes,
                      nombreArchivo: 'ficha_cobro_${ficha.id}.pdf',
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
                label: const Text('Descargar / Compartir Ficha en PDF', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  Navigator.pop(context, true);
                },
                child: const Text('Cerrar y volver'),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_cargando) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator(color: AppColors.primary)),
      );
    }

    final saldo = _prestamo.saldoActual;
    final capNum = double.tryParse(_montoCapitalCtrl.text) ?? 0.0;
    final intNum = double.tryParse(_montoInteresCtrl.text) ?? 0.0;
    final capMoney = Money.fromBs(capNum);
    final intMoney = Money.fromBs(intNum);
    final totalMoney = capMoney + intMoney;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Registrar Cobro'),
        actions: [
          IconButton(
            tooltip: 'Configurar Perfil / QR',
            icon: const Icon(Icons.account_circle_outlined),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const PerfilScreen()),
              );
              _cargarDatos();
            },
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Resumen de Deuda del Préstamo (Tarjeta Fintech Blanca)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.divider),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.04),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'TOTAL EXIGIBLE',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: saldo.saldoInteres.isPositive
                              ? AppColors.mora.withValues(alpha: 0.12)
                              : AppColors.accent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Text(
                          saldo.saldoInteres.isPositive ? 'CON INTERÉS PENDIENTE' : 'AL DÍA',
                          style: TextStyle(
                            color: saldo.saldoInteres.isPositive ? AppColors.mora : AppColors.accent,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      saldo.totalDeuda.formatBs(),
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primaryDark,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.background,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Saldo Capital', style: TextStyle(color: AppColors.textSecondary, fontSize: 11)),
                              const SizedBox(height: 3),
                              Text(
                                saldo.saldoCapital.formatBs(),
                                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.primary),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: AppColors.background,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text('Interés Pendiente', style: TextStyle(color: AppColors.textSecondary, fontSize: 11)),
                              const SizedBox(height: 3),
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
                      ),
                    ],
                  ),
                  if (_prendas.any((p) => p.estaEnCustodia)) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade50,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: Colors.amber.shade200),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.inventory_2_outlined, size: 16, color: Colors.amber.shade900),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '${_prendas.where((p) => p.estaEnCustodia).length} prenda(s) en custodia registradas.',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: Colors.brown.shade800,
                              ),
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

            // Formulario de Configuración de Montos
            const Text(
              'Configurar Monto a Cobrar',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
            ),
            const SizedBox(height: 8),

            // Accesos rápidos (Chips)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (saldo.saldoInteres.isPositive) ...[
                    ActionChip(
                      avatar: const Icon(Icons.trending_up, size: 16, color: AppColors.mora),
                      label: Text('Solo Interés (${saldo.saldoInteres.formatBs()})'),
                      onPressed: () {
                        setState(() {
                          _montoInteresCtrl.text = _formatearMontoInput(saldo.saldoInteres);
                          _montoCapitalCtrl.text = '0';
                          _recalcularTotal();
                        });
                      },
                    ),
                    const SizedBox(width: 8),
                  ],
                  ActionChip(
                    avatar: const Icon(Icons.check_circle_outline, size: 16, color: AppColors.primary),
                    label: Text('Liquidar Todo (${saldo.totalDeuda.formatBs()})'),
                    onPressed: () {
                      setState(() {
                        _montoInteresCtrl.text = _formatearMontoInput(saldo.saldoInteres);
                        _montoCapitalCtrl.text = _formatearMontoInput(saldo.saldoCapital);
                        _recalcularTotal();
                      });
                    },
                  ),
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: const Icon(Icons.payments_outlined, size: 16, color: AppColors.accent),
                    label: const Text('Solo Capital'),
                    onPressed: () {
                      setState(() {
                        _montoInteresCtrl.text = '0';
                        _montoCapitalCtrl.text = _formatearMontoInput(saldo.saldoCapital);
                        _recalcularTotal();
                      });
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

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
                        ),
                        onChanged: (_) => setState(() => _recalcularTotal()),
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
                        ),
                        onChanged: (_) => setState(() => _recalcularTotal()),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            if (_garantes.isNotEmpty) ...[
              const SizedBox(height: 16),
              const Text(
                '¿Quién realiza el pago?',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  ChoiceChip(
                    avatar: const Icon(Icons.person, size: 16),
                    label: Text('${_cliente?.nombreVisual ?? "Deudor"} (Deudor)'),
                    selected: _garantePagador == null,
                    onSelected: (val) {
                      if (val) setState(() => _garantePagador = null);
                    },
                  ),
                  ..._garantes.map((g) {
                    return ChoiceChip(
                      avatar: const Icon(Icons.shield_outlined, size: 16),
                      label: Text('${g.cliente.nombreVisual} (Garante)'),
                      selected: _garantePagador?.garante.id == g.garante.id,
                      onSelected: (val) {
                        setState(() => _garantePagador = val ? g : null);
                      },
                    );
                  }),
                ],
              ),
            ],
            const SizedBox(height: 24),

            // SECCIÓN: VISTA PREVIA DE LA FICHA QR Y COMPARTIR
            const Text(
              'Opciones de Cobro a Distancia',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
            ),
            const SizedBox(height: 10),

            Card(
              elevation: 0,
              color: AppColors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: const BorderSide(color: AppColors.divider),
              ),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    if (_perfil != null && _perfil!.tieneQr) ...[
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          color: Colors.white,
                          padding: const EdgeInsets.all(8),
                          child: Image.memory(
                            base64Decode(_perfil!.qrImageBase64!),
                            height: 160,
                            width: 160,
                            fit: BoxFit.contain,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _perfil!.nombreTitular,
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.primaryDark),
                      ),
                      if (_perfil!.banco != null)
                        Text(
                          '${_perfil!.banco} ${_perfil!.numeroCuenta != null ? "- Cta: ${_perfil!.numeroCuenta}" : ""}',
                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                        ),
                    ] else ...[
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppColors.advertenciaLight,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: AppColors.advertencia.withValues(alpha: 0.4)),
                        ),
                        child: Row(
                          children: [
                            const Icon(Icons.qr_code_scanner_rounded, color: AppColors.advertencia, size: 24),
                            const SizedBox(width: 10),
                            const Expanded(
                              child: Text(
                                'Sin código QR configurado.',
                                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                              ),
                            ),
                            TextButton(
                              onPressed: () async {
                                await Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => const PerfilScreen()),
                                );
                                _cargarDatos();
                              },
                              child: const Text('Subir QR'),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const Divider(height: 20),

                    // Desglose Numérico
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Total a Cobrar:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        Text(
                          totalMoney.formatBs(),
                          style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: AppColors.primary),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Capital: ${capMoney.formatBs()}',
                            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                        Text('Interés: ${intMoney.formatBs()}',
                            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                      ],
                    ),
                    const SizedBox(height: 12),

                    // Mensaje Preview
                    Container(
                      padding: const EdgeInsets.all(10),
                      width: double.infinity,
                      decoration: BoxDecoration(
                        color: AppColors.surfaceElevated,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        _generarMensajePreview(capMoney, intMoney, totalMoney),
                        style: const TextStyle(fontSize: 11, fontFamily: 'monospace', color: AppColors.textSecondary),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),

            // Acciones Rápidas: Compartir QR / Generar PDF
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: const Color(0xFF1E7E34),
                      side: const BorderSide(color: Color(0xFF25D366)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _procesando ? null : _compartirQrWhatsAppDirecto,
                    icon: const Icon(Icons.share_rounded, size: 18),
                    label: const Text('Compartir QR', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      side: const BorderSide(color: AppColors.primaryLight),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    onPressed: _procesando ? null : _exportarPdfDirecto,
                    icon: const Icon(Icons.picture_as_pdf_outlined, size: 18),
                    label: const Text('Generar PDF', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // BOTÓN PRINCIPAL: Cobrar (Asentar en el acto)
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 16),
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _procesando ? null : _cobrar,
              icon: _procesando
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                    )
                  : const Icon(Icons.check_circle_outline, size: 22),
              label: Text(
                _procesando ? 'Procesando...' : 'Cobrar',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
            const SizedBox(height: 12),

            // BOTÓN SECUNDARIO: Guardar Cobro (Ficha pendiente)
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _procesando ? null : _guardarCobro,
              icon: const Icon(Icons.bookmark_add_outlined, size: 20),
              label: const Text('Guardar Cobro como Pendiente'),
            ),
            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

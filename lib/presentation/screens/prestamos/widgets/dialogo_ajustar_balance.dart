import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/domain/money.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../domain/models/prestamo.dart';
import '../../../../application/use_cases/prestamos/ajustar_balance_use_case.dart';
import '../../../widgets/app_toast.dart';

/// Modal bottom sheet para registrar un movimiento manual de ajuste de balance.
class DialogoAjustarBalance extends StatefulWidget {
  final Prestamo prestamo;

  const DialogoAjustarBalance({super.key, required this.prestamo});

  static Future<bool?> mostrar(BuildContext context, Prestamo prestamo) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DialogoAjustarBalance(prestamo: prestamo),
    );
  }

  @override
  State<DialogoAjustarBalance> createState() => _DialogoAjustarBalanceState();
}

class _DialogoAjustarBalanceState extends State<DialogoAjustarBalance> {
  final _formKey = GlobalKey<FormState>();
  final _montoCtrl = TextEditingController();
  final _motivoCtrl = TextEditingController();

  DestinoAjuste _destino = DestinoAjuste.capital;
  SentidoAjuste _sentido = SentidoAjuste.disminuir;
  bool _procesando = false;

  @override
  void initState() {
    super.initState();
    _montoCtrl.addListener(_onCamposChanged);
    _motivoCtrl.addListener(_onCamposChanged);
  }

  @override
  void dispose() {
    _montoCtrl.removeListener(_onCamposChanged);
    _motivoCtrl.removeListener(_onCamposChanged);
    _montoCtrl.dispose();
    _motivoCtrl.dispose();
    super.dispose();
  }

  void _onCamposChanged() {
    setState(() {});
  }

  Money get _montoIngresado {
    final valor = double.tryParse(_montoCtrl.text.trim()) ?? 0.0;
    return Money.fromBs(valor);
  }

  bool get _esDisminucionExcesiva {
    if (_sentido != SentidoAjuste.disminuir) return false;
    final saldo = widget.prestamo.saldoActual;
    if (_destino == DestinoAjuste.capital) {
      return _montoIngresado > saldo.saldoCapital;
    } else {
      return _montoIngresado > saldo.saldoInteres;
    }
  }

  bool get _puedeConfirmar {
    final montoValido = _montoIngresado.isPositive;
    final motivoValido = _motivoCtrl.text.trim().isNotEmpty;
    return montoValido && motivoValido && !_esDisminucionExcesiva && !_procesando;
  }

  Widget _buildLabel(String texto, {bool esRequerido = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: RichText(
        text: TextSpan(
          text: texto,
          style: const TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: AppColors.textPrimary,
          ),
          children: esRequerido
              ? const [
                  TextSpan(
                    text: ' *',
                    style: TextStyle(
                      color: AppColors.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ]
              : null,
        ),
      ),
    );
  }

  InputDecoration _buildInputDecoration({
    required String hintText,
    required IconData prefixIcon,
    String? prefixText,
    String? errorText,
    bool esRequerido = false,
  }) {
    final colorFondo = esRequerido
        ? const Color(0xFFF0FDF5) // Verde muy disimulado y fresco para campos obligatorios
        : AppColors.surfaceSubtle;
    final colorBorde = esRequerido
        ? AppColors.primary.withValues(alpha: 0.35) // Borde esmeralda suave
        : AppColors.border;
    final colorIcono = esRequerido
        ? AppColors.primary.withValues(alpha: 0.75)
        : AppColors.textSecondary;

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
      prefixIcon: Icon(prefixIcon, size: 20, color: colorIcono),
      errorText: errorText,
      filled: true,
      fillColor: colorFondo,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colorBorde),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide(color: colorBorde),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
      ),
    );
  }

  Future<void> _confirmarAjuste() async {
    if (!_formKey.currentState!.validate()) return;
    if (_esDisminucionExcesiva) return;

    if (_montoIngresado.isZero || _montoIngresado.isNegative) {
      AppToast.mostrarInfo(
        context: context,
        titulo: 'Monto Inválido',
        mensaje: 'Ingresá un monto mayor a 0 Bs.',
      );
      return;
    }

    setState(() => _procesando = true);
    try {
      await ServiceLocator.ajustarBalance.execute(
        prestamoId: widget.prestamo.id!,
        destino: _destino,
        sentido: _sentido,
        monto: _montoIngresado,
        motivo: _motivoCtrl.text.trim(),
      );

      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _procesando = false);
        AppToast.mostrarError(
          context: context,
          titulo: 'Error al Ajustar',
          mensaje: e.toString(),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final saldo = widget.prestamo.saldoActual;
    final monto = _montoIngresado;

    // Cálculo del saldo resultante simulado
    Money nuevoCapital = saldo.saldoCapital;
    Money nuevoInteres = saldo.saldoInteres;

    if (_destino == DestinoAjuste.capital) {
      if (_sentido == SentidoAjuste.incrementar) {
        nuevoCapital = saldo.saldoCapital + monto;
      } else {
        nuevoCapital = monto > saldo.saldoCapital ? Money.zero : saldo.saldoCapital - monto;
      }
    } else {
      if (_sentido == SentidoAjuste.incrementar) {
        nuevoInteres = saldo.saldoInteres + monto;
      } else {
        nuevoInteres = monto > saldo.saldoInteres ? Money.zero : saldo.saldoInteres - monto;
      }
    }

    final nuevaTotalDeuda = nuevoCapital + nuevoInteres;

    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      padding: EdgeInsets.only(
        top: 20,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Barra indicadora
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.divider,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Encabezado
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.primaryLight.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.balance_rounded, color: AppColors.primary, size: 24),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Ajustar Balance',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                        ),
                        Text(
                          'Corrección manual del libro contable',
                          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              // Selector de Destino: Capital vs Interés
              const Text('Destino del Ajuste', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              SegmentedButton<DestinoAjuste>(
                segments: const [
                  ButtonSegment(
                    value: DestinoAjuste.capital,
                    label: Text('Capital'),
                    icon: Icon(Icons.account_balance_wallet_outlined),
                  ),
                  ButtonSegment(
                    value: DestinoAjuste.interes,
                    label: Text('Interés'),
                    icon: Icon(Icons.trending_up_rounded),
                  ),
                ],
                selected: {_destino},
                onSelectionChanged: (val) {
                  setState(() => _destino = val.first);
                },
              ),
              const SizedBox(height: 16),

              // Selector de Sentido: Incrementar (+) vs Disminuir (-)
              const Text('Operación', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              SegmentedButton<SentidoAjuste>(
                segments: const [
                  ButtonSegment(
                    value: SentidoAjuste.disminuir,
                    label: Text('Disminuir (-)'),
                    icon: Icon(Icons.remove_circle_outline),
                  ),
                  ButtonSegment(
                    value: SentidoAjuste.incrementar,
                    label: Text('Incrementar (+)'),
                    icon: Icon(Icons.add_circle_outline),
                  ),
                ],
                selected: {_sentido},
                onSelectionChanged: (val) {
                  setState(() => _sentido = val.first);
                },
              ),
              const SizedBox(height: 16),

              // Input Monto
              _buildLabel('Monto del Ajuste', esRequerido: true),
              TextFormField(
                controller: _montoCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*[\.,]?\d{0,2}')),
                ],
                decoration: _buildInputDecoration(
                  hintText: '0.00',
                  prefixIcon: Icons.payments_outlined,
                  prefixText: _montoCtrl.text.isNotEmpty ? 'Bs  ' : null,
                  esRequerido: true,
                  errorText: _esDisminucionExcesiva
                      ? 'No podés disminuir más del ${_destino == DestinoAjuste.capital ? "capital (${saldo.saldoCapital.formatBs()})" : "interés (${saldo.saldoInteres.formatBs()})"}'
                      : null,
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) return 'Ingresá el monto';
                  final num = double.tryParse(val.trim());
                  if (num == null || num <= 0) return 'Monto inválido';
                  return null;
                },
              ),
              const SizedBox(height: 14),

              // Input Motivo
              _buildLabel('Motivo / Glosa del Ajuste', esRequerido: true),
              TextFormField(
                controller: _motivoCtrl,
                maxLength: 100,
                textCapitalization: TextCapitalization.sentences,
                decoration: _buildInputDecoration(
                  hintText: 'Ej. Corrección por error de carga inicial',
                  prefixIcon: Icons.edit_note_rounded,
                  esRequerido: true,
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) {
                    return 'El motivo es obligatorio para auditar el ajuste';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 20),

              // Previsualización de Impacto en los Saldos
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppColors.divider),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Impacto en el Préstamo',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primaryDark),
                    ),
                    const Divider(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Saldo Capital:', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                        Text(
                          '${saldo.saldoCapital.formatBs()} ➔ ${nuevoCapital.formatBs()}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: _destino == DestinoAjuste.capital ? AppColors.primary : AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Saldo Interés:', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                        Text(
                          '${saldo.saldoInteres.formatBs()} ➔ ${nuevoInteres.formatBs()}',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: _destino == DestinoAjuste.interes ? AppColors.mora : AppColors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Total Deuda:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                        Text(
                          '${saldo.totalDeuda.formatBs()} ➔ ${nuevaTotalDeuda.formatBs()}',
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                        ),
                      ],
                    ),
                    if (_destino == DestinoAjuste.capital && monto.isPositive && !_esDisminucionExcesiva) ...[
                      const Divider(height: 16),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.info_outline_rounded, size: 16, color: AppColors.textSecondary),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'El nuevo capital de ${nuevoCapital.formatBs()} será la base para el cálculo de interés en el próximo corte.',
                              style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 22),

              // Botones de acción
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _puedeConfirmar ? _confirmarAjuste : null,
                icon: _procesando
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                    : const Icon(Icons.check_circle_outline, size: 20),
                label: Text(
                  _procesando ? 'Guardando ajuste...' : 'Confirmar Ajuste',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

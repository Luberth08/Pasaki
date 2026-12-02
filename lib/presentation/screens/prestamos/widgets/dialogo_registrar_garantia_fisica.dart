import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/domain/money.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../domain/models/garantia_fisica.dart';

class DialogoRegistrarGarantiaFisica extends StatefulWidget {
  final int prestamoId;

  const DialogoRegistrarGarantiaFisica({
    super.key,
    required this.prestamoId,
  });

  @override
  State<DialogoRegistrarGarantiaFisica> createState() => _DialogoRegistrarGarantiaFisicaState();
}

class _DialogoRegistrarGarantiaFisicaState extends State<DialogoRegistrarGarantiaFisica> {
  final _formKey = GlobalKey<FormState>();
  final _descripcionController = TextEditingController();
  final _valorEstimadoController = TextEditingController();
  final _notasController = TextEditingController();

  TipoGarantiaFisica _tipoSeleccionado = TipoGarantiaFisica.tarjetaDebito;
  DateTime _fechaRecepcion = DateTime.now();
  bool _guardando = false;

  @override
  void dispose() {
    _descripcionController.dispose();
    _valorEstimadoController.dispose();
    _notasController.dispose();
    super.dispose();
  }

  IconData _iconoPorTipo(TipoGarantiaFisica tipo) {
    switch (tipo) {
      case TipoGarantiaFisica.tarjetaDebito:
        return Icons.credit_card;
      case TipoGarantiaFisica.documento:
        return Icons.badge_outlined;
      case TipoGarantiaFisica.electrodomestico:
        return Icons.tv;
      case TipoGarantiaFisica.vehiculo:
        return Icons.two_wheeler;
      case TipoGarantiaFisica.joya:
        return Icons.diamond_outlined;
      case TipoGarantiaFisica.herramienta:
        return Icons.handyman_outlined;
      case TipoGarantiaFisica.otro:
        return Icons.inventory_2_outlined;
    }
  }

  Future<void> _seleccionarFecha() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _fechaRecepcion,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) {
      setState(() => _fechaRecepcion = picked);
    }
  }

  void _guardar() {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _guardando = true);

    Money? valor;
    final valorTexto = _valorEstimadoController.text.trim();
    if (valorTexto.isNotEmpty) {
      final parsed = double.tryParse(valorTexto.replaceAll(',', '.'));
      if (parsed != null && parsed > 0) {
        valor = Money.fromBs(parsed);
      }
    }

    final nuevaGarantia = GarantiaFisica(
      prestamoId: widget.prestamoId,
      tipo: _tipoSeleccionado,
      descripcion: _descripcionController.text.trim(),
      valorEstimado: valor,
      estado: EstadoGarantiaFisica.enCustodia,
      fechaRecepcion: _fechaRecepcion.millisecondsSinceEpoch,
      notas: _notasController.text.trim().isNotEmpty ? _notasController.text.trim() : null,
      createdAt: DateTime.now().millisecondsSinceEpoch,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );

    Navigator.of(context).pop(nuevaGarantia);
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.1),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(Icons.security, color: AppColors.primary, size: 24),
                      ),
                      const SizedBox(width: 12),
                      const Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Nueva Prenda / Garantía',
                              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                            ),
                            Text(
                              'Registrar custodia física para este préstamo',
                              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 18),

                  // Tipo de garantía
                  const Text('Tipo de Garantía', style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  DropdownButtonFormField<TipoGarantiaFisica>(
                    initialValue: _tipoSeleccionado,
                    isExpanded: true,
                    decoration: InputDecoration(
                      prefixIcon: Icon(_iconoPorTipo(_tipoSeleccionado), color: AppColors.primary),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    items: TipoGarantiaFisica.values.map((tipo) {
                      return DropdownMenuItem<TipoGarantiaFisica>(
                        value: tipo,
                        child: Row(
                          children: [
                            Icon(_iconoPorTipo(tipo), size: 18, color: AppColors.textSecondary),
                            const SizedBox(width: 8),
                            Text(tipo.etiqueta),
                          ],
                        ),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) setState(() => _tipoSeleccionado = val);
                    },
                  ),
                  const SizedBox(height: 14),

                  // Descripción obligatoria
                  const Text('Descripción de la Prenda *', style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _descripcionController,
                    decoration: InputDecoration(
                      hintText: 'Ej: Tarjeta de débito Banco Unión #4123, Garrafa 10kg',
                      prefixIcon: const Icon(Icons.description_outlined),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    validator: (val) {
                      if (val == null || val.trim().isEmpty) {
                        return 'Ingresá una descripción clara de la garantía';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),

                  // Valor estimado (opcional)
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Valor Estimado (Bs)', style: TextStyle(fontWeight: FontWeight.w600)),
                            const SizedBox(height: 6),
                            TextFormField(
                              controller: _valorEstimadoController,
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(RegExp(r'^\d+[\.,]?\d{0,2}')),
                              ],
                              decoration: InputDecoration(
                                hintText: 'Opcional (ej: 500)',
                                prefixText: 'Bs ',
                                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('Fecha de Recepción', style: TextStyle(fontWeight: FontWeight.w600)),
                            const SizedBox(height: 6),
                            InkWell(
                              onTap: _seleccionarFecha,
                              borderRadius: BorderRadius.circular(12),
                              child: InputDecorator(
                                decoration: InputDecoration(
                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                                  suffixIcon: const Icon(Icons.calendar_today, size: 18),
                                ),
                                child: Text(
                                  '${_fechaRecepcion.day.toString().padLeft(2, '0')}/${_fechaRecepcion.month.toString().padLeft(2, '0')}/${_fechaRecepcion.year}',
                                  style: const TextStyle(fontSize: 14),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Notas u observaciones adicionales
                  const Text('Observaciones / Custodia', style: TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  TextFormField(
                    controller: _notasController,
                    maxLines: 2,
                    decoration: InputDecoration(
                      hintText: 'Ej: Incluye cargador, guardada en caja fuerte #2, etc.',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 20),

                  // Botones
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Cancelar'),
                      ),
                      const SizedBox(width: 10),
                      ElevatedButton.icon(
                        onPressed: _guardando ? null : _guardar,
                        icon: const Icon(Icons.check),
                        label: const Text('Guardar Prenda'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

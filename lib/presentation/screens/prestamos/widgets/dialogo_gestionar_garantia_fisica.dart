import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../domain/models/garantia_fisica.dart';

enum AccionGarantia {
  devolver,
  ejecutar,
  reactivar,
  eliminar,
}

class ResultadoGestionGarantia {
  final AccionGarantia accion;
  final DateTime? fecha;
  final String? notas;

  const ResultadoGestionGarantia({
    required this.accion,
    this.fecha,
    this.notas,
  });
}

class DialogoGestionarGarantiaFisica extends StatefulWidget {
  final GarantiaFisica garantia;

  const DialogoGestionarGarantiaFisica({
    super.key,
    required this.garantia,
  });

  @override
  State<DialogoGestionarGarantiaFisica> createState() => _DialogoGestionarGarantiaFisicaState();
}

class _DialogoGestionarGarantiaFisicaState extends State<DialogoGestionarGarantiaFisica> {
  final _notasController = TextEditingController();
  DateTime _fechaAccion = DateTime.now();

  @override
  void dispose() {
    _notasController.dispose();
    super.dispose();
  }

  Future<void> _seleccionarFecha() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _fechaAccion,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked != null) {
      setState(() => _fechaAccion = picked);
    }
  }

  void _confirmarDevolucion() {
    Navigator.of(context).pop(ResultadoGestionGarantia(
      accion: AccionGarantia.devolver,
      fecha: _fechaAccion,
      notas: _notasController.text.trim().isNotEmpty ? _notasController.text.trim() : null,
    ));
  }

  void _confirmarEjecucion() {
    Navigator.of(context).pop(ResultadoGestionGarantia(
      accion: AccionGarantia.ejecutar,
      notas: _notasController.text.trim().isNotEmpty ? _notasController.text.trim() : null,
    ));
  }

  void _confirmarReactivacion() {
    Navigator.of(context).pop(const ResultadoGestionGarantia(
      accion: AccionGarantia.reactivar,
    ));
  }

  void _confirmarEliminacion() {
    Navigator.of(context).pop(const ResultadoGestionGarantia(
      accion: AccionGarantia.eliminar,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final g = widget.garantia;
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Padding(
          padding: const EdgeInsets.all(20),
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
                        color: g.estaEnCustodia
                            ? Colors.amber.shade100
                            : (g.estaDevuelta ? Colors.green.shade100 : Colors.red.shade100),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        g.estaEnCustodia
                            ? Icons.inventory_2_outlined
                            : (g.estaDevuelta ? Icons.assignment_turned_in : Icons.warning_amber),
                        color: g.estaEnCustodia
                            ? Colors.amber.shade800
                            : (g.estaDevuelta ? Colors.green.shade800 : Colors.red.shade800),
                        size: 24,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            g.descripcion,
                            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                          ),
                          Text(
                            '${g.tipo.etiqueta} • Estado actual: ${g.estado.etiqueta}',
                            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Resumen de la garantía
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (g.valorEstimado != null)
                        Text(
                          'Valor Estimado: Bs ${g.valorEstimado!.toBs().toStringAsFixed(2)}',
                          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                        ),
                      if (g.notas != null && g.notas!.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          'Notas registradas: ${g.notas}',
                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                if (g.estaEnCustodia) ...[
                  // Opciones cuando está en custodia
                  const Text('Opciones de Custodia', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  const SizedBox(height: 10),

                  // Fecha de devolución
                  Row(
                    children: [
                      const Text('Fecha de Entrega: ', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                      InkWell(
                        onTap: _seleccionarFecha,
                        child: Text(
                          '${_fechaAccion.day.toString().padLeft(2, '0')}/${_fechaAccion.month.toString().padLeft(2, '0')}/${_fechaAccion.year}',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primary,
                            decoration: TextDecoration.underline,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),

                  TextFormField(
                    controller: _notasController,
                    decoration: InputDecoration(
                      hintText: 'Detalle o constancia de entrega (opcional)',
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Botón Devolver
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _confirmarDevolucion,
                      icon: const Icon(Icons.check_circle_outline),
                      label: const Text('Registrar Devolución al Cliente'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green.shade700,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Botón Ejecutar
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _confirmarEjecucion,
                      icon: const Icon(Icons.gavel, color: Colors.deepOrange),
                      label: const Text('Ejecutar Prenda por Impago', style: TextStyle(color: Colors.deepOrange)),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Colors.deepOrange),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                ] else ...[
                  // Opciones cuando ya fue devuelta o ejecutada
                  const Text('Estado de la Prenda Finalizado', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                  const SizedBox(height: 8),
                  Text(
                    'Esta garantía está marcada como "${g.estado.etiqueta}". Podés reactivarla si hubo una equivocación.',
                    style: const TextStyle(fontSize: 13, color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _confirmarReactivacion,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Reactivar a "En Custodia"'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.amber.shade800,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                    ),
                  ),
                ],

                const SizedBox(height: 16),
                const Divider(),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton.icon(
                      onPressed: _confirmarEliminacion,
                      icon: const Icon(Icons.delete_outline, size: 18, color: Colors.red),
                      label: const Text('Eliminar', style: TextStyle(color: Colors.red, fontSize: 13)),
                    ),
                    TextButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Cerrar'),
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
}

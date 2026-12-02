import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../domain/models/periodo_tasa.dart';
import '../../../../domain/models/prestamo.dart';
import '../../../../domain/models/tasa_interes.dart';
import '../../../../domain/models/tipo_modalidad_interes.dart';
import '../../../../domain/services/calculador_fechas_corte.dart';
import '../../../../application/use_cases/prestamos/renegociar_prestamo_use_case.dart';
import '../../../widgets/app_toast.dart';

/// Modal bottom sheet para renegociar los parámetros y condiciones de un préstamo.
class DialogoRenegociarPrestamo extends StatefulWidget {
  final Prestamo prestamo;

  const DialogoRenegociarPrestamo({
    super.key,
    required this.prestamo,
  });

  static Future<bool?> mostrar(BuildContext context, Prestamo prestamo) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DialogoRenegociarPrestamo(prestamo: prestamo),
    );
  }

  @override
  State<DialogoRenegociarPrestamo> createState() => _DialogoRenegociarPrestamoState();
}

class _DialogoRenegociarPrestamoState extends State<DialogoRenegociarPrestamo> {
  final _formKey = GlobalKey<FormState>();

  late TextEditingController _tasaCtrl;
  late TextEditingController _motivoCtrl;

  late PeriodoTasa _periodoSeleccionado;
  late TipoModalidadInteres _modalidadSeleccionada;
  late bool _prorratearSeleccionado;

  late int _diaSemanaDeseado; // 1 = Lunes .. 7 = Domingo
  late int _diaMesDeseado; // 1..31
  late int _mesAnualDeseado; // 1..12

  bool _liquidarAcumulado = true;
  bool _capitalizarInteres = false;

  bool _calculando = false;
  bool _ejecutando = false;
  PrevisualizacionRenegociacion? _preview;
  String? _errorCalculo;

  @override
  void initState() {
    super.initState();
    _tasaCtrl = TextEditingController(text: widget.prestamo.tasa.porcentaje.toString());
    _motivoCtrl = TextEditingController();
    _periodoSeleccionado = widget.prestamo.tasa.periodo;
    _modalidadSeleccionada = widget.prestamo.modalidad;
    _prorratearSeleccionado = widget.prestamo.prorratearInteres;

    final fechaRef = widget.prestamo.fechaPrimerCorte != null
        ? DateTime.fromMillisecondsSinceEpoch(widget.prestamo.fechaPrimerCorte!)
        : DateTime.now();
    _diaSemanaDeseado = fechaRef.weekday;
    _diaMesDeseado = fechaRef.day;
    _mesAnualDeseado = fechaRef.month;

    _motivoCtrl.addListener(_onCamposChanged);
    _tasaCtrl.addListener(_onCamposChanged);

    _recalcularPreview();
  }

  @override
  void dispose() {
    _motivoCtrl.removeListener(_onCamposChanged);
    _tasaCtrl.removeListener(_onCamposChanged);
    _tasaCtrl.dispose();
    _motivoCtrl.dispose();
    super.dispose();
  }

  void _onCamposChanged() {
    setState(() {});
  }

  double get _tasaIngresada => double.tryParse(_tasaCtrl.text.trim()) ?? 0.0;
  bool get _formularioValido =>
      _tasaIngresada > 0 &&
      _motivoCtrl.text.trim().isNotEmpty &&
      !_ejecutando &&
      !_calculando;

  DateTime get _proximoCorteCalculado {
    final hoy = DateTime.now();
    return CalculadorFechasCorte.calcularPrimerCorte(
      fechaDesembolso: hoy,
      periodo: _periodoSeleccionado,
      diaSemanaDeseado: _diaSemanaDeseado,
      diaMesDeseado: _diaMesDeseado,
      mesAnualDeseado: _mesAnualDeseado,
    );
  }

  Future<void> _recalcularPreview() async {
    final tasaNum = _tasaIngresada > 0 ? _tasaIngresada : widget.prestamo.tasa.porcentaje;
    setState(() {
      _calculando = true;
      _errorCalculo = null;
    });

    try {
      final p = await ServiceLocator.renegociarPrestamo.previsualizar(
        prestamoId: widget.prestamo.id!,
        nuevaTasa: TasaInteres(porcentaje: tasaNum, periodo: _periodoSeleccionado),
        nuevaModalidad: _modalidadSeleccionada,
        nuevoProrratearInteres: _prorratearSeleccionado,
        liquidarAcumulado: _liquidarAcumulado,
        capitalizarInteresExistente: _capitalizarInteres,
        nuevoDiaCorte: _periodoSeleccionado == PeriodoTasa.mensual
            ? _diaMesDeseado
            : _periodoSeleccionado == PeriodoTasa.semanal
                ? _diaSemanaDeseado
                : null,
      );

      if (mounted) {
        setState(() {
          _preview = p;
          _calculando = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorCalculo = e.toString().replaceAll('Exception: ', '').replaceAll('StateError: ', '');
          _calculando = false;
        });
      }
    }
  }

  String _formatFecha(DateTime dt) =>
      '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';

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
    String? suffixText,
    String? errorText,
    bool esRequerido = false,
  }) {
    final colorFondo = esRequerido
        ? const Color(0xFFF0FDF5)
        : AppColors.surfaceSubtle;
    final colorBorde = esRequerido
        ? AppColors.primary.withValues(alpha: 0.35)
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
      suffixText: suffixText,
      prefixStyle: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.bold,
        color: AppColors.primary,
      ),
      suffixStyle: const TextStyle(
        fontSize: 14,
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

  Widget _buildTarjetaExplicativaCorte({
    required IconData icono,
    required String texto,
  }) {
    return Container(
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Icon(icono, size: 18, color: AppColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              texto,
              style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConfiguracionCorte() {
    switch (_periodoSeleccionado) {
      case PeriodoTasa.diario:
        return _buildTarjetaExplicativaCorte(
          icono: Icons.event_available_outlined,
          texto: 'Corte de interés diario: se genera automáticamente cada 24 horas transcurridas.',
        );

      case PeriodoTasa.quincenal:
        return _buildTarjetaExplicativaCorte(
          icono: Icons.event_available_outlined,
          texto: 'Esquema quincenal fijo: los cortes de interés se generarán automáticamente los días 15 y fin de mes.',
        );

      case PeriodoTasa.semanal:
        const dias = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];
        const diasCompletos = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];
        final hoyDiaSemana = DateTime.now().weekday;
        final nombreDia = diasCompletos[_diaSemanaDeseado - 1];

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Row(
                        children: [
                          Icon(Icons.event_repeat_rounded, size: 16, color: AppColors.primary),
                          SizedBox(width: 6),
                          Text(
                            'Día de corte semanal:',
                            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                          ),
                        ],
                      ),
                      Text(
                        _diaSemanaDeseado == hoyDiaSemana
                            ? 'Hoy (${dias[_diaSemanaDeseado - 1]})'
                            : dias[_diaSemanaDeseado - 1],
                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (int i = 1; i <= 7; i++)
                        Builder(builder: (_) {
                          final esSeleccionado = _diaSemanaDeseado == i;
                          final esHoy = i == hoyDiaSemana;

                          return InkWell(
                            onTap: () {
                              setState(() => _diaSemanaDeseado = i);
                              _recalcularPreview();
                            },
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              width: 38,
                              height: 42,
                              decoration: BoxDecoration(
                                color: esSeleccionado
                                    ? AppColors.primary
                                    : esHoy
                                        ? AppColors.primary.withValues(alpha: 0.12)
                                        : AppColors.surfaceElevated.withValues(alpha: 0.5),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: esSeleccionado
                                      ? AppColors.primary
                                      : esHoy
                                          ? AppColors.primary
                                          : AppColors.border,
                                  width: esSeleccionado || esHoy ? 1.5 : 1.0,
                                ),
                              ),
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  Center(
                                    child: Text(
                                      dias[i - 1],
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.bold,
                                        color: esSeleccionado
                                            ? Colors.white
                                            : esHoy
                                                ? AppColors.primary
                                                : AppColors.textPrimary,
                                      ),
                                    ),
                                  ),
                                  if (esHoy)
                                    Positioned(
                                      top: 4,
                                      right: 4,
                                      child: Container(
                                        width: 4.5,
                                        height: 4.5,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: esSeleccionado ? Colors.white : AppColors.primary,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        }),
                    ],
                  ),
                ],
              ),
            ),
            _buildTarjetaExplicativaCorte(
              icono: Icons.event_repeat_rounded,
              texto: 'Corte semanal: se generará automáticamente todos los $nombreDia (próximo corte: ${_formatFecha(_proximoCorteCalculado)}).',
            ),
          ],
        );

      case PeriodoTasa.mensual:
        final textoDia = _diaMesDeseado == 31 ? 'cada fin de mes' : 'el día $_diaMesDeseado de cada mes';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildCalendarioInteractivo(
              anio: DateTime.now().year,
              mes: DateTime.now().month,
              diaSeleccionado: _diaMesDeseado,
              onDiaSelected: (d) {
                setState(() => _diaMesDeseado = d);
                _recalcularPreview();
              },
              permitirNavegarMeses: false,
            ),
            _buildTarjetaExplicativaCorte(
              icono: Icons.calendar_month_outlined,
              texto: 'Corte mensual: se generará automáticamente $textoDia (próximo corte: ${_formatFecha(_proximoCorteCalculado)}).',
            ),
          ],
        );

      case PeriodoTasa.anual:
        const mesesNombres = [
          'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio',
          'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'
        ];
        final mesNom = mesesNombres[_mesAnualDeseado - 1];

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildCalendarioInteractivo(
              anio: DateTime.now().year,
              mes: _mesAnualDeseado,
              diaSeleccionado: _diaMesDeseado,
              onDiaSelected: (d) {
                setState(() => _diaMesDeseado = d);
                _recalcularPreview();
              },
              permitirNavegarMeses: true,
            ),
            _buildTarjetaExplicativaCorte(
              icono: Icons.event_note_outlined,
              texto: 'Corte anual: se generará automáticamente cada $_diaMesDeseado de $mesNom (próximo corte: ${_formatFecha(_proximoCorteCalculado)}).',
            ),
          ],
        );
    }
  }

  Widget _buildCalendarioInteractivo({
    required int anio,
    required int mes,
    required int diaSeleccionado,
    required ValueChanged<int> onDiaSelected,
    required bool permitirNavegarMeses,
  }) {
    final hoy = DateTime.now();
    final diasEnMesActual = CalculadorFechasCorte.diasEnMes(anio, mes);
    final primerDiaMes = DateTime(anio, mes, 1);
    final offsetPrimerDia = primerDiaMes.weekday - 1; // 0..6
    const diasSemanaHeader = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];
    const mesesNombres = [
      'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio',
      'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'
    ];
    final nombreMes = '${mesesNombres[mes - 1]} $anio';

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.divider),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (permitirNavegarMeses)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        InkWell(
                          onTap: mes > 1
                              ? () {
                                  setState(() => _mesAnualDeseado--);
                                  _recalcularPreview();
                                }
                              : null,
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(
                              Icons.chevron_left,
                              size: 20,
                              color: mes > 1 ? AppColors.primary : Colors.grey.shade300,
                            ),
                          ),
                        ),
                        Text(
                          nombreMes,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textPrimary,
                          ),
                        ),
                        InkWell(
                          onTap: mes < 12
                              ? () {
                                  setState(() => _mesAnualDeseado++);
                                  _recalcularPreview();
                                }
                              : null,
                          borderRadius: BorderRadius.circular(6),
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Icon(
                              Icons.chevron_right,
                              size: 20,
                              color: mes < 12 ? AppColors.primary : Colors.grey.shade300,
                            ),
                          ),
                        ),
                      ],
                    )
                  else
                    Text(
                      'Día pactado de corte',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      diaSeleccionado == 31 ? 'Fin de mes' : 'Día $diaSeleccionado',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Cabecera Días de Semana
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (final d in diasSemanaHeader)
                    Expanded(
                      child: Center(
                        child: Text(
                          d,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              const Divider(height: 1),
              const SizedBox(height: 6),

              // Grilla de Días (todos los días del mes habilitados para elegir el día de corte)
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: offsetPrimerDia + diasEnMesActual,
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 7,
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 4,
                  childAspectRatio: 1.0,
                ),
                itemBuilder: (ctx, index) {
                  if (index < offsetPrimerDia) {
                    return const SizedBox.shrink();
                  }

                  final diaNumero = index - offsetPrimerDia + 1;
                  final esDiaHoy = diaNumero == hoy.day && mes == hoy.month && anio == hoy.year;
                  final esSeleccionado = diaNumero == diaSeleccionado;

                  return InkWell(
                    onTap: () => onDiaSelected(diaNumero),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: esSeleccionado
                            ? AppColors.primary
                            : esDiaHoy
                                ? AppColors.primary.withValues(alpha: 0.12)
                                : AppColors.surfaceElevated.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: esSeleccionado
                              ? AppColors.primary
                              : esDiaHoy
                                  ? AppColors.primary
                                  : AppColors.divider,
                          width: esSeleccionado || esDiaHoy ? 1.5 : 1.0,
                        ),
                      ),
                      child: Stack(
                        fit: StackFit.expand,
                        alignment: Alignment.center,
                        children: [
                          Center(
                            child: Text(
                              '$diaNumero',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: esSeleccionado || esDiaHoy
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                                color: esSeleccionado
                                    ? Colors.white
                                    : esDiaHoy
                                        ? AppColors.primary
                                        : AppColors.textPrimary,
                              ),
                            ),
                          ),
                          if (esDiaHoy)
                            Positioned(
                              top: 3,
                              right: 3,
                              child: Container(
                                width: 4.5,
                                height: 4.5,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: esSeleccionado ? Colors.white : AppColors.primary,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmarRenegociacion() async {
    if (!_formKey.currentState!.validate()) return;
    if (_tasaIngresada <= 0) {
      AppToast.mostrarInfo(
        context: context,
        titulo: 'Tasa Inválida',
        mensaje: 'Ingresá una tasa de interés mayor a cero.',
      );
      return;
    }

    if (_motivoCtrl.text.trim().isEmpty) {
      AppToast.mostrarInfo(
        context: context,
        titulo: 'Motivo Requerido',
        mensaje: 'El motivo de la renegociación es obligatorio para auditoría.',
      );
      return;
    }

    setState(() => _ejecutando = true);
    try {
      await ServiceLocator.renegociarPrestamo.execute(
        prestamoId: widget.prestamo.id!,
        nuevaTasa: TasaInteres(porcentaje: _tasaIngresada, periodo: _periodoSeleccionado),
        nuevaModalidad: _modalidadSeleccionada,
        nuevoProrratearInteres: _prorratearSeleccionado,
        nuevaFechaProximoCorte: _proximoCorteCalculado,
        liquidarAcumulado: _liquidarAcumulado,
        capitalizarInteresExistente: _capitalizarInteres,
        motivo: _motivoCtrl.text.trim(),
      );

      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _ejecutando = false);
        AppToast.mostrarError(
          context: context,
          titulo: 'Error al Renegociar',
          mensaje: e.toString().replaceAll('Exception: ', '').replaceAll('StateError: ', ''),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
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
              // Barra indicadora superior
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

              // Encabezado con cápsula circular
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.primaryLight.withValues(alpha: 0.15),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.tune_rounded, color: AppColors.primary, size: 22),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Renegociar Condiciones',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                        ),
                        Text(
                          'Modificá la tasa, modalidad o calendario con auditoría.',
                          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // Tasa y Período
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildLabel('Nueva Tasa', esRequerido: true),
                        TextFormField(
                          controller: _tasaCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(RegExp(r'^\d*[\.,]?\d{0,2}')),
                          ],
                          decoration: _buildInputDecoration(
                            hintText: '0.00',
                            prefixIcon: Icons.percent_rounded,
                            esRequerido: true,
                          ),
                          validator: (v) {
                            final n = double.tryParse(v?.trim() ?? '');
                            if (n == null || n <= 0) return 'Inválida';
                            return null;
                          },
                          onChanged: (_) => _recalcularPreview(),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 4,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildLabel('Período'),
                        DropdownButtonFormField<PeriodoTasa>(
                          value: _periodoSeleccionado,
                          decoration: InputDecoration(
                            filled: true,
                            fillColor: AppColors.surfaceSubtle,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: AppColors.border),
                            ),
                            enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: AppColors.border),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
                            ),
                          ),
                          items: PeriodoTasa.values.map((p) {
                            return DropdownMenuItem(
                              value: p,
                              child: Text(p.etiqueta, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
                            );
                          }).toList(),
                          onChanged: (nuevo) {
                            if (nuevo != null) {
                              setState(() => _periodoSeleccionado = nuevo);
                              _recalcularPreview();
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Modalidad de Interés con SegmentedButton
              _buildLabel('Modalidad de Interés'),
              SegmentedButton<TipoModalidadInteres>(
                segments: const [
                  ButtonSegment(
                    value: TipoModalidadInteres.simple,
                    label: Text('Simple'),
                    icon: Icon(Icons.analytics_outlined),
                  ),
                  ButtonSegment(
                    value: TipoModalidadInteres.compuesto,
                    label: Text('Compuesto'),
                    icon: Icon(Icons.auto_graph_rounded),
                  ),
                ],
                selected: {_modalidadSeleccionada},
                onSelectionChanged: (val) {
                  setState(() {
                    _modalidadSeleccionada = val.first;
                    if (val.first == TipoModalidadInteres.simple) {
                      _capitalizarInteres = false;
                    }
                  });
                  _recalcularPreview();
                },
              ),
              const SizedBox(height: 16),

              // Prorrateo de Interés
              Container(
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.divider),
                ),
                child: SwitchListTile(
                  dense: true,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  title: const Text('Prorratear interés por días', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                  subtitle: const Text('Permite cobros y cortes proporcionales por días exactos', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                  value: _prorratearSeleccionado,
                  onChanged: (val) {
                    setState(() => _prorratearSeleccionado = val);
                    _recalcularPreview();
                  },
                ),
              ),
              const SizedBox(height: 16),

              // Calendario / Selector Dinámico de Corte Adaptable
              _buildLabel('Configuración del Próximo Corte'),
              _buildConfiguracionCorte(),
              const SizedBox(height: 16),

              // Tratamiento de Días Transcurridos
              if (_preview != null && _preview!.diasTranscurridos > 0) ...[
                _buildLabel('Días Previos Transcurridos (${_preview!.diasTranscurridos} días)'),
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.divider),
                  ),
                  child: Column(
                    children: [
                      RadioListTile<bool>(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                        title: Text(
                          _preview!.puedeLiquidarAcumulado
                              ? 'Liquidar acumulado a hoy (${_preview!.interesLiquidadoEstimado.formatBs()})'
                              : 'Liquidar acumulado (no disponible sin prorrateo previo)',
                          style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
                        ),
                        subtitle: const Text('Asienta el interés devengado hasta la fecha bajo la tasa anterior', style: TextStyle(fontSize: 11)),
                        value: true,
                        groupValue: _liquidarAcumulado,
                        onChanged: _preview!.puedeLiquidarAcumulado
                            ? (v) {
                                setState(() => _liquidarAcumulado = v!);
                                _recalcularPreview();
                              }
                            : null,
                      ),
                      const Divider(height: 1),
                      RadioListTile<bool>(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                        title: const Text('Reiniciar ciclo desde hoy (0.00 Bs)', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
                        subtitle: const Text('Los días transcurridos no se cobran por acuerdo pactado', style: TextStyle(fontSize: 11)),
                        value: false,
                        groupValue: _liquidarAcumulado,
                        onChanged: (v) {
                          setState(() => _liquidarAcumulado = v!);
                          _recalcularPreview();
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // Capitalización opcional (si es compuesto)
              if (_modalidadSeleccionada == TipoModalidadInteres.compuesto &&
                  (_preview == null || _preview!.saldoInteresResultante.isPositive || widget.prestamo.saldoActual.saldoInteres.isPositive)) ...[
                Container(
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.divider),
                  ),
                  child: SwitchListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    title: const Text('¿Capitalizar interés al capital?', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                    subtitle: const Text('Suma el saldo de interés pendiente a la deuda de capital', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                    value: _capitalizarInteres,
                    onChanged: (val) {
                      setState(() => _capitalizarInteres = val);
                      _recalcularPreview();
                    },
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // Simulación Contable / Resumen de Impacto
              if (_calculando) ...[
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Center(
                    child: SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
                    ),
                  ),
                ),
              ] else if (_errorCalculo != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.mora.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.mora.withValues(alpha: 0.3)),
                  ),
                  child: Text(
                    'Error en proyección: $_errorCalculo',
                    style: const TextStyle(fontSize: 12, color: AppColors.mora, fontWeight: FontWeight.w500),
                  ),
                ),
                const SizedBox(height: 14),
              ] else if (_preview != null) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.primaryLight.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.primary.withValues(alpha: 0.2)),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Nuevo Saldo Capital:', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                          Text(_preview!.capitalResultante.formatBs(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: AppColors.primaryDark)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Nuevo Saldo Interés:', style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary)),
                          Text(_preview!.saldoInteresResultante.formatBs(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: AppColors.primary)),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
              ],

              // Motivo Obligatorio (Auditoría)
              _buildLabel('Motivo de la Renegociación', esRequerido: true),
              TextFormField(
                controller: _motivoCtrl,
                maxLines: 2,
                maxLength: 150,
                textCapitalization: TextCapitalization.sentences,
                decoration: _buildInputDecoration(
                  hintText: 'Ej. Renegociación pactada con cliente, reducción de tasa...',
                  prefixIcon: Icons.edit_note_rounded,
                  esRequerido: true,
                ),
                validator: (v) {
                  if (v == null || v.trim().isEmpty) {
                    return 'El motivo es obligatorio para auditoría';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 20),

              // Botones de Acción full-width
              ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _formularioValido ? _confirmarRenegociacion : null,
                icon: _ejecutando
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2))
                    : const Icon(Icons.check_circle_outline, size: 20),
                label: Text(
                  _ejecutando ? 'Guardando cambios...' : 'Confirmar Renegociación',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _ejecutando ? null : () => Navigator.pop(context, false),
                child: const Text('Cancelar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/di/service_locator.dart';
import '../../../core/domain/money.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/models/cliente.dart';
import '../../../application/use_cases/prestamos/crear_prestamo_use_case.dart';
import '../../../core/services/pdf_documentos_service.dart';
import '../../../domain/models/garante.dart';
import '../../../domain/models/garantia_fisica.dart';
import '../../../domain/models/periodo_tasa.dart';
import '../../../domain/models/tasa_interes.dart';
import '../../../domain/models/tipo_modalidad_interes.dart';
import '../../../domain/services/calculador_fechas_corte.dart';
import '../../widgets/app_toast.dart';
import '../clientes/registro_cliente_screen.dart';
import 'detalle_prestamo_screen.dart';

class CrearPrestamoScreen extends StatefulWidget {
  final Cliente? clientePreseleccionado;

  const CrearPrestamoScreen({super.key, this.clientePreseleccionado});

  @override
  State<CrearPrestamoScreen> createState() => _CrearPrestamoScreenState();
}

class _CrearPrestamoScreenState extends State<CrearPrestamoScreen> {
  final _formKey = GlobalKey<FormState>();

  Cliente? _clienteSeleccionado;
  List<Cliente> _clientesDisponibles = [];

  final _capitalCtrl = TextEditingController(text: '1000');
  final _tasaCtrl = TextEditingController(text: '20'); // 20% default (RF-08)
  final _notaCtrl = TextEditingController();
  final _relacionGaranteCtrl = TextEditingController();

  Cliente? _garanteSeleccionado;
  final List<GarantiaFisicaInicialInput> _prendasIniciales = [];

  late DateTime _fechaDesembolsoSeleccionada;

  PeriodoTasa _periodoTasa = PeriodoTasa.mensual;
  TipoModalidadInteres _modalidad = TipoModalidadInteres.simple;
  bool _prorratearInteres = false;

  int _diaSemanaDeseado = DateTime.now().weekday;
  int _diaMesDeseado = DateTime.now().day;
  int _mesAnualDeseado = DateTime.now().month;
  int _mesEntregaDeseado = DateTime.now().month;
  int _anioEntregaDeseado = DateTime.now().year;

  bool _cargando = false;
  bool _calculandoResumen = false;
  Timer? _debounceResumenTimer;
  bool _mostrarOpcionesAvanzadas = false;
  final ScrollController _scrollCtrl = ScrollController();
  final GlobalKey _avanzadasKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _fechaDesembolsoSeleccionada = DateTime.now();
    _mesEntregaDeseado = _fechaDesembolsoSeleccionada.month;
    _anioEntregaDeseado = _fechaDesembolsoSeleccionada.year;
    _clienteSeleccionado = widget.clientePreseleccionado;
    _capitalCtrl.addListener(_onValoresModificados);
    _tasaCtrl.addListener(_onValoresModificados);
    _cargarClientes();
    _cargarTasaPredeterminada();
  }

  void _onValoresModificados() {
    setState(() {});
    _onValoresCambiados();
  }

  bool get _formularioValido {
    if (_clienteSeleccionado == null) return false;
    final cap = double.tryParse(_capitalCtrl.text) ?? 0.0;
    if (cap <= 0 || cap > 10000000) return false;
    final tasa = double.tryParse(_tasaCtrl.text);
    if (tasa == null || tasa < 0 || tasa > 500) return false;
    return true;
  }

  String get _mensajeBotonFlotante {
    if (_clienteSeleccionado == null) {
      return 'Seleccioná un cliente';
    }
    final cap = double.tryParse(_capitalCtrl.text) ?? 0.0;
    if (cap <= 0) {
      return 'Ingresá el capital';
    }
    if (cap > 10000000) {
      return 'Capital excede el máximo';
    }
    final tasa = double.tryParse(_tasaCtrl.text);
    if (tasa == null || tasa < 0) {
      return 'Ingresá la tasa de interés';
    }
    if (tasa > 500) {
      return 'Tasa excede el 500%';
    }
    return 'Confirmar y Desembolsar';
  }

  Future<void> _cargarTasaPredeterminada() async {
    try {
      final tasa = await ServiceLocator.configuracionRepo.obtenerTasaPredeterminada();
      if (mounted) {
        setState(() {
          final texto = tasa.truncateToDouble() == tasa ? tasa.toInt().toString() : tasa.toString();
          _tasaCtrl.text = texto;
        });
        _onValoresCambiados();
      }
    } catch (_) {}
  }

  Future<void> _cargarClientes() async {
    final clientes = await ServiceLocator.buscarClientes.execute();
    if (mounted) {
      setState(() {
        _clientesDisponibles = clientes.where((c) => !c.esListaNegra).toList();
        if (_clienteSeleccionado == null && _clientesDisponibles.isNotEmpty) {
          _clienteSeleccionado = _clientesDisponibles.first;
        } else if (_clienteSeleccionado != null) {
          _clienteSeleccionado = _clientesDisponibles.firstWhere(
            (c) => c.id == _clienteSeleccionado!.id,
            orElse: () => _clienteSeleccionado!,
          );
        }
      });
    }
  }

  Future<void> _crearNuevoCliente() async {
    final nuevoCliente = await Navigator.push<Cliente>(
      context,
      MaterialPageRoute(builder: (_) => const RegistroClienteScreen()),
    );

    if (nuevoCliente != null) {
      await _cargarClientes();
      if (mounted) {
        setState(() {
          _clienteSeleccionado = _clientesDisponibles.firstWhere(
            (c) => c.id == nuevoCliente.id,
            orElse: () => nuevoCliente,
          );
        });
      }
    }
  }

  Future<void> _abrirSelectorCliente() async {
    final clienteElegido = await showModalBottomSheet<Cliente>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _ModalSelectorCliente(
        clientes: _clientesDisponibles,
        clienteActual: _clienteSeleccionado,
        onCrearNuevo: () async {
          Navigator.pop(ctx);
          await _crearNuevoCliente();
        },
      ),
    );

    if (clienteElegido != null && mounted) {
      setState(() {
        _clienteSeleccionado = clienteElegido;
      });
    }
  }

  Future<void> _abrirSelectorGarante() async {
    final opcionesGarantes = _clientesDisponibles
        .where((c) => _clienteSeleccionado == null || c.id != _clienteSeleccionado!.id)
        .toList();

    final resultado = await showModalBottomSheet<_ResultadoSelectorGarante>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _ModalSelectorGarante(
        clientes: opcionesGarantes,
        garanteActual: _garanteSeleccionado,
      ),
    );

    if (resultado != null && mounted) {
      setState(() {
        if (resultado.esSinGarante) {
          _garanteSeleccionado = null;
          _relacionGaranteCtrl.clear();
        } else if (resultado.cliente != null) {
          _garanteSeleccionado = resultado.cliente;
        }
      });
    }
  }

  @override
  void dispose() {
    _debounceResumenTimer?.cancel();
    _capitalCtrl.removeListener(_onValoresModificados);
    _tasaCtrl.removeListener(_onValoresModificados);
    _capitalCtrl.dispose();
    _tasaCtrl.dispose();
    _notaCtrl.dispose();
    _relacionGaranteCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  DateTime? _primerCorteMemo;
  List<DateTime>? _proximosCortesMemo;

  void _invalidarProyecciones() {
    _primerCorteMemo = null;
    _proximosCortesMemo = null;
  }

  void _onValoresCambiados() {
    _invalidarProyecciones();
    _debounceResumenTimer?.cancel();
    if (!_calculandoResumen) {
      setState(() {
        _calculandoResumen = true;
      });
    }

    _debounceResumenTimer = Timer(const Duration(milliseconds: 200), () {
      if (mounted) {
        setState(() {
          _calculandoResumen = false;
        });
      }
    });
  }

  void _agregarCapitalRapido(double extra) {
    final actual = double.tryParse(_capitalCtrl.text) ?? 0.0;
    final nuevo = (actual + extra).clamp(0.0, 10000000.0);
    _capitalCtrl.text = nuevo.toStringAsFixed(0);
    _onValoresCambiados();
  }

  Money get _capitalActual {
    final val = double.tryParse(_capitalCtrl.text) ?? 0.0;
    return Money.fromBs(val);
  }

  double get _tasaActual => double.tryParse(_tasaCtrl.text) ?? 0.0;

  Money get _interesProyectado => _capitalActual.applyPercentage(_tasaActual);

  DateTime get _fechaDesembolso => _fechaDesembolsoSeleccionada;

  int get _cortesVencidosCount {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final primerCorteDia = DateTime(_primerCorte.year, _primerCorte.month, _primerCorte.day);
    if (primerCorteDia.isAfter(today)) return 0;

    int count = 0;
    DateTime cursor = primerCorteDia;
    while (!cursor.isAfter(today)) {
      count++;
      final diaRef = (_periodoTasa == PeriodoTasa.mensual) ? _diaMesDeseado : _primerCorte.day;
      cursor = CalculadorFechasCorte.calcularSiguienteCorte(
        cortePrevio: cursor,
        periodo: _periodoTasa,
        diaMesReferencia: diaRef,
      );
    }
    return count;
  }

  Money get _interesRetroactivoEstimado {
    final count = _cortesVencidosCount;
    if (count == 0) return Money.zero;
    if (_aplicaProrrateoPrimerCorte) {
      final intPrimerCorte = _interesPrimerCorte.cents;
      final intResto = (count - 1) * _interesProyectado.cents;
      return Money.fromCents(intPrimerCorte + intResto);
    }
    return Money.fromCents(_interesProyectado.cents * count);
  }

  DateTime get _primerCorte {
    return _primerCorteMemo ??= CalculadorFechasCorte.calcularPrimerCorte(
      fechaDesembolso: _fechaDesembolso,
      periodo: _periodoTasa,
      diaSemanaDeseado: _diaSemanaDeseado,
      diaMesDeseado: _diaMesDeseado,
      mesAnualDeseado: _mesAnualDeseado,
    );
  }

  List<DateTime> get _proximosCortes {
    return _proximosCortesMemo ??= CalculadorFechasCorte.proyectarCortes(
      fechaDesembolso: _fechaDesembolso,
      periodo: _periodoTasa,
      diaSemanaDeseado: _diaSemanaDeseado,
      diaMesDeseado: _diaMesDeseado,
      mesAnualDeseado: _mesAnualDeseado,
      cantidad: 3,
    );
  }

  int get _diasHastaPrimerCorte {
    final fDesembolso = DateTime(
      _fechaDesembolso.year,
      _fechaDesembolso.month,
      _fechaDesembolso.day,
    );
    final fPrimerCorte = DateTime(
      _primerCorte.year,
      _primerCorte.month,
      _primerCorte.day,
    );
    final diff = fPrimerCorte.difference(fDesembolso).inDays;
    return diff <= 0 ? 1 : diff;
  }

  bool get _esCicloCompletoPrimerCorte {
    return CalculadorFechasCorte.esCicloCompleto(
      fechaInicio: _fechaDesembolso,
      fechaCorte: _primerCorte,
      periodo: _periodoTasa,
      diaSemanaDeseado: _diaSemanaDeseado,
      diaMesDeseado: _diaMesDeseado,
      mesAnualDeseado: _mesAnualDeseado,
    );
  }

  bool get _aplicaProrrateoPrimerCorte {
    return _periodoTasa != PeriodoTasa.diario &&
        _prorratearInteres &&
        !_esCicloCompletoPrimerCorte;
  }

  Money get _interesPrimerCorte {
    final base = _interesProyectado;
    if (_aplicaProrrateoPrimerCorte) {
      final prop = _diasHastaPrimerCorte / _periodoTasa.diasReferencia;
      return Money.fromCents((base.cents * prop).round());
    }
    return base;
  }

  String _formatearFechaCorta(DateTime dt) {
    const meses = ['Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun', 'Jul', 'Ago', 'Sep', 'Oct', 'Nov', 'Dic'];
    final dia = dt.day.toString().padLeft(2, '0');
    final mes = meses[dt.month - 1];
    return '$dia $mes ${dt.year}';
  }

  Future<void> _guardarPrestamo() async {
    if (!_formKey.currentState!.validate()) return;
    if (_clienteSeleccionado == null) {
      AppToast.mostrarError(
        context: context,
        titulo: 'Cliente Requerido',
        mensaje: 'Seleccioná un cliente para el préstamo.',
      );
      return;
    }

    setState(() => _cargando = true);
    try {
      final now = DateTime.now();
      final hoy = DateTime(now.year, now.month, now.day);
      final esHoy = _fechaDesembolsoSeleccionada.year == hoy.year &&
          _fechaDesembolsoSeleccionada.month == hoy.month &&
          _fechaDesembolsoSeleccionada.day == hoy.day;

      final fechaInicioFinal = esHoy
          ? now.millisecondsSinceEpoch
          : DateTime(
              _fechaDesembolsoSeleccionada.year,
              _fechaDesembolsoSeleccionada.month,
              _fechaDesembolsoSeleccionada.day,
              now.hour,
              now.minute,
              now.second,
            ).millisecondsSinceEpoch;

      final prestamoCreado = await ServiceLocator.crearPrestamo.execute(
        clienteId: _clienteSeleccionado!.id!,
        capitalInicial: _capitalActual,
        tasa: TasaInteres(porcentaje: _tasaActual, periodo: _periodoTasa),
        modalidad: _modalidad,
        prorratearInteres: _prorratearInteres,
        fechaInicio: fechaInicioFinal,
        fechaPrimerCorte: _primerCorte.millisecondsSinceEpoch,
        nota: _notaCtrl.text.trim().isNotEmpty ? _notaCtrl.text.trim() : null,
        garanteClienteId: _garanteSeleccionado?.id,
        relacionGarante: _relacionGaranteCtrl.text.trim().isNotEmpty ? _relacionGaranteCtrl.text.trim() : null,
        garantiasFisicasIniciales: _prendasIniciales.isNotEmpty ? _prendasIniciales : null,
      );

      if (mounted) {
        Navigator.pop(context, prestamoCreado);

        await Future.delayed(const Duration(milliseconds: 180));

        AppToast.mostrarExito(
          titulo: 'Préstamo Otorgado',
          mensaje: 'Se desembolsó ${_capitalActual.formatBs()} a ${_clienteSeleccionado!.nombreVisual}',
          accionTexto: 'VER PRÉSTAMO',
          onAccion: () {
            AppToast.navigatorKey.currentState?.push(
              MaterialPageRoute(
                builder: (_) => DetallePrestamoScreen(prestamoId: prestamoCreado.id!),
              ),
            );
          },
        );
      }
    } catch (e) {
      if (mounted) {
        String errorMsg;
        if (e is StateError) {
          errorMsg = e.message;
        } else if (e is ArgumentError) {
          errorMsg = e.message?.toString() ?? e.toString();
        } else {
          errorMsg = e
              .toString()
              .replaceAll('Bad state: ', '')
              .replaceAll('Exception: ', '')
              .replaceAll('ArgumentError: ', '')
              .replaceAll('StateError: ', '');
        }

        AppToast.mostrarError(
          context: context,
          titulo: 'No se pudo otorgar el préstamo',
          mensaje: errorMsg,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _cargando = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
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
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: const Text(
          'Nuevo Préstamo',
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          controller: _scrollCtrl,
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. TARJETA: CLIENTE DEUDOR
                _buildCardClienteDeudor(),
                const SizedBox(height: 16),

                // 2. TARJETA: CONDICIONES DEL PRÉSTAMO
                _buildCardCondicionesPrestamo(),
                const SizedBox(height: 16),

                // 3. TARJETA: RESUMEN DE LIQUIDACIÓN
                _buildResumenLiquidacionEnVivo(),
                const SizedBox(height: 16),

                // 4. DIVISOR INTERACTIVO: OPCIONES AVANZADAS
                _buildBotonColapsableAvanzadas(),

                if (_mostrarOpcionesAvanzadas) ...[
                  const SizedBox(height: 12),
                  // 5. TARJETA: ENTREGA Y MODALIDAD
                  KeyedSubtree(
                    key: _avanzadasKey,
                    child: _buildCardEntregaYModalidad(),
                  ),
                  const SizedBox(height: 16),
                  // 6. TARJETA: RESPALDO Y GARANTÍAS
                  _buildCardRespaldoYGarantias(),
                ],
              ],
            ),
          ),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: _buildBarraFlotanteDesembolso(),
    );
  }

  /// Tarjeta 1: Selección y datos del cliente deudor
  Widget _buildCardClienteDeudor() {
    return _buildCardContenedor(
      titulo: 'Cliente Deudor',
      subtitulo: 'Titular del crédito a desembolsar',
      icono: Icons.person_outline,
      colorIcono: AppColors.primary,
      colorFondoIcono: AppColors.primaryContainer,
      trailing: widget.clientePreseleccionado == null
          ? TextButton.icon(
              onPressed: _crearNuevoCliente,
              icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
              label: const Text('Nuevo'),
            )
          : null,
      children: [
        if (widget.clientePreseleccionado != null)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                const CircleAvatar(
                  radius: 20,
                  backgroundColor: AppColors.primaryContainer,
                  child: Icon(
                    Icons.person_outline,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.clientePreseleccionado!.nombreVisual,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: AppColors.primaryDark,
                        ),
                      ),
                      if (widget.clientePreseleccionado!.alias != null &&
                          widget.clientePreseleccionado!.alias!.isNotEmpty)
                        Text(
                          '"${widget.clientePreseleccionado!.alias}"',
                          style: const TextStyle(
                            color: AppColors.primary,
                            fontWeight: FontWeight.w500,
                            fontSize: 12,
                          ),
                        ),
                      Text(
                        'WhatsApp: ${widget.clientePreseleccionado!.telefonoPrincipal}',
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Tooltip(
                  message: 'Cliente fijado',
                  child: Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.lock_outline, size: 16, color: AppColors.primary),
                  ),
                ),
              ],
            ),
          )
        else if (_clientesDisponibles.isEmpty)
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                const Icon(Icons.people_outline, size: 36, color: AppColors.textMuted),
                const SizedBox(height: 8),
                const Text(
                  'Aún no tenés clientes registrados para otorgar un préstamo.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                ),
                const SizedBox(height: 12),
                ElevatedButton.icon(
                  onPressed: _crearNuevoCliente,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Registrar Primer Cliente'),
                ),
              ],
            ),
          )
        else
          FormField<Cliente>(
            initialValue: _clienteSeleccionado,
            validator: (val) {
              if (_clienteSeleccionado == null) {
                return 'Seleccioná un cliente para el préstamo';
              }
              return null;
            },
            builder: (state) {
              final c = _clienteSeleccionado;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  InkWell(
                    onTap: _abrirSelectorCliente,
                    borderRadius: BorderRadius.circular(14),
                    hoverColor: Colors.transparent,
                    focusColor: Colors.transparent,
                    splashColor: AppColors.primary.withValues(alpha: 0.15),
                    highlightColor: AppColors.primary.withValues(alpha: 0.08),
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: c != null
                            ? AppColors.primaryContainer.withValues(alpha: 0.2)
                            : AppColors.surfaceSubtle,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: state.hasError
                              ? AppColors.mora
                              : c != null
                                  ? AppColors.primary.withValues(alpha: 0.4)
                                  : AppColors.border,
                          width: state.hasError || c != null ? 1.5 : 1.0,
                        ),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 20,
                            backgroundColor: c != null
                                ? AppColors.primaryContainer
                                : Colors.grey.shade100,
                            child: Icon(
                              Icons.person_outline,
                              color: c != null ? AppColors.primary : Colors.grey,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: c != null
                                ? Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        c.nombreVisual,
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                          color: AppColors.primaryDark,
                                        ),
                                      ),
                                      Text(
                                        'WhatsApp: ${c.telefonoPrincipal}',
                                        style: const TextStyle(
                                          color: AppColors.textSecondary,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  )
                                : const Text(
                                    'Toca para seleccionar cliente...',
                                    style: TextStyle(
                                      color: AppColors.textMuted,
                                      fontSize: 14,
                                    ),
                                  ),
                          ),
                          const Icon(Icons.arrow_drop_down, color: AppColors.primary),
                        ],
                      ),
                    ),
                  ),
                  if (state.hasError)
                    Padding(
                      padding: const EdgeInsets.only(left: 12, top: 6),
                      child: Text(
                        state.errorText!,
                        style: const TextStyle(color: AppColors.mora, fontSize: 12),
                      ),
                    ),
                ],
              );
            },
          ),
      ],
    );
  }

  /// Tarjeta 2: Condiciones esenciales (Capital con chips, tasa y ciclo de corte)
  Widget _buildCardCondicionesPrestamo() {
    final capVal = double.tryParse(_capitalCtrl.text) ?? 0.0;
    final esCapValido = capVal > 0 && capVal <= 10000000;
    final tasaVal = double.tryParse(_tasaCtrl.text) ?? -1.0;
    final esTasaValida = tasaVal >= 0 && tasaVal <= 500;

    return _buildCardContenedor(
      titulo: 'Condiciones del Préstamo',
      subtitulo: 'Capital, tasa pactada y ciclo de cobro',
      icono: Icons.attach_money_rounded,
      colorIcono: AppColors.desembolso,
      colorFondoIcono: AppColors.desembolsoContainer,
      children: [
        _buildLabel('Capital a Desembolsar (Bs)'),
        TextFormField(
          controller: _capitalCtrl,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          maxLength: 10,
          inputFormatters: [
            FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
          ],
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
          decoration: _buildInputDecoration(
            hintText: 'Ej: 1000',
            prefixIcon: Icons.payments_outlined,
            prefixText: _capitalCtrl.text.isNotEmpty ? 'Bs  ' : null,
            esRequerido: true,
            esValido: esCapValido,
          ),
          validator: (val) {
            if (val == null || val.trim().isEmpty) return 'Ingresá el monto de capital';
            final numVal = double.tryParse(val.trim()) ?? 0.0;
            if (numVal <= 0) return 'El capital debe ser mayor a 0';
            if (numVal > 10000000) return 'El monto máximo es de Bs 10,000,000';
            return null;
          },
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            _buildChipRapido('Bs 500', 500),
            _buildChipRapido('Bs 1,000', 1000),
            _buildChipRapido('Bs 2,000', 2000),
            _buildChipRapido('Bs 5,000', 5000),
          ],
        ),
        const SizedBox(height: 20),
        _buildLabel('Tasa de Interés y Período'),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              flex: 2,
              child: TextFormField(
                controller: _tasaCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                maxLength: 5,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                ],
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                decoration: _buildInputDecoration(
                  hintText: 'Ej: 20',
                  prefixIcon: Icons.percent_rounded,
                  suffixText: '%',
                  esRequerido: true,
                  esValido: esTasaValida,
                ),
                validator: (val) {
                  if (val == null || val.trim().isEmpty) return 'Ingresá la tasa';
                  final numVal = double.tryParse(val.trim());
                  if (numVal == null) return 'Inválida';
                  if (numVal < 0) return '>= 0';
                  if (numVal > 500) return '<= 500%';
                  return null;
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 3,
              child: DropdownButtonFormField<PeriodoTasa>(
                value: _periodoTasa,
                items: PeriodoTasa.values.map((p) {
                  return DropdownMenuItem(value: p, child: Text(p.etiqueta));
                }).toList(),
                onChanged: (val) {
                  if (val != null) {
                    setState(() {
                      _periodoTasa = val;
                      if (_periodoTasa == PeriodoTasa.diario) {
                        _prorratearInteres = false;
                      }
                    });
                    _onValoresCambiados();
                  }
                },
                decoration: _buildInputDecoration(
                  hintText: 'Período',
                  prefixIcon: Icons.calendar_today_outlined,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        _buildLabel('Día de Cobro'),
        _buildConfiguracionCorte(),
      ],
    );
  }

  /// Tarjeta 3: Resumen dinámico en vivo de liquidación al 1° corte
  Widget _buildResumenLiquidacionEnVivo() {
    return AnimatedOpacity(
      opacity: _calculandoResumen ? 0.6 : 1.0,
      duration: const Duration(milliseconds: 150),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFF7C3AED).withValues(alpha: 0.3)),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF7C3AED).withValues(alpha: 0.04),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: const BoxDecoration(
                    color: Color(0xFFF5F3FF),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.receipt_long_outlined, color: Color(0xFF7C3AED), size: 20),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Resumen de Liquidación',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primaryDark,
                        ),
                      ),
                      Text(
                        'Proyección estimada al primer corte',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_calculandoResumen)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF7C3AED)),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('Capital inicial:', style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
                Text(_capitalActual.formatBs(), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _aplicaProrrateoPrimerCorte
                      ? 'Interés 1° corte (prorrateado):'
                      : 'Interés ${_periodoTasa.etiqueta.toLowerCase()}:',
                  style: const TextStyle(color: AppColors.textSecondary, fontSize: 13),
                ),
                Text(
                  _interesPrimerCorte.formatBs(),
                  style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.primary, fontSize: 13),
                ),
              ],
            ),
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Divider(height: 1, color: AppColors.divider),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Total al primer corte:',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.textPrimary),
                ),
                Text(
                  (_capitalActual + _interesPrimerCorte).formatBs(),
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: AppColors.primaryDark),
                ),
              ],
            ),
            _buildAlertaCortesRetroactivos(),
          ],
        ),
      ),
    );
  }

  /// Acordeón colapsable para Opciones Avanzadas (Sin badges)
  void _toggleOpcionesAvanzadas() {
    final nuevoEstado = !_mostrarOpcionesAvanzadas;
    setState(() {
      _mostrarOpcionesAvanzadas = nuevoEstado;
    });

    if (nuevoEstado) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _avanzadasKey.currentContext;
        if (ctx != null) {
          Scrollable.ensureVisible(
            ctx,
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeInOutCubic,
            alignment: 0.05,
          );
        }
      });
    }
  }

  /// Divisor horizontal interactivo con botón sutil para Opciones Avanzadas
  Widget _buildBotonColapsableAvanzadas() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          const Expanded(
            child: Divider(
              color: AppColors.divider,
              thickness: 1,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Material(
              color: _mostrarOpcionesAvanzadas
                  ? AppColors.primaryContainer.withValues(alpha: 0.35)
                  : Colors.white,
              borderRadius: BorderRadius.circular(20),
              elevation: 0,
              child: InkWell(
                onTap: _toggleOpcionesAvanzadas,
                borderRadius: BorderRadius.circular(20),
                hoverColor: Colors.transparent,
                focusColor: Colors.transparent,
                splashColor: AppColors.primary.withValues(alpha: 0.15),
                highlightColor: AppColors.primary.withValues(alpha: 0.08),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: _mostrarOpcionesAvanzadas
                          ? AppColors.primary.withValues(alpha: 0.35)
                          : AppColors.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        size: 15,
                        color: _mostrarOpcionesAvanzadas ? AppColors.primary : AppColors.textSecondary,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'Opciones Avanzadas',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: _mostrarOpcionesAvanzadas ? AppColors.primaryDark : AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        _mostrarOpcionesAvanzadas
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: _mostrarOpcionesAvanzadas ? AppColors.primary : AppColors.textSecondary,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const Expanded(
            child: Divider(
              color: AppColors.divider,
              thickness: 1,
            ),
          ),
        ],
      ),
    );
  }

  /// Tarjeta 4: Opciones avanzadas de Entrega y Modalidad
  Widget _buildCardEntregaYModalidad() {
    return _buildCardContenedor(
      titulo: 'Entrega y Modalidad',
      subtitulo: 'Fecha de desembolso, prorrateo y modalidad',
      icono: Icons.event_available_outlined,
      colorIcono: const Color(0xFF0D9488),
      colorFondoIcono: const Color(0xFFCCFBF1),
      children: [
        _buildSelectorFechaEntrega(),
        if (_periodoTasa != PeriodoTasa.diario) ...[
          const SizedBox(height: 16),
          _buildSwitchProrrateo(),
        ],
        const SizedBox(height: 16),
        _buildSelectorModalidad(),
      ],
    );
  }

  /// Tarjeta 5: Opciones avanzadas de Respaldo y Garantías
  Widget _buildCardRespaldoYGarantias() {
    return _buildCardContenedor(
      titulo: 'Respaldo y Garantías',
      subtitulo: 'Garante personal, prendas físicas y notas',
      icono: Icons.shield_outlined,
      colorIcono: const Color(0xFFD97706),
      colorFondoIcono: const Color(0xFFFEF3C7),
      children: [
        _buildCampoNota(),
        const SizedBox(height: 16),
        _buildSeccionGarante(),
        const SizedBox(height: 16),
        _buildSeccionPrendas(),
      ],
    );
  }

  /// Barra flotante persistente con validación interactiva en tiempo real
  Widget _buildBarraFlotanteDesembolso() {
    final valido = _formularioValido;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: SizedBox(
        width: double.infinity,
        height: 52,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: (valido && !_cargando)
                ? [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.38),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : [],
          ),
          child: Material(
            color: (_cargando || !valido) ? const Color(0xFF859F91) : AppColors.primary,
            borderRadius: BorderRadius.circular(16),
            child: InkWell(
              onTap: (_cargando || !valido) ? null : _guardarPrestamo,
              borderRadius: BorderRadius.circular(16),
              hoverColor: Colors.transparent,
              focusColor: Colors.transparent,
              splashColor: Colors.white24,
              highlightColor: Colors.white12,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Center(
                  child: _cargando
                      ? const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(
                              height: 20,
                              width: 20,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            ),
                            SizedBox(width: 12),
                            Text(
                              'Desembolsando...',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: Colors.white),
                            ),
                          ],
                        )
                      : Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              valido ? Icons.check_circle_outline : Icons.lock_outline,
                              size: 20,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                _mensajeBotonFlotante,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13.5,
                                  color: Colors.white,
                                  height: 1.15,
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  }

  void _mostrarDialogoProrrateo() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.pie_chart_outline, color: AppColors.primary, size: 22),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Prorrateo de Interés',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'El prorrateo es una regla de proporcionalidad temporal diaria que calcula el interés exacto según los días reales de uso del dinero en cada momento:',
                style: TextStyle(fontSize: 13, height: 1.4, color: AppColors.textPrimary),
              ),
              const SizedBox(height: 12),
              const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('1. ', style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.primaryDark, fontSize: 13)),
                  Expanded(
                    child: Text(
                      'Desembolso inicial a mitad de ciclo: Cobra únicamente los días transcurridos entre la fecha de entrega y la fecha del primer corte.',
                      style: TextStyle(fontSize: 12.5, height: 1.35),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('2. ', style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.primaryDark, fontSize: 13)),
                  Expanded(
                    child: Text(
                      'Amortizaciones anticipadas a capital: Si el cliente abona capital antes del corte, el interés se calcula en dos tramos proporcionales (días con capital anterior y días con el nuevo saldo reducido).',
                      style: TextStyle(fontSize: 12.5, height: 1.35),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('3. ', style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.primaryDark, fontSize: 13)),
                  Expanded(
                    child: Text(
                      'Ampliaciones o desembolsos adicionales: Los montos extras entregados a mitad de mes devengan interés únicamente desde el día de su entrega hasta el corte.',
                      style: TextStyle(fontSize: 12.5, height: 1.35),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('4. ', style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.primaryDark, fontSize: 13)),
                  Expanded(
                    child: Text(
                      'Modificación o reestructuración de tasa: Si se pacta una nueva tasa a mitad de período, se aplica la tasa anterior hasta la fecha de cambio y la nueva en los días restantes.',
                      style: TextStyle(fontSize: 12.5, height: 1.35),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.divider),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.compare_arrows_rounded, size: 16, color: AppColors.primary),
                        SizedBox(width: 6),
                        Text(
                          'Con vs Sin Prorrateo',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                        ),
                      ],
                    ),
                    SizedBox(height: 6),
                    Text(
                      '• Con prorrateo: Cobro financiero exacto. Se paga por los días reales que el cliente tuvo el dinero en mano.',
                      style: TextStyle(fontSize: 12, height: 1.35, color: AppColors.textPrimary),
                    ),
                    SizedBox(height: 4),
                    Text(
                      '• Sin prorrateo: Práctica de período cerrado. Se cobra siempre la cuota completa del período (semana o mes cerrado), sin importar en qué día se inició o modificó el crédito.',
                      style: TextStyle(fontSize: 12, height: 1.35, color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text('Entendido'),
          ),
        ],
      ),
    );
  }

  void _mostrarDialogoModalidad() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.calculate_outlined, color: AppColors.primary, size: 22),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Modalidades de Cálculo',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Interés Simple',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: AppColors.primaryDark),
              ),
              const SizedBox(height: 4),
              const Text(
                'El interés se calcula siempre sobre el capital original. El interés acumulado impago nunca genera nuevos intereses.',
                style: TextStyle(fontSize: 12.5, height: 1.35),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.divider),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.show_chart, size: 15, color: AppColors.primary),
                        SizedBox(width: 6),
                        Text(
                          'Ejemplo Simple',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                        ),
                      ],
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Prestás Bs 1,000 al 20% mensual:\n• Mes 1: Genera Bs 200.\n• Mes 2 (si no pagó): Acumula Bs 400 de interés total. El capital sigue siendo exactamente Bs 1,000.',
                      style: TextStyle(fontSize: 12, height: 1.35, color: AppColors.textPrimary),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Interés Compuesto',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: AppColors.primaryDark),
              ),
              const SizedBox(height: 4),
              const Text(
                'Si el cliente no paga los intereses al vencimiento, el interés impago se suma al capital (capitalización), generando intereses sobre una deuda mayor.',
                style: TextStyle(fontSize: 12.5, height: 1.35),
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.surfaceElevated.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.divider),
                ),
                child: const Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.stacked_line_chart, size: 15, color: AppColors.primary),
                        SizedBox(width: 6),
                        Text(
                          'Ejemplo Compuesto',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                        ),
                      ],
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Prestás Bs 1,000 al 20% mensual:\n• Mes 1: Debe Bs 200 de interés.\n• Si no paga, se capitaliza: la nueva deuda es Bs 1,200.\n• Mes 2: El 20% se calcula sobre Bs 1,200 = Bs 240.',
                      style: TextStyle(fontSize: 12, height: 1.35, color: AppColors.textPrimary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            child: const Text('Entendido'),
          ),
        ],
      ),
    );
  }

  /// Switch de prorrateo con diálogo explicativo pedagógico
  Widget _buildSwitchProrrateo() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.surfaceSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                const Text(
                  'Prorratear interés',
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    fontSize: 14,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(width: 6),
                Tooltip(
                  message: 'Explicación de prorrateo',
                  child: InkWell(
                    onTap: _mostrarDialogoProrrateo,
                    borderRadius: BorderRadius.circular(16),
                    hoverColor: Colors.transparent,
                    focusColor: Colors.transparent,
                    splashColor: AppColors.primary.withValues(alpha: 0.15),
                    highlightColor: AppColors.primary.withValues(alpha: 0.08),
                    child: const Padding(
                      padding: EdgeInsets.all(4),
                      child: Icon(Icons.info_outline, size: 18, color: AppColors.primary),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Switch(
            value: _prorratearInteres,
            activeColor: AppColors.primary,
            onChanged: (val) {
              setState(() => _prorratearInteres = val);
              _onValoresCambiados();
            },
          ),
        ],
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

  /// Selector de modalidad simple vs compuesto con diálogo pedagógico
  Widget _buildSelectorModalidad() {
    final bool esSimple = _modalidad == TipoModalidadInteres.simple;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Text(
              'Modalidad de Cálculo',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
            const SizedBox(width: 6),
            Tooltip(
              message: 'Diferencia entre Interés Simple y Compuesto',
              child: InkWell(
                onTap: _mostrarDialogoModalidad,
                borderRadius: BorderRadius.circular(16),
                hoverColor: Colors.transparent,
                focusColor: Colors.transparent,
                splashColor: AppColors.primary.withValues(alpha: 0.15),
                highlightColor: AppColors.primary.withValues(alpha: 0.08),
                child: const Padding(
                  padding: EdgeInsets.all(4),
                  child: Icon(Icons.info_outline, size: 18, color: AppColors.primary),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 42,
          child: Row(
            children: [
              Expanded(
                child: _buildMitadToggle(
                  label: 'Interés Simple',
                  icono: Icons.show_chart_rounded,
                  esIzquierda: true,
                  seleccionado: esSimple,
                  onTap: () {
                    if (!esSimple) {
                      setState(() => _modalidad = TipoModalidadInteres.simple);
                      _onValoresCambiados();
                    }
                  },
                ),
              ),
              Expanded(
                child: _buildMitadToggle(
                  label: 'Compuesto',
                  icono: Icons.stacked_line_chart_rounded,
                  esIzquierda: false,
                  seleccionado: !esSimple,
                  onTap: () {
                    if (esSimple) {
                      setState(() => _modalidad = TipoModalidadInteres.compuesto);
                      _onValoresCambiados();
                    }
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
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
                color: AppColors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  esSimple
                      ? 'Interés Simple: La tasa se aplica sobre el capital prestado en cada período.'
                      : 'Interés Compuesto: Los intereses no cancelados se capitalizan sobre el saldo anterior.',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                    height: 1.25,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Chip rápido de incremento de capital con animación de escala
  Widget _buildChipRapido(String texto, double valor) {
    return _BotonChipRapido(
      texto: texto,
      valor: valor,
      onTap: () => _agregarCapitalRapido(valor),
    );
  }

  /// Label superior estático sin cortes de borde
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

  /// Decoración unificada de campos de texto
  InputDecoration _buildInputDecoration({
    required String hintText,
    required IconData prefixIcon,
    String? prefixText,
    String? suffixText,
    bool esRequerido = false,
    bool esValido = false,
  }) {
    final Color colorFondo;
    final Color colorBorde;
    final Color colorIcono;

    if (esValido) {
      colorFondo = AppColors.primaryContainer.withValues(alpha: 0.35);
      colorBorde = AppColors.primary;
      colorIcono = AppColors.primary;
    } else if (esRequerido) {
      colorFondo = const Color(0xFFF0FDF5);
      colorBorde = AppColors.primary.withValues(alpha: 0.35);
      colorIcono = AppColors.primary.withValues(alpha: 0.75);
    } else {
      colorFondo = AppColors.surfaceSubtle;
      colorBorde = AppColors.border;
      colorIcono = AppColors.textSecondary;
    }

    final bordeActivo = BorderSide(color: colorBorde, width: esValido ? 1.5 : 1.0);

    return InputDecoration(
      counterText: '',
      hintText: hintText,
      hintStyle: TextStyle(
        color: AppColors.textMuted.withValues(alpha: 0.65),
        fontSize: 14,
      ),
      prefixText: prefixText,
      prefixStyle: const TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.bold,
        color: AppColors.primary,
      ),
      suffixText: suffixText,
      suffixStyle: const TextStyle(
        fontSize: 15,
        fontWeight: FontWeight.bold,
        color: AppColors.primary,
      ),
      prefixIcon: Icon(prefixIcon, size: 20, color: colorIcono),
      filled: true,
      fillColor: colorFondo,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: bordeActivo,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: bordeActivo,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.8),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.mora),
      ),
    );
  }

  /// Tarjeta estilizada con cabecera temática e icono distintivo
  Widget _buildCardContenedor({
    required String titulo,
    required String subtitulo,
    required IconData icono,
    required Color colorIcono,
    required Color colorFondoIcono,
    required List<Widget> children,
    Widget? trailing,
  }) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: colorFondoIcono,
                  shape: BoxShape.circle,
                ),
                child: Icon(icono, color: colorIcono, size: 20),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      titulo,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primaryDark,
                      ),
                    ),
                    Text(
                      subtitulo,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
          const SizedBox(height: 16),
          ...children,
        ],
      ),
    );
  }

  Widget _buildSelectorFechaEntrega() {
    final now = DateTime.now();
    final hoy = DateTime(now.year, now.month, now.day);
    final esHoy = _fechaDesembolsoSeleccionada.year == hoy.year &&
        _fechaDesembolsoSeleccionada.month == hoy.month &&
        _fechaDesembolsoSeleccionada.day == hoy.day;
    final diasAtras = hoy.difference(_fechaDesembolsoSeleccionada).inDays;

    final limiteInferior = hoy.subtract(const Duration(days: 7));
    final anio = _anioEntregaDeseado;
    final mes = _mesEntregaDeseado;
    final diasEnMesActual = CalculadorFechasCorte.diasEnMes(anio, mes);
    final primerDiaMes = DateTime(anio, mes, 1);
    final offsetPrimerDia = primerDiaMes.weekday - 1; // 0..6
    const diasSemanaHeader = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];
    const mesesNombres = [
      'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio',
      'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'
    ];
    final nombreMes = '${mesesNombres[mes - 1]} $anio';

    final primerDiaMesActual = DateTime(anio, mes, 1);
    final primerDiaLimite = DateTime(limiteInferior.year, limiteInferior.month, 1);
    final primerDiaHoy = DateTime(hoy.year, hoy.month, 1);
    final puedeIrAtras = primerDiaMesActual.isAfter(primerDiaLimite);
    final puedeIrAdelante = primerDiaMesActual.isBefore(primerDiaHoy);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLabel('Fecha de Entrega del Dinero'),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 320),
            child: Container(
              margin: const EdgeInsets.only(bottom: 4),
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
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (puedeIrAtras || puedeIrAdelante)
                            InkWell(
                              onTap: puedeIrAtras
                                  ? () {
                                      setState(() {
                                        if (_mesEntregaDeseado == 1) {
                                          _mesEntregaDeseado = 12;
                                          _anioEntregaDeseado--;
                                        } else {
                                          _mesEntregaDeseado--;
                                        }
                                      });
                                    }
                                  : null,
                              borderRadius: BorderRadius.circular(6),
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Icon(
                                  Icons.chevron_left,
                                  size: 20,
                                  color: puedeIrAtras ? AppColors.primary : Colors.grey.shade300,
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
                          if (puedeIrAtras || puedeIrAdelante)
                            InkWell(
                              onTap: puedeIrAdelante
                                  ? () {
                                      setState(() {
                                        if (_mesEntregaDeseado == 12) {
                                          _mesEntregaDeseado = 1;
                                          _anioEntregaDeseado++;
                                        } else {
                                          _mesEntregaDeseado++;
                                        }
                                      });
                                    }
                                  : null,
                              borderRadius: BorderRadius.circular(6),
                              child: Padding(
                                padding: const EdgeInsets.all(4),
                                child: Icon(
                                  Icons.chevron_right,
                                  size: 20,
                                  color: puedeIrAdelante ? AppColors.primary : Colors.grey.shade300,
                                ),
                              ),
                            ),
                        ],
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: (esHoy ? AppColors.primary : const Color(0xFF0D9488)).withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          esHoy
                              ? 'Hoy: Día ${hoy.day}'
                              : 'Hace $diasAtras ${diasAtras == 1 ? 'día' : 'días'}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: esHoy ? AppColors.primary : const Color(0xFF0D9488),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),

                  // Cabecera L M X J V S D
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

                  // Cuadrícula de días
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
                      final fechaDia = DateTime(anio, mes, diaNumero);
                      final esHabilitado = !fechaDia.isBefore(limiteInferior) && !fechaDia.isAfter(hoy);
                      final esDiaHoy = diaNumero == hoy.day && mes == hoy.month && anio == hoy.year;
                      final esSeleccionado = diaNumero == _fechaDesembolsoSeleccionada.day &&
                          mes == _fechaDesembolsoSeleccionada.month &&
                          anio == _fechaDesembolsoSeleccionada.year;

                      return InkWell(
                        onTap: esHabilitado
                            ? () {
                                setState(() {
                                  _fechaDesembolsoSeleccionada = fechaDia;
                                });
                                _onValoresCambiados();
                              }
                            : null,
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: esSeleccionado
                                ? AppColors.primary
                                : esDiaHoy
                                    ? AppColors.primary.withValues(alpha: 0.12)
                                    : esHabilitado
                                        ? AppColors.surfaceElevated.withValues(alpha: 0.3)
                                        : Colors.transparent,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: esSeleccionado
                                  ? AppColors.primary
                                  : esDiaHoy
                                      ? AppColors.primary
                                      : esHabilitado
                                          ? AppColors.divider
                                          : AppColors.divider.withValues(alpha: 0.25),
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
                                        : esHabilitado
                                            ? FontWeight.w500
                                            : FontWeight.normal,
                                    color: esSeleccionado
                                        ? Colors.white
                                        : !esHabilitado
                                            ? AppColors.textMuted.withValues(alpha: 0.28)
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
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Row(
            children: [
              Icon(
                esHoy ? Icons.check_circle_outline : Icons.history_rounded,
                size: 14,
                color: esHoy ? AppColors.primary : const Color(0xFF0D9488),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  esHoy
                      ? 'Entrega pactada hoy (Fecha estándar de desembolso)'
                      : 'Entrega retroactiva registrada el ${_formatearFechaCorta(_fechaDesembolsoSeleccionada)} (hace $diasAtras ${diasAtras == 1 ? 'día' : 'días'})',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: esHoy ? FontWeight.normal : FontWeight.w600,
                    color: esHoy ? AppColors.textSecondary : const Color(0xFF0D9488),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCampoNota() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLabel('Motivo o Nota'),
        TextFormField(
          controller: _notaCtrl,
          maxLength: 80,
          decoration: _buildInputDecoration(
            hintText: 'Ej: Mercadería feria, urgencia médica, personal...',
            prefixIcon: Icons.edit_note_outlined,
          ),
        ),
      ],
    );
  }

  Widget _buildSeccionGarante() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildLabel('Garante'),
        InkWell(
          onTap: _abrirSelectorGarante,
          borderRadius: BorderRadius.circular(14),
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          splashColor: AppColors.primary.withValues(alpha: 0.15),
          highlightColor: AppColors.primary.withValues(alpha: 0.08),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: _garanteSeleccionado != null
                  ? AppColors.surfaceSubtle
                  : Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _garanteSeleccionado != null
                    ? AppColors.primary.withValues(alpha: 0.5)
                    : AppColors.border,
                width: _garanteSeleccionado != null ? 1.5 : 1.0,
              ),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 20,
                  backgroundColor: _garanteSeleccionado != null
                      ? AppColors.primaryContainer
                      : Colors.grey.shade100,
                  child: Icon(
                    _garanteSeleccionado != null
                        ? Icons.shield_outlined
                        : Icons.person_off_outlined,
                    color: _garanteSeleccionado != null
                        ? AppColors.primary
                        : Colors.grey,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _garanteSeleccionado != null
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _garanteSeleccionado!.nombreVisual,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                                color: AppColors.primaryDark,
                              ),
                            ),
                            Text(
                              'WhatsApp: ${_garanteSeleccionado!.telefonoPrincipal}',
                              style: const TextStyle(
                                color: AppColors.textSecondary,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        )
                      : const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Sin garante',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 14,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            Text(
                              'Toca para seleccionar un garante o aval...',
                              style: TextStyle(
                                color: AppColors.textMuted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                ),
                const Icon(Icons.arrow_drop_down, color: AppColors.primary),
              ],
            ),
          ),
        ),
        if (_garanteSeleccionado != null) ...[
          const SizedBox(height: 10),
          TextFormField(
            controller: _relacionGaranteCtrl,
            maxLength: 50,
            decoration: _buildInputDecoration(
              hintText: 'Relación: Hermano, Amigo, Compañero de trabajo...',
              prefixIcon: Icons.people_outline,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildBotonAccionFila({
    required IconData icon,
    required Color color,
    required Color backgroundColor,
    required VoidCallback? onTap,
  }) {
    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        splashColor: color.withValues(alpha: 0.2),
        highlightColor: color.withValues(alpha: 0.1),
        child: Padding(
          padding: const EdgeInsets.all(6.5),
          child: Icon(icon, size: 16, color: color),
        ),
      ),
    );
  }

  Widget _buildSeccionPrendas() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            _buildLabel('Garantías Físicas'),
            TextButton.icon(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                foregroundColor: AppColors.primary,
              ),
              onPressed: () => _abrirModalPrenda(),
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Agregar Prenda', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        if (_prendasIniciales.isEmpty)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.border),
            ),
            child: const Row(
              children: [
                Icon(Icons.info_outline, size: 20, color: AppColors.textMuted),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Sin prendas registradas. Tocá "Agregar Prenda" para registrar garantías físicas o en custodia.',
                    style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                  ),
                ),
              ],
            ),
          )
        else
          Container(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.border),
            ),
            child: Column(
              children: [
                for (int idx = 0; idx < _prendasIniciales.length; idx++) ...[
                  if (idx > 0) const Divider(height: 1, color: AppColors.divider),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: const BoxDecoration(
                            color: Color(0xFFFEF3C7),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.inventory_2_outlined,
                            size: 17,
                            color: Color(0xFFD97706),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                _prendasIniciales[idx].descripcion,
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13.5,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Tipo: ${_prendasIniciales[idx].tipo.etiqueta}'
                                '${_prendasIniciales[idx].valorEstimado != null ? ' • Valor est: ${_prendasIniciales[idx].valorEstimado!.formatBs()}' : ''}',
                                style: const TextStyle(
                                  color: AppColors.textSecondary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              if (_prendasIniciales[idx].fechaRecepcion != null ||
                                  (_prendasIniciales[idx].notas != null && _prendasIniciales[idx].notas!.isNotEmpty)) ...[
                                const SizedBox(height: 2),
                                Text(
                                  [
                                    if (_prendasIniciales[idx].fechaRecepcion != null)
                                      'Recibida: ${_formatearFechaCorta(_prendasIniciales[idx].fechaRecepcion!)}',
                                    if (_prendasIniciales[idx].notas != null && _prendasIniciales[idx].notas!.isNotEmpty)
                                      _prendasIniciales[idx].notas!,
                                  ].join(' • '),
                                  style: const TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 11,
                                    fontStyle: FontStyle.italic,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _buildBotonAccionFila(
                              icon: Icons.edit_outlined,
                              color: AppColors.primaryDark,
                              backgroundColor: AppColors.primaryContainer.withValues(alpha: 0.45),
                              onTap: () => _abrirModalPrenda(index: idx),
                            ),
                            const SizedBox(width: 6),
                            _buildBotonAccionFila(
                              icon: Icons.delete_outline_rounded,
                              color: AppColors.mora,
                              backgroundColor: AppColors.moraLight,
                              onTap: () {
                                setState(() {
                                  _prendasIniciales.removeAt(idx);
                                });
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _abrirModalPrenda({int? index}) async {
    final prendaExistente = index != null ? _prendasIniciales[index] : null;
    final formDialogKey = GlobalKey<FormState>();

    final descripcionCtrl = TextEditingController(text: prendaExistente?.descripcion ?? '');
    final valorCtrl = TextEditingController(
      text: prendaExistente?.valorEstimado != null
          ? prendaExistente!.valorEstimado!.toBs().toStringAsFixed(0)
          : '',
    );
    final notasCtrl = TextEditingController(text: prendaExistente?.notas ?? '');
    TipoGarantiaFisica tipoSel = prendaExistente?.tipo ?? TipoGarantiaFisica.tarjetaDebito;
    DateTime fechaRecepcion = prendaExistente?.fechaRecepcion ?? _fechaDesembolsoSeleccionada;
    int mesRecepcionDeseado = fechaRecepcion.month;
    int anioRecepcionDeseado = fechaRecepcion.year;

    final resultado = await showModalBottomSheet<GarantiaFisicaInicialInput>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (modalCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final bool huboCambios = index == null ||
                descripcionCtrl.text.trim() != (prendaExistente?.descripcion ?? '') ||
                valorCtrl.text.trim() !=
                    (prendaExistente?.valorEstimado != null
                        ? prendaExistente!.valorEstimado!.toBs().toStringAsFixed(0)
                        : '') ||
                notasCtrl.text.trim() != (prendaExistente?.notas ?? '') ||
                tipoSel != prendaExistente?.tipo ||
                fechaRecepcion != prendaExistente?.fechaRecepcion;
            final esValido = descripcionCtrl.text.trim().isNotEmpty && huboCambios;

            final now = DateTime.now();
            final hoy = DateTime(now.year, now.month, now.day);
            final esHoy = fechaRecepcion.year == hoy.year &&
                fechaRecepcion.month == hoy.month &&
                fechaRecepcion.day == hoy.day;
            final diasAtras = hoy.difference(DateTime(fechaRecepcion.year, fechaRecepcion.month, fechaRecepcion.day)).inDays;

            final limiteInferior = hoy.subtract(const Duration(days: 7));
            final anio = anioRecepcionDeseado;
            final mes = mesRecepcionDeseado;
            final diasEnMesActual = CalculadorFechasCorte.diasEnMes(anio, mes);
            final primerDiaMes = DateTime(anio, mes, 1);
            final offsetPrimerDia = primerDiaMes.weekday - 1; // 0..6
            const diasSemanaHeader = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];
            const mesesNombres = [
              'Enero', 'Febrero', 'Marzo', 'Abril', 'Mayo', 'Junio',
              'Julio', 'Agosto', 'Septiembre', 'Octubre', 'Noviembre', 'Diciembre'
            ];
            final nombreMes = '${mesesNombres[mes - 1]} $anio';

            final primerDiaMesActual = DateTime(anio, mes, 1);
            final primerDiaLimite = DateTime(limiteInferior.year, limiteInferior.month, 1);
            final primerDiaHoy = DateTime(hoy.year, hoy.month, 1);
            final puedeIrAtras = primerDiaMesActual.isAfter(primerDiaLimite);
            final puedeIrAdelante = primerDiaMesActual.isBefore(primerDiaHoy);

            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(modalCtx).viewInsets.bottom + 20,
              ),
              child: Form(
                key: formDialogKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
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
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: const BoxDecoration(
                              color: Color(0xFFFEF3C7),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.inventory_2_outlined,
                              size: 20,
                              color: Color(0xFFD97706),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Text(
                            index == null ? 'Nueva Prenda' : 'Editar Prenda',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 17,
                              color: AppColors.primaryDark,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),
                      _buildLabel('Tipo de Garantía'),
                      DropdownButtonFormField<TipoGarantiaFisica>(
                        value: tipoSel,
                        isExpanded: true,
                        decoration: _buildInputDecoration(
                          hintText: 'Tipo',
                          prefixIcon: Icons.category_outlined,
                        ),
                        items: TipoGarantiaFisica.values.map((t) {
                          return DropdownMenuItem(value: t, child: Text(t.etiqueta));
                        }).toList(),
                        onChanged: (val) {
                          if (val != null) {
                            setModalState(() => tipoSel = val);
                          }
                        },
                      ),
                      const SizedBox(height: 14),
                      _buildLabel('Descripción de la Prenda'),
                      TextFormField(
                        controller: descripcionCtrl,
                        textCapitalization: TextCapitalization.sentences,
                        autofocus: index == null,
                        maxLength: 80,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) => setModalState(() {}),
                        decoration: _buildInputDecoration(
                          hintText: 'Ej: Tarjeta de débito Banco Unión #5432, TV Samsung 43"',
                          prefixIcon: Icons.description_outlined,
                          esRequerido: true,
                        ),
                        validator: (val) {
                          if (val == null || val.trim().isEmpty) {
                            return 'Ingresá la descripción de la prenda';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                      _buildLabel('Valor Estimado (Bs)'),
                      TextFormField(
                        controller: valorCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        maxLength: 10,
                        textInputAction: TextInputAction.next,
                        onChanged: (_) => setModalState(() {}),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'^\d*[\.,]?\d{0,2}')),
                        ],
                        decoration: _buildInputDecoration(
                          hintText: 'Ej: 1500',
                          prefixIcon: Icons.payments_outlined,
                          prefixText: valorCtrl.text.isNotEmpty ? 'Bs  ' : null,
                        ),
                      ),
                      const SizedBox(height: 14),
                      _buildLabel('Fecha de Recepción'),
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 320),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 4),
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
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (puedeIrAtras || puedeIrAdelante)
                                          InkWell(
                                            onTap: puedeIrAtras
                                                ? () {
                                                    setModalState(() {
                                                      if (mesRecepcionDeseado == 1) {
                                                        mesRecepcionDeseado = 12;
                                                        anioRecepcionDeseado--;
                                                      } else {
                                                        mesRecepcionDeseado--;
                                                      }
                                                    });
                                                  }
                                                : null,
                                            borderRadius: BorderRadius.circular(6),
                                            child: Padding(
                                              padding: const EdgeInsets.all(4),
                                              child: Icon(
                                                Icons.chevron_left,
                                                size: 20,
                                                color: puedeIrAtras ? AppColors.primary : Colors.grey.shade300,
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
                                        if (puedeIrAtras || puedeIrAdelante)
                                          InkWell(
                                            onTap: puedeIrAdelante
                                                ? () {
                                                    setModalState(() {
                                                      if (mesRecepcionDeseado == 12) {
                                                        mesRecepcionDeseado = 1;
                                                        anioRecepcionDeseado++;
                                                      } else {
                                                        mesRecepcionDeseado++;
                                                      }
                                                    });
                                                  }
                                                : null,
                                            borderRadius: BorderRadius.circular(6),
                                            child: Padding(
                                              padding: const EdgeInsets.all(4),
                                              child: Icon(
                                                Icons.chevron_right,
                                                size: 20,
                                                color: puedeIrAdelante ? AppColors.primary : Colors.grey.shade300,
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: (esHoy ? AppColors.primary : const Color(0xFF0D9488)).withValues(alpha: 0.1),
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        esHoy
                                            ? 'Hoy: Día ${hoy.day}'
                                            : 'Hace $diasAtras ${diasAtras == 1 ? 'día' : 'días'}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: esHoy ? AppColors.primary : const Color(0xFF0D9488),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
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
                                    final fechaDia = DateTime(anio, mes, diaNumero);
                                    final esHabilitado = !fechaDia.isBefore(limiteInferior) && !fechaDia.isAfter(hoy);
                                    final esDiaHoy = diaNumero == hoy.day && mes == hoy.month && anio == hoy.year;
                                    final esSeleccionado = diaNumero == fechaRecepcion.day &&
                                        mes == fechaRecepcion.month &&
                                        anio == fechaRecepcion.year;

                                    return InkWell(
                                      onTap: esHabilitado
                                          ? () {
                                              setModalState(() {
                                                fechaRecepcion = fechaDia;
                                              });
                                            }
                                          : null,
                                      borderRadius: BorderRadius.circular(6),
                                      child: Container(
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: esSeleccionado
                                              ? AppColors.primary
                                              : esDiaHoy
                                                  ? AppColors.primary.withValues(alpha: 0.12)
                                                  : esHabilitado
                                                      ? AppColors.surfaceElevated.withValues(alpha: 0.3)
                                                      : Colors.transparent,
                                          borderRadius: BorderRadius.circular(6),
                                          border: Border.all(
                                            color: esSeleccionado
                                                ? AppColors.primary
                                                : esDiaHoy
                                                    ? AppColors.primary
                                                    : esHabilitado
                                                        ? AppColors.divider
                                                        : AppColors.divider.withValues(alpha: 0.25),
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
                                                      : esHabilitado
                                                          ? FontWeight.w500
                                                          : FontWeight.normal,
                                                  color: esSeleccionado
                                                      ? Colors.white
                                                      : !esHabilitado
                                                          ? AppColors.textMuted.withValues(alpha: 0.28)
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
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                        child: Row(
                          children: [
                            Icon(
                              esHoy ? Icons.check_circle_outline : Icons.history_rounded,
                              size: 14,
                              color: esHoy ? AppColors.primary : const Color(0xFF0D9488),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                esHoy
                                    ? 'Recibida hoy (Garantía ingresada en custodia)'
                                    : 'Recibida el ${_formatearFechaCorta(fechaRecepcion)} (hace $diasAtras ${diasAtras == 1 ? 'día' : 'días'})',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: esHoy ? FontWeight.normal : FontWeight.w600,
                                  color: esHoy ? AppColors.textSecondary : const Color(0xFF0D9488),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 14),
                      _buildLabel('Observación o Nota'),
                      TextFormField(
                        controller: notasCtrl,
                        maxLines: 2,
                        maxLength: 100,
                        textCapitalization: TextCapitalization.sentences,
                        textInputAction: TextInputAction.done,
                        onChanged: (_) => setModalState(() {}),
                        decoration: _buildInputDecoration(
                          hintText: 'Ej: Con clave anotada, guardada en caja fuerte',
                          prefixIcon: Icons.notes_outlined,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(modalCtx),
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                side: const BorderSide(color: AppColors.border),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              child: const Text('Cancelar', style: TextStyle(color: AppColors.textSecondary)),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: esValido
                                  ? () {
                                      if (!formDialogKey.currentState!.validate()) return;
                                      final desc = descripcionCtrl.text.trim();
                                      Money? valor;
                                      final valText = valorCtrl.text.trim();
                                      if (valText.isNotEmpty) {
                                        final parsed = double.tryParse(valText.replaceAll(',', '.'));
                                        if (parsed != null && parsed > 0) {
                                          valor = Money.fromBs(parsed);
                                        }
                                      }
                                      final notaLimpia = notasCtrl.text.trim();
                                      Navigator.pop(
                                        modalCtx,
                                        GarantiaFisicaInicialInput(
                                          tipo: tipoSel,
                                          descripcion: desc,
                                          valorEstimado: valor,
                                          notas: notaLimpia.isNotEmpty ? notaLimpia : null,
                                          fechaRecepcion: fechaRecepcion,
                                        ),
                                      );
                                    }
                                  : null,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                                disabledBackgroundColor: AppColors.primary.withValues(alpha: 0.3),
                                disabledForegroundColor: Colors.white.withValues(alpha: 0.7),
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              ),
                              child: Text(index == null
                                  ? 'Agregar'
                                  : (huboCambios ? 'Guardar' : 'Sin cambios')),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );

    if (resultado != null) {
      setState(() {
        if (index == null) {
          _prendasIniciales.add(resultado);
        } else {
          _prendasIniciales[index] = resultado;
        }
      });
    }
  }

  Widget _buildAlertaCortesRetroactivos() {
    final count = _cortesVencidosCount;
    if (count == 0) return const SizedBox.shrink();

    final montoEstimado = _interesRetroactivoEstimado;

    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.advertencia.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.advertencia.withValues(alpha: 0.4)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline, color: AppColors.advertencia, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Liquidación retroactiva pendiente ($count ${count == 1 ? 'corte vencido' : 'cortes vencidos'})',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13.5,
                    color: AppColors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'El dinero fue entregado en el pasado y ya se cumplió el ciclo pactado. Al registrar el préstamo, se liquidará automáticamente un interés estimado de ${montoEstimado.formatBs()} en el libro contable.',
                  style: const TextStyle(fontSize: 12, height: 1.35, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _mostrarInfoMesesCortos() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.info_outline, color: AppColors.primary, size: 24),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Ajuste en meses cortos',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            RichText(
              text: const TextSpan(
                style: TextStyle(fontSize: 13.5, color: AppColors.textPrimary, height: 1.45),
                children: [
                  TextSpan(
                    text: 'Tope automático: ',
                    style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                  ),
                  TextSpan(
                    text: 'Si un mes no cuenta con el día pactado (como el 29, 30 o 31 en febrero), el corte se efectúa el último día real de ese mes (28 o 29).\n\n',
                  ),
                  TextSpan(
                    text: 'Sin descalibración: ',
                    style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                  ),
                  TextSpan(
                    text: 'Al mes siguiente, el sistema retoma automáticamente el día pactado original sin alterar el cronograma del préstamo.',
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Entendido', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
  }

  Widget _buildTarjetaExplicativaCorte({
    required IconData icono,
    required String texto,
    VoidCallback? onInfoTap,
    String? tooltipInfo,
  }) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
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
          if (onInfoTap != null) ...[
            const SizedBox(width: 6),
            Tooltip(
              message: tooltipInfo ?? 'Información sobre meses con menos días',
              child: InkWell(
                onTap: onInfoTap,
                borderRadius: BorderRadius.circular(16),
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Icon(
                    Icons.info_outline,
                    size: 18,
                    color: AppColors.primary.withValues(alpha: 0.8),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildConfiguracionCorte() {
    switch (_periodoTasa) {
      case PeriodoTasa.diario:
        return _buildTarjetaExplicativaCorte(
          icono: Icons.event_available_outlined,
          texto: 'Corte de interés diario: se genera automáticamente cada 24 horas transcurridas.',
        );

      case PeriodoTasa.semanal:
        const dias = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];
        const diasCompletos = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];
        final hoyDiaSemana = DateTime.now().weekday; // 1 = Lunes .. 7 = Domingo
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
                          Icon(Icons.event_repeat, size: 16, color: AppColors.primary),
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
                              _onValoresCambiados();
                            },
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              width: 40,
                              height: 44,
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
                                        width: 5,
                                        height: 5,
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
              icono: Icons.event_repeat,
              texto: 'Corte semanal: se generará automáticamente todos los $nombreDia.',
            ),
          ],
        );

      case PeriodoTasa.quincenal:
        return _buildTarjetaExplicativaCorte(
          icono: Icons.event_available_outlined,
          texto: 'Esquema quincenal fijo: los cortes de interés se generarán los días 15 y fin de mes.',
        );

      case PeriodoTasa.mensual:
        final textoDia = _diaMesDeseado == 31 ? 'cada fin de mes' : 'el día $_diaMesDeseado de cada mes';
        return Column(
          children: [
            _buildCalendarioInteractivo(
              anio: DateTime.now().year,
              mes: DateTime.now().month,
              diaSeleccionado: _diaMesDeseado,
              onDiaSelected: (d) {
                setState(() => _diaMesDeseado = d);
                _onValoresCambiados();
              },
              permitirNavegarMeses: false,
            ),
            _buildTarjetaExplicativaCorte(
              icono: Icons.calendar_month_outlined,
              texto: 'Corte mensual: se generará automáticamente $textoDia.',
              onInfoTap: _mostrarInfoMesesCortos,
              tooltipInfo: '¿Qué ocurre en meses con menos días?',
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
          children: [
            _buildCalendarioInteractivo(
              anio: DateTime.now().year,
              mes: _mesAnualDeseado,
              diaSeleccionado: _diaMesDeseado,
              onDiaSelected: (d) {
                setState(() => _diaMesDeseado = d);
                _onValoresCambiados();
              },
              permitirNavegarMeses: true,
            ),
            _buildTarjetaExplicativaCorte(
              icono: Icons.event_note_outlined,
              texto: 'Corte anual: se generará automáticamente cada $_diaMesDeseado de $mesNom.',
              onInfoTap: _mostrarInfoMesesCortos,
              tooltipInfo: '¿Qué ocurre en años no bisiestos?',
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
        constraints: const BoxConstraints(maxWidth: 320),
        child: Container(
          margin: const EdgeInsets.only(bottom: 12),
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
                                  _onValoresCambiados();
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
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                        ),
                        InkWell(
                          onTap: mes < 12
                              ? () {
                                  setState(() => _mesAnualDeseado++);
                                  _onValoresCambiados();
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
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.calendar_month_outlined, size: 16, color: AppColors.primary),
                        const SizedBox(width: 6),
                        Text(
                          nombreMes,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                        ),
                      ],
                    ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      permitirNavegarMeses
                          ? 'Corte: $diaSeleccionado ${mesesNombres[mes - 1].substring(0, 3)}'
                          : diaSeleccionado == hoy.day
                              ? 'Hoy: Día ${hoy.day}'
                              : diaSeleccionado == 31
                                  ? 'Corte: Fin de mes'
                                  : 'Corte: Día $diaSeleccionado',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.primary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Cabecera L M X J V S D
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

              // Cuadrícula compacta
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: offsetPrimerDia + 31,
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
                  final esDiaFaltante = diaNumero > diasEnMesActual;
                  final esHoy = diaNumero == hoy.day && mes == hoy.month && anio == hoy.year && !esDiaFaltante;
                  final esSeleccionado = diaNumero == diaSeleccionado;

                  return InkWell(
                    onTap: () => onDiaSelected(diaNumero),
                    borderRadius: BorderRadius.circular(6),
                    child: Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: esSeleccionado
                            ? (esDiaFaltante ? AppColors.primary.withValues(alpha: 0.85) : AppColors.primary)
                            : esHoy
                                ? AppColors.primary.withValues(alpha: 0.12)
                                : esDiaFaltante
                                    ? Colors.grey.shade50
                                    : AppColors.surfaceElevated.withValues(alpha: 0.3),
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(
                          color: esSeleccionado
                              ? AppColors.primary
                              : esHoy
                                  ? AppColors.primary
                                  : esDiaFaltante
                                      ? AppColors.divider.withValues(alpha: 0.4)
                                      : AppColors.divider,
                          width: esSeleccionado || esHoy ? 1.5 : 1.0,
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
                                fontWeight: esSeleccionado || esHoy ? FontWeight.bold : FontWeight.w500,
                                color: esSeleccionado
                                    ? Colors.white
                                    : esDiaFaltante
                                        ? AppColors.textMuted.withValues(alpha: 0.5)
                                        : esHoy
                                            ? AppColors.primary
                                            : AppColors.textPrimary,
                              ),
                            ),
                          ),
                          if (esHoy)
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
}

class _BotonChipRapido extends StatefulWidget {
  final String texto;
  final double valor;
  final VoidCallback onTap;

  const _BotonChipRapido({
    required this.texto,
    required this.valor,
    required this.onTap,
  });

  @override
  State<_BotonChipRapido> createState() => _BotonChipRapidoState();
}

class _BotonChipRapidoState extends State<_BotonChipRapido> with SingleTickerProviderStateMixin {
  late AnimationController _animCtrl;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 90),
      reverseDuration: const Duration(milliseconds: 140),
    );
    _scaleAnimation = Tween<double>(begin: 1.0, end: 0.90).animate(
      CurvedAnimation(parent: _animCtrl, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    super.dispose();
  }

  Future<void> _handleTap() async {
    HapticFeedback.selectionClick();
    await _animCtrl.forward();
    if (mounted) {
      await _animCtrl.reverse();
    }
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    return ScaleTransition(
      scale: _scaleAnimation,
      child: Material(
        color: AppColors.primaryContainer.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(20),
        child: InkWell(
          onTap: _handleTap,
          borderRadius: BorderRadius.circular(20),
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          splashColor: AppColors.primary.withValues(alpha: 0.2),
          highlightColor: AppColors.primary.withValues(alpha: 0.1),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.add, size: 14, color: AppColors.primary),
                const SizedBox(width: 4),
                Text(
                  widget.texto,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryDark,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ModalSelectorCliente extends StatefulWidget {
  final List<Cliente> clientes;
  final Cliente? clienteActual;
  final VoidCallback onCrearNuevo;

  const _ModalSelectorCliente({
    required this.clientes,
    required this.clienteActual,
    required this.onCrearNuevo,
  });

  @override
  State<_ModalSelectorCliente> createState() => _ModalSelectorClienteState();
}

class _ModalSelectorClienteState extends State<_ModalSelectorCliente> {
  final _searchCtrl = TextEditingController();
  final _focusNode = FocusNode();
  String _filtro = '';
  bool _buscando = false;
  Timer? _debounceTimer;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _debounceTimer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String val) {
    _debounceTimer?.cancel();
    final queryLimpia = val.trim().toLowerCase();

    if (queryLimpia.isEmpty) {
      setState(() {
        _filtro = '';
        _buscando = false;
      });
      return;
    }

    setState(() {
      _buscando = true;
    });

    _debounceTimer = Timer(const Duration(milliseconds: 250), () {
      if (mounted) {
        setState(() {
          _filtro = queryLimpia;
          _buscando = false;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final filtrados = widget.clientes.where((c) {
      if (_filtro.isEmpty) return true;
      final matchNombre = c.nombre.toLowerCase().contains(_filtro);
      final matchApellido = c.apellido?.toLowerCase().contains(_filtro) ?? false;
      final matchAlias = c.alias?.toLowerCase().contains(_filtro) ?? false;
      final matchTel = c.telefonoPrincipal.contains(_filtro);
      return matchNombre || matchApellido || matchAlias || matchTel;
    }).toList();

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.8,
      ),
      padding: EdgeInsets.only(
        top: 16,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppColors.border,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(
                child: Text(
                  'Seleccionar Cliente',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryDark,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              TextButton.icon(
                onPressed: widget.onCrearNuevo,
                style: TextButton.styleFrom(
                  foregroundColor: AppColors.primary,
                ),
                icon: const Icon(Icons.person_add_alt_1_outlined, size: 18),
                label: const Text('Nuevo'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            height: 48,
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _focusNode.hasFocus ? AppColors.primary : AppColors.border,
                width: _focusNode.hasFocus ? 1.5 : 1.0,
              ),
            ),
            child: Center(
              child: TextField(
                controller: _searchCtrl,
                focusNode: _focusNode,
                maxLength: 50,
                onChanged: _onSearchChanged,
                style: const TextStyle(fontSize: 14.5, color: AppColors.primaryDark),
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  fillColor: Colors.transparent,
                  hoverColor: Colors.transparent,
                  counterText: '',
                  hintText: 'Buscar por nombre, alias o teléfono...',
                  hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 13.5),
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
                            child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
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
                                  _filtro = '';
                                  _buscando = false;
                                });
                              },
                            )
                          : null),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: filtrados.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _buscando ? Icons.search : Icons.person_search_outlined,
                            size: 48,
                            color: Colors.grey.shade400,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _buscando
                                ? 'Buscando clientes...'
                                : (_filtro.isNotEmpty
                                    ? 'No se encontraron clientes para "$_filtro"'
                                    : 'No hay clientes registrados'),
                            style: const TextStyle(color: AppColors.textMuted),
                            textAlign: TextAlign.center,
                          ),
                          if (!_buscando) ...[
                            const SizedBox(height: 12),
                            ElevatedButton.icon(
                              onPressed: widget.onCrearNuevo,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.primary,
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(Icons.add, size: 18),
                              label: const Text('Crear este Cliente'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  )
                : AnimatedOpacity(
                    opacity: _buscando ? 0.4 : 1.0,
                    duration: const Duration(milliseconds: 150),
                    child: ListView.separated(
                    itemCount: filtrados.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (ctx, i) {
                      final c = filtrados[i];
                      final esSeleccionado = c.id == widget.clienteActual?.id;

                      return InkWell(
                        onTap: () => Navigator.pop(context, c),
                        borderRadius: BorderRadius.circular(12),
                        hoverColor: Colors.transparent,
                        focusColor: Colors.transparent,
                        splashColor: AppColors.primary.withValues(alpha: 0.15),
                        highlightColor: AppColors.primary.withValues(alpha: 0.08),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: esSeleccionado
                                ? AppColors.primaryContainer.withValues(alpha: 0.45)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: esSeleccionado
                                  ? AppColors.primary
                                  : AppColors.border,
                              width: esSeleccionado ? 1.5 : 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 20,
                                backgroundColor: esSeleccionado
                                    ? AppColors.primary
                                    : AppColors.primaryContainer.withValues(alpha: 0.5),
                                child: Text(
                                  c.nombre.isNotEmpty ? c.nombre[0].toUpperCase() : '?',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                    color: esSeleccionado ? Colors.white : AppColors.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      c.nombreCompleto,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14.5,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    if (c.alias != null && c.alias!.isNotEmpty)
                                      Text(
                                        '"${c.alias}"',
                                        style: const TextStyle(
                                          color: AppColors.primary,
                                          fontWeight: FontWeight.w500,
                                          fontSize: 12,
                                        ),
                                      ),
                                    Text(
                                      'WhatsApp: ${c.telefonoPrincipal}',
                                      style: const TextStyle(
                                        color: AppColors.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (esSeleccionado)
                                const Icon(Icons.check_circle_rounded, color: AppColors.primary),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
          ),
        ],
      ),
    );
  }
}

class _ResultadoSelectorGarante {
  final Cliente? cliente;
  final bool esSinGarante;

  const _ResultadoSelectorGarante({
    this.cliente,
    this.esSinGarante = false,
  });
}

class _ModalSelectorGarante extends StatefulWidget {
  final List<Cliente> clientes;
  final Cliente? garanteActual;

  const _ModalSelectorGarante({
    required this.clientes,
    required this.garanteActual,
  });

  @override
  State<_ModalSelectorGarante> createState() => _ModalSelectorGaranteState();
}

class _ModalSelectorGaranteState extends State<_ModalSelectorGarante> {
  final _searchCtrl = TextEditingController();
  final _focusNode = FocusNode();
  String _filtro = '';
  bool _buscando = false;
  Timer? _debounceTimer;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _focusNode.dispose();
    _debounceTimer?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onSearchChanged(String val) {
    _debounceTimer?.cancel();
    final queryLimpia = val.trim().toLowerCase();

    if (queryLimpia.isEmpty) {
      setState(() {
        _filtro = '';
        _buscando = false;
      });
      return;
    }

    setState(() => _buscando = true);
    _debounceTimer = Timer(const Duration(milliseconds: 200), () {
      if (mounted) {
        setState(() {
          _filtro = queryLimpia;
          _buscando = false;
        });
      }
    });
  }

  List<Cliente> get _clientesFiltrados {
    if (_filtro.isEmpty) return widget.clientes;
    return widget.clientes.where((c) {
      final matchNombre = c.nombreCompleto.toLowerCase().contains(_filtro);
      final matchTelefono = c.telefonoPrincipal.contains(_filtro);
      final matchAlias = c.alias?.toLowerCase().contains(_filtro) ?? false;
      final matchCi = c.ci?.toLowerCase().contains(_filtro) ?? false;
      return matchNombre || matchTelefono || matchAlias || matchCi;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final filtrados = _clientesFiltrados;
    final esSinGaranteSeleccionado = widget.garanteActual == null;

    return Container(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.of(context).size.height * 0.8,
      ),
      padding: EdgeInsets.only(
        top: 16,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Drag handle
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
          const Row(
            children: [
              Icon(Icons.shield_outlined, color: Color(0xFFD97706), size: 22),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Seleccionar Garante',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primaryDark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          // Buscador
          Container(
            height: 48,
            decoration: BoxDecoration(
              color: AppColors.surfaceSubtle,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: _focusNode.hasFocus ? AppColors.primary : AppColors.border,
                width: _focusNode.hasFocus ? 1.5 : 1.0,
              ),
            ),
            child: Center(
              child: TextField(
                controller: _searchCtrl,
                focusNode: _focusNode,
                maxLength: 50,
                onChanged: _onSearchChanged,
                style: const TextStyle(fontSize: 14.5, color: AppColors.primaryDark),
                decoration: InputDecoration(
                  isDense: true,
                  filled: false,
                  fillColor: Colors.transparent,
                  hoverColor: Colors.transparent,
                  counterText: '',
                  hintText: 'Buscar por nombre, alias o teléfono...',
                  hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 13.5),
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
                            child: CircularProgressIndicator(strokeWidth: 2, color: AppColors.primary),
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
                                _onSearchChanged('');
                              },
                            )
                          : null),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          // Lista de opciones
          Expanded(
            child: _buscando
                ? const Center(
                    child: CircularProgressIndicator(color: AppColors.primary, strokeWidth: 2),
                  )
                : ListView.separated(
                    itemCount: 1 + filtrados.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (ctx, i) {
                      if (i == 0) {
                        // Opción "Sin Garante"
                        return InkWell(
                          onTap: () => Navigator.pop(
                            context,
                            const _ResultadoSelectorGarante(esSinGarante: true),
                          ),
                          borderRadius: BorderRadius.circular(12),
                          hoverColor: Colors.transparent,
                          focusColor: Colors.transparent,
                          splashColor: AppColors.primary.withValues(alpha: 0.15),
                          highlightColor: AppColors.primary.withValues(alpha: 0.08),
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            decoration: BoxDecoration(
                              color: esSinGaranteSeleccionado
                                  ? AppColors.primaryContainer.withValues(alpha: 0.45)
                                  : Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: esSinGaranteSeleccionado
                                    ? AppColors.primary
                                    : AppColors.border,
                                width: esSinGaranteSeleccionado ? 1.5 : 1.0,
                              ),
                            ),
                            child: Row(
                              children: [
                                CircleAvatar(
                                  radius: 20,
                                  backgroundColor: esSinGaranteSeleccionado
                                      ? AppColors.primary
                                      : Colors.grey.shade100,
                                  child: Icon(
                                    Icons.person_off_outlined,
                                    color: esSinGaranteSeleccionado ? Colors.white : Colors.grey,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                const Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Sin garante',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 14.5,
                                        ),
                                      ),
                                      Text(
                                        'Préstamo respaldado únicamente por el deudor',
                                        style: TextStyle(
                                          color: AppColors.textSecondary,
                                          fontSize: 12,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                if (esSinGaranteSeleccionado)
                                  const Icon(Icons.check_circle_rounded, color: AppColors.primary),
                              ],
                            ),
                          ),
                        );
                      }

                      final c = filtrados[i - 1];
                      final esSeleccionado = c.id == widget.garanteActual?.id;

                      return InkWell(
                        onTap: () => Navigator.pop(
                          context,
                          _ResultadoSelectorGarante(cliente: c),
                        ),
                        borderRadius: BorderRadius.circular(12),
                        hoverColor: Colors.transparent,
                        focusColor: Colors.transparent,
                        splashColor: AppColors.primary.withValues(alpha: 0.15),
                        highlightColor: AppColors.primary.withValues(alpha: 0.08),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: esSeleccionado
                                ? AppColors.primaryContainer.withValues(alpha: 0.45)
                                : Colors.white,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(
                              color: esSeleccionado
                                  ? AppColors.primary
                                  : AppColors.border,
                              width: esSeleccionado ? 1.5 : 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              CircleAvatar(
                                radius: 20,
                                backgroundColor: esSeleccionado
                                    ? AppColors.primary
                                    : AppColors.primaryContainer.withValues(alpha: 0.5),
                                child: Text(
                                  c.nombre.isNotEmpty ? c.nombre[0].toUpperCase() : '?',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                    color: esSeleccionado ? Colors.white : AppColors.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      c.nombreCompleto,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14.5,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    if (c.alias != null && c.alias!.isNotEmpty)
                                      Text(
                                        '"${c.alias}"',
                                        style: const TextStyle(
                                          color: AppColors.primary,
                                          fontWeight: FontWeight.w500,
                                          fontSize: 12,
                                        ),
                                      ),
                                    Text(
                                      'WhatsApp: ${c.telefonoPrincipal}',
                                      style: const TextStyle(
                                        color: AppColors.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (esSeleccionado)
                                const Icon(Icons.check_circle_rounded, color: AppColors.primary),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

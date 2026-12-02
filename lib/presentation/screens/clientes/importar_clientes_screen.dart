import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../../../core/di/service_locator.dart';
import '../../../core/services/excel_cliente_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../widgets/app_toast.dart';
import '../../widgets/whatsapp_icon.dart';

enum TabDetalleImportacion { todos, validos, duplicados, errores }

class _ParamsAnalisisIsolate {
  final String nombreArchivo;
  final Uint8List bytes;
  final Set<String> clientesExistentesClaves;

  const _ParamsAnalisisIsolate({
    required this.nombreArchivo,
    required this.bytes,
    required this.clientesExistentesClaves,
  });
}

Future<ResultadoAnalisisImportacion> _analizarArchivoEnIsolate(_ParamsAnalisisIsolate params) async {
  return ExcelClienteService.analizarArchivo(
    nombreArchivo: params.nombreArchivo,
    bytes: params.bytes,
    clientesExistentesClaves: params.clientesExistentesClaves,
  );
}

class ImportarClientesScreen extends StatefulWidget {
  const ImportarClientesScreen({super.key});

  @override
  State<ImportarClientesScreen> createState() => _ImportarClientesScreenState();
}

class _ImportarClientesScreenState extends State<ImportarClientesScreen>
    with SingleTickerProviderStateMixin {
  static const int _maxFileSizeBytes = 5 * 1024 * 1024; // 5 MB

  bool _procesandoArchivo = false;
  bool _guardando = false;
  String? _nombreArchivo;
  int? _tamanoBytes;
  ResultadoAnalisisImportacion? _analisis;
  List<ClienteImportadoFila> _filasStaging = [];
  Set<String> _clientesExistentesClaves = {};
  TabDetalleImportacion _tabSeleccionado = TabDetalleImportacion.todos;
  bool _cambiandoTab = false;
  bool _transicionandoPagina = false;
  double _opacidadFilas = 1.0;
  int _paginaActual = 1;
  static const int _tamanoPagina = 30;

  final ScrollController _scrollController = ScrollController();
  final GlobalKey _paginacionKey = GlobalKey();

  late AnimationController _shimmerController;
  late Animation<double> _shimmerAnimation;

  @override
  void initState() {
    super.initState();
    _shimmerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..repeat(reverse: true);
    _shimmerAnimation = Tween<double>(begin: 0.35, end: 0.85).animate(
      CurvedAnimation(parent: _shimmerController, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _shimmerController.dispose();
    super.dispose();
  }

  void _cambiarTab(TabDetalleImportacion nuevoTab) {
    if (_tabSeleccionado == nuevoTab) return;
    setState(() {
      _tabSeleccionado = nuevoTab;
      _paginaActual = 1;
      _cambiandoTab = true;
      _transicionandoPagina = false;
      _opacidadFilas = 1.0;
    });
    Future.delayed(const Duration(milliseconds: 260), () {
      if (mounted) {
        setState(() {
          _cambiandoTab = false;
        });
      }
    });
  }

  void _cambiarPagina(int nuevaPagina) {
    if (_transicionandoPagina || _paginaActual == nuevaPagina) return;

    // 1. Medir la posición vertical en pantalla de la tarjeta de paginación antes del cambio
    final RenderBox? box =
        _paginacionKey.currentContext?.findRenderObject() as RenderBox?;
    final double? posicionPrevia = box?.localToGlobal(Offset.zero).dy;

    // 2. Bloquear interacciones y ocultar momentáneamente las filas durante el recálculo
    setState(() {
      _transicionandoPagina = true;
      _opacidadFilas = 0.0;
      _paginaActual = nuevaPagina;
    });

    // 3. En el frame post-layout, compensar el scroll ANTES de que se revelen las filas
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;

      if (_scrollController.hasClients && posicionPrevia != null) {
        final RenderBox? nuevoBox =
            _paginacionKey.currentContext?.findRenderObject() as RenderBox?;
        if (nuevoBox != null) {
          final double nuevaPosicion = nuevoBox.localToGlobal(Offset.zero).dy;
          final double delta = nuevaPosicion - posicionPrevia;
          if (delta.abs() > 0.5) {
            final double nuevoOffset = (_scrollController.offset + delta)
                .clamp(0.0, _scrollController.position.maxScrollExtent);
            _scrollController.jumpTo(nuevoOffset);
          }
        }
      }

      // 4. Con el scroll en la posición exacta, revelar las filas con transición suave
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          setState(() {
            _opacidadFilas = 1.0;
          });
        }
      });
    });

    // Seguro de desborde temporal: garantizar que el bloqueo de toque nunca quede congelado
    Future.delayed(const Duration(milliseconds: 320), () {
      if (mounted && _transicionandoPagina) {
        setState(() {
          _transicionandoPagina = false;
        });
      }
    });
  }

  String _formatearContador(int count) {
    if (count > 99) return '+99';
    return '$count';
  }

  Future<void> _seleccionarArchivo() async {
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'csv'],
      );

      if (files.isEmpty) return;

      final file = files.first;
      final String nombreOriginal = file.name;
      final String extension = nombreOriginal.contains('.')
          ? nombreOriginal.split('.').last.toLowerCase()
          : '';

      if (extension != 'xlsx' && extension != 'csv') {
        AppToast.mostrarError(
          titulo: 'Formato no permitido',
          mensaje: 'Solo se admiten planillas Excel (.xlsx) o archivos CSV (.csv). Has seleccionado un archivo .$extension.',
        );
        return;
      }

      final size = await file.length() ?? 0;

      // Validación defensiva del peso máximo (5 MB)
      if (size > _maxFileSizeBytes) {
        AppToast.mostrarError(
          titulo: 'Archivo muy pesado',
          mensaje: 'El archivo supera el límite de 5 MB (${_formatearTamano(size)}). Selecciona un archivo más liviano.',
        );
        return;
      }

      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        AppToast.mostrarError(
          titulo: 'Archivo vacío',
          mensaje: 'El archivo seleccionado no contiene datos.',
        );
        return;
      }

      setState(() {
        _procesandoArchivo = true;
        _nombreArchivo = file.name;
        _tamanoBytes = size;
      });

      // Obtener clientes existentes para detectar duplicados por Nombre + Teléfono
      final clientesDb = await ServiceLocator.clienteRepo.obtenerTodos();
      final clientesExistentesClaves = clientesDb
          .map((c) => ExcelClienteService.generarClaveCliente(
                nombre: c.nombre,
                telefono: c.telefonoPrincipal,
              ))
          .toSet();

      _clientesExistentesClaves = clientesExistentesClaves;

      final stopwatch = Stopwatch()..start();
      final analisis = await compute(
        _analizarArchivoEnIsolate,
        _ParamsAnalisisIsolate(
          nombreArchivo: file.name,
          bytes: bytes,
          clientesExistentesClaves: _clientesExistentesClaves,
        ),
      );

      final elapsed = stopwatch.elapsedMilliseconds;
      if (elapsed < 450) {
        await Future.delayed(Duration(milliseconds: 450 - elapsed));
      }

      if (analisis.errorArchivo != null || analisis.totalFilasLeidas == 0) {
        if (mounted) {
          setState(() {
            _procesandoArchivo = false;
            _nombreArchivo = null;
            _tamanoBytes = null;
            _analisis = null;
            _filasStaging = [];
            _clientesExistentesClaves = {};
          });
          AppToast.mostrarError(
            titulo: 'Archivo sin datos',
            mensaje: analisis.errorArchivo ?? 'El archivo seleccionado está vacío o no contiene registros de clientes.',
          );
        }
        return;
      }

      if (mounted) {
        setState(() {
          _filasStaging = [
            ...analisis.filasValidas,
            ...analisis.filasDuplicadas,
            ...analisis.filasConError,
          ]..sort((a, b) => a.numeroFila.compareTo(b.numeroFila));
          _analisis = analisis;
          _procesandoArchivo = false;
          _paginaActual = 1;
          _tabSeleccionado = analisis.puedeImportar
              ? TabDetalleImportacion.todos
              : (analisis.tieneErrores
                  ? TabDetalleImportacion.errores
                  : TabDetalleImportacion.todos);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _procesandoArchivo = false;
          _nombreArchivo = null;
          _tamanoBytes = null;
          _analisis = null;
          _filasStaging = [];
          _clientesExistentesClaves = {};
        });
        AppToast.mostrarError(
          titulo: 'Error de archivo',
          mensaje: 'Error al procesar archivo: ${e.toString()}',
        );
      }
    }
  }

  void _descartarArchivo() {
    setState(() {
      _nombreArchivo = null;
      _tamanoBytes = null;
      _analisis = null;
      _filasStaging = [];
      _clientesExistentesClaves = {};
      _tabSeleccionado = TabDetalleImportacion.todos;
      _paginaActual = 1;
      _transicionandoPagina = false;
      _opacidadFilas = 1.0;
    });
  }

  Future<void> _mostrarDialogoEliminarFila(ClienteImportadoFila fila) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Row(
          children: [
            const Icon(Icons.delete_outline_rounded, color: AppColors.mora, size: 22),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Eliminar Fila ${fila.numeroFila}',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(
          '¿Estás seguro de descartar a "${fila.nombreCompleto.isNotEmpty ? fila.nombreCompleto : 'este registro'}" del lote a importar?',
          style: const TextStyle(fontSize: 13.5, height: 1.4, color: AppColors.textPrimary),
        ),
        actions: [
          Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              onTap: () => Navigator.pop(ctx, false),
              borderRadius: BorderRadius.circular(10),
              hoverColor: Colors.transparent,
              focusColor: Colors.transparent,
              splashColor: AppColors.textSecondary.withValues(alpha: 0.1),
              highlightColor: AppColors.textSecondary.withValues(alpha: 0.05),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                child: Text(
                  'Cancelar',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              boxShadow: [
                BoxShadow(
                  color: AppColors.mora.withValues(alpha: 0.35),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Material(
              color: AppColors.mora,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                onTap: () => Navigator.pop(ctx, true),
                borderRadius: BorderRadius.circular(10),
                hoverColor: Colors.transparent,
                focusColor: Colors.transparent,
                splashColor: Colors.white24,
                highlightColor: Colors.white12,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  child: Text(
                    'Sí, Eliminar',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmar != true) return;

    _filasStaging.removeWhere((f) => f.numeroFila == fila.numeroFila);

    if (_filasStaging.isEmpty) {
      _descartarArchivo();
      AppToast.mostrarInfo(
        titulo: 'Lote vacío',
        mensaje: 'Se descartaron todas las filas del archivo.',
      );
      return;
    }

    final nuevoAnalisis = ExcelClienteService.reevaluarFilas(
      nombreArchivo: _nombreArchivo ?? 'archivo',
      filas: _filasStaging,
      clientesExistentesClaves: _clientesExistentesClaves,
    );

    setState(() {
      _analisis = nuevoAnalisis;
      _filasStaging = [
        ...nuevoAnalisis.filasValidas,
        ...nuevoAnalisis.filasDuplicadas,
        ...nuevoAnalisis.filasConError,
      ]..sort((a, b) => a.numeroFila.compareTo(b.numeroFila));
    });

    AppToast.mostrarExito(
      titulo: 'Fila eliminada',
      mensaje: 'Se descartó la fila ${fila.numeroFila} del lote a importar.',
    );
  }

  Future<void> _abrirModalEdicionFila(ClienteImportadoFila fila) async {
    String truncar(String? val, int max) {
      if (val == null) return '';
      final t = val.trim();
      return t.length > max ? t.substring(0, max) : t;
    }

    final nombreCtrl = TextEditingController(text: truncar(fila.nombre, 50));
    final apellidoCtrl = TextEditingController(text: truncar(fila.apellido, 50));
    final aliasCtrl = TextEditingController(text: truncar(fila.alias, 40));
    final ciCtrl = TextEditingController(text: truncar(fila.ci, 14));
    final telCtrl = TextEditingController(text: truncar(fila.telefonoPrincipal, 16));
    final dirCtrl = TextEditingController(text: truncar(fila.direccion, 120));

    final formKey = GlobalKey<FormState>();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (modalCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final nombreTexto = nombreCtrl.text.trim();
            final apellidoTexto = apellidoCtrl.text.trim();
            final aliasTexto = aliasCtrl.text.trim();
            final ciTexto = ciCtrl.text.trim();
            final telTexto = telCtrl.text.trim();
            final dirTexto = dirCtrl.text.trim();

            final String? origApellido = fila.apellido?.trim();
            final String? origAlias = fila.alias?.trim();
            final String? origCi = fila.ci?.trim();
            final String? origDir = fila.direccion?.trim();

            final hayCambios = (nombreTexto != fila.nombre.trim()) ||
                (apellidoTexto != (origApellido ?? '')) ||
                (aliasTexto != (origAlias ?? '')) ||
                (ciTexto != (origCi ?? '')) ||
                (telTexto != fila.telefonoPrincipal.trim()) ||
                (dirTexto != (origDir ?? ''));

            final telDigitos = ExcelClienteService.normalizarTelefono(telTexto);
            final bool nombreValido = nombreTexto.isNotEmpty && nombreTexto.length <= 50;
            // Validación estricta del teléfono: solo dígitos numéricos (sin '+' ni decimales), de 7 a 15 dígitos
            final telPattern = RegExp(r'^[0-9]{7,15}$');
            final bool telValido = telTexto.isNotEmpty && telPattern.hasMatch(telTexto);
            final bool apellidoValido = apellidoTexto.length <= 50;
            final bool aliasValido = aliasTexto.length <= 40;
            final bool ciValido = ciTexto.length <= 14;
            final bool dirValido = dirTexto.length <= 120;

            final bool formularioValido = nombreValido && telValido && apellidoValido && aliasValido && ciValido && dirValido;
            final bool puedeGuardar = hayCambios && formularioValido;

            final mq = MediaQuery.of(ctx);
            final double bottomPadding = (mq.viewInsets.bottom > mq.viewPadding.bottom
                    ? mq.viewInsets.bottom
                    : mq.viewPadding.bottom) +
                20.0;

            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 16,
                bottom: bottomPadding,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: mq.size.height * 0.88,
                ),
                child: SingleChildScrollView(
                  child: Form(
                    key: formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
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

                        // Header
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: const BoxDecoration(
                                color: AppColors.primaryContainer,
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(
                                Icons.edit_note_rounded,
                                size: 22,
                                color: AppColors.primary,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Editar Cliente (Fila ${fila.numeroFila})',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16.5,
                                      color: AppColors.primaryDark,
                                    ),
                                  ),
                                  const Text(
                                    'Corregí datos para habilitar su importación',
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
                        const SizedBox(height: 18),

                        // Campo Nombre
                        _buildLabelModal('Nombre'),
                        TextFormField(
                          controller: nombreCtrl,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          maxLength: 50,
                          onChanged: (_) => setModalState(() {}),
                          decoration: _buildModalInputDecoration(
                            hintText: 'Ej: René',
                            prefixIcon: Icons.person_outline,
                            esRequerido: true,
                            esValido: nombreValido,
                            mostrarCheck: true,
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Campo Apellido
                        _buildLabelModal('Apellido'),
                        TextFormField(
                          controller: apellidoCtrl,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          maxLength: 50,
                          onChanged: (_) => setModalState(() {}),
                          decoration: _buildModalInputDecoration(
                            hintText: 'Ej: Vaca',
                            prefixIcon: Icons.person_outline,
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Alias y CI en Row
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _buildLabelModal('Alias (Apodo)'),
                                  TextFormField(
                                    controller: aliasCtrl,
                                    textCapitalization: TextCapitalization.words,
                                    textInputAction: TextInputAction.next,
                                    maxLength: 40,
                                    onChanged: (_) => setModalState(() {}),
                                    decoration: _buildModalInputDecoration(
                                      hintText: 'Ej: El mecánico',
                                      prefixIcon: Icons.alternate_email_rounded,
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
                                  _buildLabelModal('Cédula (CI)'),
                                  TextFormField(
                                    controller: ciCtrl,
                                    textCapitalization: TextCapitalization.characters,
                                    textInputAction: TextInputAction.next,
                                    maxLength: 14,
                                    onChanged: (_) => setModalState(() {}),
                                    decoration: _buildModalInputDecoration(
                                      hintText: 'Ej: 4589234 SC',
                                      prefixIcon: Icons.credit_card_outlined,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),

                        // Campo Teléfono
                        _buildLabelModal('Teléfono Principal'),
                        TextFormField(
                          controller: telCtrl,
                          keyboardType: TextInputType.phone,
                          textInputAction: TextInputAction.next,
                          maxLength: 15,
                          onChanged: (_) => setModalState(() {}),
                          inputFormatters: [
                            FilteringTextInputFormatter.digitsOnly,
                          ],
                          decoration: _buildModalInputDecoration(
                            hintText: 'Ej: 71122334 o 59170012345',
                            prefixIcon: Icons.phone_outlined,
                            esRequerido: true,
                            esValido: telValido,
                            mostrarCheck: true,
                          ),
                        ),
                        const SizedBox(height: 12),

                        // Campo Dirección
                        _buildLabelModal('Dirección (Opcional)'),
                        TextFormField(
                          controller: dirCtrl,
                          textCapitalization: TextCapitalization.sentences,
                          textInputAction: TextInputAction.done,
                          maxLength: 120,
                          maxLines: 2,
                          onChanged: (_) => setModalState(() {}),
                          decoration: _buildModalInputDecoration(
                            hintText: 'Ej: Av. Cristo Redentor #450, entre 3er y 4to anillo',
                            prefixIcon: Icons.location_on_outlined,
                          ),
                        ),
                        const SizedBox(height: 20),

                        // Botones de acción: Cancelar y Guardar Cambios
                        Row(
                          children: [
                            Expanded(
                              child: Container(
                                height: 48,
                                decoration: BoxDecoration(
                                  border: Border.all(color: AppColors.border),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Material(
                                  color: Colors.transparent,
                                  borderRadius: BorderRadius.circular(12),
                                  child: InkWell(
                                    onTap: () => Navigator.pop(ctx),
                                    borderRadius: BorderRadius.circular(12),
                                    hoverColor: Colors.transparent,
                                    focusColor: Colors.transparent,
                                    splashColor: AppColors.textSecondary.withValues(alpha: 0.1),
                                    highlightColor: AppColors.textSecondary.withValues(alpha: 0.05),
                                    child: const Center(
                                      child: Text(
                                        'Cancelar',
                                        style: TextStyle(
                                          color: AppColors.textSecondary,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Container(
                                height: 48,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(12),
                                  boxShadow: puedeGuardar
                                      ? [
                                          BoxShadow(
                                            color: AppColors.primary.withValues(alpha: 0.38),
                                            blurRadius: 10,
                                            offset: const Offset(0, 3),
                                          ),
                                        ]
                                      : [],
                                ),
                                child: Material(
                                  color: puedeGuardar ? AppColors.primary : const Color(0xFF859F91),
                                  borderRadius: BorderRadius.circular(12),
                                  child: InkWell(
                                    onTap: !puedeGuardar
                                        ? null
                                        : () {
                                            final filaActualizada = fila.copyWith(
                                              nombre: nombreTexto,
                                              apellido: apellidoTexto.isNotEmpty ? apellidoTexto : null,
                                              alias: aliasTexto.isNotEmpty ? aliasTexto : null,
                                              ci: ciTexto.isNotEmpty ? ciTexto : null,
                                              telefonoPrincipal: telTexto,
                                              direccion: dirTexto.isNotEmpty ? dirTexto : null,
                                            );

                                            final index = _filasStaging.indexWhere((f) => f.numeroFila == fila.numeroFila);
                                            if (index != -1) {
                                              _filasStaging[index] = filaActualizada;
                                            }

                                            final nuevoAnalisis = ExcelClienteService.reevaluarFilas(
                                              nombreArchivo: _nombreArchivo ?? 'archivo',
                                              filas: _filasStaging,
                                              clientesExistentesClaves: _clientesExistentesClaves,
                                            );

                                            setState(() {
                                              _analisis = nuevoAnalisis;
                                              _filasStaging = [
                                                ...nuevoAnalisis.filasValidas,
                                                ...nuevoAnalisis.filasDuplicadas,
                                                ...nuevoAnalisis.filasConError,
                                              ]..sort((a, b) => a.numeroFila.compareTo(b.numeroFila));
                                            });

                                            Navigator.pop(ctx);

                                            // Feedback al usuario según el nuevo estado de la fila
                                            final fReevaluada = [
                                              ...nuevoAnalisis.filasValidas,
                                              ...nuevoAnalisis.filasDuplicadas,
                                              ...nuevoAnalisis.filasConError,
                                            ].firstWhere(
                                              (f) => f.numeroFila == fila.numeroFila,
                                              orElse: () => filaActualizada,
                                            );

                                            if (!fReevaluada.esValido) {
                                              AppToast.mostrarError(
                                                titulo: 'Fila con observaciones',
                                                mensaje: 'Fila ${fila.numeroFila} guardada con errores: ${fReevaluada.errores.join(", ")}',
                                              );
                                            } else if (fReevaluada.esDuplicado) {
                                              AppToast.mostrarInfo(
                                                titulo: 'Cambios guardados',
                                                mensaje: 'Fila ${fila.numeroFila} actualizada (aún figura como duplicado por Nombre y Teléfono).',
                                              );
                                            } else {
                                              AppToast.mostrarExito(
                                                titulo: 'Fila actualizada',
                                                mensaje: '¡Listo! Fila ${fila.numeroFila} ahora es válida para importar.',
                                              );
                                            }
                                          },
                                    borderRadius: BorderRadius.circular(12),
                                    hoverColor: Colors.transparent,
                                    focusColor: Colors.transparent,
                                    splashColor: Colors.white24,
                                    highlightColor: Colors.white12,
                                    child: Center(
                                      child: Row(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            puedeGuardar ? Icons.check_circle_outline : Icons.lock_outline,
                                            size: 18,
                                            color: Colors.white,
                                          ),
                                          const SizedBox(width: 8),
                                          const Text(
                                            'Guardar Cambios',
                                            style: TextStyle(
                                              fontWeight: FontWeight.bold,
                                              fontSize: 13.5,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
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
          },
        );
      },
    );
  }

  Widget _buildLabelModal(String texto) {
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

  InputDecoration _buildModalInputDecoration({
    required String hintText,
    required IconData prefixIcon,
    bool esRequerido = false,
    bool esValido = false,
    bool mostrarCheck = false,
  }) {
    final Color colorFondo;
    final Color colorBorde;
    final Color colorIcono;

    if (mostrarCheck && esValido) {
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

    final bordeActivo = BorderSide(
      color: colorBorde,
      width: (mostrarCheck && esValido) ? 1.5 : 1.0,
    );

    return InputDecoration(
      counterText: '',
      hintText: hintText,
      hintStyle: TextStyle(
        color: AppColors.textMuted.withValues(alpha: 0.65),
        fontSize: 14,
      ),
      prefixIcon: Icon(prefixIcon, size: 20, color: colorIcono),
      suffixIcon: (mostrarCheck && esValido)
          ? const Icon(Icons.check_circle_rounded, size: 20, color: AppColors.primary)
          : null,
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

  void _mostrarModalEstructura() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.table_chart_outlined, color: AppColors.primary, size: 22),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Estructura Requerida',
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
                'Columnas del Archivo',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: AppColors.primaryDark),
              ),
              const SizedBox(height: 4),
              const Text(
                'Tu archivo Excel (.xlsx) o CSV debe incluir las siguientes 6 columnas en su primera fila:',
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
                        Icon(Icons.view_column_outlined, size: 15, color: AppColors.primary),
                        SizedBox(width: 6),
                        Text(
                          'Detalle de Campos',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                        ),
                      ],
                    ),
                    SizedBox(height: 6),
                    Text(
                      '• Nombre: Obligatorio (máx. 50 caracteres).\n'
                      '• Apellido: Opcional (máx. 50 caracteres).\n'
                      '• Alias: Opcional (apodo o negocio, máx. 40 car.).\n'
                      '• CI: Opcional (cédula, máx. 14 caracteres).\n'
                      '• Teléfono: Obligatorio (7 a 16 dígitos, estándar E.164).\n'
                      '• Dirección: Opcional (domicilio o referencia, máx. 120 car.).',
                      style: TextStyle(fontSize: 12, height: 1.35, color: AppColors.textPrimary),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              const Text(
                'Archivos sin Encabezados',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: AppColors.primaryDark),
              ),
              const SizedBox(height: 4),
              const Text(
                'Si el archivo no incluye nombres de columnas en la primera fila, el sistema leerá los datos siguiendo el orden exacto de los campos indicados.',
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
                        Icon(Icons.lightbulb_outline_rounded, size: 15, color: AppColors.primary),
                        SizedBox(width: 6),
                        Text(
                          'Recomendación',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                        ),
                      ],
                    ),
                    SizedBox(height: 4),
                    Text(
                      'Te sugerimos descargar o compartirte la plantilla oficial que ya viene con los encabezados y un registro de ejemplo listo para usar.',
                      style: TextStyle(fontSize: 12, height: 1.35, color: AppColors.textPrimary),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.35),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Material(
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                onTap: () => Navigator.pop(ctx),
                borderRadius: BorderRadius.circular(10),
                hoverColor: Colors.transparent,
                focusColor: Colors.transparent,
                splashColor: Colors.white24,
                highlightColor: Colors.white12,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 20, vertical: 10),
                  child: Text(
                    'Entendido',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _descargarPlantilla({required bool esXlsx}) async {
    try {
      final bytes = esXlsx
          ? ExcelClienteService.generarPlantillaXlsx()
          : ExcelClienteService.generarPlantillaCsv();
      final ext = esXlsx ? 'xlsx' : 'csv';
      final filename = 'plantilla_clientes_pasaki.$ext';

      if (kIsWeb) {
        final xfile = XFile.fromData(bytes, name: filename);
        await xfile.saveTo(filename);
        AppToast.mostrarExito(
          titulo: 'Descarga iniciada',
          mensaje: 'La plantilla $ext se ha descargado correctamente.',
        );
        return;
      }

      Uri? uriGuardado;
      try {
        final mimeType = esXlsx
            ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
            : 'text/csv';
        // Abre el explorador de archivos nativo del SO para que el usuario elija la carpeta y nombre
        uriGuardado = await FilePicker.saveFile(
          dialogTitle: 'Elegir ubicación para guardar plantilla',
          fileName: filename,
          mimeType: mimeType,
          bytes: bytes,
        );
      } catch (_) {
        // Fallback defensivo si el explorador del SO falla o no está disponible en el entorno
        Directory? dir;
        try {
          dir = await getDownloadsDirectory();
        } catch (_) {}
        dir ??= await getApplicationDocumentsDirectory();
        final file = File('${dir.path}/$filename');
        await file.writeAsBytes(bytes, flush: true);
        uriGuardado = file.uri;
      }

      // Si el usuario canceló en el explorador de archivos nativo
      if (uriGuardado == null) return;

      AppToast.mostrarExito(
        titulo: 'Plantilla guardada',
        mensaje: 'Guardada como $filename correctamente.',
      );
    } catch (e) {
      AppToast.mostrarError(
        titulo: 'Error al descargar',
        mensaje: 'No se pudo guardar la plantilla: $e',
      );
    }
  }

  Future<void> _compartirPorWhatsApp({required bool esXlsx}) async {
    try {
      final bytes = esXlsx
          ? ExcelClienteService.generarPlantillaXlsx()
          : ExcelClienteService.generarPlantillaCsv();
      final ext = esXlsx ? 'xlsx' : 'csv';
      final mime = esXlsx
          ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
          : 'text/csv';
      final filename = 'plantilla_clientes_pasaki.$ext';

      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final tempDir = await getTemporaryDirectory();
        final file = File('${tempDir.path}/$filename');
        await file.writeAsBytes(bytes, flush: true);

        try {
          const channel = MethodChannel('com.pasaki.pasaki/whatsapp_share');
          final res = await channel.invokeMethod<bool>(
            'compartirArchivoWhatsApp',
            {
              'filePath': file.path,
              'mimeType': mime,
            },
          );
          if (res == true) return;
        } on PlatformException catch (e) {
          if (e.code == 'WHATSAPP_NOT_INSTALLED') {
            AppToast.mostrarError(
              titulo: 'WhatsApp no disponible',
              mensaje: 'WhatsApp no se encuentra instalado en tu dispositivo.',
            );
            return;
          }
        }
      }

      if (!kIsWeb) {
        final tempDir = await getTemporaryDirectory();
        final file = File('${tempDir.path}/$filename');
        await file.writeAsBytes(bytes, flush: true);
        await SharePlus.instance.share(
          ShareParams(
            files: [XFile(file.path, mimeType: mime, name: filename)],
            text: 'Plantilla de importación de clientes para PasaKi ($ext).',
          ),
        );
        return;
      }

      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: mime, name: filename)],
          text: 'Plantilla de importación de clientes para PasaKi ($ext).',
        ),
      );
    } catch (e) {
      AppToast.mostrarError(
        titulo: 'Error al compartir',
        mensaje: 'No se pudo compartir la plantilla: $e',
      );
    }
  }

  Future<void> _confirmarEImportar() async {
    if (_analisis == null || !_analisis!.puedeImportar) return;

    final total = _analisis!.totalImportables;
    final String etiquetaCliente = total == 1 ? '1 cliente válido' : '$total clientes válidos';

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(Icons.check_circle_outline, color: AppColors.primary, size: 22),
            SizedBox(width: 8),
            Expanded(
              child: Text(
                'Confirmar Importación',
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
              Text(
                '¿Deseas importar los $etiquetaCliente a tu base de datos?',
                style: const TextStyle(fontSize: 13.5, height: 1.4, color: AppColors.textPrimary),
              ),
              if (_analisis!.tieneDuplicados || _analisis!.tieneErrores) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.divider),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.info_outline,
                            size: 15,
                            color: _analisis!.tieneErrores ? AppColors.mora : const Color(0xFFB78103),
                          ),
                          const SizedBox(width: 6),
                          const Text(
                            'Observaciones del archivo',
                            style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      if (_analisis!.tieneDuplicados)
                        Text(
                          '• ${_analisis!.filasDuplicadas.length} duplicados serán omitidos.',
                          style: const TextStyle(fontSize: 12, height: 1.35, color: Color(0xFF856404)),
                        ),
                      if (_analisis!.tieneErrores) ...[
                        if (_analisis!.tieneDuplicados) const SizedBox(height: 3),
                        Text(
                          '• ${_analisis!.filasConError.length} filas con error no se importarán.',
                          style: const TextStyle(fontSize: 12, height: 1.35, color: AppColors.mora),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          Material(
            color: Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            child: InkWell(
              onTap: () => Navigator.pop(ctx, false),
              borderRadius: BorderRadius.circular(10),
              hoverColor: Colors.transparent,
              focusColor: Colors.transparent,
              splashColor: AppColors.textSecondary.withValues(alpha: 0.1),
              highlightColor: AppColors.textSecondary.withValues(alpha: 0.05),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                child: Text(
                  'Cancelar',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              boxShadow: [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.35),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
            ),
            child: Material(
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                onTap: () => Navigator.pop(ctx, true),
                borderRadius: BorderRadius.circular(10),
                hoverColor: Colors.transparent,
                focusColor: Colors.transparent,
                splashColor: Colors.white24,
                highlightColor: Colors.white12,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  child: Text(
                    'Sí, Importar',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );

    if (confirmar != true) return;

    setState(() => _guardando = true);

    try {
      final resultado = await ServiceLocator.importarClientes.execute(_analisis!);
      if (mounted) {
        setState(() => _guardando = false);
        AppToast.mostrarExito(
          titulo: 'Importación exitosa',
          mensaje: '¡Éxito! Se importaron ${resultado.totalImportados} clientes correctamente.',
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _guardando = false);
        AppToast.mostrarError(
          titulo: 'Error al importar',
          mensaje: 'Error durante la importación: ${e.toString()}',
        );
      }
    }
  }

  String _formatearTamano(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final analisis = _analisis;

    return Scaffold(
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
          onPressed: () => Navigator.pop(context),
        ),
        title: const Text(
          'Importar Clientes',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
      ),
      body: Stack(
        children: [
          ListView(
            controller: _scrollController,
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            children: [
              // 1. Tarjeta de Plantillas de ejemplo (Descargar / WhatsApp)
              _buildCardPlantillas(),
              const SizedBox(height: 16),

              // 2. Tarjeta de selección de archivo con info integrada
              _buildCardSelectorArchivo(),
              const SizedBox(height: 16),

              // 3. Resultados y Vista Previa (si ya analizó un archivo)
              if (_procesandoArchivo)
                _buildIndicadorProcesando()
              else if (analisis != null) ...[
                AbsorbPointer(
                  absorbing: _transicionandoPagina,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _buildCardResultados(analisis),
                      _buildCardPaginacion(analisis),
                    ],
                  ),
                ),
              ],
            ],
          ),

          // Botón flotante inferior de acción (sin barra detrás, con sombra al estar habilitado)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _buildBotonFlotanteImportar(analisis),
          ),
        ],
      ),
    );
  }

  /// Tarjeta de subida o visualización del archivo seleccionado
  Widget _buildCardSelectorArchivo() {
    final tieneArchivo = _nombreArchivo != null;

    if (tieneArchivo) {
      // Estilo idéntico a una tarjeta de la lista de clientes
      return Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.03),
              blurRadius: 10,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.all(15),
          child: Row(
            children: [
              // Avatar circular verde suave con ícono de tabla
              Container(
                width: 46,
                height: 46,
                decoration: const BoxDecoration(
                  color: AppColors.accentLight,
                  shape: BoxShape.circle,
                ),
                child: const Center(
                  child: Icon(Icons.table_chart_rounded, color: AppColors.primary, size: 24),
                ),
              ),
              const SizedBox(width: 14),

              // Datos del archivo
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _nombreArchivo!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15.5,
                        color: AppColors.primaryDark,
                      ),
                    ),
                    const SizedBox(height: 3),
                    if (_tamanoBytes != null)
                      Text(
                        _formatearTamano(_tamanoBytes!),
                        style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary, fontWeight: FontWeight.w500),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 10),

              // Botones de acción: Cambiar y Descartar
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    height: 36,
                    child: Material(
                      color: AppColors.primaryContainer.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        onTap: _seleccionarArchivo,
                        borderRadius: BorderRadius.circular(10),
                        hoverColor: Colors.transparent,
                        focusColor: Colors.transparent,
                        splashColor: AppColors.primary.withValues(alpha: 0.2),
                        highlightColor: AppColors.primary.withValues(alpha: 0.1),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 10),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(Icons.sync_rounded, size: 17, color: AppColors.primaryDark),
                              SizedBox(width: 5),
                              Text(
                                'Cambiar',
                                style: TextStyle(
                                  color: AppColors.primaryDark,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    height: 36,
                    width: 36,
                    child: Material(
                      color: AppColors.moraLight,
                      borderRadius: BorderRadius.circular(10),
                      child: InkWell(
                        onTap: _descartarArchivo,
                        borderRadius: BorderRadius.circular(10),
                        hoverColor: Colors.transparent,
                        focusColor: Colors.transparent,
                        splashColor: AppColors.mora.withValues(alpha: 0.2),
                        highlightColor: AppColors.mora.withValues(alpha: 0.1),
                        child: const Center(
                          child: Icon(Icons.delete_outline_rounded, color: AppColors.mora, size: 19),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    // Estado vacío para seleccionar archivo
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _seleccionarArchivo,
          borderRadius: BorderRadius.circular(16),
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          splashColor: AppColors.primary.withValues(alpha: 0.1),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            child: Column(
              children: [
                // Fila superior con botón/ícono de información
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    InkWell(
                      onTap: _mostrarModalEstructura,
                      borderRadius: BorderRadius.circular(20),
                      hoverColor: Colors.transparent,
                      focusColor: Colors.transparent,
                      child: const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.info_outline, size: 17, color: AppColors.primary),
                            SizedBox(width: 4),
                            Text(
                              'Estructura requerida',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Ícono central
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: const BoxDecoration(
                    color: AppColors.accentLight,
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.cloud_upload_outlined, color: AppColors.primary, size: 36),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Toca para seleccionar tu archivo Excel o CSV',
                  style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.primaryDark),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 4),
                const Text(
                  'Formatos compatibles: .xlsx y .csv (máximo 5 MB)',
                  style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Tarjeta dedicada de plantillas de ejemplo
  Widget _buildCardPlantillas() {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Plantillas de Ejemplo',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14.5, color: AppColors.primaryDark),
          ),
          const SizedBox(height: 4),
          const Text(
            'Descárgala o envíatela por WhatsApp para llenarla con tus clientes:',
            style: TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),

          // Fila 1: Excel (.xlsx)
          _buildFilaPlantilla(
            titulo: 'Plantilla Excel (.xlsx)',
            esXlsx: true,
          ),
          const Divider(height: 16, color: AppColors.divider),

          // Fila 2: CSV (.csv)
          _buildFilaPlantilla(
            titulo: 'Plantilla CSV (.csv)',
            esXlsx: false,
          ),
        ],
      ),
    );
  }

  Widget _buildMiniBotonPlantilla({
    required Widget child,
    required Color backgroundColor,
    required VoidCallback onTap,
  }) {
    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        splashColor: AppColors.primary.withValues(alpha: 0.15),
        highlightColor: AppColors.primary.withValues(alpha: 0.08),
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: child,
        ),
      ),
    );
  }

  Widget _buildFilaPlantilla({
    required String titulo,
    required bool esXlsx,
  }) {
    return Row(
      children: [
        Icon(
          esXlsx ? Icons.table_view_rounded : Icons.insert_drive_file_outlined,
          size: 20,
          color: esXlsx ? const Color(0xFF1D6F42) : AppColors.textSecondary,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            titulo,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.primaryDark),
          ),
        ),
        // Botón Descargar (solo icono)
        _buildMiniBotonPlantilla(
          child: const Icon(Icons.download_rounded, size: 16, color: AppColors.primaryDark),
          backgroundColor: AppColors.primaryContainer.withValues(alpha: 0.5),
          onTap: () => _descargarPlantilla(esXlsx: esXlsx),
        ),
        const SizedBox(width: 8),

        // Botón WhatsApp (solo icono)
        _buildMiniBotonPlantilla(
          child: const WhatsAppIcon(size: 16, color: AppColors.primaryDark),
          backgroundColor: AppColors.primaryContainer.withValues(alpha: 0.5),
          onTap: () => _compartirPorWhatsApp(esXlsx: esXlsx),
        ),
      ],
    );
  }

  Widget _buildIndicadorProcesando() {
    return Container(
      padding: const EdgeInsets.all(24),
      alignment: Alignment.center,
      child: const Column(
        children: [
          CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.primary),
          SizedBox(height: 12),
          Text(
            'Analizando y validando estructura...',
            style: TextStyle(fontSize: 13.5, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }

  Widget _buildCardResultados(ResultadoAnalisisImportacion analisis) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Resumen del análisis',
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.primaryDark),
          ),
          const SizedBox(height: 12),

          // Píldoras de resumen
          Row(
            children: [
              Expanded(
                child: _buildBadgeResumen(
                  etiqueta: 'Válidos',
                  conteo: analisis.filasValidas.length,
                  colorFondo: AppColors.accentLight,
                  colorTexto: AppColors.primary,
                  icono: Icons.check_circle_outline_rounded,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildBadgeResumen(
                  etiqueta: 'Duplicados',
                  conteo: analisis.filasDuplicadas.length,
                  colorFondo: const Color(0xFFFFF3CD),
                  colorTexto: const Color(0xFF856404),
                  icono: Icons.copy_rounded,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildBadgeResumen(
                  etiqueta: 'Con Error',
                  conteo: analisis.filasConError.length,
                  colorFondo: AppColors.moraLight,
                  colorTexto: AppColors.mora,
                  icono: Icons.cancel_outlined,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Cápsulas de filtro consistentes con ListaClientesScreen
          _buildCapsulasFiltro(analisis),
          const SizedBox(height: 12),

          // Lista de filas según pestaña seleccionada
          _buildListaFilasSegunTab(analisis),
        ],
      ),
    );
  }

  Widget _buildBadgeResumen({
    required String etiqueta,
    required int conteo,
    required Color colorFondo,
    required Color colorTexto,
    required IconData icono,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: colorFondo,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        children: [
          Icon(icono, color: colorTexto, size: 20),
          const SizedBox(height: 4),
          Text(
            _formatearContador(conteo),
            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: colorTexto),
          ),
          Text(
            etiqueta,
            style: TextStyle(fontSize: 11, color: colorTexto, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }

  /// Cápsulas consistentes con ListaClientesScreen
  Widget _buildCapsulasFiltro(ResultadoAnalisisImportacion analisis) {
    return Row(
      children: [
        Expanded(
          child: _buildFilterTab(
            titulo: 'Todos',
            conteo: '(${_formatearContador(analisis.totalFilasLeidas)})',
            selected: _tabSeleccionado == TabDetalleImportacion.todos,
            onTap: () => _cambiarTab(TabDetalleImportacion.todos),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _buildFilterTab(
            titulo: 'Válidos',
            conteo: '(${_formatearContador(analisis.filasValidas.length)})',
            selected: _tabSeleccionado == TabDetalleImportacion.validos,
            onTap: () => _cambiarTab(TabDetalleImportacion.validos),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _buildFilterTab(
            titulo: 'Duplicados',
            conteo: '(${_formatearContador(analisis.filasDuplicadas.length)})',
            selected: _tabSeleccionado == TabDetalleImportacion.duplicados,
            isDuplicados: true,
            hasAlert: analisis.filasDuplicadas.isNotEmpty,
            onTap: () => _cambiarTab(TabDetalleImportacion.duplicados),
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: _buildFilterTab(
            titulo: 'Errores',
            conteo: '(${_formatearContador(analisis.filasConError.length)})',
            selected: _tabSeleccionado == TabDetalleImportacion.errores,
            isErrores: true,
            hasAlert: analisis.filasConError.isNotEmpty,
            onTap: () => _cambiarTab(TabDetalleImportacion.errores),
          ),
        ),
      ],
    );
  }

  Widget _buildFilterTab({
    required String titulo,
    required String conteo,
    required bool selected,
    required VoidCallback onTap,
    bool isDuplicados = false,
    bool isErrores = false,
    bool hasAlert = false,
  }) {
    Color backgroundColor = Colors.white;
    Color borderColor = AppColors.border;
    Color textColor = AppColors.textSecondary;
    FontWeight fontWeight = FontWeight.w600;

    if (selected) {
      fontWeight = FontWeight.bold;
      if (isErrores) {
        backgroundColor = AppColors.moraLight;
        borderColor = AppColors.mora;
        textColor = AppColors.mora;
      } else if (isDuplicados) {
        backgroundColor = const Color(0xFFFFF3CD);
        borderColor = const Color(0xFFB78103);
        textColor = const Color(0xFF856404);
      } else {
        backgroundColor = AppColors.accentLight;
        borderColor = AppColors.primary;
        textColor = AppColors.primaryDark;
      }
    } else if (isErrores && hasAlert) {
      textColor = AppColors.mora;
      borderColor = AppColors.mora.withValues(alpha: 0.35);
    } else if (isDuplicados && hasAlert) {
      textColor = const Color(0xFF856404);
      borderColor = const Color(0xFFB78103).withValues(alpha: 0.35);
    }

    final Color splashHighlightBase = isErrores
        ? AppColors.mora
        : (isDuplicados ? const Color(0xFFB78103) : AppColors.primary);

    return Material(
      color: backgroundColor,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        hoverColor: Colors.transparent,
        focusColor: Colors.transparent,
        splashColor: splashHighlightBase.withValues(alpha: 0.16),
        highlightColor: splashHighlightBase.withValues(alpha: 0.08),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor, width: selected ? 1.5 : 1),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                titulo,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: fontWeight,
                  color: textColor,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                conteo,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                  color: textColor,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSkeletonLista() {
    return AnimatedBuilder(
      animation: _shimmerAnimation,
      builder: (context, child) {
        final opacity = _shimmerAnimation.value;
        return Column(
          children: List.generate(
            4,
            (index) => Padding(
              padding: const EdgeInsets.symmetric(vertical: 11),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Opacity(
                    opacity: opacity,
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: const BoxDecoration(
                        color: AppColors.border,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Opacity(
                          opacity: opacity,
                          child: Container(
                            height: 14,
                            width: 140,
                            decoration: BoxDecoration(
                              color: AppColors.border,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Opacity(
                          opacity: opacity,
                          child: Container(
                            height: 12,
                            width: 200,
                            decoration: BoxDecoration(
                              color: AppColors.border,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Opacity(
                          opacity: opacity,
                          child: Container(
                            height: 11,
                            width: 90,
                            decoration: BoxDecoration(
                              color: AppColors.border,
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildListaFilasSegunTab(ResultadoAnalisisImportacion analisis) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      switchInCurve: Curves.easeOut,
      switchOutCurve: Curves.easeIn,
      child: _cambiandoTab
          ? KeyedSubtree(
              key: const ValueKey('skeleton_tab'),
              child: _buildSkeletonLista(),
            )
          : KeyedSubtree(
              key: ValueKey('lista_${_tabSeleccionado.name}'),
              child: _buildListaFilasContent(analisis),
            ),
    );
  }

  List<ClienteImportadoFila> _obtenerFilasSegunTab(ResultadoAnalisisImportacion analisis) {
    switch (_tabSeleccionado) {
      case TabDetalleImportacion.todos:
        return _filasStaging.isNotEmpty
            ? _filasStaging
            : [
                ...analisis.filasValidas,
                ...analisis.filasDuplicadas,
                ...analisis.filasConError,
              ];
      case TabDetalleImportacion.validos:
        return analisis.filasValidas;
      case TabDetalleImportacion.duplicados:
        return analisis.filasDuplicadas;
      case TabDetalleImportacion.errores:
        return analisis.filasConError;
    }
  }

  Widget _buildListaFilasContent(ResultadoAnalisisImportacion analisis) {
    final lista = _obtenerFilasSegunTab(analisis);

    if (lista.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(vertical: 24),
        alignment: Alignment.center,
        child: const Text(
          'No hay registros en esta sección',
          style: TextStyle(fontSize: 13, color: AppColors.textMuted),
        ),
      );
    }

    final int totalItems = lista.length;
    final int totalPaginas = (totalItems / _tamanoPagina).ceil();
    final int paginaValida = _paginaActual.clamp(1, totalPaginas > 0 ? totalPaginas : 1);
    final int indiceInicio = (paginaValida - 1) * _tamanoPagina;
    final int indiceFin = (indiceInicio + _tamanoPagina > totalItems)
        ? totalItems
        : indiceInicio + _tamanoPagina;
    final List<ClienteImportadoFila> filasPagina =
        totalItems > 0 ? lista.sublist(indiceInicio, indiceFin) : [];

    return AnimatedOpacity(
      duration: const Duration(milliseconds: 140),
      curve: Curves.easeOut,
      opacity: _opacidadFilas,
      onEnd: () {
        if (mounted && _transicionandoPagina && _opacidadFilas == 1.0) {
          setState(() {
            _transicionandoPagina = false;
          });
        }
      },
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: filasPagina.length,
        separatorBuilder: (_, _) => const Divider(height: 1, color: AppColors.divider),
        itemBuilder: (ctx, i) {
          final fila = filasPagina[i];
          return _buildFilaItem(fila);
        },
      ),
    );
  }

  /// Tarjeta independiente para los controles de paginación
  Widget _buildCardPaginacion(ResultadoAnalisisImportacion analisis) {
    if (_cambiandoTab) return const SizedBox.shrink();

    final lista = _obtenerFilasSegunTab(analisis);
    final int totalItems = lista.length;
    final int totalPaginas = (totalItems / _tamanoPagina).ceil();
    if (totalPaginas <= 1) return const SizedBox.shrink();

    final int paginaValida = _paginaActual.clamp(1, totalPaginas > 0 ? totalPaginas : 1);
    final int indiceInicio = (paginaValida - 1) * _tamanoPagina;
    final int indiceFin = (indiceInicio + _tamanoPagina > totalItems)
        ? totalItems
        : indiceInicio + _tamanoPagina;

    return Container(
      key: _paginacionKey,
      margin: const EdgeInsets.only(top: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
      child: Column(
        children: [
          // Línea 1: Página actual y total
          Text(
            'Página $paginaValida de $totalPaginas',
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.bold,
              color: AppColors.primaryDark,
            ),
          ),
          const SizedBox(height: 2),
          // Línea 2: Rango de filas en línea propia
          Text(
            'Filas ${indiceInicio + 1} a $indiceFin de $totalItems',
            style: const TextStyle(
              fontSize: 11.5,
              color: AppColors.textSecondary,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 12),

          // Botones de navegación con iconos vectoriales de Flutter (sin flechas amarillas de emoji)
          Row(
            children: [
              Expanded(
                child: _buildBotonNavegacionPagina(
                  label: 'Anterior',
                  icono: Icons.chevron_left_rounded,
                  esAnterior: true,
                  habilitado: paginaValida > 1,
                  onTap: () => _cambiarPagina(paginaValida - 1),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildBotonNavegacionPagina(
                  label: 'Siguiente',
                  icono: Icons.chevron_right_rounded,
                  esAnterior: false,
                  habilitado: paginaValida < totalPaginas,
                  onTap: () => _cambiarPagina(paginaValida + 1),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBotonNavegacionPagina({
    required String label,
    required IconData icono,
    required bool esAnterior,
    required bool habilitado,
    required VoidCallback onTap,
  }) {
    final Color bgColor = habilitado
        ? AppColors.primaryContainer.withValues(alpha: 0.5)
        : AppColors.surfaceSubtle;
    final Color textColor = habilitado ? AppColors.primaryDark : AppColors.textMuted;
    final Color iconColor = habilitado ? AppColors.primaryDark : AppColors.textMuted;

    return SizedBox(
      height: 38,
      child: Material(
        color: bgColor,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: habilitado ? onTap : null,
          borderRadius: BorderRadius.circular(10),
          hoverColor: Colors.transparent,
          focusColor: Colors.transparent,
          splashColor: habilitado
              ? AppColors.primary.withValues(alpha: 0.18)
              : Colors.transparent,
          highlightColor: habilitado
              ? AppColors.primary.withValues(alpha: 0.08)
              : Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (esAnterior) ...[
                  Icon(icono, size: 20, color: iconColor),
                  const SizedBox(width: 4),
                ],
                Text(
                  label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: habilitado ? FontWeight.bold : FontWeight.w500,
                    color: textColor,
                  ),
                ),
                if (!esAnterior) ...[
                  const SizedBox(width: 4),
                  Icon(icono, size: 20, color: iconColor),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFilaItem(ClienteImportadoFila fila) {
    Color estadoColor;
    IconData estadoIcon;

    if (!fila.esValido) {
      estadoColor = AppColors.mora;
      estadoIcon = Icons.cancel_outlined;
    } else if (fila.esDuplicado) {
      estadoColor = const Color(0xFFB78103);
      estadoIcon = Icons.warning_amber_rounded;
    } else {
      estadoColor = AppColors.primary;
      estadoIcon = Icons.check_circle_outline_rounded;
    }

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: estadoColor.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(estadoIcon, color: estadoColor, size: 16),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Fila y Nombre completo (hasta 2 líneas con elipsis para evitar recortes)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Fila ${fila.numeroFila}: ',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.textSecondary),
                    ),
                    Expanded(
                      child: Text(
                        fila.nombreCompleto.isNotEmpty ? fila.nombreCompleto : '(Sin nombre)',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: AppColors.primaryDark,
                          height: 1.25,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        softWrap: true,
                      ),
                    ),
                  ],
                ),

                // Alias si está presente (con elipsis para proteger el ancho)
                if (fila.alias != null && fila.alias!.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Alias: "${fila.alias}"',
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: AppColors.primary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],

                // Teléfono y Cédula con Wrap fluido: si caben están juntos, si no, salta de línea sin desbordar
                if (fila.telefonoPrincipal.isNotEmpty || (fila.ci != null && fila.ci!.trim().isNotEmpty)) ...[
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 8,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (fila.telefonoPrincipal.isNotEmpty)
                        Text(
                          'Tel: ${fila.telefonoPrincipal}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      if (fila.ci != null && fila.ci!.trim().isNotEmpty)
                        Text(
                          'CI: ${fila.ci}',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                    ],
                  ),
                ],

                // Dirección (hasta 2 líneas con elipsis)
                if (fila.direccion != null && fila.direccion!.trim().isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Dir: ${fila.direccion}',
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, height: 1.25),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    softWrap: true,
                  ),
                ],

                const SizedBox(height: 4),
                // Estado o Lista de Errores como viñetas independientes
                if (!fila.esValido)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: fila.errores.map((error) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              '• ',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: AppColors.mora,
                                height: 1.2,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                error,
                                style: const TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.mora,
                                  height: 1.2,
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  )
                else
                  Text(
                    fila.esDuplicado
                        ? 'Ya existe en el sistema (omitido)'
                        : 'Listo para importar',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: estadoColor,
                    ),
                  ),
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
                onTap: () => _abrirModalEdicionFila(fila),
              ),
              const SizedBox(width: 6),
              _buildBotonAccionFila(
                icon: Icons.delete_outline_rounded,
                color: AppColors.mora,
                backgroundColor: AppColors.moraLight,
                onTap: () => _mostrarDialogoEliminarFila(fila),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildBotonAccionFila({
    required IconData icon,
    required Color color,
    required Color backgroundColor,
    required VoidCallback onTap,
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

  Widget _buildBotonFlotanteImportar(ResultadoAnalisisImportacion? analisis) {
    final bool habilitado = analisis != null && analisis.puedeImportar && !_guardando;
    final int total = analisis?.totalImportables ?? 0;
    final String etiquetaCliente = total == 1 ? '1 cliente' : '$total clientes';
    final String textoBoton = habilitado
        ? 'Importar $etiquetaCliente'
        : 'Selecciona un archivo con clientes válidos';

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: SizedBox(
          width: double.infinity,
          height: 52,
          child: Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              boxShadow: habilitado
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
              color: habilitado ? AppColors.primary : const Color(0xFF859F91),
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                onTap: habilitado ? _confirmarEImportar : null,
                borderRadius: BorderRadius.circular(16),
                hoverColor: Colors.transparent,
                focusColor: Colors.transparent,
                splashColor: Colors.white24,
                highlightColor: Colors.white12,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Center(
                    child: _guardando
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colors.white,
                            ),
                          )
                        : Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                habilitado ? Icons.check_circle_outline : Icons.lock_outline,
                                color: Colors.white,
                                size: 20,
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(
                                  textoBoton,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.bold,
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
}

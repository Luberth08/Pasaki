import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/di/service_locator.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/models/cliente.dart';
import '../../../domain/models/contacto.dart';
import '../../widgets/app_toast.dart';

class EditarClienteScreen extends StatefulWidget {
  final Cliente cliente;

  const EditarClienteScreen({super.key, required this.cliente});

  @override
  State<EditarClienteScreen> createState() => _EditarClienteScreenState();
}

class _EditarClienteScreenState extends State<EditarClienteScreen> {
  final _formKey = GlobalKey<FormState>();

  late final TextEditingController _nombreCtrl;
  late final TextEditingController _apellidoCtrl;
  late final TextEditingController _aliasCtrl;
  late final TextEditingController _ciCtrl;
  late final TextEditingController _telefonoCtrl;
  late final TextEditingController _direccionCtrl;

  List<Contacto> _contactosSecundarios = [];
  bool _guardando = false;

  @override
  void initState() {
    super.initState();
    final c = widget.cliente;
    _nombreCtrl = TextEditingController(text: c.nombre);
    _apellidoCtrl = TextEditingController(text: c.apellido ?? '');
    _aliasCtrl = TextEditingController(text: c.alias ?? '');
    _ciCtrl = TextEditingController(text: c.ci ?? '');
    _telefonoCtrl = TextEditingController(text: c.telefonoPrincipal);
    _direccionCtrl = TextEditingController(text: c.direccion ?? '');

    _contactosSecundarios = List<Contacto>.from(c.contactos);

    _nombreCtrl.addListener(_onFieldChanged);
    _apellidoCtrl.addListener(_onFieldChanged);
    _aliasCtrl.addListener(_onFieldChanged);
    _ciCtrl.addListener(_onFieldChanged);
    _telefonoCtrl.addListener(_onFieldChanged);
    _direccionCtrl.addListener(_onFieldChanged);
  }

  void _onFieldChanged() {
    setState(() {});
  }

  bool get _nombreValido =>
      _nombreCtrl.text.trim().isNotEmpty && _nombreCtrl.text.trim().length <= 50;

  bool get _telefonoValido =>
      _telefonoCtrl.text.trim().length >= 7 && _telefonoCtrl.text.trim().length <= 20;

  bool get _formularioValido => _nombreValido && _telefonoValido;

  bool get _hayCambios {
    final c = widget.cliente;
    if (_nombreCtrl.text.trim() != c.nombre) return true;
    if (_apellidoCtrl.text.trim() != (c.apellido ?? '')) return true;
    if (_aliasCtrl.text.trim() != (c.alias ?? '')) return true;
    if (_ciCtrl.text.trim() != (c.ci ?? '')) return true;
    if (_telefonoCtrl.text.trim() != c.telefonoPrincipal) return true;
    if (_direccionCtrl.text.trim() != (c.direccion ?? '')) return true;

    if (_contactosSecundarios.length != c.contactos.length) return true;
    for (int i = 0; i < _contactosSecundarios.length; i++) {
      if (_contactosSecundarios[i].telefono != c.contactos[i].telefono ||
          _contactosSecundarios[i].etiqueta != c.contactos[i].etiqueta) {
        return true;
      }
    }
    return false;
  }

  String get _mensajeBotonFlotante {
    if (_guardando) return 'Guardando...';
    if (!_nombreValido && !_telefonoValido) return 'Falta Nombre y Teléfono';
    if (!_nombreValido) return 'Falta ingresar el Nombre';
    if (!_telefonoValido) return 'Falta ingresar el Teléfono';
    if (!_hayCambios) return 'Sin cambios para guardar';
    return 'Guardar Cambios';
  }

  @override
  void dispose() {
    _nombreCtrl.removeListener(_onFieldChanged);
    _apellidoCtrl.removeListener(_onFieldChanged);
    _aliasCtrl.removeListener(_onFieldChanged);
    _ciCtrl.removeListener(_onFieldChanged);
    _telefonoCtrl.removeListener(_onFieldChanged);
    _direccionCtrl.removeListener(_onFieldChanged);

    _nombreCtrl.dispose();
    _apellidoCtrl.dispose();
    _aliasCtrl.dispose();
    _ciCtrl.dispose();
    _telefonoCtrl.dispose();
    _direccionCtrl.dispose();
    super.dispose();
  }

  /// Modal BottomSheet ergonómico para agregar o editar un contacto secundario
  Future<void> _abrirModalContacto({int? index}) async {
    final contactoExistente = index != null ? _contactosSecundarios[index] : null;
    final telCtrl = TextEditingController(text: contactoExistente?.telefono ?? '');
    final etiqCtrl = TextEditingController(text: contactoExistente?.etiqueta ?? '');
    final formDialogKey = GlobalKey<FormState>();

    final resultado = await showModalBottomSheet<Contacto>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            final esTelValido = telCtrl.text.trim().length >= 7;

            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(modalCtx).viewInsets.bottom + 20,
              ),
              child: Form(
                key: formDialogKey,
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
                            color: AppColors.primaryContainer,
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.phone_in_talk_outlined,
                            size: 20,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          index == null ? 'Nuevo Teléfono Secundario' : 'Editar Teléfono Secundario',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 17,
                            color: AppColors.primaryDark,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _buildLabel('Número de Teléfono'),
                    TextFormField(
                      controller: telCtrl,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.next,
                      autofocus: true,
                      maxLength: 20,
                      onChanged: (_) => setModalState(() {}),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[\d+]')),
                      ],
                      decoration: _buildInputDecoration(
                        hintText: 'Ej: 71122334 o +59170012345',
                        prefixIcon: Icons.phone_outlined,
                        esRequerido: true,
                        esValido: esTelValido,
                        mostrarCheck: true,
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) {
                          return 'Ingresá el número de teléfono';
                        }
                        if (val.trim().length < 7) {
                          return 'Mínimo 7 dígitos';
                        }
                        return null;
                      },
                    ),
                    const SizedBox(height: 12),
                    _buildLabel('Etiqueta o Parentesco'),
                    TextFormField(
                      controller: etiqCtrl,
                      maxLength: 30,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.done,
                      decoration: _buildInputDecoration(
                        hintText: 'Ej: Esposa, Garante, Taller',
                        prefixIcon: Icons.label_outline,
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
                            onPressed: () {
                              if (!formDialogKey.currentState!.validate()) return;
                              final now = DateTime.now().millisecondsSinceEpoch;
                              final contacto = Contacto(
                                id: contactoExistente?.id,
                                clienteId: widget.cliente.id ?? 0,
                                telefono: telCtrl.text.trim(),
                                etiqueta: etiqCtrl.text.trim().isNotEmpty ? etiqCtrl.text.trim() : null,
                                createdAt: contactoExistente?.createdAt ?? now,
                                updatedAt: now,
                              );
                              Navigator.pop(modalCtx, contacto);
                            },
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primary,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            child: Text(index == null ? 'Agregar' : 'Guardar'),
                          ),
                        ),
                      ],
                    ),
                  ],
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
          _contactosSecundarios.add(resultado);
        } else {
          _contactosSecundarios[index] = resultado;
        }
      });
    }
  }

  Future<void> _guardarCambios() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _guardando = true);
    try {
      final clienteActualizado = await ServiceLocator.actualizarCliente.execute(
        id: widget.cliente.id!,
        nombre: _nombreCtrl.text,
        apellido: _apellidoCtrl.text,
        alias: _aliasCtrl.text,
        ci: _ciCtrl.text,
        telefonoPrincipal: _telefonoCtrl.text,
        direccion: _direccionCtrl.text,
        genero: widget.cliente.genero,
        fechaNacimiento: widget.cliente.fechaNacimiento,
        esListaNegra: widget.cliente.esListaNegra,
        contactos: _contactosSecundarios,
      );

      if (mounted) {
        Navigator.pop(context, true);

        await Future.delayed(const Duration(milliseconds: 180));

        AppToast.mostrarExito(
          titulo: 'Cliente Actualizado',
          mensaje: 'Los datos de ${clienteActualizado.nombreVisual} fueron guardados correctamente.',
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

        final esSqliteUnique = errorMsg.toLowerCase().contains('unique');
        final mensajeFinal = esSqliteUnique
            ? 'Ya existe otro cliente registrado con este mismo teléfono.'
            : errorMsg;

        AppToast.mostrarError(
          context: context,
          titulo: 'No se pudo actualizar',
          mensaje: mensajeFinal,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _guardando = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surfaceSubtle,
      appBar: AppBar(
        title: const Text('Editar Cliente'),
        centerTitle: true,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 1. TARJETA: IDENTIDAD DEL CLIENTE
                _buildCardContenedor(
                  titulo: 'Identidad del Cliente',
                  subtitulo: 'Datos personales para contratos y pagarés',
                  icono: Icons.badge_outlined,
                  colorIcono: AppColors.primary,
                  colorFondoIcono: AppColors.primaryContainer,
                  children: [
                    _buildLabel('Nombre'),
                    TextFormField(
                      controller: _nombreCtrl,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      maxLength: 50,
                      enabled: !_guardando,
                      decoration: _buildInputDecoration(
                        hintText: 'Ej: René',
                        prefixIcon: Icons.person_outline,
                        esRequerido: true,
                        esValido: _nombreValido,
                        mostrarCheck: true,
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) return 'Ingresá el nombre del cliente';
                        if (val.trim().length > 50) return 'Máximo 50 caracteres';
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    _buildLabel('Apellido'),
                    TextFormField(
                      controller: _apellidoCtrl,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      maxLength: 50,
                      enabled: !_guardando,
                      decoration: _buildInputDecoration(
                        hintText: 'Ej: Vaca',
                        prefixIcon: Icons.person_outline,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _buildLabel('Alias / Apodo'),
                              TextFormField(
                                controller: _aliasCtrl,
                                textCapitalization: TextCapitalization.words,
                                textInputAction: TextInputAction.next,
                                maxLength: 40,
                                enabled: !_guardando,
                                decoration: _buildInputDecoration(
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
                              _buildLabel('Cédula (CI)'),
                              TextFormField(
                                controller: _ciCtrl,
                                textCapitalization: TextCapitalization.characters,
                                textInputAction: TextInputAction.next,
                                maxLength: 20,
                                enabled: !_guardando,
                                decoration: _buildInputDecoration(
                                  hintText: 'Ej: 4589234 SC',
                                  prefixIcon: Icons.credit_card_outlined,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // 2. TARJETA: COBRANZA Y CONTACTO PRINCIPAL
                _buildCardContenedor(
                  titulo: 'Cobranza y Contacto',
                  subtitulo: 'Canal principal para notificaciones de pago',
                  icono: Icons.contact_phone_outlined,
                  colorIcono: AppColors.desembolso,
                  colorFondoIcono: AppColors.desembolsoContainer,
                  children: [
                    _buildLabel('Teléfono Principal (WhatsApp)'),
                    TextFormField(
                      controller: _telefonoCtrl,
                      keyboardType: TextInputType.phone,
                      textInputAction: TextInputAction.next,
                      maxLength: 20,
                      enabled: !_guardando,
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[\d+]')),
                      ],
                      decoration: _buildInputDecoration(
                        hintText: 'Ej: 70012345 o +59170012345',
                        prefixIcon: Icons.phone_outlined,
                        esRequerido: true,
                        esValido: _telefonoValido,
                        mostrarCheck: true,
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) return 'Ingresá el teléfono de cobro';
                        if (val.trim().length < 7) return 'El teléfono debe tener al menos 7 dígitos';
                        if (val.trim().length > 20) return 'Máximo 20 caracteres';
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),
                    _buildLabel('Dirección o Domicilio'),
                    TextFormField(
                      controller: _direccionCtrl,
                      textCapitalization: TextCapitalization.sentences,
                      textInputAction: TextInputAction.done,
                      maxLength: 120,
                      maxLines: 2,
                      enabled: !_guardando,
                      decoration: _buildInputDecoration(
                        hintText: 'Ej: Barrio Los Pozos, calle 3 #45',
                        prefixIcon: Icons.location_on_outlined,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // 3. TARJETA: TELÉFONOS SECUNDARIOS Y REFERENCIAS
                _buildCardContenedor(
                  titulo: 'Teléfonos Secundarios',
                  subtitulo: 'Contactos de respaldo, familiares o garantes',
                  icono: Icons.people_alt_outlined,
                  colorIcono: AppColors.capitalizacion,
                  colorFondoIcono: AppColors.capitalizacionContainer,
                  trailing: TextButton.icon(
                    onPressed: _guardando ? null : () => _abrirModalContacto(),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Agregar'),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.primary,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                  children: [
                    if (_contactosSecundarios.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(16),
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
                                'Sin teléfonos adicionales. Tocá "Agregar" para registrar contactos de respaldo.',
                                style: TextStyle(color: AppColors.textSecondary, fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      ...List.generate(_contactosSecundarios.length, (i) {
                        final c = _contactosSecundarios[i];
                        return Container(
                          margin: EdgeInsets.only(bottom: i < _contactosSecundarios.length - 1 ? 8 : 0),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          decoration: BoxDecoration(
                            color: AppColors.surfaceSubtle,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppColors.border),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                decoration: const BoxDecoration(
                                  color: AppColors.primaryContainer,
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.phone_outlined, size: 18, color: AppColors.primary),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      c.telefono,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: AppColors.textPrimary,
                                        fontFeatures: [FontFeature.tabularFigures()],
                                      ),
                                    ),
                                    if (c.etiqueta != null && c.etiqueta!.isNotEmpty)
                                      Text(
                                        c.etiqueta!,
                                        style: const TextStyle(
                                          color: AppColors.textSecondary,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: const Icon(Icons.edit_outlined, size: 20, color: AppColors.textSecondary),
                                tooltip: 'Editar',
                                onPressed: _guardando ? null : () => _abrirModalContacto(index: i),
                                visualDensity: VisualDensity.compact,
                              ),
                              IconButton(
                                icon: const Icon(Icons.delete_outline, size: 20, color: AppColors.mora),
                                tooltip: 'Eliminar',
                                onPressed: _guardando
                                    ? null
                                    : () {
                                        setState(() {
                                          _contactosSecundarios.removeAt(i);
                                        });
                                      },
                                visualDensity: VisualDensity.compact,
                              ),
                            ],
                          ),
                        );
                      }),
                  ],
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
      floatingActionButton: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: (_guardando || !_formularioValido || !_hayCambios) ? null : _guardarCambios,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              disabledBackgroundColor: const Color(0xFF859F91),
              foregroundColor: Colors.white,
              disabledForegroundColor: Colors.white.withValues(alpha: 0.92),
              elevation: (_formularioValido && _hayCambios) ? 6 : 2,
              shadowColor: (_formularioValido && _hayCambios)
                  ? AppColors.primary.withValues(alpha: 0.35)
                  : Colors.black.withValues(alpha: 0.08),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
            child: _guardando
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
                        'Guardando...',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                      ),
                    ],
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        (_formularioValido && _hayCambios)
                            ? Icons.check_circle_outline
                            : Icons.lock_outline,
                        size: 20,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _mensajeBotonFlotante,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  /// Label superior estático sin cortes de borde ni chips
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

  /// Decoración estandarizada:
  /// - Campos obligatorios: fondo verde menta disimulado con borde esmeralda suave
  /// - Al ser válidos: fondo verde contenedor con checkmark de éxito
  /// - Campos opcionales: fondo neutro slate
  InputDecoration _buildInputDecoration({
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

  /// Tarjeta estilizada con borde suave, cabecera explicativa e icono temático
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
}

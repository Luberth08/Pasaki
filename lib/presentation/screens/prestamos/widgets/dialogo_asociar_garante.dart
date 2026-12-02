import 'dart:async';
import 'package:flutter/material.dart';
import '../../../../core/di/service_locator.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../domain/models/cliente.dart';
import '../../../../domain/models/prestamo.dart';
import '../../../widgets/app_toast.dart';
import '../../clientes/registro_cliente_screen.dart';

/// Modal bottom sheet para asociar un garante a un préstamo existente.
class DialogoAsociarGarante extends StatefulWidget {
  final Prestamo prestamo;

  const DialogoAsociarGarante({super.key, required this.prestamo});

  static Future<bool?> mostrar(BuildContext context, Prestamo prestamo) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => DialogoAsociarGarante(prestamo: prestamo),
    );
  }

  @override
  State<DialogoAsociarGarante> createState() => _DialogoAsociarGaranteState();
}

class _DialogoAsociarGaranteState extends State<DialogoAsociarGarante> {
  final _formKey = GlobalKey<FormState>();
  final _relacionCtrl = TextEditingController();

  Cliente? _garanteSeleccionado;
  List<Cliente> _clientesDisponibles = [];
  bool _cargando = true;
  bool _guardando = false;

  @override
  void initState() {
    super.initState();
    _cargarClientes();
  }

  @override
  void dispose() {
    _relacionCtrl.dispose();
    super.dispose();
  }

  Future<void> _cargarClientes() async {
    try {
      final todos = await ServiceLocator.clienteRepo.obtenerTodos();
      // Excluir al cliente deudor actual
      final filtrados = todos.where((c) => c.id != widget.prestamo.clienteId).toList();
      if (mounted) {
        setState(() {
          _clientesDisponibles = filtrados;
          _cargando = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _abrirSelectorGarante() async {
    final seleccionado = await showModalBottomSheet<Cliente>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => ModalBuscarGarante(
        clientes: _clientesDisponibles,
        garanteActual: _garanteSeleccionado,
      ),
    );

    if (seleccionado != null && mounted) {
      setState(() => _garanteSeleccionado = seleccionado);
    }
  }

  Future<void> _abrirRegistroNuevoCliente() async {
    final nuevoCliente = await Navigator.push<Cliente>(
      context,
      MaterialPageRoute<Cliente>(builder: (_) => const RegistroClienteScreen()),
    );
    if (nuevoCliente != null) {
      await _cargarClientes();
      final recienCreado = _clientesDisponibles.firstWhere(
        (c) => c.id == nuevoCliente.id,
        orElse: () => nuevoCliente,
      );
      if (mounted) {
        setState(() => _garanteSeleccionado = recienCreado);
      }
    }
  }

  Future<void> _guardarGarante() async {
    if (_garanteSeleccionado == null) return;

    setState(() => _guardando = true);
    try {
      await ServiceLocator.asociarGarante.execute(
        prestamoId: widget.prestamo.id!,
        garanteClienteId: _garanteSeleccionado!.id!,
        relacion: _relacionCtrl.text.trim().isNotEmpty ? _relacionCtrl.text.trim() : null,
      );

      if (mounted) {
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _guardando = false);
        AppToast.mostrarError(
          context: context,
          titulo: 'Error al Asociar Garante',
          mensaje: e.toString(),
        );
      }
    }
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
  }) {
    return InputDecoration(
      counterText: '',
      hintText: hintText,
      hintStyle: TextStyle(
        color: AppColors.textMuted.withValues(alpha: 0.65),
        fontSize: 14,
      ),
      prefixIcon: Icon(prefixIcon, size: 20, color: AppColors.textSecondary),
      filled: true,
      fillColor: AppColors.surfaceSubtle,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
      ),
    );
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
                      Icons.shield_outlined,
                      size: 20,
                      color: Color(0xFFD97706),
                    ),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Asociar Garante / Aval',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primaryDark,
                          ),
                        ),
                        Text(
                          'Vinculá un garante que respalde este préstamo',
                          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 20),

              if (_cargando)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(24),
                    child: CircularProgressIndicator(),
                  ),
                )
              else ...[
                // Etiqueta y botón de nuevo garante
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _buildLabel('Garante'),
                    TextButton.icon(
                      style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                      onPressed: _abrirRegistroNuevoCliente,
                      icon: const Icon(Icons.person_add_alt_1, size: 15),
                      label: const Text(
                        'Nuevo Garante',
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                      ),
                    ),
                  ],
                ),

                // Tarjeta interactiva para seleccionar garante
                InkWell(
                  onTap: _abrirSelectorGarante,
                  borderRadius: BorderRadius.circular(12),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    decoration: BoxDecoration(
                      color: _garanteSeleccionado != null
                          ? AppColors.surfaceSubtle
                          : Colors.white,
                      borderRadius: BorderRadius.circular(12),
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
                                : Icons.person_search_outlined,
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
                                        fontSize: 14.5,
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
                                      'Seleccionar garante',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: AppColors.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      'Tocá para buscar en tu lista de clientes...',
                                      style: TextStyle(
                                        color: AppColors.textMuted,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                        ),
                        const Icon(
                          Icons.keyboard_arrow_right_rounded,
                          color: AppColors.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),

                // Campo Relación / Parentesco (visible una vez seleccionado el garante)
                if (_garanteSeleccionado != null) ...[
                  const SizedBox(height: 14),
                  _buildLabel('Relación o Parentesco (Opcional)'),
                  TextFormField(
                    controller: _relacionCtrl,
                    maxLength: 50,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: _buildInputDecoration(
                      hintText: 'Ej. Hermano, Amigo, Vecino, Compañero de trabajo',
                      prefixIcon: Icons.people_outline,
                    ),
                  ),
                ],

                const SizedBox(height: 20),

                // Botón Confirmar: Deshabilitado si no hay garante seleccionado
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: (_guardando || _garanteSeleccionado == null) ? null : _guardarGarante,
                  icon: _guardando
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.check_circle_outline, size: 20),
                  label: Text(
                    _guardando ? 'Guardando...' : 'Confirmar Garante',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancelar'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Modal de búsqueda y selección con scroll para clientes garantes.
class ModalBuscarGarante extends StatefulWidget {
  final List<Cliente> clientes;
  final Cliente? garanteActual;

  const ModalBuscarGarante({
    super.key,
    required this.clientes,
    required this.garanteActual,
  });

  @override
  State<ModalBuscarGarante> createState() => _ModalBuscarGaranteState();
}

class _ModalBuscarGaranteState extends State<ModalBuscarGarante> {
  final _searchCtrl = TextEditingController();
  String _filtro = '';
  bool _buscando = false;
  Timer? _debounceTimer;

  @override
  void dispose() {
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
                  Icons.shield_outlined,
                  size: 20,
                  color: Color(0xFFD97706),
                ),
              ),
              const SizedBox(width: 12),
              const Text(
                'Seleccionar Garante',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  color: AppColors.primaryDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _searchCtrl,
            onChanged: _onSearchChanged,
            autofocus: true,
            decoration: InputDecoration(
              hintText: 'Buscar garante por nombre, alias o teléfono...',
              hintStyle: TextStyle(
                color: AppColors.textMuted.withValues(alpha: 0.65),
                fontSize: 13.5,
              ),
              prefixIcon: const Icon(Icons.search, size: 20, color: AppColors.primary),
              suffixIcon: _searchCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 18, color: AppColors.textSecondary),
                      onPressed: () {
                        _searchCtrl.clear();
                        _onSearchChanged('');
                      },
                    )
                  : null,
              filled: true,
              fillColor: AppColors.surfaceSubtle,
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: AppColors.border),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: AppColors.border),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: const BorderSide(color: AppColors.primary, width: 1.8),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _buscando
                ? const Center(
                    child: CircularProgressIndicator(color: AppColors.primary, strokeWidth: 2),
                  )
                : filtrados.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.person_search_outlined, size: 48, color: Colors.grey.shade300),
                            const SizedBox(height: 12),
                            const Text(
                              'No se encontraron clientes',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Verificá el texto ingresado o registrá un nuevo garante.',
                              style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                            ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        itemCount: filtrados.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (ctx, i) {
                          final c = filtrados[i];
                          final esSeleccionado = c.id == widget.garanteActual?.id;

                          return InkWell(
                            onTap: () => Navigator.pop(context, c),
                            borderRadius: BorderRadius.circular(12),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                              decoration: BoxDecoration(
                                color: esSeleccionado
                                    ? AppColors.primary.withValues(alpha: 0.06)
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: esSeleccionado ? AppColors.primary : AppColors.divider,
                                  width: esSeleccionado ? 1.5 : 1.0,
                                ),
                              ),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    radius: 20,
                                    backgroundColor: esSeleccionado
                                        ? AppColors.primary
                                        : AppColors.primary.withValues(alpha: 0.1),
                                    child: Text(
                                      c.nombre[0].toUpperCase(),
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
                                    const Icon(Icons.check_circle, color: AppColors.primary),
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

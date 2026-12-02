import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/di/service_locator.dart';
import '../../../core/services/excel_cliente_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../widgets/app_toast.dart';

class ImportarDesdeAppScreen extends StatefulWidget {
  const ImportarDesdeAppScreen({super.key});

  @override
  State<ImportarDesdeAppScreen> createState() => _ImportarDesdeAppScreenState();
}

class _ImportarDesdeAppScreenState extends State<ImportarDesdeAppScreen> {
  final List<ClienteImportadoFila> _filas = [];
  Set<String> _clientesExistentesClaves = {};
  ResultadoAnalisisImportacion? _analisis;
  bool _guardando = false;
  bool _cargandoInicial = true;
  int _contadorFilas = 0;

  @override
  void initState() {
    super.initState();
    _cargarClientesExistentes();
  }

  Future<void> _cargarClientesExistentes() async {
    try {
      final clientes = await ServiceLocator.clienteRepo.obtenerTodos();
      if (mounted) {
        setState(() {
          _clientesExistentesClaves = clientes
              .map(
                (c) => ExcelClienteService.generarClaveCliente(
                  nombre: c.nombre,
                  telefono: c.telefonoPrincipal,
                ),
              )
              .toSet();
          _cargandoInicial = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _cargandoInicial = false;
        });
      }
    }
  }

  void _reevaluarFilas() {
    final nuevoAnalisis = ExcelClienteService.reevaluarFilas(
      nombreArchivo: 'Carga en Lote',
      filas: _filas,
      clientesExistentesClaves: _clientesExistentesClaves,
    );

    setState(() {
      _analisis = nuevoAnalisis;
      _filas.clear();
      _filas.addAll([
        ...nuevoAnalisis.filasValidas,
        ...nuevoAnalisis.filasDuplicadas,
        ...nuevoAnalisis.filasConError,
      ]..sort((a, b) => a.numeroFila.compareTo(b.numeroFila)));
    });
  }

  Future<void> _eliminarFila(ClienteImportadoFila fila) async {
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

    _filas.removeWhere((f) => f.numeroFila == fila.numeroFila);
    _reevaluarFilas();

    AppToast.mostrarInfo(
      titulo: 'Cliente descartado',
      mensaje: 'Se quitó el cliente de la lista.',
    );
  }

  Future<void> _abrirModalCliente({ClienteImportadoFila? filaExistente}) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (modalCtx) {
        return _ModalClienteSheet(
          filaExistente: filaExistente,
          onGuardar: (filaResultado) {
            if (filaExistente != null) {
              final idx = _filas.indexWhere((f) => f.numeroFila == filaExistente.numeroFila);
              if (idx != -1) {
                _filas[idx] = filaResultado.copyWith(numeroFila: filaExistente.numeroFila);
              }
            } else {
              _contadorFilas++;
              _filas.add(filaResultado.copyWith(numeroFila: _contadorFilas));
            }
            _reevaluarFilas();

            if (filaExistente != null) {
              AppToast.mostrarExito(
                titulo: 'Cliente actualizado',
                mensaje: 'Se guardaron los cambios del cliente.',
              );
            }
          },
        );
      },
    );
  }

  Future<void> _guardarLote() async {
    if (_analisis == null || _analisis!.filasValidas.isEmpty) {
      AppToast.mostrarError(
        titulo: 'Sin clientes válidos',
        mensaje: 'No hay clientes válidos para registrar.',
      );
      return;
    }

    final int validosCount = _analisis!.filasValidas.length;
    final int omitidosCount = _analisis!.filasDuplicadas.length + _analisis!.filasConError.length;

    String mensajeConfirmacion = 'Se registrarán $validosCount clientes nuevos en tu base de datos.';
    if (omitidosCount > 0) {
      mensajeConfirmacion += ' ($omitidosCount registros con error u omitidos no se guardarán).';
    }

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Confirmar importación', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
        content: Text(mensajeConfirmacion, style: const TextStyle(fontSize: 14, color: AppColors.textSecondary)),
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
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                  child: Text(
                    'Importar $validosCount ${validosCount == 1 ? 'cliente' : 'clientes'}',
                    style: const TextStyle(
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
          mensaje: '¡Éxito! Se registraron ${resultado.totalImportados} clientes correctamente.',
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _guardando = false);
        AppToast.mostrarError(
          titulo: 'Error al importar',
          mensaje: e.toString(),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_cargandoInicial) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(color: AppColors.primary),
        ),
      );
    }

    final int totalFilas = _filas.length;
    final int validos = _analisis?.filasValidas.length ?? 0;
    final int duplicados = _analisis?.filasDuplicadas.length ?? 0;
    final int errores = _analisis?.filasConError.length ?? 0;

    return Scaffold(
      backgroundColor: AppColors.background,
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
          style: TextStyle(fontWeight: FontWeight.bold, color: Colors.white),
        ),
        centerTitle: true,
      ),
      body: Stack(
        children: [
          if (_filas.isEmpty)
            _buildEmptyState()
          else
            ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
              children: [
                // Resumen superior en tarjeta
                _buildCardResumen(
                  total: totalFilas,
                  validos: validos,
                  duplicados: duplicados,
                  errores: errores,
                ),
                const SizedBox(height: 14),

                // Lista de clientes añadidos
                Container(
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
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  child: ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _filas.length,
                    separatorBuilder: (_, _) => const Divider(height: 1, color: AppColors.divider),
                    itemBuilder: (ctx, i) {
                      final fila = _filas[i];
                      return _buildFilaItem(fila);
                    },
                  ),
                ),
              ],
            ),

          // Botones inferiores fijos
          if (_filas.isNotEmpty)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: _buildBarraInferior(validos),
            ),
        ],
      ),
    );
  }

  /// Empty state idéntico en estilo, icono y colores al de ListaClientesScreen
  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                color: AppColors.surfaceSubtle,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.people_alt_rounded,
                color: AppColors.textMuted,
                size: 48,
              ),
            ),
            const SizedBox(height: 18),
            const Text(
              'No tenés clientes en la lista',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: AppColors.primaryDark,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Añadí clientes para comenzar a registrarlos en lote.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13.5,
                color: AppColors.textSecondary,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 24),
            Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primary.withValues(alpha: 0.35),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Material(
                color: AppColors.primary,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  onTap: () => _abrirModalCliente(),
                  borderRadius: BorderRadius.circular(14),
                  hoverColor: Colors.transparent,
                  focusColor: Colors.transparent,
                  splashColor: Colors.white24,
                  highlightColor: Colors.white12,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 24, vertical: 13),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.person_add_alt_1_rounded, size: 20, color: Colors.white),
                        SizedBox(width: 8),
                        Text(
                          'Añadir Primer Cliente',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCardResumen({
    required int total,
    required int validos,
    required int duplicados,
    required int errores,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _buildPildoraResumen('Total', '$total', AppColors.primaryDark),
          Container(width: 1, height: 28, color: AppColors.divider),
          _buildPildoraResumen('Válidos', '$validos', AppColors.primary),
          if (duplicados > 0) ...[
            Container(width: 1, height: 28, color: AppColors.divider),
            _buildPildoraResumen('Duplicados', '$duplicados', const Color(0xFFB78103)),
          ],
          if (errores > 0) ...[
            Container(width: 1, height: 28, color: AppColors.divider),
            _buildPildoraResumen('Errores', '$errores', AppColors.mora),
          ],
        ],
      ),
    );
  }

  Widget _buildPildoraResumen(String label, String valor, Color color) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          valor,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.bold,
            color: color,
          ),
        ),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11,
            color: AppColors.textSecondary,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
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
                // Fila y Nombre
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '#${fila.numeroFila}: ',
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

                // Alias si está presente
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

                // Teléfono y CI con Wrap fluido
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

                // Dirección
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
                // Estado o Lista de Errores como viñetas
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
                    fila.esDuplicado ? 'Ya existe en el sistema (omitido)' : 'Listo para registrar',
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
                onTap: () => _abrirModalCliente(filaExistente: fila),
              ),
              const SizedBox(width: 6),
              _buildBotonAccionFila(
                icon: Icons.delete_outline_rounded,
                color: AppColors.mora,
                backgroundColor: AppColors.moraLight,
                onTap: () => _eliminarFila(fila),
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
    return SizedBox(
      width: 32,
      height: 32,
      child: Material(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Icon(icon, size: 16, color: color),
        ),
      ),
    );
  }

  Widget _buildBarraInferior(int validos) {
    final bool habilitado = validos > 0 && !_guardando;
    final String etiquetaCliente = validos == 1 ? '1 cliente' : '$validos clientes';

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            AppColors.background.withValues(alpha: 0.0),
            AppColors.background.withValues(alpha: 0.85),
            AppColors.background,
          ],
          stops: const [0.0, 0.4, 1.0],
        ),
      ),
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 0),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Row(
            children: [
              // Botón secundario: Añadir (con el mismo estilo visual que el botón Cancelar de los modales)
              Expanded(
                child: SizedBox(
                  height: 50,
                  child: Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppColors.border),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.03),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                    child: Material(
                      color: Colors.transparent,
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        onTap: _guardando ? null : () => _abrirModalCliente(),
                        borderRadius: BorderRadius.circular(14),
                        hoverColor: Colors.transparent,
                        focusColor: Colors.transparent,
                        splashColor: AppColors.textSecondary.withValues(alpha: 0.1),
                        highlightColor: AppColors.textSecondary.withValues(alpha: 0.05),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(horizontal: 8),
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.add_rounded, size: 20, color: AppColors.textSecondary),
                                  SizedBox(width: 6),
                                  Text(
                                    'Añadir',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: AppColors.textSecondary,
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
              ),
              const SizedBox(width: 12),
              // Botón primario: Guardar X clientes
              Expanded(
                child: SizedBox(
                  height: 50,
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: habilitado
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
                      color: habilitado ? AppColors.primary : const Color(0xFF859F91),
                      borderRadius: BorderRadius.circular(14),
                      child: InkWell(
                        onTap: habilitado ? _guardarLote : null,
                        borderRadius: BorderRadius.circular(14),
                        hoverColor: Colors.transparent,
                        focusColor: Colors.transparent,
                        splashColor: Colors.white24,
                        highlightColor: Colors.white12,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10),
                          child: Center(
                            child: _guardando
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                  )
                                : FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      habilitado
                                          ? (validos > 999 ? 'Guardar ($validos)' : 'Guardar $etiquetaCliente')
                                          : 'Sin válidos',
                                      maxLines: 1,
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Panel deslizante independiente para evitar el error de ciclo de vida _dependents.isEmpty
/// y unificar al 100% el diseño visual con el modal de importar_clientes_screen.dart
class _ModalClienteSheet extends StatefulWidget {
  final ClienteImportadoFila? filaExistente;
  final void Function(ClienteImportadoFila fila) onGuardar;

  const _ModalClienteSheet({
    this.filaExistente,
    required this.onGuardar,
  });

  @override
  State<_ModalClienteSheet> createState() => _ModalClienteSheetState();
}

class _ModalClienteSheetState extends State<_ModalClienteSheet> {
  late final TextEditingController _nombreCtrl;
  late final TextEditingController _apellidoCtrl;
  late final TextEditingController _aliasCtrl;
  late final TextEditingController _ciCtrl;
  late final TextEditingController _telCtrl;
  late final TextEditingController _dirCtrl;

  bool get _esEdicion => widget.filaExistente != null;

  @override
  void initState() {
    super.initState();
    _nombreCtrl = TextEditingController(text: widget.filaExistente?.nombre ?? '');
    _apellidoCtrl = TextEditingController(text: widget.filaExistente?.apellido ?? '');
    _aliasCtrl = TextEditingController(text: widget.filaExistente?.alias ?? '');
    _ciCtrl = TextEditingController(text: widget.filaExistente?.ci ?? '');
    _telCtrl = TextEditingController(text: widget.filaExistente?.telefonoPrincipal ?? '');
    _dirCtrl = TextEditingController(text: widget.filaExistente?.direccion ?? '');
  }

  @override
  void dispose() {
    _nombreCtrl.dispose();
    _apellidoCtrl.dispose();
    _aliasCtrl.dispose();
    _ciCtrl.dispose();
    _telCtrl.dispose();
    _dirCtrl.dispose();
    super.dispose();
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

  @override
  Widget build(BuildContext context) {
    final nombreTexto = _nombreCtrl.text.trim();
    final apellidoTexto = _apellidoCtrl.text.trim();
    final aliasTexto = _aliasCtrl.text.trim();
    final ciTexto = _ciCtrl.text.trim();
    final telTexto = _telCtrl.text.trim();
    final dirTexto = _dirCtrl.text.trim();

    final String? origApellido = widget.filaExistente?.apellido?.trim();
    final String? origAlias = widget.filaExistente?.alias?.trim();
    final String? origCi = widget.filaExistente?.ci?.trim();
    final String? origDir = widget.filaExistente?.direccion?.trim();

    final bool hayCambios = !_esEdicion ||
        (nombreTexto != (widget.filaExistente?.nombre.trim() ?? '')) ||
        (apellidoTexto != (origApellido ?? '')) ||
        (aliasTexto != (origAlias ?? '')) ||
        (ciTexto != (origCi ?? '')) ||
        (telTexto != (widget.filaExistente?.telefonoPrincipal.trim() ?? '')) ||
        (dirTexto != (origDir ?? ''));

    final bool nombreValido = nombreTexto.isNotEmpty && nombreTexto.length <= 50;
    final telPattern = RegExp(r'^[0-9]{7,15}$');
    final bool telValido = telTexto.isNotEmpty && telPattern.hasMatch(telTexto);
    final bool apellidoValido = apellidoTexto.length <= 50;
    final bool aliasValido = aliasTexto.length <= 40;
    final bool ciValido = ciTexto.length <= 14;
    final bool dirValido = dirTexto.length <= 120;

    final bool formularioValido =
        nombreValido && telValido && apellidoValido && aliasValido && ciValido && dirValido;

    final bool puedeGuardar = hayCambios && formularioValido;

    final mq = MediaQuery.of(context);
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

              // Header unificado según Image 2 (SIN "X")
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
                          _esEdicion
                              ? 'Editar Cliente (Fila ${widget.filaExistente!.numeroFila})'
                              : 'Añadir Cliente',
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16.5,
                            color: AppColors.primaryDark,
                          ),
                        ),
                        Text(
                          _esEdicion
                              ? 'Corregí datos para habilitar su importación'
                              : 'Ingresá datos para habilitar su importación',
                          style: const TextStyle(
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
                controller: _nombreCtrl,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                maxLength: 50,
                onChanged: (_) => setState(() {}),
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
                controller: _apellidoCtrl,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                maxLength: 50,
                onChanged: (_) => setState(() {}),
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
                          controller: _aliasCtrl,
                          textCapitalization: TextCapitalization.words,
                          textInputAction: TextInputAction.next,
                          maxLength: 40,
                          onChanged: (_) => setState(() {}),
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
                          controller: _ciCtrl,
                          textCapitalization: TextCapitalization.characters,
                          textInputAction: TextInputAction.next,
                          maxLength: 14,
                          onChanged: (_) => setState(() {}),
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
                controller: _telCtrl,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                maxLength: 15,
                onChanged: (_) => setState(() {}),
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
                controller: _dirCtrl,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                maxLength: 120,
                maxLines: 2,
                onChanged: (_) => setState(() {}),
                decoration: _buildModalInputDecoration(
                  hintText: 'Ej: Av. Cristo Redentor #450, entre 3er y 4to anillo',
                  prefixIcon: Icons.location_on_outlined,
                ),
              ),
              const SizedBox(height: 20),

              // Botones de acción: Cancelar y Guardar Cambios / Añadir Cliente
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
                          onTap: () => Navigator.pop(context),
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
                                  final filaResultado = ClienteImportadoFila(
                                    numeroFila: widget.filaExistente?.numeroFila ?? 0,
                                    nombre: nombreTexto,
                                    apellido: apellidoTexto.isNotEmpty ? apellidoTexto : null,
                                    alias: aliasTexto.isNotEmpty ? aliasTexto : null,
                                    ci: ciTexto.isNotEmpty ? ciTexto : null,
                                    telefonoPrincipal: telTexto,
                                    direccion: dirTexto.isNotEmpty ? dirTexto : null,
                                    errores: const [],
                                    esValido: true,
                                    esDuplicado: false,
                                  );
                                  widget.onGuardar(filaResultado);
                                  Navigator.pop(context);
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
                                Text(
                                  _esEdicion ? 'Guardar Cambios' : 'Añadir Cliente',
                                  style: const TextStyle(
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
    );
  }
}

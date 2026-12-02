import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/di/service_locator.dart';
import '../../../core/domain/money.dart';
import '../../../core/services/compartir_ficha_service.dart';
import '../../../core/services/pdf_documentos_service.dart';
import '../../../core/services/pdf_recibo_service.dart';
import '../../../core/theme/app_colors.dart';
import '../../../domain/models/cliente.dart';
import '../../../domain/models/ficha_cobro.dart';
import '../../../domain/models/movimiento_financiero.dart';
import '../../../domain/models/periodo_tasa.dart';
import '../../../domain/models/prestamo.dart';
import '../../../domain/models/tipo_movimiento.dart';
import '../../../domain/models/tramo_interes.dart';
import '../../../domain/models/garante.dart';
import '../../../domain/models/garantia_fisica.dart';
import '../../../domain/services/calculador_fechas_corte.dart';
import '../../widgets/app_toast.dart';
import '../cobro/cobro_screen.dart';
import 'widgets/dialogo_ajustar_balance.dart';
import 'widgets/dialogo_asociar_garante.dart';
import 'widgets/dialogo_gestionar_garantia_fisica.dart';
import 'widgets/dialogo_registrar_cobro.dart';
import 'widgets/dialogo_renegociar_prestamo.dart';

enum FiltroMovimiento {
  todos,
  pagos,
  intereses,
  desembolsos,
  otros,
}

class DetallePrestamoScreen extends StatefulWidget {
  final int prestamoId;

  const DetallePrestamoScreen({super.key, required this.prestamoId});

  @override
  State<DetallePrestamoScreen> createState() => _DetallePrestamoScreenState();
}

class _DetallePrestamoScreenState extends State<DetallePrestamoScreen> with SingleTickerProviderStateMixin {
  Prestamo? _prestamo;
  List<MovimientoFinanciero> _movimientos = [];
  List<FichaCobro> _fichas = [];
  List<GaranteConCliente> _garantes = [];
  List<GarantiaFisica> _garantiasFisicas = [];
  bool _cargando = true;

  // Control de ordenación y filtrado de movimientos
  bool _ordenDescendente = true;
  FiltroMovimiento _filtroMovimientoSeleccionado = FiltroMovimiento.todos;
  bool _mostrarDetallesContrato = false;

  int get _conteoTodos => _movimientos.length;
  int get _conteoPagos => _movimientos.where((m) => m.tipo == TipoMovimiento.pago).length;
  int get _conteoIntereses => _movimientos.where((m) =>
      m.tipo == TipoMovimiento.interesGenerado ||
      m.tipo == TipoMovimiento.capitalizacion).length;
  int get _conteoDesembolsos => _movimientos.where((m) => m.tipo == TipoMovimiento.desembolso).length;
  int get _conteoOtros => _movimientos.where((m) =>
      m.tipo != TipoMovimiento.pago &&
      m.tipo != TipoMovimiento.interesGenerado &&
      m.tipo != TipoMovimiento.capitalizacion &&
      m.tipo != TipoMovimiento.desembolso).length;

  List<MovimientoFinanciero> get _movimientosFiltradosYOrdenados {
    final filtrados = _movimientos.where((m) {
      switch (_filtroMovimientoSeleccionado) {
        case FiltroMovimiento.todos:
          return true;
        case FiltroMovimiento.pagos:
          return m.tipo == TipoMovimiento.pago;
        case FiltroMovimiento.intereses:
          return m.tipo == TipoMovimiento.interesGenerado ||
              m.tipo == TipoMovimiento.capitalizacion;
        case FiltroMovimiento.desembolsos:
          return m.tipo == TipoMovimiento.desembolso;
        case FiltroMovimiento.otros:
          return m.tipo != TipoMovimiento.pago &&
              m.tipo != TipoMovimiento.interesGenerado &&
              m.tipo != TipoMovimiento.capitalizacion &&
              m.tipo != TipoMovimiento.desembolso;
      }
    }).toList();

    filtrados.sort((a, b) {
      final comp = _ordenDescendente
          ? b.fecha.compareTo(a.fecha)
          : a.fecha.compareTo(b.fecha);
      if (comp != 0) return comp;
      return _ordenDescendente
          ? (b.id ?? 0).compareTo(a.id ?? 0)
          : (a.id ?? 0).compareTo(b.id ?? 0);
    });

    return filtrados;
  }

  Money? _obtenerMontoAumento(MovimientoFinanciero m) {
    if (m.debe != null) return m.debe;
    final chronoIndex = _movimientos.indexOf(m);
    if (chronoIndex > 0) {
      if (m.tipo == TipoMovimiento.interesGenerado) {
        final prevInt = _movimientos[chronoIndex - 1].saldoInteresResultante;
        final diff = m.saldoInteresResultante - prevInt;
        if (diff.isPositive) return diff;
      } else if (m.tipo == TipoMovimiento.capitalizacion) {
        final prevCap = _movimientos[chronoIndex - 1].saldoCapitalResultante;
        final diff = m.saldoCapitalResultante - prevCap;
        if (diff.isPositive) return diff;
      }
    }
    return null;
  }

  String _formatearFechaCorta(DateTime dt) {
    const meses = ['Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun', 'Jul', 'Ago', 'Sep', 'Oct', 'Nov', 'Dic'];
    final dia = dt.day.toString().padLeft(2, '0');
    final mes = meses[dt.month - 1];
    return '$dia $mes ${dt.year}';
  }

  String _formatearFechaHora(DateTime dt) {
    const meses = ['Ene', 'Feb', 'Mar', 'Abr', 'May', 'Jun', 'Jul', 'Ago', 'Sep', 'Oct', 'Nov', 'Dic'];
    final dia = dt.day.toString().padLeft(2, '0');
    final mes = meses[dt.month - 1];
    final hora = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$dia $mes ${dt.year} • $hora:$min';
  }

  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    _cargarDetalle();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _cargarDetalle() async {
    await ServiceLocator.verificarYDevengarAutomatico.execute();
    final prestamo = await ServiceLocator.prestamoRepo.obtenerPorId(widget.prestamoId);
    final movimientos = await ServiceLocator.prestamoRepo.obtenerMovimientos(widget.prestamoId);
    final fichas = await ServiceLocator.fichaCobroRepo.obtenerPorPrestamo(widget.prestamoId);
    final garantes = await ServiceLocator.garanteRepo.obtenerGarantesPorPrestamo(widget.prestamoId);
    final garantiasFisicas = await ServiceLocator.garantiaFisicaRepo.obtenerPorPrestamo(widget.prestamoId);

    if (mounted) {
      setState(() {
        _prestamo = prestamo;
        _movimientos = movimientos;
        _fichas = fichas;
        _garantes = garantes;
        _garantiasFisicas = garantiasFisicas;
        _cargando = false;
      });
    }
  }

  DateTime _obtenerUltimaFechaCorte() {
    final cortes = _movimientos
        .where((m) =>
            m.tipo == TipoMovimiento.interesGenerado ||
            m.tipo == TipoMovimiento.reestructuracion)
        .toList();
    if (cortes.isNotEmpty) {
      cortes.sort((a, b) => b.fecha.compareTo(a.fecha));
      return DateTime.fromMillisecondsSinceEpoch(cortes.first.fecha);
    }
    return DateTime.fromMillisecondsSinceEpoch(_prestamo!.fechaInicio);
  }

  bool get _puedeCortarAHoy {
    if (_prestamo == null || !_prestamo!.isActivo || _prestamo!.isLiquidado) return false;
    if (!_prestamo!.prorratearInteres || _prestamo!.tasa.periodo == PeriodoTasa.diario) return false;
    if (!_prestamo!.saldoActual.saldoCapital.isPositive) return false;
    final ultimaFecha = _obtenerUltimaFechaCorte();
    final ultimaFechaDia = DateTime(ultimaFecha.year, ultimaFecha.month, ultimaFecha.day);
    final hoy = DateTime.now();
    final hoyDia = DateTime(hoy.year, hoy.month, hoy.day);
    return hoyDia.isAfter(ultimaFechaDia);
  }

  Future<void> _mostrarDialogoRenegociar() async {
    if (_prestamo == null || _prestamo!.isLiquidado) return;

    final renegociado = await DialogoRenegociarPrestamo.mostrar(context, _prestamo!);

    if (renegociado == true && mounted) {
      await _cargarDetalle();
      if (mounted) {
        AppToast.mostrarExito(
          titulo: 'Préstamo Renegociado',
          mensaje: 'Condiciones actualizadas con éxito.',
        );
      }
    }
  }

  Future<void> _mostrarDialogoCortarAHoy() async {
    if (_prestamo == null) return;

    try {
      final preview = await ServiceLocator.cortarInteresAHoy.previsualizar(
        prestamoId: widget.prestamoId,
      );

      if (!mounted) return;

      String formatFecha(DateTime dt) =>
          '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';

      final confirmado = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Row(
            children: const [
              Icon(Icons.content_cut, color: AppColors.primary, size: 24),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Cortar Interés a Hoy',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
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
                  'Se realizará un corte ad-hoc prorrateado exacto por los días transcurridos hasta hoy.',
                  style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 14),

                // Resumen del Devengamiento
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.divider),
                  ),
                  child: Column(
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Último corte:', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                          Text(formatFecha(preview.fechaUltimoCorte), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Días transcurridos:', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                          Text(
                            '${preview.diasTranscurridos} de ${preview.diasTotalesPeriodo} días',
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.primary),
                          ),
                        ],
                      ),
                      const Divider(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('Interés prorrateado a generar:', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
                          Text(
                            preview.interesAGenerar.formatBs(),
                            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.mora),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                // Sección Especial si es Interés Compuesto (Capitalización)
                if (preview.esInteresCompuesto) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.advertenciaLight.withValues(alpha: 0.5),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: AppColors.advertencia.withValues(alpha: 0.5)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: const [
                            Icon(Icons.trending_up, size: 18, color: AppColors.advertencia),
                            SizedBox(width: 6),
                            Text(
                              'Capitalización (Interés Compuesto)',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.textPrimary),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        if (preview.montoACapitalizar != null && preview.montoACapitalizar!.isPositive) ...[
                          Text(
                            'El interés vencido acumulado (${preview.montoACapitalizar!.formatBs()}) se sumará al capital del préstamo:',
                            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Capital anterior:', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                              Text(preview.capitalActual.formatBs(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Nuevo capital base:', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                              Text(preview.capitalResultante.formatBs(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.primary)),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Interés resultante:', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                              Text(preview.saldoInteresResultante.formatBs(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.mora)),
                            ],
                          ),
                        ] else ...[
                          const Text(
                            'No hay intereses previos acumulados para capitalizar. El interés generado hoy quedará pendiente para cobro o capitalización en el siguiente ciclo.',
                            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],

                const SizedBox(height: 12),
                // Reenganche al calendario habitual
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.event_repeat, size: 18, color: AppColors.primaryLight),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'El calendario normal se reengancha para el: ${formatFecha(preview.proximoCorteReenganchado)}',
                          style: const TextStyle(fontSize: 12, color: AppColors.textPrimary, fontWeight: FontWeight.w500),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Confirmar Corte', style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );

      if (confirmado == true) {
        if (!mounted) return;
        setState(() => _cargando = true);
        await ServiceLocator.cortarInteresAHoy.execute(prestamoId: widget.prestamoId);
        await _cargarDetalle();
        if (mounted) {
          AppToast.mostrarExito(
            titulo: 'Corte Aplicado',
            mensaje: 'Corte de interés a hoy registrado con éxito.',
          );
        }
      }
    } catch (e) {
      if (mounted) {
        AppToast.mostrarError(
          context: context,
          titulo: 'Error al Cortar Interés',
          mensaje: e.toString(),
        );
      }
    }
  }

  Future<void> _confirmarFicha(FichaCobro ficha) async {
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('¿Confirmar Cobro de Ficha #${ficha.id}?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Al confirmar, se asentará el cobro recibido en el libro mayor con el desglose exacto de la ficha:',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.accentLight.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.accent.withValues(alpha: 0.3)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Total a Asentar:', style: TextStyle(fontWeight: FontWeight.bold)),
                      Text(
                        ficha.totalAPagar.formatBs(),
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.primary),
                      ),
                    ],
                  ),
                  const Divider(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Abono a Capital:', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                      Text(ficha.montoCapital.formatBs(), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Abono a Interés:', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                      Text(ficha.montoInteres.formatBs(), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              '⚠️ Si el deudor pagó un monto diferente, cancelá esta confirmación y anulá la ficha para registrar el monto correcto.',
              style: TextStyle(fontSize: 11, color: AppColors.textMuted),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.primary,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirmar y Asentar'),
          ),
        ],
      ),
    );

    if (confirmado == true) {
      try {
        await ServiceLocator.confirmarFichaCobro.execute(
          fichaId: ficha.id!,
          montoRealCapital: ficha.montoCapital,
          montoRealInteres: ficha.montoInteres,
        );

        if (mounted) {
          AppToast.mostrarExito(
            titulo: 'Ficha Confirmada',
            mensaje: 'Pago de Ficha QR asentado en el libro contable.',
          );
          _cargarDetalle();
        }
      } catch (e) {
        if (mounted) {
          AppToast.mostrarError(
            context: context,
            titulo: 'Error al Confirmar Ficha',
            mensaje: e.toString(),
          );
        }
      }
    }
  }

  Future<void> _anularFicha(FichaCobro ficha) async {
    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Anular Ficha de Cobro?'),
        content: const Text(
          'Esta ficha ya no podrá ser cobrada ni causará asientos contables en el libro.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.mora),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Anular Ficha'),
          ),
        ],
      ),
    );

    if (confirmar == true) {
      await ServiceLocator.anularFichaCobro.execute(ficha.id!);
      if (mounted) {
        AppToast.mostrarInfo(
          context: context,
          titulo: 'Ficha Anulada',
          mensaje: 'Ficha #${ficha.id} anulada correctamente.',
        );
        _cargarDetalle();
      }
    }
  }

  void _compartirWhatsApp(FichaCobro ficha) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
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
              decoration: BoxDecoration(color: AppColors.divider, borderRadius: BorderRadius.circular(2)),
            ),
            const SizedBox(height: 16),
            const Text(
              'Código QR de la Ficha',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
            ),
            const SizedBox(height: 6),
            Text(
              'Total a transferir: ${ficha.totalAPagar.formatBs()}',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.primary),
            ),
            const SizedBox(height: 16),
            Container(
              width: 180,
              height: 180,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.primaryLight, width: 2),
              ),
              child: Center(
                child: (ficha.qrData != null && ficha.qrData!.length > 50)
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: Image.memory(
                          base64Decode(ficha.qrData!),
                          width: 176,
                          height: 176,
                          fit: BoxFit.contain,
                        ),
                      )
                    : const Icon(Icons.qr_code_2, size: 120, color: AppColors.primaryDark),
              ),
            ),
            const SizedBox(height: 20),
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
              },
              icon: const Icon(Icons.share_rounded, size: 20),
              label: const Text('Compartir Ficha (WhatsApp y más)', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primary,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () async {
                Navigator.pop(ctx);
                _exportarPdfFicha(ficha);
              },
              icon: const Icon(Icons.picture_as_pdf_outlined, size: 20),
              label: const Text('Descargar / Compartir Ficha en PDF', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _exportarPdfFicha(FichaCobro ficha) async {
    try {
      final perfil = await ServiceLocator.perfilRepo.obtenerPerfil();
      final cliente = _prestamo != null
          ? await ServiceLocator.clienteRepo.obtenerPorId(_prestamo!.clienteId)
          : null;
      final bytes = await PdfReciboService.generarFichaCobroPdf(
        ficha: ficha,
        nombreCliente: cliente?.nombreCompleto,
        perfil: perfil,
      );
      await PdfReciboService.compartirPdf(
        bytes: bytes,
        nombreArchivo: 'ficha_cobro_${ficha.id}.pdf',
      );
    } catch (e) {
      if (mounted) {
        AppToast.mostrarError(
          context: context,
          titulo: 'Error al Generar PDF',
          mensaje: e.toString(),
        );
      }
    }
  }

  Future<void> _mostrarDialogoDesembolsoAdicional() async {
    if (_prestamo == null || _prestamo!.isLiquidado) return;

    final formKey = GlobalKey<FormState>();
    final montoCtrl = TextEditingController();
    final notaCtrl = TextEditingController();

    final now = DateTime.now();
    final hoy = DateTime(now.year, now.month, now.day);
    DateTime fechaSeleccionada = hoy;
    int mesSeleccionado = hoy.month;
    int anioSeleccionado = hoy.year;

    // Reglas de fecha:
    // 1. No antes de fechaInicio del préstamo
    // 2. No más de 7 días atrás
    // 3. No posterior a hoy
    final fechaInicioPrestamo = DateTime.fromMillisecondsSinceEpoch(_prestamo!.fechaInicio);
    final fechaBasePrestamo = DateTime(fechaInicioPrestamo.year, fechaInicioPrestamo.month, fechaInicioPrestamo.day);

    final limite7DiasAtras = hoy.subtract(const Duration(days: 7));
    final limiteInferior = fechaBasePrestamo.isAfter(limite7DiasAtras)
        ? fechaBasePrestamo
        : limite7DiasAtras;

    final confirmado = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setModalState) {
          final montoNum = double.tryParse(montoCtrl.text.trim()) ?? 0.0;
          final capitalActual = _prestamo!.saldoActual.saldoCapital;
          final nuevoCapital = capitalActual + Money.fromBs(montoNum);

          final anio = anioSeleccionado;
          final mes = mesSeleccionado;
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

          final esHoy = fechaSeleccionada.year == hoy.year &&
              fechaSeleccionada.month == hoy.month &&
              fechaSeleccionada.day == hoy.day;
          final diasAtras = hoy.difference(DateTime(fechaSeleccionada.year, fechaSeleccionada.month, fechaSeleccionada.day)).inDays;

          return Container(
            padding: EdgeInsets.only(
              top: 20,
              left: 20,
              right: 20,
              bottom: MediaQuery.of(context).viewInsets.bottom + 20,
            ),
            decoration: const BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
            ),
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: AppColors.primaryLight.withValues(alpha: 0.15),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.add_circle_outline_rounded,
                            size: 20,
                            color: AppColors.primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Desembolso Adicional',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.primaryDark,
                                ),
                              ),
                              Text(
                                'Se sumará al capital del préstamo actual',
                                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Campo de Monto
                    _buildLabel('Monto a Desembolsar (Bs.)'),
                    TextFormField(
                      controller: montoCtrl,
                      autofocus: true,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                      ],
                      decoration: _buildInputDecoration(
                        hintText: 'Ej. 1000',
                        prefixIcon: Icons.attach_money_rounded,
                        prefixText: montoCtrl.text.isNotEmpty ? 'Bs  ' : null,
                        esRequerido: true,
                      ),
                      onChanged: (_) => setModalState(() {}),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) return 'Ingresá el monto a desembolsar';
                        final numVal = double.tryParse(val.trim());
                        if (numVal == null || numVal <= 0) return 'El monto debe ser mayor a 0';
                        return null;
                      },
                    ),
                    const SizedBox(height: 14),

                    // Selector de Fecha Integrado con Calendario
                    _buildLabel('Fecha de Entrega'),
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
                                                    if (mesSeleccionado == 1) {
                                                      mesSeleccionado = 12;
                                                      anioSeleccionado--;
                                                    } else {
                                                      mesSeleccionado--;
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
                                                    if (mesSeleccionado == 12) {
                                                      mesSeleccionado = 1;
                                                      anioSeleccionado++;
                                                    } else {
                                                      mesSeleccionado++;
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
                                  final esSeleccionado = diaNumero == fechaSeleccionada.day &&
                                      mes == fechaSeleccionada.month &&
                                      anio == fechaSeleccionada.year;

                                  return InkWell(
                                    onTap: esHabilitado
                                        ? () {
                                            setModalState(() {
                                              fechaSeleccionada = DateTime(
                                                fechaDia.year,
                                                fechaDia.month,
                                                fechaDia.day,
                                                DateTime.now().hour,
                                                DateTime.now().minute,
                                              );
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
                                  ? 'Entregado hoy'
                                  : 'Entregado el ${_formatearFechaCorta(fechaSeleccionada)} (hace $diasAtras ${diasAtras == 1 ? 'día' : 'días'})',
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

                    // Nota opcional
                    _buildLabel('Nota o Motivo (Opcional)'),
                    TextFormField(
                      controller: notaCtrl,
                      maxLength: 100,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: _buildInputDecoration(
                        hintText: 'Ej. Mercadería extra, ampliación...',
                        prefixIcon: Icons.edit_note_rounded,
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Resumen de impacto de saldo
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: AppColors.surfaceSubtle,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.divider),
                      ),
                      child: Column(
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Capital actual:', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                              Text(capitalActual.formatBs(), style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: AppColors.textPrimary)),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Aumento:', style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
                              Text(
                                '+ ${Money.fromBs(montoNum).formatBs()}',
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primary),
                              ),
                            ],
                          ),
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 8),
                            child: Divider(height: 1),
                          ),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Nuevo Capital Consolidado:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primaryDark)),
                              Text(
                                nuevoCapital.formatBs(),
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.primaryDark),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.info_outline_rounded,
                                size: 16,
                                color: AppColors.textSecondary,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  _prestamo!.prorratearInteres
                                      ? 'Con prorrateo activo, este monto solo generará intereses por los días restantes hasta el próximo corte.'
                                      : 'Sin prorrateo: en el próximo corte el interés se calculará sobre el total de capital consolidado.',
                                  style: const TextStyle(fontSize: 11, color: AppColors.textSecondary, height: 1.3),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),

                    // Botones de acción centrados / full-width
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: (montoNum > 0)
                          ? () {
                              if (formKey.currentState!.validate()) {
                                Navigator.pop(ctx, true);
                              }
                            }
                          : null,
                      icon: const Icon(Icons.check_circle_outline, size: 20),
                      label: const Text('Confirmar Desembolso', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Cancelar'),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );

    if (confirmado == true && mounted) {
      final montoNum = double.tryParse(montoCtrl.text.trim()) ?? 0.0;
      try {
        await ServiceLocator.desembolsarAdicional.execute(
          prestamoId: _prestamo!.id!,
          monto: Money.fromBs(montoNum),
          fecha: fechaSeleccionada,
          nota: notaCtrl.text.trim().isNotEmpty ? notaCtrl.text.trim() : null,
        );

        await _cargarDetalle();

        if (mounted) {
          AppToast.mostrarExito(
            titulo: 'Desembolso Registrado',
            mensaje: 'Desembolso de Bs. ${montoCtrl.text.trim()} registrado exitosamente.',
          );
        }
      } catch (e) {
        if (mounted) {
          AppToast.mostrarError(
            context: context,
            titulo: 'Error al Desembolsar',
            mensaje: e.toString(),
          );
        }
      }
    }
  }

  Future<void> _mostrarDialogoRegistrarCobro() async {
    if (_prestamo == null || _prestamo!.isLiquidado) return;
    final cobrado = await DialogoRegistrarCobro.mostrar(context, _prestamo!);
    if (cobrado == true) {
      await _cargarDetalle();
    }
  }

  Future<void> _mostrarDialogoAsociarGarante() async {
    if (_prestamo == null || _prestamo!.isLiquidado) return;
    final confirmado = await DialogoAsociarGarante.mostrar(context, _prestamo!);
    if (confirmado == true) {
      if (mounted) {
        AppToast.mostrarExito(
          titulo: 'Garante Asociado',
          mensaje: 'Garante asociado con éxito al préstamo.',
        );
      }
      _cargarDetalle();
    }
  }

  Future<void> _cambiarGarante(GaranteConCliente gActual) async {
    if (_prestamo == null || _prestamo!.isLiquidado) return;

    try {
      final todos = await ServiceLocator.clienteRepo.obtenerTodos();
      final filtrados = todos.where(
        (c) => c.id != _prestamo!.clienteId && c.id != gActual.cliente.id,
      ).toList();

      if (!mounted) return;

      final nuevoGarante = await showModalBottomSheet<Cliente>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (_) => ModalBuscarGarante(
          clientes: filtrados,
          garanteActual: null,
        ),
      );

      if (nuevoGarante == null || !mounted) return;

      await ServiceLocator.desvincularGarante.execute(gActual.garante.id!);
      await ServiceLocator.asociarGarante.execute(
        prestamoId: _prestamo!.id!,
        garanteClienteId: nuevoGarante.id!,
        relacion: gActual.garante.relacion,
      );

      if (mounted) {
        AppToast.mostrarExito(
          titulo: 'Garante Actualizado',
          mensaje: 'Se reemplazó a ${gActual.cliente.nombreCompleto} por ${nuevoGarante.nombreCompleto}.',
        );
        _cargarDetalle();
      }
    } catch (e) {
      if (mounted) {
        AppToast.mostrarError(
          titulo: 'Error al Cambiar Garante',
          mensaje: e.toString(),
        );
        _cargarDetalle();
      }
    }
  }

  Future<void> _confirmarQuitarGarante(GaranteConCliente g) async {
    if (_prestamo == null || _prestamo!.isLiquidado) return;

    final confirmar = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Quitar Garante?'),
        content: Text(
          '¿Estás seguro de que deseás desvincular a ${g.cliente.nombreCompleto} como garante de este préstamo?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.mora,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Quitar Garante'),
          ),
        ],
      ),
    );

    if (confirmar == true && mounted) {
      try {
        await ServiceLocator.desvincularGarante.execute(g.garante.id!);
        if (mounted) {
          AppToast.mostrarExito(
            titulo: 'Garante Desvinculado',
            mensaje: '${g.cliente.nombreCompleto} ya no figura como garante.',
          );
          _cargarDetalle();
        }
      } catch (e) {
        if (mounted) {
          AppToast.mostrarError(
            titulo: 'Error al Desvincular Garante',
            mensaje: e.toString(),
          );
        }
      }
    }
  }

  Future<void> _notificarGaranteWhatsApp(GaranteConCliente g) async {
    final buffer = StringBuffer();
    buffer.writeln('Hola *${g.cliente.nombreVisual}*, te contacto respecto al préstamo de tu respaldado/a en *Pasaki*.');
    if (_prestamo != null) {
      buffer.writeln('• Capital Pendiente: ${_prestamo!.saldoActual.saldoCapital.formatBs()}');
      buffer.writeln('• Interés Pendiente: ${_prestamo!.saldoActual.saldoInteres.formatBs()}');
      buffer.writeln('• TOTAL PENDIENTE: ${_prestamo!.saldoActual.totalDeuda.formatBs()}');
    }
    buffer.writeln('Te escribo porque figurás formalmente como garante de esta operación.');
    await CompartirFichaService.compartirTexto(buffer.toString());
  }

  void _copiarTelefonoGarante(String telefono) {
    Clipboard.setData(ClipboardData(text: telefono));
    AppToast.mostrarInfo(
      context: context,
      titulo: 'Teléfono Copiado',
      mensaje: telefono,
    );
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
    bool esRequerido = false,
  }) {
    final colorFondo = esRequerido ? const Color(0xFFF0FDF5) : AppColors.surfaceSubtle;
    final colorBorde = esRequerido ? AppColors.primary.withValues(alpha: 0.35) : AppColors.border;
    final colorIcono = esRequerido ? AppColors.primary.withValues(alpha: 0.75) : AppColors.textSecondary;
    final borderStyle = BorderSide(color: colorBorde, width: 1.0);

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
      prefixIcon: Icon(prefixIcon, size: 20, color: colorIcono),
      filled: true,
      fillColor: colorFondo,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: borderStyle),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: borderStyle),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AppColors.primary, width: 1.5),
      ),
    );
  }

  Future<void> _mostrarModalRegistrarPrenda() async {
    if (_prestamo == null) return;
    final formDialogKey = GlobalKey<FormState>();

    final descripcionCtrl = TextEditingController();
    final valorCtrl = TextEditingController();
    final notasCtrl = TextEditingController();
    TipoGarantiaFisica tipoSel = TipoGarantiaFisica.tarjetaDebito;
    DateTime fechaRecepcion = DateTime.now();
    int mesRecepcionDeseado = fechaRecepcion.month;
    int anioRecepcionDeseado = fechaRecepcion.year;

    final resultado = await showModalBottomSheet<_NuevaPrendaInput>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (modalCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final esValido = descripcionCtrl.text.trim().isNotEmpty;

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
                          const Text(
                            'Nueva Prenda en Custodia',
                            style: TextStyle(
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
                        autofocus: true,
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
                                        _NuevaPrendaInput(
                                          tipo: tipoSel,
                                          descripcion: desc,
                                          valorEstimado: valor,
                                          notas: notaLimpia.isNotEmpty ? notaLimpia : null,
                                          fechaRecepcion: fechaRecepcion.millisecondsSinceEpoch,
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
                              child: const Text('Agregar Prenda'),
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
      await ServiceLocator.registrarGarantiaFisica.execute(
        prestamoId: _prestamo!.id!,
        tipo: resultado.tipo,
        descripcion: resultado.descripcion,
        valorEstimado: resultado.valorEstimado,
        fechaRecepcion: resultado.fechaRecepcion,
        notas: resultado.notas,
      );

      if (mounted) {
        AppToast.mostrarExito(
          titulo: 'Prenda Registrada',
          mensaje: 'Garantía física registrada con éxito en custodia.',
        );
      }
      _cargarDetalle();
    }
  }

  Future<void> _gestionarGarantiaFisica(GarantiaFisica g) async {
    final resultado = await showDialog<ResultadoGestionGarantia>(
      context: context,
      builder: (_) => DialogoGestionarGarantiaFisica(garantia: g),
    );

    if (resultado == null) return;

    switch (resultado.accion) {
      case AccionGarantia.devolver:
        await ServiceLocator.gestionarGarantiaFisica.devolverGarantia(
          id: g.id!,
          fechaDevolucion: resultado.fecha?.millisecondsSinceEpoch,
          notasEntrega: resultado.notas,
        );
        if (mounted) {
          AppToast.mostrarExito(
            titulo: 'Garantía Devuelta',
            mensaje: 'Prenda marcada como devuelta al cliente.',
          );
        }
        break;
      case AccionGarantia.ejecutar:
        await ServiceLocator.gestionarGarantiaFisica.ejecutarGarantia(
          id: g.id!,
          motivo: resultado.notas,
        );
        if (mounted) {
          AppToast.mostrarInfo(
            context: context,
            titulo: 'Garantía Ejecutada',
            mensaje: 'Prenda marcada como ejecutada por impago.',
          );
        }
        break;
      case AccionGarantia.reactivar:
        await ServiceLocator.gestionarGarantiaFisica.reactivarCustodia(id: g.id!);
        if (mounted) {
          AppToast.mostrarInfo(
            context: context,
            titulo: 'Custodia Reactivada',
            mensaje: 'Prenda reactivada a estado en custodia.',
          );
        }
        break;
      case AccionGarantia.eliminar:
        await ServiceLocator.gestionarGarantiaFisica.eliminarGarantia(g.id!);
        if (mounted) {
          AppToast.mostrarInfo(
            context: context,
            titulo: 'Garantía Eliminada',
            mensaje: 'Garantía física eliminada del registro.',
          );
        }
        break;
    }
    _cargarDetalle();
  }

  Future<void> _mostrarDialogoAjustarBalance() async {
    if (_prestamo == null || _prestamo!.isLiquidado) return;
    final confirmado = await DialogoAjustarBalance.mostrar(context, _prestamo!);
    if (confirmado == true) {
      if (mounted) {
        AppToast.mostrarExito(
          titulo: 'Balance Ajustado',
          mensaje: 'Ajuste de balance registrado con éxito en el libro contable.',
        );
      }
      _cargarDetalle();
    }
  }

  Future<void> _exportarContratoPdf() async {
    if (_prestamo == null) return;
    try {
      final deudor = await ServiceLocator.clienteRepo.obtenerPorId(_prestamo!.clienteId);
      if (deudor == null) return;
      final perfil = await ServiceLocator.perfilRepo.obtenerPerfil();
      final garante = _garantes.isNotEmpty ? _garantes.first : null;

      final pdfBytes = await PdfDocumentosService.generarContratoPrestamoPdf(
        prestamo: _prestamo!,
        deudor: deudor,
        acreedor: perfil,
        garante: garante,
        garantiasFisicas: _garantiasFisicas,
      );

      await PdfDocumentosService.imprimirOCompartirContrato(
        bytes: pdfBytes,
        nombreCliente: deudor.nombreVisual.replaceAll(' ', '_'),
      );
    } catch (e) {
      if (mounted) {
        AppToast.mostrarError(
          context: context,
          titulo: 'Error al Generar Contrato',
          mensaje: e.toString(),
        );
      }
    }
  }

  Future<void> _exportarEstadoCuentaPdf() async {
    if (_prestamo == null) return;
    try {
      final deudor = await ServiceLocator.clienteRepo.obtenerPorId(_prestamo!.clienteId);
      if (deudor == null) return;
      final perfil = await ServiceLocator.perfilRepo.obtenerPerfil();
      final garante = _garantes.isNotEmpty ? _garantes.first : null;

      final pdfBytes = await PdfDocumentosService.generarEstadoCuentaPdf(
        prestamo: _prestamo!,
        deudor: deudor,
        movimientos: _movimientos,
        acreedor: perfil,
        garante: garante,
        garantiasFisicas: _garantiasFisicas,
      );

      await PdfDocumentosService.imprimirOCompartirEstadoCuenta(
        bytes: pdfBytes,
        nombreCliente: deudor.nombreVisual.replaceAll(' ', '_'),
      );
    } catch (e) {
      if (mounted) {
        AppToast.mostrarError(
          context: context,
          titulo: 'Error al Generar Estado de Cuenta',
          mensaje: e.toString(),
        );
      }
    }
  }

  Color _colorPorTipo(TipoMovimiento tipo) {
    switch (tipo) {
      case TipoMovimiento.desembolso:
        return AppColors.primary;
      case TipoMovimiento.pago:
        return AppColors.accent;
      case TipoMovimiento.interesGenerado:
        return AppColors.advertencia;
      case TipoMovimiento.condonacion:
        return Colors.purple;
      case TipoMovimiento.reestructuracion:
        return Colors.blue;
      case TipoMovimiento.capitalizacion:
        return Colors.deepPurple;
      case TipoMovimiento.ajuste:
        return Colors.teal;
      default:
        return AppColors.textSecondary;
    }
  }

  IconData _iconoPorTipo(TipoMovimiento tipo) {
    switch (tipo) {
      case TipoMovimiento.desembolso:
        return Icons.arrow_outward;
      case TipoMovimiento.pago:
        return Icons.arrow_downward;
      case TipoMovimiento.interesGenerado:
        return Icons.trending_up;
      case TipoMovimiento.condonacion:
        return Icons.card_giftcard;
      case TipoMovimiento.reestructuracion:
        return Icons.published_with_changes;
      case TipoMovimiento.capitalizacion:
        return Icons.auto_mode_rounded;
      case TipoMovimiento.ajuste:
        return Icons.balance_rounded;
      default:
        return Icons.receipt_long;
    }
  }

  Widget _buildBannerPrendasPendientes() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: Colors.amber.shade50,
          border: Border.all(color: Colors.amber.shade400, width: 1.5),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(Icons.warning_amber_rounded, color: Colors.amber.shade900, size: 28),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Préstamo Liquidado • Prendas Pendientes',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.amber.shade900),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Tenés ${_garantiasFisicas.where((g) => g.estaEnCustodia).length} garantía(s) física(s) en custodia. Recordá devolverlas al cliente.',
                    style: TextStyle(fontSize: 12, color: Colors.brown.shade800),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilaDatoContrato(String etiqueta, String valor) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          etiqueta,
          style: const TextStyle(
            fontSize: 12,
            color: AppColors.textSecondary,
          ),
        ),
        Text(
          valor,
          style: const TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: AppColors.primaryDark,
          ),
        ),
      ],
    );
  }

  String _obtenerDiaCobroTexto() {
    final fechaRef = DateTime.fromMillisecondsSinceEpoch(
      _prestamo!.fechaPrimerCorte ?? _prestamo!.fechaInicio,
    );
    switch (_prestamo!.tasa.periodo) {
      case PeriodoTasa.diario:
        return 'Todos los días';
      case PeriodoTasa.semanal:
        const diasSemana = ['Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo'];
        return 'Cada ${diasSemana[fechaRef.weekday - 1]}';
      case PeriodoTasa.quincenal:
        return 'Día 15 y fin de mes';
      case PeriodoTasa.mensual:
        return 'Día ${fechaRef.day} de cada mes';
      case PeriodoTasa.anual:
        return 'Cada ${_formatearFechaCorta(fechaRef)}';
    }
  }

  Widget _buildTarjetaResumenSuperior(dynamic saldo) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Container(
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
            // Fila 1: Total Deuda y Badge de Estado
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'TOTAL DEUDA',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.5,
                        color: AppColors.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      saldo.totalDeuda.formatBs(),
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primaryDark,
                      ),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: _prestamo!.isLiquidado
                        ? AppColors.accentLight
                        : AppColors.primaryLight.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _prestamo!.estado.toUpperCase(),
                    style: TextStyle(
                      color: _prestamo!.isLiquidado ? AppColors.accent : AppColors.primary,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Fila 2: Cajas de Saldo Capital e Interés Pendiente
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
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.primary),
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
                            fontSize: 15,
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
            const SizedBox(height: 10),

            // Botón de Toggle "Más información del préstamo / Ocultar"
            InkWell(
              onTap: () {
                setState(() {
                  _mostrarDetallesContrato = !_mostrarDetallesContrato;
                });
              },
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      _mostrarDetallesContrato ? 'Menos información' : 'Más información del préstamo',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.primary,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      _mostrarDetallesContrato ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                      size: 18,
                      color: AppColors.primary,
                    ),
                  ],
                ),
              ),
            ),

            // Sección Colapsable con los Detalles Técnicos y Contractuales
            AnimatedCrossFade(
              duration: const Duration(milliseconds: 250),
              crossFadeState: _mostrarDetallesContrato ? CrossFadeState.showSecond : CrossFadeState.showFirst,
              firstChild: const SizedBox.shrink(),
              secondChild: Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 4),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceSubtle,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.divider),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildFilaDatoContrato('Tasa de Interés', '${_prestamo!.tasa.porcentaje}%'),
                      const SizedBox(height: 6),
                      _buildFilaDatoContrato('Período', _prestamo!.tasa.periodo.etiqueta),
                      const SizedBox(height: 6),
                      _buildFilaDatoContrato('Modalidad', _prestamo!.modalidad.etiqueta),
                      const SizedBox(height: 6),
                      _buildFilaDatoContrato('Prorrateo', _prestamo!.prorratearInteres ? 'Activo (días exactos)' : 'Ciclo completo'),
                      const SizedBox(height: 6),
                      _buildFilaDatoContrato('Día de cobro', _obtenerDiaCobroTexto()),
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 8),
                        child: Divider(height: 1),
                      ),

                      // Sección Garante(s)
                      if (_garantes.isNotEmpty) ...[
                        const Text(
                          'GARANTE(S)',
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.5,
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ..._garantes.map((g) {
                          return Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: AppColors.divider),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.shield_outlined, size: 18, color: AppColors.primary),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Garante: ${g.cliente.nombreCompleto}',
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.primaryDark),
                                      ),
                                      Text(
                                        '${g.garante.relacion ?? "Garante"} • Tel: ${g.cliente.telefonoPrincipal}',
                                        style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.phone_outlined, size: 18, color: AppColors.primary),
                                  tooltip: 'Copiar teléfono',
                                  onPressed: () => _copiarTelefonoGarante(g.cliente.telefonoPrincipal),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(Icons.chat_bubble_outline, size: 18, color: Color(0xFF25D366)),
                                  tooltip: 'WhatsApp al Garante',
                                  onPressed: () => _notificarGaranteWhatsApp(g),
                                ),
                                if (!_prestamo!.isLiquidado)
                                  PopupMenuButton<String>(
                                    icon: const Icon(Icons.more_vert, size: 18, color: AppColors.textSecondary),
                                    tooltip: 'Opciones de garante',
                                    onSelected: (val) {
                                      if (val == 'cambiar') {
                                        _cambiarGarante(g);
                                      } else if (val == 'quitar') {
                                        _confirmarQuitarGarante(g);
                                      }
                                    },
                                    itemBuilder: (ctx) => [
                                      const PopupMenuItem(
                                        value: 'cambiar',
                                        child: Row(
                                          children: [
                                            Icon(Icons.sync_alt_rounded, size: 18, color: AppColors.primary),
                                            SizedBox(width: 8),
                                            Text('Cambiar Garante'),
                                          ],
                                        ),
                                      ),
                                      const PopupMenuItem(
                                        value: 'quitar',
                                        child: Row(
                                          children: [
                                            Icon(Icons.person_remove_outlined, size: 18, color: AppColors.mora),
                                            SizedBox(width: 8),
                                            Text('Quitar Garante', style: TextStyle(color: AppColors.mora)),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          );
                        }),
                      ] else ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Sin garante registrado', style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
                            if (!_prestamo!.isLiquidado)
                              TextButton.icon(
                                style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
                                onPressed: _mostrarDialogoAsociarGarante,
                                icon: const Icon(Icons.add_moderator_outlined, size: 16),
                                label: const Text('Asociar Garante', style: TextStyle(fontSize: 12)),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
            const Divider(height: 20),

            // Botones Principales de Operación
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(42),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      side: const BorderSide(color: AppColors.primary),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: (_prestamo == null || _prestamo!.isLiquidado)
                        ? null
                        : () => _mostrarDialogoDesembolsoAdicional(),
                    icon: const Icon(Icons.add_circle_outline, size: 18),
                    label: const Text('Desembolso Adicional', style: TextStyle(fontWeight: FontWeight.w600)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      minimumSize: const Size.fromHeight(42),
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      backgroundColor: AppColors.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: _prestamo!.isLiquidado
                        ? null
                        : () => _mostrarDialogoRegistrarCobro(),
                    icon: const Icon(Icons.payments_rounded, size: 18),
                    label: const Text('Registrar Cobro', style: TextStyle(fontWeight: FontWeight.bold)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_cargando) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Detalle del Préstamo'),
          centerTitle: true,
        ),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (_prestamo == null) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Detalle del Préstamo'),
          centerTitle: true,
        ),
        body: const Center(child: Text('Préstamo no encontrado')),
      );
    }

    final saldo = _prestamo!.saldoActual;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Detalle del Préstamo'),
        centerTitle: true,
        actions: [
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            tooltip: 'Más opciones',
            onSelected: (val) {
              if (val == 'contrato') {
                _exportarContratoPdf();
              } else if (val == 'extracto') {
                _exportarEstadoCuentaPdf();
              } else if (val == 'renegociar') {
                _mostrarDialogoRenegociar();
              } else if (val == 'ajustar') {
                _mostrarDialogoAjustarBalance();
              } else if (val == 'cortar') {
                _mostrarDialogoCortarAHoy();
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'contrato',
                child: Row(
                  children: [
                    Icon(Icons.description_outlined, size: 20, color: AppColors.primary),
                    SizedBox(width: 10),
                    Text('Contrato de Préstamo (PDF)', style: TextStyle(fontSize: 13)),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'extracto',
                child: Row(
                  children: [
                    Icon(Icons.receipt_long_outlined, size: 20, color: AppColors.primary),
                    SizedBox(width: 10),
                    Text('Estado de Cuenta (Kardex PDF)', style: TextStyle(fontSize: 13)),
                  ],
                ),
              ),
              const PopupMenuDivider(),
              PopupMenuItem(
                value: 'renegociar',
                enabled: _prestamo != null && !_prestamo!.isLiquidado,
                child: const Row(
                  children: [
                    Icon(Icons.tune_rounded, size: 20, color: AppColors.primary),
                    SizedBox(width: 10),
                    Text('Renegociar condiciones', style: TextStyle(fontSize: 13)),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'ajustar',
                enabled: _prestamo != null && !_prestamo!.isLiquidado,
                child: const Row(
                  children: [
                    Icon(Icons.balance_rounded, size: 20, color: Colors.teal),
                    SizedBox(width: 10),
                    Text('Ajustar balance contable', style: TextStyle(fontSize: 13)),
                  ],
                ),
              ),
              if (_puedeCortarAHoy)
                const PopupMenuItem(
                  value: 'cortar',
                  child: Row(
                    children: [
                      Icon(Icons.content_cut, size: 20, color: AppColors.primary),
                      SizedBox(width: 10),
                      Text('Cortar interés a hoy', style: TextStyle(fontSize: 13)),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
      body: NestedScrollView(
        headerSliverBuilder: (BuildContext context, bool innerBoxIsScrolled) {
          return <Widget>[
            SliverToBoxAdapter(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_prestamo!.isLiquidado && _garantiasFisicas.any((g) => g.estaEnCustodia))
                    _buildBannerPrendasPendientes(),
                  _buildTarjetaResumenSuperior(saldo),
                ],
              ),
            ),
            SliverPersistentHeader(
              pinned: true,
              delegate: _TabBarHeaderDelegate(
                height: 48,
                child: _buildBarraPestanasDinamica(),
              ),
            ),
          ];
        },
        body: TabBarView(
          controller: _tabController,
          children: [
            _buildTabMovimientos(),
            _buildTabFichasQr(),
            _buildTabPrendas(),
          ],
        ),
      ),
    );
  }

  /// Pestaña 1: Libro Contable de Movimientos
  Widget _buildTabMovimientos() {
    if (_movimientos.isEmpty) {
      return Column(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(
                bottom: BorderSide(color: AppColors.divider, width: 1),
              ),
            ),
            child: const Row(
              children: [
                Text(
                  '0 movimientos registrados',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _cargarDetalle,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(height: 120),
                  Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text('No hay movimientos registrados.', style: TextStyle(color: AppColors.textMuted)),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    final movimientosVisibles = _movimientosFiltradosYOrdenados;

    return Column(
      children: [
        _buildBarraFiltrosYOrden(movimientosVisibles),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _cargarDetalle,
            child: movimientosVisibles.isEmpty
                ? ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    children: [
                      const SizedBox(height: 60),
                      Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.filter_list_off_rounded,
                              size: 48,
                              color: AppColors.textMuted,
                            ),
                            const SizedBox(height: 12),
                            const Text(
                              'No hay movimientos para este filtro.',
                              style: TextStyle(color: AppColors.textMuted, fontSize: 14),
                            ),
                            const SizedBox(height: 8),
                            TextButton.icon(
                              onPressed: () {
                                setState(() {
                                  _filtroMovimientoSeleccionado = FiltroMovimiento.todos;
                                });
                              },
                              icon: const Icon(Icons.refresh, size: 16),
                              label: const Text('Mostrar todos'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    itemCount: movimientosVisibles.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (ctx, index) {
                      final m = movimientosVisibles[index];
                      if (m.tipo == TipoMovimiento.reestructuracion) {
                        return _buildTarjetaReestructuracion(m);
                      }
                      final color = _colorPorTipo(m.tipo);
                      final montoAumento = _obtenerMontoAumento(m);
                      final bool esInteres = m.tipo == TipoMovimiento.interesGenerado;

                      // Es anulable si es desembolso adicional y es el último movimiento del préstamo (Rollback Inmediato)
                      final chronoIndex = _movimientos.indexOf(m);
                      final bool esDesembolsoAnulable = m.tipo == TipoMovimiento.desembolso &&
                          chronoIndex > 0 &&
                          chronoIndex == _movimientos.length - 1;

                      return Material(
                        color: Colors.transparent,
                        child: InkWell(
                          onTap: esInteres ? () => _mostrarDesgloseLiquidacion(m) : null,
                          borderRadius: BorderRadius.circular(12),
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: esInteres ? AppColors.advertencia.withValues(alpha: 0.3) : AppColors.divider,
                              ),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                CircleAvatar(
                                  radius: 18,
                                  backgroundColor: color.withValues(alpha: 0.12),
                                  child: Icon(_iconoPorTipo(m.tipo), size: 18, color: color),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                m.tipo.etiqueta,
                                                style: TextStyle(fontWeight: FontWeight.bold, color: color, fontSize: 14),
                                              ),
                                              if (esDesembolsoAnulable) ...[
                                                const SizedBox(width: 6),
                                                Container(
                                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                                                  decoration: BoxDecoration(
                                                    color: AppColors.moraLight,
                                                    borderRadius: BorderRadius.circular(6),
                                                  ),
                                                  child: const Text(
                                                    'Anulable',
                                                    style: TextStyle(color: AppColors.mora, fontSize: 10, fontWeight: FontWeight.bold),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              if (montoAumento != null)
                                                Text('+ ${montoAumento.formatBs()}',
                                                    style: TextStyle(fontWeight: FontWeight.bold, color: color, fontSize: 14))
                                              else if (m.haber != null)
                                                Text('- ${m.haber!.formatBs()}',
                                                    style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.accent, fontSize: 14)),
                                              if (esDesembolsoAnulable) ...[
                                                const SizedBox(width: 6),
                                                InkWell(
                                                  onTap: () => _confirmarAnulacionDesembolso(m),
                                                  borderRadius: BorderRadius.circular(16),
                                                  child: const Padding(
                                                    padding: EdgeInsets.all(2),
                                                    child: Icon(Icons.delete_outline, color: AppColors.mora, size: 18),
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 2),
                                      Text(m.detalle, style: const TextStyle(fontSize: 13, color: AppColors.textPrimary)),
                                      if (esInteres) ...[
                                        const SizedBox(height: 4),
                                        const Row(
                                          children: [
                                            Icon(Icons.touch_app_outlined, size: 13, color: AppColors.advertencia),
                                            SizedBox(width: 4),
                                            Text(
                                              'Toca para ver desglose de liquidación',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: AppColors.advertencia,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                      const SizedBox(height: 6),
                                      Row(
                                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                        children: [
                                          Text(
                                            _formatearFechaHora(DateTime.fromMillisecondsSinceEpoch(m.fecha)),
                                            style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                                          ),
                                          Text(
                                            'Capital: ${m.saldoCapitalResultante.formatBs()} | Int: ${m.saldoInteresResultante.formatBs()}',
                                            style: const TextStyle(fontSize: 11, color: AppColors.textSecondary),
                                          ),
                                        ],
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
                  ),
          ),
        ),
      ],
    );
  }

  Widget _buildTarjetaReestructuracion(MovimientoFinanciero m) {
    const colorPrimario = Color(0xFF2563EB); // Azul refinado
    const colorFondo = Color(0xFFF8FAFC);
    const colorBorde = Color(0xFFBFDBFE);

    // Parseo del texto de auditoría
    final partes = m.detalle.split('. Detalle: ');
    final motivo = partes.isNotEmpty ? partes[0].trim() : m.detalle;
    final detalleCambios = partes.length > 1 ? partes[1].trim() : '';
    final listaCambios = detalleCambios.isNotEmpty
        ? detalleCambios.split(', ').map((s) => s.trim()).where((s) => s.isNotEmpty).toList()
        : <String>[];

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => _mostrarDetalleReestructuracion(m, motivo, listaCambios),
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colorFondo,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: colorBorde, width: 1.2),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Header: Icono + Título + Badge
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: colorPrimario.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.tune_rounded, size: 18, color: colorPrimario),
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Reestructuración de Condiciones',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13.5,
                            color: Color(0xFF1E3A8A),
                          ),
                        ),
                        Text(
                          'Modificación contractual auditada',
                          style: TextStyle(
                            fontSize: 11,
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: colorPrimario.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: colorPrimario.withValues(alpha: 0.25)),
                    ),
                    child: const Text(
                      'Pacto Nuevo',
                      style: TextStyle(
                        color: colorPrimario,
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // Motivo o Glosa
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.divider),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.format_quote_rounded, size: 16, color: colorPrimario),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        motivo,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: AppColors.textPrimary,
                          fontStyle: FontStyle.italic,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Chips de cambios
              if (listaCambios.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: listaCambios.map((cambio) {
                    IconData icon = Icons.check_circle_outline;
                    Color chipColor = colorPrimario;

                    final cLower = cambio.toLowerCase();
                    if (cLower.contains('tasa')) {
                      icon = Icons.percent_rounded;
                    } else if (cLower.contains('modalidad')) {
                      icon = Icons.analytics_outlined;
                    } else if (cLower.contains('prorrateo')) {
                      icon = Icons.timeline_rounded;
                    } else if (cLower.contains('liquidado')) {
                      icon = Icons.payments_outlined;
                      chipColor = AppColors.mora;
                    } else if (cLower.contains('capitalizado')) {
                      icon = Icons.savings_outlined;
                      chipColor = AppColors.primary;
                    } else if (cLower.contains('perdonados')) {
                      icon = Icons.handshake_outlined;
                      chipColor = const Color(0xFF0D9488);
                    }

                    final textoFormateado = cambio.replaceAll('->', '➔');

                    return Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: chipColor.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: chipColor.withValues(alpha: 0.2)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, size: 12, color: chipColor),
                          const SizedBox(width: 4),
                          Text(
                            textoFormateado,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: chipColor,
                            ),
                          ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
              ],

              const SizedBox(height: 10),
              const Divider(height: 1),
              const SizedBox(height: 6),

              // Footer: Fecha y Saldos
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _formatearFechaHora(DateTime.fromMillisecondsSinceEpoch(m.fecha)),
                    style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                  ),
                  Text(
                    'Capital: ${m.saldoCapitalResultante.formatBs()} | Int: ${m.saldoInteresResultante.formatBs()}',
                    style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _mostrarDetalleReestructuracion(
    MovimientoFinanciero m,
    String motivo,
    List<String> listaCambios,
  ) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(color: AppColors.border, borderRadius: BorderRadius.circular(2)),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF2563EB).withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.tune_rounded, size: 20, color: Color(0xFF2563EB)),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Ficha de Reestructuración',
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                        ),
                        Text(
                          'Detalle formal asentado en el libro contable',
                          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.surfaceSubtle,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: AppColors.divider),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Motivo del Acuerdo:', style: TextStyle(fontSize: 11, color: AppColors.textSecondary, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text(motivo, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
                    const Divider(height: 16),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Fecha de Aplicación:', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                        Text(
                          _formatearFechaHora(DateTime.fromMillisecondsSinceEpoch(m.fecha)),
                          style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (listaCambios.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text('Cambios Registrados:', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                ...listaCambios.map((c) {
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(Icons.arrow_right_rounded, size: 18, color: Color(0xFF2563EB)),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            c.replaceAll('->', '➔'),
                            style: const TextStyle(fontSize: 12.5, color: AppColors.textPrimary, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ],
                    ),
                  );
                }),
              ],
              const SizedBox(height: 16),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(vertical: 12),
                ),
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Entendido'),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Barra de control con contador, botón de ordenación y cápsulas de filtrado por tipo
  Widget _buildBarraFiltrosYOrden(List<MovimientoFinanciero> movimientosVisibles) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: AppColors.divider, width: 1),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Fila 1: Contador y Botón de Toggle Orden
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${movimientosVisibles.length} de ${_movimientos.length} ${movimientosVisibles.length == 1 ? 'movimiento' : 'movimientos'}',
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textSecondary,
                ),
              ),
              InkWell(
                onTap: () {
                  setState(() {
                    _ordenDescendente = !_ordenDescendente;
                  });
                },
                borderRadius: BorderRadius.circular(8),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _ordenDescendente ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                        size: 14,
                        color: AppColors.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _ordenDescendente ? 'Más recientes' : 'Más antiguos',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: AppColors.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Fila 2: Carrusel horizontal de FilterChips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildFilterChip(
                  filtro: FiltroMovimiento.todos,
                  etiqueta: 'Todos ($_conteoTodos)',
                  color: AppColors.primary,
                ),
                const SizedBox(width: 6),
                _buildFilterChip(
                  filtro: FiltroMovimiento.pagos,
                  etiqueta: 'Pagos ($_conteoPagos)',
                  color: AppColors.accent,
                ),
                const SizedBox(width: 6),
                _buildFilterChip(
                  filtro: FiltroMovimiento.intereses,
                  etiqueta: 'Intereses ($_conteoIntereses)',
                  color: AppColors.advertencia,
                ),
                const SizedBox(width: 6),
                _buildFilterChip(
                  filtro: FiltroMovimiento.desembolsos,
                  etiqueta: 'Desembolsos ($_conteoDesembolsos)',
                  color: AppColors.primary,
                ),
                if (_conteoOtros > 0) ...[
                  const SizedBox(width: 6),
                  _buildFilterChip(
                    filtro: FiltroMovimiento.otros,
                    etiqueta: 'Otros ($_conteoOtros)',
                    color: Colors.purple,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterChip({
    required FiltroMovimiento filtro,
    required String etiqueta,
    required Color color,
  }) {
    final isSelected = _filtroMovimientoSeleccionado == filtro;
    return FilterChip(
      label: Text(
        etiqueta,
        style: TextStyle(
          fontSize: 12,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
          color: isSelected ? color : AppColors.textPrimary,
        ),
      ),
      selected: isSelected,
      onSelected: (sel) {
        if (sel) {
          setState(() {
            _filtroMovimientoSeleccionado = filtro;
          });
        }
      },
      selectedColor: color.withValues(alpha: 0.15),
      checkmarkColor: color,
      backgroundColor: AppColors.background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: isSelected ? color : AppColors.divider,
          width: isSelected ? 1.5 : 1.0,
        ),
      ),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
    );
  }

  /// Muestra diálogo de confirmación para anular/deshacer un desembolso adicional reciente
  Future<void> _confirmarAnulacionDesembolso(MovimientoFinanciero m) async {
    final monto = m.debe ?? Money.zero;
    final confirmado = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Deshacer desembolso adicional?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Esta acción revertirá el aumento de capital y eliminará este registro del libro contable:',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.moraLight,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.mora.withValues(alpha: 0.3)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Monto a revertir:', style: TextStyle(fontWeight: FontWeight.w600)),
                  Text(
                    '- ${monto.formatBs()}',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: AppColors.mora,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Detalle: ${m.detalle}',
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.mora),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Deshacer Desembolso'),
          ),
        ],
      ),
    );

    if (confirmado == true && m.id != null) {
      try {
        await ServiceLocator.anularDesembolsoAdicional.execute(
          prestamoId: widget.prestamoId,
          movimientoId: m.id!,
        );
        if (mounted) {
          AppToast.mostrarExito(
            titulo: 'Desembolso Anulado',
            mensaje: 'Desembolso de ${monto.formatBs()} deshecho correctamente.',
          );
          _cargarDetalle();
        }
      } catch (e) {
        if (mounted) {
          AppToast.mostrarError(
            context: context,
            titulo: 'Error al Deshacer Desembolso',
            mensaje: e.toString(),
          );
        }
      }
    }
  }

  /// Muestra el modal BottomSheet con la auditoría matemática y desglose relacional de liquidación
  Future<void> _mostrarDesgloseLiquidacion(MovimientoFinanciero m) async {
    if (m.id == null) return;

    List<TramoInteres> tramos = [];
    try {
      tramos = await ServiceLocator.prestamoRepo.obtenerTramosInteres(m.id!);
    } catch (_) {}

    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
          ),
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 16,
            bottom: MediaQuery.of(ctx).padding.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade300,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: AppColors.advertencia.withOpacity(0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: const Icon(Icons.analytics_outlined, color: AppColors.advertencia, size: 22),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Liquidación de Intereses',
                            style: TextStyle(fontWeight: FontWeight.bold, fontSize: 17, color: AppColors.textPrimary),
                          ),
                          Text(
                            'Corte: ${_formatearFechaCorta(DateTime.fromMillisecondsSinceEpoch(m.fecha))}',
                            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    ],
                  ),
                  if (m.debe != null)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: AppColors.advertencia.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        '+ ${m.debe!.formatBs()}',
                        style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.advertencia, fontSize: 15),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              const Divider(height: 1, color: AppColors.divider),
              const SizedBox(height: 16),

              if (tramos.isEmpty) ...[
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.grey.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.divider),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline, color: AppColors.textSecondary, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          m.detalle,
                          style: const TextStyle(fontSize: 13, color: AppColors.textPrimary),
                        ),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                Text(
                  'Desglose por tramos de capital (${tramos.length} ${tramos.length == 1 ? 'tramo' : 'tramos'}):',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 10),

                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: tramos.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 10),
                    itemBuilder: (_, i) {
                      final t = tramos[i];
                      final esBase = t.tipo == TipoTramoInteres.base;
                      final esAmort = t.tipo == TipoTramoInteres.amortizacion;
                      final colorTema = esBase
                          ? Colors.deepPurple
                          : (esAmort ? AppColors.accent : Colors.amber.shade800);

                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: colorTema.withValues(alpha: 0.05),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: colorTema.withValues(alpha: 0.25),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: colorTema,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        esBase ? 'TRAMO BASE' : (esAmort ? 'AMORTIZACIÓN' : 'DESEMBOLSO'),
                                        style: const TextStyle(color: Colors.white, fontSize: 10, fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      t.descripcion ?? (esBase ? 'Capital activo' : (esAmort ? 'Abono a capital' : 'Inyección de capital')),
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.textPrimary),
                                    ),
                                  ],
                                ),
                                Text(
                                  '+ ${t.interesGenerado.formatBs()}',
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                    color: colorTema,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),

                            if (esBase && t.capitalPrevio != null && t.montoCapitalizado != null && t.montoCapitalizado!.isPositive) ...[
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: Colors.deepPurple.withOpacity(0.15)),
                                ),
                                child: Column(
                                  children: [
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        const Text('Capital ciclo anterior:', style: TextStyle(fontSize: 11, color: AppColors.textSecondary)),
                                        Text(t.capitalPrevio!.formatBs(), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500)),
                                      ],
                                    ),
                                    const SizedBox(height: 2),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        const Text('(+) Interés capitalizado:', style: TextStyle(fontSize: 11, color: Colors.deepPurple)),
                                        Text('+ ${t.montoCapitalizado!.formatBs()}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.deepPurple)),
                                      ],
                                    ),
                                    const Divider(height: 8, thickness: 0.5),
                                    Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        const Text('(=) Capital base activo:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                        Text(t.capitalBase.formatBs(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.deepPurple)),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 6),
                            ] else ...[
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    esBase ? 'Capital base:' : 'Monto desembolsado:',
                                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                  ),
                                  Text(
                                    t.capitalBase.formatBs(),
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                            ],

                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Prorrateo: ${t.diasActivos} de ${t.diasTotales} días al ${t.tasaPorcentaje}%',
                                  style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                                ),
                                if (t.fechaDesembolso != null)
                                  Text(
                                    'Entregado: ${t.fechaDesembolso!.toLocal().toString().split(' ')[0]}',
                                    style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],

              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  onPressed: () => Navigator.pop(ctx),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: const Text('Entendido', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildBarraControlFichas({required int total, required int pendientes}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: AppColors.divider, width: 1),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            pendientes > 0
                ? '$pendientes ${pendientes == 1 ? 'pendiente' : 'pendientes'} · $total ${total == 1 ? 'ficha' : 'fichas'}'
                : '$total ${total == 1 ? 'ficha generada' : 'fichas generadas'}',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          if (!_prestamo!.isLiquidado)
            InkWell(
              onTap: () async {
                final res = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(builder: (_) => CobroScreen(prestamo: _prestamo!)),
                );
                if (res == true) _cargarDetalle();
              },
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.2),
                  ),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_circle_outline, size: 14, color: AppColors.primary),
                    SizedBox(width: 4),
                    Text(
                      'Nueva Ficha',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Pestaña 2: Fichas QR (Pendientes e Historial)
  Widget _buildTabFichasQr() {
    final pendientes = _fichas.where((f) => f.isPendiente).toList();
    final historicas = _fichas.where((f) => !f.isPendiente).toList();

    return Column(
      children: [
        _buildBarraControlFichas(total: _fichas.length, pendientes: pendientes.length),
        Expanded(
          child: _fichas.isEmpty
              ? RefreshIndicator(
                  onRefresh: _cargarDetalle,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(32),
                    children: [
                      const SizedBox(height: 40),
                      Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.qr_code_2, size: 64, color: Colors.grey.shade400),
                            const SizedBox(height: 12),
                            const Text(
                              'No hay fichas QR generadas.',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textSecondary),
                            ),
                            const SizedBox(height: 4),
                            const Text(
                              'Generá una ficha para enviarle el QR de cobro por WhatsApp a tu deudor.',
                              textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 13, color: AppColors.textMuted),
                            ),
                            const SizedBox(height: 16),
                            ElevatedButton.icon(
                              onPressed: _prestamo!.isLiquidado
                                  ? null
                                  : () async {
                                      final res = await Navigator.push<bool>(
                                        context,
                                        MaterialPageRoute(builder: (_) => CobroScreen(prestamo: _prestamo!)),
                                      );
                                      if (res == true) _cargarDetalle();
                                    },
                              icon: const Icon(Icons.qr_code_rounded),
                              label: const Text('Generar Ficha QR'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _cargarDetalle,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (pendientes.isNotEmpty) ...[
                        const Row(
                          children: [
                            Icon(Icons.pending_actions, size: 18, color: AppColors.advertencia),
                            SizedBox(width: 8),
                            Text(
                              'Pendientes de Cobro (En el aire)',
                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.primaryDark),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        ...pendientes.map((f) => _buildTarjetaFichaPendiente(f)),
                        const SizedBox(height: 20),
                      ],
                      if (historicas.isNotEmpty) ...[
                        const Text(
                          'Historial de Fichas Anteriores',
                          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.textSecondary),
                        ),
                        const SizedBox(height: 8),
                        ...historicas.map((f) => _buildTarjetaFichaHistorica(f)),
                      ],
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _buildTarjetaFichaPendiente(FichaCobro f) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB), // Ámbar suave
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFFDE68A), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.amber.withOpacity(0.08),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Ficha #${f.id}',
                style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.primaryDark, fontSize: 15),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: Colors.amber.shade700,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'PENDIENTE',
                  style: TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Total Solicitado:', style: TextStyle(color: AppColors.textSecondary)),
              Text(
                f.totalAPagar.formatBs(),
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.primary),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Desglose: Capital ${f.montoCapital.formatBs()} | Interés ${f.montoInteres.formatBs()}',
            style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
          const SizedBox(height: 4),
          Text(
            'Emitida el ${_formatearFechaHora(DateTime.fromMillisecondsSinceEpoch(f.fechaEmision))}',
            style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
          ),
          const Divider(height: 20),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF1E7E34),
                    side: const BorderSide(color: Color(0xFF25D366)),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  onPressed: () => _compartirWhatsApp(f),
                  icon: const Icon(Icons.share, size: 16),
                  label: const Text('WhatsApp', style: TextStyle(fontSize: 12)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    padding: const EdgeInsets.symmetric(vertical: 8),
                  ),
                  onPressed: () => _confirmarFicha(f),
                  icon: const Icon(Icons.check_circle_outline, size: 16),
                  label: const Text('Confirmar', style: TextStyle(fontSize: 12)),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Exportar PDF',
                icon: const Icon(Icons.picture_as_pdf_outlined, color: AppColors.primary, size: 20),
                onPressed: () => _exportarPdfFicha(f),
              ),
              Container(
                height: 24,
                width: 1,
                color: AppColors.divider,
                margin: const EdgeInsets.symmetric(horizontal: 4),
              ),
              IconButton(
                tooltip: 'Anular Ficha',
                icon: const Icon(Icons.delete_outline, color: AppColors.mora, size: 20),
                onPressed: () => _anularFicha(f),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTarjetaFichaHistorica(FichaCobro f) {
    final esCobrada = f.isCobrada;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppColors.divider),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 16,
                backgroundColor: esCobrada ? AppColors.accentLight : Colors.grey.shade200,
                child: Icon(
                  esCobrada ? Icons.check : Icons.close,
                  size: 16,
                  color: esCobrada ? AppColors.accent : Colors.grey.shade600,
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Ficha #${f.id} - ${f.totalAPagar.formatBs()}',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Cap: ${f.montoCapital.formatBs()} | Int: ${f.montoInteres.formatBs()}',
                    style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                  ),
                ],
              ),
            ],
          ),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: esCobrada ? AppColors.accentLight : Colors.grey.shade200,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  f.estado.toUpperCase(),
                  style: TextStyle(
                    color: esCobrada ? AppColors.accent : Colors.grey.shade700,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Exportar PDF',
                icon: const Icon(Icons.picture_as_pdf_outlined, color: AppColors.primary, size: 18),
                onPressed: () => _exportarPdfFicha(f),
              ),
            ],
          ),
        ],
      ),
    );
  }
  String? _formatearContador(int count) {
    if (count <= 0) return null;
    if (count > 99) return '+99';
    return '$count';
  }

  Widget _buildBarraPestanasDinamica() {
    final indexActivo = _tabController.index;
    final pendientesCount = _fichas.where((f) => f.isPendiente).length;
    final prendasEnCustodia = _garantiasFisicas.where((g) => g.estaEnCustodia).length;

    return Container(
      color: AppColors.surfaceSubtle,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          // Línea divisoria base que recorre el panel
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              height: 1.0,
              color: AppColors.divider,
            ),
          ),
          // Riel de Pestañas
          Padding(
            padding: const EdgeInsets.only(left: 12, right: 12, top: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                _buildItemPestana(
                  index: 0,
                  label: 'Movimientos',
                  icon: Icons.swap_horiz_rounded,
                  count: _movimientos.length,
                  isSelected: indexActivo == 0,
                ),
                const SizedBox(width: 6),
                _buildItemPestana(
                  index: 1,
                  label: 'Fichas QR',
                  icon: Icons.qr_code_scanner_rounded,
                  count: _fichas.length,
                  alertCount: pendientesCount > 0 ? pendientesCount : null,
                  isSelected: indexActivo == 1,
                ),
                const SizedBox(width: 6),
                _buildItemPestana(
                  index: 2,
                  label: 'Prendas',
                  icon: Icons.inventory_2_outlined,
                  count: _garantiasFisicas.length,
                  alertCount: prendasEnCustodia > 0 ? prendasEnCustodia : null,
                  isSelected: indexActivo == 2,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildItemPestana({
    required int index,
    required String label,
    required IconData icon,
    required int count,
    int? alertCount,
    required bool isSelected,
  }) {
    final countStr = _formatearContador(alertCount ?? count);
    final bool tieneAlerta = alertCount != null && alertCount > 0;

    final contenido = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            icon,
            size: 19,
            color: isSelected ? AppColors.primaryDark : AppColors.textSecondary,
          ),
          if (isSelected) ...[
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
            ),
          ],
          if (countStr != null) ...[
            const SizedBox(width: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: tieneAlerta
                    ? AppColors.mora
                    : (isSelected ? AppColors.surfaceSubtle : AppColors.borderStrong.withValues(alpha: 0.5)),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                countStr,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: tieneAlerta
                      ? Colors.white
                      : (isSelected ? AppColors.primaryDark : AppColors.textSecondary),
                ),
              ),
            ),
          ],
        ],
      ),
    );

    if (isSelected) {
      return Expanded(
        flex: 2,
        child: SizedBox(
          height: 44,
          child: CustomPaint(
            painter: const _TabFolderPainter(),
            child: contenido,
          ),
        ),
      );
    }

    return Expanded(
      flex: 1,
      child: SizedBox(
        height: 44,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(8)),
            onTap: () {
              _tabController.animateTo(index);
              setState(() {});
            },
            child: contenido,
          ),
        ),
      ),
    );
  }

  Widget _buildBarraControlPrendas({required int total, required int enCustodia}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(
          bottom: BorderSide(color: AppColors.divider, width: 1),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            enCustodia > 0
                ? '$enCustodia en custodia · $total ${total == 1 ? 'garantía' : 'garantías'}'
                : '$total ${total == 1 ? 'garantía registrada' : 'garantías registradas'}',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          if (!_prestamo!.isLiquidado)
            InkWell(
              onTap: _mostrarModalRegistrarPrenda,
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.2),
                  ),
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.add_circle_outline, size: 14, color: AppColors.primary),
                    SizedBox(width: 4),
                    Text(
                      'Nueva Prenda',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.bold,
                        color: AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Pestaña 3: Gestión de Prendas / Garantías Físicas
  Widget _buildTabPrendas() {
    final enCustodia = _garantiasFisicas.where((g) => g.estaEnCustodia).length;

    return Column(
      children: [
        _buildBarraControlPrendas(total: _garantiasFisicas.length, enCustodia: enCustodia),
        Expanded(
          child: _garantiasFisicas.isEmpty
              ? RefreshIndicator(
                  onRefresh: _cargarDetalle,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(24),
                    children: [
                      const SizedBox(height: 40),
                      Center(
                        child: Container(
                          width: 72,
                          height: 72,
                          decoration: BoxDecoration(
                            color: AppColors.surfaceSubtle,
                            shape: BoxShape.circle,
                            border: Border.all(color: AppColors.divider),
                          ),
                          child: const Icon(
                            Icons.inventory_2_outlined,
                            size: 36,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      const Center(
                        child: Text(
                          'Sin Prendas en Custodia',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: AppColors.primaryDark,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      const Center(
                        child: Padding(
                          padding: EdgeInsets.symmetric(horizontal: 20),
                          child: Text(
                            'Este préstamo no tiene garantías físicas registradas como respaldo prendario.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 13,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      Center(
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: _mostrarModalRegistrarPrenda,
                          icon: const Icon(Icons.add_circle_outline, size: 18),
                          label: const Text('Registrar Nueva Prenda', style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ],
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _cargarDetalle,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                    children: [
                      ..._garantiasFisicas.map((g) {
            final colorFondoEstado = g.estaEnCustodia
                ? Colors.amber.shade100
                : (g.estaDevuelta ? Colors.green.shade100 : Colors.red.shade100);
            final colorTextoEstado = g.estaEnCustodia
                ? Colors.amber.shade900
                : (g.estaDevuelta ? Colors.green.shade900 : Colors.red.shade900);
            final colorBorde = g.estaEnCustodia ? Colors.amber.shade300 : AppColors.divider;

            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: colorBorde),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.03),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: g.estaEnCustodia
                          ? Colors.amber.shade50
                          : (g.estaDevuelta ? Colors.green.shade50 : Colors.red.shade50),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      g.estaEnCustodia
                          ? Icons.inventory_2_outlined
                          : (g.estaDevuelta ? Icons.assignment_turned_in_outlined : Icons.warning_amber_rounded),
                      size: 22,
                      color: g.estaEnCustodia
                          ? Colors.amber.shade900
                          : (g.estaDevuelta ? Colors.green.shade800 : Colors.red.shade800),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                g.descripcion,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.bold,
                                  color: AppColors.primaryDark,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: colorFondoEstado,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                g.estado.etiqueta,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.bold,
                                  color: colorTextoEstado,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Tipo: ${g.tipo.etiqueta}',
                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w500),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Valor estimado: ${g.valorEstimado != null ? g.valorEstimado!.formatBs() : "No especificado"}',
                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w500),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Recibida: ${_formatearFechaCorta(DateTime.fromMillisecondsSinceEpoch(g.fechaRecepcion))}',
                          style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w500),
                        ),
                        if (g.notas != null && g.notas!.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppColors.surfaceSubtle,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(Icons.notes_rounded, size: 14, color: AppColors.textMuted),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    g.notas!,
                                    style: const TextStyle(
                                      fontSize: 11.5,
                                      fontStyle: FontStyle.italic,
                                      color: AppColors.textSecondary,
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
                  PopupMenuButton<String>(
                    icon: const Icon(Icons.more_vert, size: 20, color: AppColors.textSecondary),
                    tooltip: 'Opciones de Prenda',
                    onSelected: (val) {
                      _gestionarGarantiaFisica(g);
                    },
                    itemBuilder: (ctx) => [
                      PopupMenuItem(
                        value: 'gestionar',
                        child: Row(
                          children: [
                            Icon(
                              g.estaEnCustodia ? Icons.handshake_outlined : Icons.settings_outlined,
                              size: 18,
                              color: AppColors.primary,
                            ),
                            const SizedBox(width: 8),
                            Text(g.estaEnCustodia ? 'Devolver / Ejecutar' : 'Gestionar Estado'),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    ),
  ),
],
);
  }
}

class _TabBarHeaderDelegate extends SliverPersistentHeaderDelegate {
  final Widget child;
  final double height;

  _TabBarHeaderDelegate({required this.child, this.height = 48.0});

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlapsContent) {
    return Container(
      color: AppColors.surfaceSubtle,
      child: child,
    );
  }

  @override
  bool shouldRebuild(covariant _TabBarHeaderDelegate oldDelegate) {
    return true;
  }
}

class _NuevaPrendaInput {
  final TipoGarantiaFisica tipo;
  final String descripcion;
  final Money? valorEstimado;
  final int fechaRecepcion;
  final String? notas;

  const _NuevaPrendaInput({
    required this.tipo,
    required this.descripcion,
    this.valorEstimado,
    required this.fechaRecepcion,
    this.notas,
  });
}

/// Painter que dibuja la solapa de pestaña activa estilo folder/carpeta:
/// - Fondo blanco continuo que se solapa 1px hacia abajo con el panel inferior
/// - Borde redondeado sutil en AppColors.divider
/// - Base abierta (sin trazo inferior) para fusionarse con el contenedor blanco inferior
class _TabFolderPainter extends CustomPainter {
  const _TabFolderPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const double radius = 10.0;
    const double strokeWidth = 1.0;

    // Fondo blanco que cubre la pestaña y se solapa con la línea inferior
    final fillPath = Path()
      ..moveTo(0, size.height + 1.0)
      ..lineTo(0, radius)
      ..arcToPoint(const Offset(radius, 0), radius: const Radius.circular(radius))
      ..lineTo(size.width - radius, 0)
      ..arcToPoint(Offset(size.width, radius), radius: const Radius.circular(radius))
      ..lineTo(size.width, size.height + 1.0)
      ..close();

    final fillPaint = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.fill;

    canvas.drawPath(fillPath, fillPaint);

    // Contorno uniforme y limpio en AppColors.divider
    // Base abierta para fundirse con el panel inferior
    final borderPath = Path()
      ..moveTo(0.5, size.height + 1.0)
      ..lineTo(0.5, radius)
      ..arcToPoint(const Offset(radius, 0.5), radius: const Radius.circular(radius))
      ..lineTo(size.width - radius, 0.5)
      ..arcToPoint(Offset(size.width - 0.5, radius), radius: const Radius.circular(radius))
      ..lineTo(size.width - 0.5, size.height + 1.0);

    final borderPaint = Paint()
      ..color = AppColors.divider
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    canvas.drawPath(borderPath, borderPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}


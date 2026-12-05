import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/moonve_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../auth/presentation/auth_provider.dart';
import '../../cajas/domain/caja_models.dart';
import '../data/reportes_pdf_service.dart';
import '../data/reportes_repository.dart';
import '../domain/reportes_models.dart';

enum _PeriodoFiltro { hoy, semana, mes, personalizado }

/// Pantalla principal del Módulo 05 — Reportes con Exportación PDF (`ADR-008`).
class ReportesScreen extends StatefulWidget {
  const ReportesScreen({
    super.key,
    this.repository,
    this.pdfService,
  });

  final ReportesRepository? repository;
  final ReportesPdfService? pdfService;

  @override
  State<ReportesScreen> createState() => _ReportesScreenState();
}

class _ReportesScreenState extends State<ReportesScreen>
    with SingleTickerProviderStateMixin {
  late final ReportesRepository _repo;
  late final ReportesPdfService _pdfService;
  late final TabController _tabController;

  _PeriodoFiltro _periodo = _PeriodoFiltro.mes;
  late DateTime _desde;
  late DateTime _hasta;
  bool _ordenarTopPorMonto = false;
  bool _loading = true;
  bool _exportingPdf = false;
  String? _error;

  ReporteUtilidadesData? _utilidades;
  List<ProductoMasConsumidoItem> _topProductos = const [];
  ReporteCajaData? _caja;
  ReporteAlertasData? _alertas;
  ReporteValorizacionData? _valorizacion;

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? ReportesRepository();
    _pdfService = widget.pdfService ?? const ReportesPdfService();
    _tabController = TabController(length: 5, vsync: this);
    _applyPreset(_PeriodoFiltro.mes, reload: false);
    _loadAll();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _applyPreset(_PeriodoFiltro preset, {bool reload = true}) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    setState(() {
      _periodo = preset;
      switch (preset) {
        case _PeriodoFiltro.hoy:
          _desde = today;
          _hasta = today;
        case _PeriodoFiltro.semana:
          _desde = today.subtract(const Duration(days: 6));
          _hasta = today;
        case _PeriodoFiltro.mes:
          _desde = DateTime(today.year, today.month, 1);
          _hasta = today;
        case _PeriodoFiltro.personalizado:
          break;
      }
    });
    if (reload) _loadAll();
  }

  Future<void> _pickCustomRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      initialDateRange: DateTimeRange(start: _desde, end: _hasta),
    );
    if (picked != null && mounted) {
      setState(() {
        _periodo = _PeriodoFiltro.personalizado;
        _desde = picked.start;
        _hasta = picked.end;
      });
      await _loadAll();
    }
  }

  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _repo.getReporteUtilidades(desde: _desde, hasta: _hasta),
        _repo.getProductosMasConsumidos(
          desde: _desde,
          hasta: _hasta,
          ordenarPorMonto: _ordenarTopPorMonto,
        ),
        _repo.getReporteCaja(desde: _desde, hasta: _hasta),
        _repo.getReporteAlertas(),
        _repo.getReporteValorizacion(),
      ]);
      if (!mounted) return;
      setState(() {
        _utilidades = results[0] as ReporteUtilidadesData;
        _topProductos = results[1] as List<ProductoMasConsumidoItem>;
        _caja = results[2] as ReporteCajaData;
        _alertas = results[3] as ReporteAlertasData;
        _valorizacion = results[4] as ReporteValorizacionData;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Error al generar reportes: $e';
        _loading = false;
      });
    }
  }

  Future<void> _exportCurrentTabPdf({bool general = false}) async {
    if (_loading || _exportingPdf) return;
    setState(() => _exportingPdf = true);

    try {
      final username =
          context.read<AuthProvider>().currentUser?.nombreUsuario ?? 'admin';
      final contexto = await _repo.getContexto(
        desde: _desde,
        hasta: _hasta,
        usuarioGenerador: username,
      );

      final stamp =
          '${DateTime.now().year}${DateTime.now().month.toString().padLeft(2, '0')}${DateTime.now().day.toString().padLeft(2, '0')}';

      final Uint8List bytes;
      final String filename;

      if (general) {
        bytes = await _pdfService.buildResumenGeneralPdf(
          contexto: contexto,
          utilidades: _utilidades!,
          topProductos: _topProductos,
          caja: _caja!,
          alertas: _alertas!,
          valorizacion: _valorizacion!,
        );
        filename = 'moonve_reporte_general_$stamp.pdf';
      } else {
        switch (_tabController.index) {
          case 0:
            bytes = await _pdfService.buildUtilidadesPdf(
              contexto: contexto,
              data: _utilidades!,
            );
            filename = 'moonve_utilidades_$stamp.pdf';
          case 1:
            bytes = await _pdfService.buildMasConsumidosPdf(
              contexto: contexto,
              items: _topProductos,
            );
            filename = 'moonve_mas_consumidos_$stamp.pdf';
          case 2:
            bytes = await _pdfService.buildCajaPdf(
              contexto: contexto,
              data: _caja!,
            );
            filename = 'moonve_cajas_$stamp.pdf';
          case 3:
            bytes = await _pdfService.buildAlertasPdf(
              contexto: contexto,
              data: _alertas!,
            );
            filename = 'moonve_alertas_inventario_$stamp.pdf';
          default:
            bytes = await _pdfService.buildValorizacionPdf(
              contexto: contexto,
              data: _valorizacion!,
            );
            filename = 'moonve_valorizacion_$stamp.pdf';
        }
      }

      await _pdfService.downloadOrShare(bytes: bytes, filename: filename);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('PDF generado: $filename'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Error al exportar PDF: $e'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _exportingPdf = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Reportes'),
        actions: [
          TextButton.icon(
            onPressed: (_loading || _exportingPdf)
                ? null
                : () => _exportCurrentTabPdf(general: true),
            icon: const Icon(Icons.summarize_rounded, size: 18),
            label: const Text('PDF General'),
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            const Tab(text: 'Utilidades'),
            const Tab(text: 'Más vendidos'),
            const Tab(text: 'Cajas'),
            Tab(
              text: _alertas != null && _alertas!.totalAlertas > 0
                  ? 'Alertas (${_alertas!.totalAlertas})'
                  : 'Alertas',
            ),
            const Tab(text: 'Inventario'),
          ],
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: (_loading || _exportingPdf)
            ? null
            : () => _exportCurrentTabPdf(),
        icon: _exportingPdf
            ? SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colorScheme.onPrimaryContainer,
                ),
              )
            : const Icon(Icons.picture_as_pdf_rounded),
        label: const Text('Descargar PDF'),
      ),
      body: Column(
        children: [
          // Barra de filtro de fechas
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  ChoiceChip(
                    label: const Text('Hoy'),
                    selected: _periodo == _PeriodoFiltro.hoy,
                    onSelected: (_) => _applyPreset(_PeriodoFiltro.hoy),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('7 días'),
                    selected: _periodo == _PeriodoFiltro.semana,
                    onSelected: (_) => _applyPreset(_PeriodoFiltro.semana),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('Este mes'),
                    selected: _periodo == _PeriodoFiltro.mes,
                    onSelected: (_) => _applyPreset(_PeriodoFiltro.mes),
                  ),
                  const SizedBox(width: 8),
                  ActionChip(
                    avatar: const Icon(Icons.date_range_rounded, size: 16),
                    label: Text(
                      _periodo == _PeriodoFiltro.personalizado
                          ? '${MoonveFormatters.date(_desde)} - ${MoonveFormatters.date(_hasta)}'
                          : 'Rango',
                    ),
                    onPressed: _pickCustomRange,
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(child: Text(_error!))
                : TabBarView(
                    controller: _tabController,
                    children: [
                      _buildUtilidadesTab(context),
                      _buildMasVendidosTab(context),
                      _buildCajasTab(context),
                      _buildAlertasTab(context),
                      _buildValorizacionTab(context),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildUtilidadesTab(BuildContext context) {
    final data = _utilidades!;
    final colorScheme = Theme.of(context).colorScheme;
    final semantic = context.semanticColors;

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          Row(
            children: [
              Expanded(
                child: _KpiCard(
                  label: 'Utilidad Neta',
                  value: MoonveFormatters.money(data.utilidadNeta),
                  color: data.utilidadNeta >= 0
                      ? semantic.success
                      : semantic.danger,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _KpiCard(
                  label: 'Ingresos Netos',
                  value: MoonveFormatters.money(data.ingresosNetos),
                  color: colorScheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _KpiCard(
                  label: 'Costo Mercadería',
                  value: MoonveFormatters.money(data.costoMercaderia),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _KpiCard(
                  label: 'Margen • Ventas',
                  value:
                      '${data.margenPorcentaje.toStringAsFixed(1)}% • ${data.cantidadVentas}',
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'Detalle por venta (${data.porVenta.length})',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          if (data.porVenta.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text('No hay ventas completadas en este periodo.'),
              ),
            )
          else
            ...data.porVenta.map(
              (v) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: ListTile(
                    title: Text(
                      '${v.numeroRecibo} • ${v.clienteNombre}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      'Total: ${MoonveFormatters.money(v.total)} • '
                      'Costo: ${MoonveFormatters.money(v.costo)} • '
                      '${MetodosPago.label(v.metodoPago)}',
                    ),
                    trailing: Text(
                      MoonveFormatters.money(v.utilidadNeta),
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: v.utilidadNeta >= 0
                            ? semantic.success
                            : semantic.danger,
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

  Widget _buildMasVendidosTab(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantic = context.semanticColors;

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(
                value: false,
                label: Text('Por unidades'),
                icon: Icon(Icons.shopping_bag_outlined),
              ),
              ButtonSegment(
                value: true,
                label: Text('Por monto (Bs)'),
                icon: Icon(Icons.attach_money_rounded),
              ),
            ],
            selected: {_ordenarTopPorMonto},
            onSelectionChanged: (set) {
              setState(() => _ordenarTopPorMonto = set.first);
              _loadAll();
            },
          ),
          const SizedBox(height: 12),
          if (_topProductos.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text('Sin productos vendidos en este periodo.'),
              ),
            )
          else
            ...List.generate(_topProductos.length, (i) {
              final item = _topProductos[i];
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: ListTile(
                    leading: CircleAvatar(
                      backgroundColor: colorScheme.primaryContainer,
                      foregroundColor: colorScheme.onPrimaryContainer,
                      child: Text(
                        '#${i + 1}',
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    title: Text(
                      item.productoNombre,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${_formatQty(item.unidadesVendidas)} unid. • '
                      'Vendido: ${MoonveFormatters.money(item.montoVendido)}',
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          MoonveFormatters.money(item.utilidadBruta),
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: semantic.success,
                          ),
                        ),
                        Text(
                          'Utilidad',
                          style: TextStyle(
                            fontSize: 11,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildCajasTab(BuildContext context) {
    final data = _caja!;
    final colorScheme = Theme.of(context).colorScheme;
    final semantic = context.semanticColors;

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          Row(
            children: [
              Expanded(
                child: _KpiCard(
                  label: 'Ventas Efectivo',
                  value: MoonveFormatters.money(data.ventasEfectivo),
                  color: semantic.success,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _KpiCard(
                  label: 'Ventas QR',
                  value: MoonveFormatters.money(data.ventasQr),
                  color: semantic.info,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _KpiCard(
                  label: 'Transferencia',
                  value: MoonveFormatters.money(data.ventasTransferencia),
                  color: colorScheme.secondary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _KpiCard(
                  label: 'Flujo Neto Periodo',
                  value: MoonveFormatters.money(data.flujoNetoPeriodo),
                  color: colorScheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'Movimientos de caja (${data.movimientos.length})',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          if (data.movimientos.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text('Sin movimientos de caja en el periodo.'),
              ),
            )
          else
            ...data.movimientos.map(
              (m) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: ListTile(
                    title: Text(
                      m.descripcion,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      '${MetodosPago.label(m.metodoPago)} • '
                      '${MoonveFormatters.dateTime(m.fechaMovimiento)}',
                    ),
                    trailing: Text(
                      '${m.esIngreso ? '+' : '-'}${MoonveFormatters.money(m.monto)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: m.esIngreso ? semantic.success : semantic.danger,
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

  Widget _buildAlertasTab(BuildContext context) {
    final data = _alertas!;
    final semantic = context.semanticColors;

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          Row(
            children: [
              Expanded(
                child: _KpiCard(
                  label: 'Lotes Vencidos',
                  value: '${data.lotesVencidos.length}',
                  color: semantic.danger,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _KpiCard(
                  label: 'Por Vencer (${data.diasAlerta} d)',
                  value: '${data.lotesPorVencer.length}',
                  color: semantic.warning,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _KpiCard(
                  label: 'Stock Bajo',
                  value: '${data.productosStockBajo.length}',
                  color: semantic.warning,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text(
            'Lotes vencidos y próximos a vencer',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          if (data.lotesVencidos.isEmpty && data.lotesPorVencer.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('Sin alertas de vencimiento activas.'),
              ),
            )
          else ...[
            for (final l in data.lotesVencidos)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: ListTile(
                    leading: Icon(Icons.error_rounded, color: semantic.danger),
                    title: Text(
                      l.productoNombre ?? 'Producto',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${l.codigoLote} • Venció: ${l.fechaVencimiento != null ? MoonveFormatters.date(l.fechaVencimiento!) : '-'}',
                    ),
                    trailing: Text(
                      '${_formatQty(l.cantidadDisponible)} disp.',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: semantic.danger,
                      ),
                    ),
                  ),
                ),
              ),
            for (final l in data.lotesPorVencer)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: ListTile(
                    leading: Icon(
                      Icons.warning_amber_rounded,
                      color: semantic.warning,
                    ),
                    title: Text(
                      l.productoNombre ?? 'Producto',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${l.codigoLote} • Vence: ${l.fechaVencimiento != null ? MoonveFormatters.date(l.fechaVencimiento!) : '-'}',
                    ),
                    trailing: Text(
                      '${_formatQty(l.cantidadDisponible)} disp.',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: semantic.warning,
                      ),
                    ),
                  ),
                ),
              ),
          ],
          const SizedBox(height: 16),
          Text(
            'Productos con stock bajo o agotado',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          if (data.productosStockBajo.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text('Todos los productos están sobre su stock mínimo.'),
              ),
            )
          else
            ...data.productosStockBajo.map(
              (p) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: ListTile(
                    title: Text(
                      p.nombre,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      'Mínimo: ${_formatQty(p.stockMinimo)} • ${p.marcaNombre ?? ''}',
                    ),
                    trailing: Text(
                      'Stock: ${_formatQty(p.stockActual)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: p.isSinStock
                            ? semantic.danger
                            : semantic.warning,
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

  Widget _buildValorizacionTab(BuildContext context) {
    final data = _valorizacion!;
    final colorScheme = Theme.of(context).colorScheme;
    final semantic = context.semanticColors;

    return RefreshIndicator(
      onRefresh: _loadAll,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          Row(
            children: [
              Expanded(
                child: _KpiCard(
                  label: 'Capital (Compra)',
                  value: MoonveFormatters.money(data.valorCompraTotal),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _KpiCard(
                  label: 'Valor Venta',
                  value: MoonveFormatters.money(data.valorVentaTotal),
                  color: colorScheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _KpiCard(
            label:
                'Utilidad potencial proyectada (${data.totalProductosConStock} productos • ${_formatQty(data.totalUnidades)} unid.)',
            value: MoonveFormatters.money(data.utilidadPotencial),
            color: semantic.success,
          ),
          const SizedBox(height: 16),
          if (data.items.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text('No hay stock valorizable actualmente.'),
              ),
            )
          else
            ...data.items.map(
              (item) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: ListTile(
                    title: Text(
                      item.productoNombre,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      'Stock: ${_formatQty(item.stockDisponible)} • '
                      'Compra: ${MoonveFormatters.money(item.valorCompra)}',
                    ),
                    trailing: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          MoonveFormatters.money(item.valorVenta),
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: colorScheme.primary,
                          ),
                        ),
                        Text(
                          '+${MoonveFormatters.money(item.utilidadPotencial)}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: semantic.success,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _formatQty(double value) =>
      value == value.roundToDouble() ? value.toInt().toString() : '$value';
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.label,
    required this.value,
    this.color,
  });

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              value,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

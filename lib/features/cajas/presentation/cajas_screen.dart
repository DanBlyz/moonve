import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/moonve_colors.dart';
import '../../../core/services/data_refresh_notifier.dart';
import '../../../core/utils/formatters.dart';
import '../data/cajas_repository.dart';
import '../domain/caja_models.dart';
import 'abrir_caja_sheet.dart';
import 'cerrar_caja_sheet.dart';
import 'movimiento_caja_sheet.dart';

/// Pantalla principal del Módulo 02 — Control de Cajas (`Más` → `Control de Cajas`).
class CajasScreen extends StatefulWidget {
  const CajasScreen({super.key, this.repository});

  final CajasRepository? repository;

  @override
  State<CajasScreen> createState() => _CajasScreenState();
}

class _CajasScreenState extends State<CajasScreen> {
  late final CajasRepository _repo;
  CajaModel? _cajaAbierta;
  List<MovimientoCajaModel> _movimientosActuales = const [];
  List<CajaModel> _historial = const [];
  String? _metodoFiltro;
  int _lastCajaVersion = -1;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? CajasRepository();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final version = context.watch<DataRefreshNotifier>().cajaVersion;
    if (_lastCajaVersion != -1 && _lastCajaVersion != version) {
      _load();
    }
    _lastCajaVersion = version;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final caja = await _repo.getCajaAbierta();
      final movs = caja != null
          ? await _repo.listMovimientosCaja(
              cajaId: caja.id,
              metodoPago: _metodoFiltro,
            )
          : const <MovimientoCajaModel>[];
      final historial = await _repo.listHistorialCajas();
      if (!mounted) return;
      setState(() {
        _cajaAbierta = caja;
        _movimientosActuales = movs;
        _historial = historial;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Error al cargar control de cajas: $e';
        _loading = false;
      });
    }
  }

  Future<void> _abrirCaja() async {
    final opened = await showAbrirCajaSheet(context, repository: _repo);
    if (opened != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Caja #${opened.id} abierta con ${MoonveFormatters.money(opened.montoAperturaEfectivo)}.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      await _load();
    }
  }

  Future<void> _nuevoMovimiento() async {
    final caja = _cajaAbierta;
    if (caja == null) return;
    final updated = await showMovimientoCajaSheet(
      context,
      cajaId: caja.id,
      repository: _repo,
    );
    if (updated != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Movimiento registrado en caja.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      await _load();
    }
  }

  Future<void> _cerrarCaja() async {
    final caja = _cajaAbierta;
    if (caja == null) return;
    final closed = await showCerrarCajaSheet(
      context,
      caja: caja,
      repository: _repo,
    );
    if (closed != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Caja #${closed.id} cerrada. Total esperado: '
            '${MoonveFormatters.money(closed.montoCierreTotalEsperado)}.',
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Control de Cajas'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Caja actual'),
              Tab(text: 'Historial'),
            ],
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _error != null
            ? Center(child: Text(_error!))
            : TabBarView(
                children: [
                  _buildCajaActualTab(context),
                  _buildHistorialTab(context),
                ],
              ),
      ),
    );
  }

  Widget _buildCajaActualTab(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantic = context.semanticColors;
    final caja = _cajaAbierta;

    if (caja == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 68,
                    height: 68,
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Icon(
                      Icons.point_of_sale_rounded,
                      size: 36,
                      color: colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'No hay una caja abierta',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Abre un turno de caja con el monto inicial en efectivo para registrar ventas y controlar ingresos por Efectivo, QR y Transferencia.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 20),
                  FilledButton.icon(
                    onPressed: _abrirCaja,
                    icon: const Icon(Icons.lock_open_rounded),
                    label: const Text('Abrir caja ahora'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Tarjeta principal de estado y monto cierre total esperado
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [colorScheme.primary, colorScheme.secondary],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: colorScheme.onPrimary.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        'CAJA ABIERTA #${caja.id}',
                        style: TextStyle(
                          color: colorScheme.onPrimary,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      MoonveFormatters.dateTime(caja.fechaApertura),
                      style: TextStyle(
                        color: colorScheme.onPrimary.withValues(alpha: 0.9),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Text(
                  'Monto cierre total esperado',
                  style: TextStyle(
                    color: colorScheme.onPrimary.withValues(alpha: 0.85),
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  MoonveFormatters.money(caja.montoCierreTotalEsperado),
                  style: TextStyle(
                    color: colorScheme.onPrimary,
                    fontSize: 28,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'Efectivo esperado en caja: ${MoonveFormatters.money(caja.montoCierreEfectivoEsperado)}'
                  '${caja.usuarioAperturaNombre != null ? ' • @${caja.usuarioAperturaNombre}' : ''}',
                  style: TextStyle(
                    color: colorScheme.onPrimary.withValues(alpha: 0.92),
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Desglose por método de pago + apertura
          Row(
            children: [
              Expanded(
                child: _KpiTile(
                  label: 'Apertura Efectivo',
                  value: MoonveFormatters.money(caja.montoAperturaEfectivo),
                  icon: Icons.lock_open_rounded,
                  accent: colorScheme.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _KpiTile(
                  label: 'Ventas Efectivo',
                  value: MoonveFormatters.money(caja.totalEfectivo),
                  icon: Icons.payments_rounded,
                  accent: semantic.success,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _KpiTile(
                  label: 'Ventas QR',
                  value: MoonveFormatters.money(caja.totalQr),
                  icon: Icons.qr_code_rounded,
                  accent: semantic.info,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _KpiTile(
                  label: 'Transferencia',
                  value: MoonveFormatters.money(caja.totalTransferencia),
                  icon: Icons.account_balance_rounded,
                  accent: colorScheme.secondary,
                ),
              ),
            ],
          ),
          if (caja.totalIngresosManuales > 0 ||
              caja.totalEgresosManuales > 0) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _KpiTile(
                    label: 'Ingresos manuales',
                    value:
                        '+${MoonveFormatters.money(caja.totalIngresosManuales)}',
                    icon: Icons.arrow_downward_rounded,
                    accent: semantic.success,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _KpiTile(
                    label: 'Egresos manuales',
                    value:
                        '-${MoonveFormatters.money(caja.totalEgresosManuales)}',
                    icon: Icons.arrow_upward_rounded,
                    accent: semantic.danger,
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 14),

          // Botones de acción
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _nuevoMovimiento,
                  icon: const Icon(Icons.swap_horiz_rounded),
                  label: const Text('Movimiento'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: colorScheme.error,
                    foregroundColor: colorScheme.onError,
                  ),
                  onPressed: _cerrarCaja,
                  icon: const Icon(Icons.lock_rounded),
                  label: const Text('Cerrar caja'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),

          // Libro financiero unificado (movimientos_caja)
          Text(
            'Movimientos de esta caja',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                FilterChip(
                  label: const Text('Todos'),
                  selected: _metodoFiltro == null,
                  onSelected: (_) {
                    setState(() => _metodoFiltro = null);
                    _load();
                  },
                ),
                for (final m in MetodosPago.individuales) ...[
                  const SizedBox(width: 8),
                  FilterChip(
                    label: Text(MetodosPago.label(m)),
                    selected: _metodoFiltro == m,
                    onSelected: (selected) {
                      setState(() => _metodoFiltro = selected ? m : null);
                      _load();
                    },
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (_movimientosActuales.isEmpty)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  'Aún no hay movimientos registrados en este turno.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: colorScheme.onSurfaceVariant),
                ),
              ),
            )
          else
            ..._movimientosActuales.map(
              (mov) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _MovimientoCajaCard(mov: mov),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildHistorialTab(BuildContext context) {
    final semantic = context.semanticColors;
    final colorScheme = Theme.of(context).colorScheme;

    if (_historial.isEmpty) {
      return const Center(
        child: Text('Aún no existen cierres de caja registrados.'),
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _historial.length,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final c = _historial[index];
          final diff = c.diferenciaEfectivo ?? 0;
          final (diffText, diffColor, diffBg) = diff.abs() < 0.005
              ? ('Exacto', semantic.success, semantic.successContainer)
              : diff > 0
              ? (
                  '+${MoonveFormatters.money(diff)}',
                  semantic.info,
                  semantic.infoContainer,
                )
              : (
                  MoonveFormatters.money(diff),
                  semantic.danger,
                  semantic.dangerContainer,
                );

          return Card(
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      _CajaDetalleScreen(caja: c, repository: _repo),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Caja #${c.id} • ${c.sucursalNombre ?? 'Sucursal'}',
                            style: const TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 15,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: diffBg,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            diffText,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: diffColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Cierre total esperado: ${MoonveFormatters.money(c.montoCierreTotalEsperado)}',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: colorScheme.primary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Efec: ${MoonveFormatters.money(c.totalEfectivo)} • '
                      'QR: ${MoonveFormatters.money(c.totalQr)} • '
                      'Transf: ${MoonveFormatters.money(c.totalTransferencia)}',
                      style: TextStyle(
                        fontSize: 12,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Abierta: ${MoonveFormatters.dateTime(c.fechaApertura)}'
                      '${c.fechaCierre != null ? ' • Cerrada: ${MoonveFormatters.dateTime(c.fechaCierre!)}' : ''}',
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
        },
      ),
    );
  }
}

class _CajaDetalleScreen extends StatefulWidget {
  const _CajaDetalleScreen({
    required this.caja,
    required this.repository,
  });

  final CajaModel caja;
  final CajasRepository repository;

  @override
  State<_CajaDetalleScreen> createState() => _CajaDetalleScreenState();
}

class _CajaDetalleScreenState extends State<_CajaDetalleScreen> {
  List<MovimientoCajaModel> _movimientos = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final movs = await widget.repository.listMovimientosCaja(
      cajaId: widget.caja.id,
    );
    if (!mounted) return;
    setState(() {
      _movimientos = movs;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.caja;
    return Scaffold(
      appBar: AppBar(title: Text('Detalle Caja #${c.id}')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _DetailRow(
                    'Apertura efectivo',
                    MoonveFormatters.money(c.montoAperturaEfectivo),
                  ),
                  _DetailRow(
                    'Ventas Efectivo',
                    MoonveFormatters.money(c.totalEfectivo),
                  ),
                  _DetailRow('Ventas QR', MoonveFormatters.money(c.totalQr)),
                  _DetailRow(
                    'Ventas Transferencia',
                    MoonveFormatters.money(c.totalTransferencia),
                  ),
                  _DetailRow(
                    'Ingresos manuales',
                    MoonveFormatters.money(c.totalIngresosManuales),
                  ),
                  _DetailRow(
                    'Egresos manuales',
                    MoonveFormatters.money(c.totalEgresosManuales),
                  ),
                  const Divider(height: 18),
                  _DetailRow(
                    'Efectivo esperado',
                    MoonveFormatters.money(c.montoCierreEfectivoEsperado),
                    bold: true,
                  ),
                  if (c.montoCierreRealEfectivo != null)
                    _DetailRow(
                      'Efectivo real contado',
                      MoonveFormatters.money(c.montoCierreRealEfectivo!),
                      bold: true,
                    ),
                  _DetailRow(
                    'Total cierre esperado',
                    MoonveFormatters.money(c.montoCierreTotalEsperado),
                    bold: true,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Movimientos del turno (${_movimientos.length})',
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          if (_loading)
            const Center(child: CircularProgressIndicator())
          else if (_movimientos.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Text('Sin movimientos registrados en este turno.'),
              ),
            )
          else
            ..._movimientos.map(
              (m) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _MovimientoCajaCard(mov: m),
              ),
            ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow(this.label, this.value, {this.bold = false});

  final String label;
  final String value;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontWeight: bold ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: accent),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              value,
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MovimientoCajaCard extends StatelessWidget {
  const _MovimientoCajaCard({required this.mov});

  final MovimientoCajaModel mov;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantic = context.semanticColors;
    final color = mov.esIngreso ? semantic.success : semantic.danger;
    final bg = mov.esIngreso
        ? semantic.successContainer
        : semantic.dangerContainer;
    final sign = mov.esIngreso ? '+' : '-';

    return Card(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(
            mov.esIngreso
                ? Icons.arrow_downward_rounded
                : Icons.arrow_upward_rounded,
            color: color,
          ),
        ),
        title: Text(
          mov.descripcion,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Text(
          [
            MetodosPago.label(mov.metodoPago),
            OrigenesMovimientoCaja.label(mov.origen),
            if (mov.numeroRecibo != null) mov.numeroRecibo!,
            MoonveFormatters.dateTime(mov.fechaMovimiento),
          ].join(' • '),
          style: TextStyle(fontSize: 12, color: colorScheme.onSurfaceVariant),
        ),
        trailing: Text(
          '$sign${MoonveFormatters.money(mov.monto)}',
          style: TextStyle(
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../../app/theme/moonve_colors.dart';
import '../../../core/services/data_refresh_notifier.dart';
import '../../../core/utils/formatters.dart';
import '../../auth/presentation/auth_provider.dart';
import '../../cajas/domain/caja_models.dart';
import '../data/ventas_repository.dart';
import '../domain/venta_models.dart';

/// Pantalla de Comprobante / Detalle completo de una Venta.
class VentaDetalleScreen extends StatefulWidget {
  const VentaDetalleScreen({
    super.key,
    required this.ventaId,
    this.repository,
  });

  final int ventaId;
  final VentasRepository? repository;

  @override
  State<VentaDetalleScreen> createState() => _VentaDetalleScreenState();
}

class _VentaDetalleScreenState extends State<VentaDetalleScreen> {
  late final VentasRepository _repo;
  VentaCompletaModel? _completa;
  bool _loading = true;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? VentasRepository();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final data = await _repo.getVentaCompleta(widget.ventaId);
    if (!mounted) return;
    setState(() {
      _completa = data;
      _loading = false;
    });
  }

  Future<void> _confirmAnular() async {
    final motivoCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Anular venta'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Al anular esta venta, las unidades volverán a sus lotes originales y se registrará la devolución en caja.',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: motivoCtrl,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Motivo de anulación *',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Anular venta'),
          ),
        ],
      ),
    );

    final motivo = motivoCtrl.text.trim();
    motivoCtrl.dispose();
    if (confirmed != true || !mounted) return;

    try {
      final actorId = context.read<AuthProvider>().currentUser!.id;
      await _repo.anularVenta(
        actorUserId: actorId,
        ventaId: widget.ventaId,
        motivo: motivo,
      );
      if (!mounted) return;
      final refresh = context.read<DataRefreshNotifier>();
      refresh.notifyInventoryChanged();
      refresh.notifyCajaChanged();
      _changed = true;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Venta anulada. Stock y caja actualizados.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      await _load();
    } on VentasException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), behavior: SnackBarBehavior.floating),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantic = context.semanticColors;
    final completa = _completa;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.of(context).pop(_changed);
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(completa?.venta.numeroRecibo ?? 'Detalle de venta'),
          actions: [
            if (completa != null && completa.venta.estaCompletada)
              IconButton(
                tooltip: 'Anular venta',
                onPressed: _confirmAnular,
                icon: Icon(
                  Icons.cancel_outlined,
                  color: colorScheme.error,
                ),
              ),
          ],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : completa == null
            ? const Center(child: Text('Venta no encontrada.'))
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  completa.venta.numeroRecibo,
                                  style: Theme.of(context).textTheme.titleLarge
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: completa.venta.estaCompletada
                                      ? semantic.successContainer
                                      : semantic.dangerContainer,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  completa.venta.estaCompletada
                                      ? 'Completada'
                                      : 'Anulada',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: completa.venta.estaCompletada
                                        ? semantic.success
                                        : semantic.danger,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Fecha: ${MoonveFormatters.dateTime(completa.venta.fechaVenta)}',
                          ),
                          Text(
                            'Cliente: ${completa.venta.clienteNombre ?? 'Consumidor Final'}',
                          ),
                          Text(
                            'Sucursal: ${completa.venta.sucursalNombre ?? ''} • '
                            'Caja #${completa.venta.cajaId}'
                            '${completa.venta.usuarioNombre != null ? ' • @${completa.venta.usuarioNombre}' : ''}',
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          if (completa.venta.motivoAnulacion != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Motivo anulación: ${completa.venta.motivoAnulacion}',
                              style: TextStyle(
                                color: semantic.danger,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Productos vendidos',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    child: Column(
                      children: [
                        for (var i = 0; i < completa.detalles.length; i++) ...[
                          ListTile(
                            title: Text(
                              completa.detalles[i].productoNombre ?? 'Producto',
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              '${_formatQty(completa.detalles[i].cantidad)} × '
                              '${MoonveFormatters.money(completa.detalles[i].precioVentaUnitario)} '
                              '• Lote: ${completa.detalles[i].codigoLote ?? ''}',
                            ),
                            trailing: Text(
                              MoonveFormatters.money(completa.detalles[i].total),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (i < completa.detalles.length - 1) const Divider(),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          _LineRow(
                            'Subtotal',
                            MoonveFormatters.money(completa.venta.subtotal),
                          ),
                          if (completa.venta.descuentoGlobal > 0)
                            _LineRow(
                              'Descuento global',
                              '-${MoonveFormatters.money(completa.venta.descuentoGlobal)}',
                              color: semantic.warning,
                            ),
                          const Divider(height: 18),
                          _LineRow(
                            'Total cobrado',
                            MoonveFormatters.money(completa.venta.total),
                            bold: true,
                            color: colorScheme.primary,
                          ),
                          if (completa.venta.montoRecibido != null) ...[
                            const SizedBox(height: 6),
                            _LineRow(
                              'Efectivo recibido',
                              MoonveFormatters.money(
                                completa.venta.montoRecibido!,
                              ),
                            ),
                            _LineRow(
                              'Cambio / Vuelto',
                              MoonveFormatters.money(completa.venta.cambioVuelto),
                            ),
                          ],
                          const Divider(height: 18),
                          _LineRow(
                            'Utilidad neta de la venta',
                            MoonveFormatters.money(completa.utilidadNeta),
                            bold: true,
                            color: completa.utilidadNeta >= 0
                                ? semantic.success
                                : semantic.danger,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Pagos registrados en caja (${MetodosPago.label(completa.venta.metodoPago)})',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Card(
                    child: Column(
                      children: [
                        for (var i = 0; i < completa.pagosCaja.length; i++) ...[
                          ListTile(
                            leading: Icon(
                              completa.pagosCaja[i].esIngreso
                                  ? Icons.arrow_downward_rounded
                                  : Icons.arrow_upward_rounded,
                              color: completa.pagosCaja[i].esIngreso
                                  ? semantic.success
                                  : semantic.danger,
                            ),
                            title: Text(completa.pagosCaja[i].descripcion),
                            subtitle: Text(
                              MetodosPago.label(
                                completa.pagosCaja[i].metodoPago,
                              ),
                            ),
                            trailing: Text(
                              '${completa.pagosCaja[i].esIngreso ? '+' : '-'}${MoonveFormatters.money(completa.pagosCaja[i].monto)}',
                              style: TextStyle(
                                fontWeight: FontWeight.w800,
                                color: completa.pagosCaja[i].esIngreso
                                    ? semantic.success
                                    : semantic.danger,
                              ),
                            ),
                          ),
                          if (i < completa.pagosCaja.length - 1) const Divider(),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  String _formatQty(double value) =>
      value == value.roundToDouble() ? value.toInt().toString() : '$value';
}

class _LineRow extends StatelessWidget {
  const _LineRow(
    this.label,
    this.value, {
    this.bold = false,
    this.color,
  });

  final String label;
  final String value;
  final bool bold;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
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
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

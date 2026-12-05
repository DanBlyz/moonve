import 'package:material_ui/material_ui.dart';

import '../../../app/theme/moonve_colors.dart';
import '../../../core/utils/formatters.dart';
import '../data/inventario_repository.dart';
import '../domain/inventario_models.dart';
import 'salida_manual_sheet.dart';

/// Pantalla de Historial de Movimientos / Kardex (`Más` → `Movimientos de Inventario`).
class MovimientosScreen extends StatefulWidget {
  const MovimientosScreen({
    super.key,
    this.inventarioRepo,
    this.productoId,
  });

  final InventarioRepository? inventarioRepo;
  final int? productoId;

  @override
  State<MovimientosScreen> createState() => _MovimientosScreenState();
}

class _MovimientosScreenState extends State<MovimientosScreen> {
  late final InventarioRepository _repo;
  final _searchCtrl = TextEditingController();
  List<MovimientoModel> _movimientos = const [];
  String? _tipoFiltro;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = widget.inventarioRepo ?? InventarioRepository();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await _repo.listMovimientos(
        query: _searchCtrl.text,
        tipoMovimiento: _tipoFiltro,
        productoId: widget.productoId,
      );
      if (!mounted) return;
      setState(() {
        _movimientos = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Error al cargar movimientos: $e';
        _loading = false;
      });
    }
  }

  Future<void> _openSalidaManual() async {
    final saved = await showSalidaManualSheet(
      context,
      inventarioRepo: _repo,
    );
    if (saved == true && mounted) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantic = context.semanticColors;

    return Scaffold(
      appBar: AppBar(title: const Text('Movimientos de Inventario')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openSalidaManual,
        icon: const Icon(Icons.remove_circle_outline_rounded),
        label: const Text('Salida manual'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (_) => _load(),
              decoration: InputDecoration(
                hintText: 'Buscar por producto, lote o motivo...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        onPressed: () {
                          _searchCtrl.clear();
                          _load();
                        },
                        icon: const Icon(Icons.close_rounded),
                      )
                    : null,
              ),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                FilterChip(
                  label: const Text('Todos'),
                  selected: _tipoFiltro == null,
                  onSelected: (_) {
                    setState(() => _tipoFiltro = null);
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                FilterChip(
                  avatar: Icon(
                    Icons.arrow_downward_rounded,
                    size: 16,
                    color: semantic.success,
                  ),
                  label: const Text('Ingresos'),
                  selected: _tipoFiltro == TiposMovimiento.ingreso,
                  onSelected: (_) {
                    setState(() => _tipoFiltro = TiposMovimiento.ingreso);
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                FilterChip(
                  avatar: Icon(
                    Icons.arrow_upward_rounded,
                    size: 16,
                    color: semantic.danger,
                  ),
                  label: const Text('Salidas'),
                  selected: _tipoFiltro == TiposMovimiento.salida,
                  onSelected: (_) {
                    setState(() => _tipoFiltro = TiposMovimiento.salida);
                    _load();
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(child: Text(_error!))
                : _movimientos.isEmpty
                ? const Center(
                    child: Text('No se registran movimientos de inventario.'),
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                      itemCount: _movimientos.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final mov = _movimientos[index];
                        final color = mov.esIngreso
                            ? semantic.success
                            : semantic.danger;
                        final bg = mov.esIngreso
                            ? semantic.successContainer
                            : semantic.dangerContainer;
                        final sign = mov.esIngreso ? '+' : '-';

                        return Card(
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            leading: Container(
                              width: 42,
                              height: 42,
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
                              mov.productoNombre ?? 'Producto',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${MotivosMovimiento.label(mov.motivo)} • ${mov.codigoLote ?? ''}',
                                  ),
                                  Text(
                                    'Lote: ${_formatQty(mov.stockAnteriorLote)} → ${_formatQty(mov.stockPosteriorLote)} • '
                                    'Costo: ${MoonveFormatters.money(mov.precioCompraUnitario)}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  Text(
                                    '${MoonveFormatters.dateTime(mov.fechaMovimiento)}'
                                    '${mov.usuarioNombre != null ? ' • @${mov.usuarioNombre}' : ''}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  if (mov.observaciones != null &&
                                      mov.observaciones!.isNotEmpty)
                                    Text(
                                      mov.observaciones!,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontStyle: FontStyle.italic,
                                        color: colorScheme.onSurfaceVariant,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            trailing: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: bg,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                '$sign${_formatQty(mov.cantidad)}',
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: color,
                                ),
                              ),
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

  String _formatQty(double value) =>
      value == value.roundToDouble() ? value.toInt().toString() : '$value';
}

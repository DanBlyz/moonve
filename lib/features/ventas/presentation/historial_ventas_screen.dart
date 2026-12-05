import 'package:material_ui/material_ui.dart';

import '../../../app/theme/moonve_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../cajas/domain/caja_models.dart';
import '../data/ventas_repository.dart';
import '../domain/venta_models.dart';
import 'venta_detalle_screen.dart';

/// Pantalla de Historial de Ventas (`Más` → `Historial de Ventas` y desde Ventas).
class HistorialVentasScreen extends StatefulWidget {
  const HistorialVentasScreen({super.key, this.repository});

  final VentasRepository? repository;

  @override
  State<HistorialVentasScreen> createState() => _HistorialVentasScreenState();
}

class _HistorialVentasScreenState extends State<HistorialVentasScreen> {
  late final VentasRepository _repo;
  final _searchCtrl = TextEditingController();
  List<VentaModel> _ventas = const [];
  String? _estadoFiltro;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? VentasRepository();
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
      final list = await _repo.listVentas(
        query: _searchCtrl.text,
        estado: _estadoFiltro,
      );
      if (!mounted) return;
      setState(() {
        _ventas = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Error al cargar ventas: $e';
        _loading = false;
      });
    }
  }

  Future<void> _openDetail(VentaModel venta) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute<bool>(
        builder: (_) =>
            VentaDetalleScreen(ventaId: venta.id, repository: _repo),
      ),
    );
    if (changed == true && mounted) {
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantic = context.semanticColors;

    return Scaffold(
      appBar: AppBar(title: const Text('Historial de Ventas')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (_) => _load(),
              decoration: InputDecoration(
                hintText: 'Buscar por recibo (REC-...) o cliente...',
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
                  label: const Text('Todas'),
                  selected: _estadoFiltro == null,
                  onSelected: (_) {
                    setState(() => _estadoFiltro = null);
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('Completadas'),
                  selected: _estadoFiltro == EstadosVenta.completada,
                  onSelected: (_) {
                    setState(() => _estadoFiltro = EstadosVenta.completada);
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                FilterChip(
                  label: const Text('Anuladas'),
                  selected: _estadoFiltro == EstadosVenta.anulada,
                  onSelected: (_) {
                    setState(() => _estadoFiltro = EstadosVenta.anulada);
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
                : _ventas.isEmpty
                ? const Center(child: Text('No hay ventas registradas.'))
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                      itemCount: _ventas.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final v = _ventas[index];
                        return Card(
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            onTap: () => _openDetail(v),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 8,
                            ),
                            leading: Container(
                              width: 42,
                              height: 42,
                              decoration: BoxDecoration(
                                color: v.estaCompletada
                                    ? colorScheme.primaryContainer
                                    : semantic.dangerContainer,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(
                                Icons.receipt_long_rounded,
                                color: v.estaCompletada
                                    ? colorScheme.onPrimaryContainer
                                    : semantic.danger,
                              ),
                            ),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    v.numeroRecibo,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                Text(
                                  MoonveFormatters.money(v.total),
                                  style: TextStyle(
                                    fontWeight: FontWeight.w800,
                                    color: v.estaCompletada
                                        ? colorScheme.primary
                                        : semantic.danger,
                                    decoration: v.estaAnulada
                                        ? TextDecoration.lineThrough
                                        : null,
                                  ),
                                ),
                              ],
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${v.clienteNombre ?? 'Consumidor Final'} • ${MetodosPago.label(v.metodoPago)}',
                                  ),
                                  Text(
                                    '${MoonveFormatters.dateTime(v.fechaVenta)}'
                                    '${v.estaAnulada ? ' • ANULADA' : ''}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: v.estaAnulada
                                          ? semantic.danger
                                          : colorScheme.onSurfaceVariant,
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
      ),
    );
  }
}

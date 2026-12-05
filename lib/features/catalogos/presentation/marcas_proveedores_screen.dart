import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../auth/presentation/auth_provider.dart';
import '../data/catalogos_repository.dart';
import '../domain/catalogos_models.dart';

/// Abre el modal reutilizable de creación/edición de Marca - Proveedor.
Future<MarcaProveedorModel?> showMarcaProveedorFormSheet(
  BuildContext context, {
  CatalogosRepository? repository,
  MarcaProveedorModel? existing,
}) {
  final actorUserId = context.read<AuthProvider>().currentUser!.id;
  return showModalBottomSheet<MarcaProveedorModel>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _MarcaProveedorFormSheet(
      repository: repository ?? CatalogosRepository(),
      actorUserId: actorUserId,
      existing: existing,
    ),
  );
}

/// Pantalla de gestión de Marcas - Proveedores (Módulo 06).
class MarcasProveedoresScreen extends StatefulWidget {
  const MarcasProveedoresScreen({super.key, this.repository});

  final CatalogosRepository? repository;

  @override
  State<MarcasProveedoresScreen> createState() =>
      _MarcasProveedoresScreenState();
}

class _MarcasProveedoresScreenState extends State<MarcasProveedoresScreen> {
  late final CatalogosRepository _repo;
  final _searchCtrl = TextEditingController();
  List<MarcaProveedorModel> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _repo = widget.repository ?? CatalogosRepository();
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
      final list = await _repo.listMarcasProveedores(query: _searchCtrl.text);
      if (!mounted) return;
      setState(() {
        _items = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Error al cargar marcas y proveedores: $e';
        _loading = false;
      });
    }
  }

  Future<void> _openForm({MarcaProveedorModel? item}) async {
    final saved = await showMarcaProveedorFormSheet(
      context,
      repository: _repo,
      existing: item,
    );
    if (saved != null && mounted) {
      await _load();
    }
  }

  Future<void> _confirmDelete(MarcaProveedorModel item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar marca - proveedor'),
        content: Text(
          '¿Deseas eliminar "${item.nombreMarca}" (${item.nombreEmpresa})? '
          'Los productos históricos conservarán la referencia de auditoría.',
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
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    final actorId = context.read<AuthProvider>().currentUser!.id;
    await _repo.softDeleteMarcaProveedor(actorUserId: actorId, id: item.id);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('"${item.nombreMarca}" eliminado.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Marcas - Proveedores')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.add_business_rounded),
        label: const Text('Nueva marca'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (_) => _load(),
              decoration: InputDecoration(
                hintText: 'Buscar por marca, empresa, proveedor o NIT...',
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
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(child: Text(_error!))
                : _items.isEmpty
                ? const Center(
                    child: Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        'Aún no hay marcas ni proveedores registrados.\n'
                        'Registra al menos uno para vincular tus productos.',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                      itemCount: _items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final item = _items[index];
                        return Card(
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            leading: CircleAvatar(
                              backgroundColor: colorScheme.primaryContainer,
                              foregroundColor: colorScheme.onPrimaryContainer,
                              child: const Icon(Icons.local_shipping_rounded),
                            ),
                            title: Text(
                              item.nombreMarca,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${item.nombreEmpresa} • ${item.nombreProveedor}',
                                  ),
                                  if (item.nit != null || item.celular != null)
                                    Text(
                                      [
                                        if (item.nit != null) 'NIT: ${item.nit}',
                                        if (item.celular != null)
                                          'Cel: ${item.celular}',
                                      ].join(' • '),
                                    ),
                                ],
                              ),
                            ),
                            trailing: PopupMenuButton<String>(
                              onSelected: (action) {
                                if (action == 'edit') {
                                  _openForm(item: item);
                                } else if (action == 'delete') {
                                  _confirmDelete(item);
                                }
                              },
                              itemBuilder: (_) => [
                                const PopupMenuItem(
                                  value: 'edit',
                                  child: Row(
                                    children: [
                                      Icon(Icons.edit_outlined, size: 20),
                                      SizedBox(width: 8),
                                      Text('Editar'),
                                    ],
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'delete',
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.delete_outline_rounded,
                                        size: 20,
                                        color: colorScheme.error,
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'Eliminar',
                                        style: TextStyle(
                                          color: colorScheme.error,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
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

class _MarcaProveedorFormSheet extends StatefulWidget {
  const _MarcaProveedorFormSheet({
    required this.repository,
    required this.actorUserId,
    this.existing,
  });

  final CatalogosRepository repository;
  final int actorUserId;
  final MarcaProveedorModel? existing;

  @override
  State<_MarcaProveedorFormSheet> createState() =>
      _MarcaProveedorFormSheetState();
}

class _MarcaProveedorFormSheetState extends State<_MarcaProveedorFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _marcaCtrl;
  late final TextEditingController _empresaCtrl;
  late final TextEditingController _proveedorCtrl;
  late final TextEditingController _celularCtrl;
  late final TextEditingController _nitCtrl;
  late final TextEditingController _direccionCtrl;
  late final TextEditingController _correoCtrl;
  late final TextEditingController _obsCtrl;
  bool _saving = false;
  String? _error;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final m = widget.existing;
    _marcaCtrl = TextEditingController(text: m?.nombreMarca ?? '');
    _empresaCtrl = TextEditingController(text: m?.nombreEmpresa ?? '');
    _proveedorCtrl = TextEditingController(text: m?.nombreProveedor ?? '');
    _celularCtrl = TextEditingController(text: m?.celular ?? '');
    _nitCtrl = TextEditingController(text: m?.nit ?? '');
    _direccionCtrl = TextEditingController(text: m?.direccion ?? '');
    _correoCtrl = TextEditingController(text: m?.correo ?? '');
    _obsCtrl = TextEditingController(text: m?.observaciones ?? '');
  }

  @override
  void dispose() {
    _marcaCtrl.dispose();
    _empresaCtrl.dispose();
    _proveedorCtrl.dispose();
    _celularCtrl.dispose();
    _nitCtrl.dispose();
    _direccionCtrl.dispose();
    _correoCtrl.dispose();
    _obsCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final MarcaProveedorModel saved;
      if (_isEditing) {
        saved = await widget.repository.updateMarcaProveedor(
          actorUserId: widget.actorUserId,
          id: widget.existing!.id,
          nombreMarca: _marcaCtrl.text,
          nombreEmpresa: _empresaCtrl.text,
          nombreProveedor: _proveedorCtrl.text,
          celular: _celularCtrl.text,
          nit: _nitCtrl.text,
          direccion: _direccionCtrl.text,
          correo: _correoCtrl.text,
          observaciones: _obsCtrl.text,
        );
      } else {
        saved = await widget.repository.createMarcaProveedor(
          actorUserId: widget.actorUserId,
          nombreMarca: _marcaCtrl.text,
          nombreEmpresa: _empresaCtrl.text,
          nombreProveedor: _proveedorCtrl.text,
          celular: _celularCtrl.text,
          nit: _nitCtrl.text,
          direccion: _direccionCtrl.text,
          correo: _correoCtrl.text,
          observaciones: _obsCtrl.text,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(saved);
    } on CatalogosException catch (e) {
      setState(() {
        _error = e.message;
        _saving = false;
      });
    } catch (e) {
      setState(() {
        _error = 'Error al guardar: $e';
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final colorScheme = Theme.of(context).colorScheme;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, bottomInset + 20),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _isEditing
                          ? 'Editar marca - proveedor'
                          : 'Nueva marca - proveedor',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (_error != null) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _error!,
                    style: TextStyle(color: colorScheme.onErrorContainer),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _marcaCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nombre de marca *',
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Obligatorio' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _empresaCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nombre de empresa *',
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Obligatorio' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _proveedorCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nombre de proveedor / contacto *',
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Obligatorio' : null,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _celularCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(labelText: 'Celular'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _nitCtrl,
                      decoration: const InputDecoration(labelText: 'NIT'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _direccionCtrl,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(labelText: 'Dirección'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _correoCtrl,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'Correo'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _obsCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Observaciones (ej. días de entrega)',
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_rounded),
                label: Text(_isEditing ? 'Guardar cambios' : 'Guardar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

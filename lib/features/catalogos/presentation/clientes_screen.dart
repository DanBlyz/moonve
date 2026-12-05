import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../auth/presentation/auth_provider.dart';
import '../data/catalogos_repository.dart';
import '../domain/catalogos_models.dart';

/// Abre el modal reutilizable de creación/edición de Cliente.
///
/// Devuelve el [ClienteModel] guardado o `null` si se canceló.
Future<ClienteModel?> showClienteFormSheet(
  BuildContext context, {
  CatalogosRepository? repository,
  ClienteModel? existing,
}) {
  final actorUserId = context.read<AuthProvider>().currentUser!.id;
  return showModalBottomSheet<ClienteModel>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _ClienteFormSheet(
      repository: repository ?? CatalogosRepository(),
      actorUserId: actorUserId,
      existing: existing,
    ),
  );
}

/// Pantalla de gestión de Clientes (Módulo 06).
class ClientesScreen extends StatefulWidget {
  const ClientesScreen({super.key, this.repository});

  final CatalogosRepository? repository;

  @override
  State<ClientesScreen> createState() => _ClientesScreenState();
}

class _ClientesScreenState extends State<ClientesScreen> {
  late final CatalogosRepository _repo;
  final _searchCtrl = TextEditingController();
  List<ClienteModel> _clientes = const [];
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
      final list = await _repo.listClientes(query: _searchCtrl.text);
      if (!mounted) return;
      setState(() {
        _clientes = list;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Error al cargar clientes: $e';
        _loading = false;
      });
    }
  }

  Future<void> _openForm({ClienteModel? cliente}) async {
    final saved = await showClienteFormSheet(
      context,
      repository: _repo,
      existing: cliente,
    );
    if (saved != null && mounted) {
      await _load();
    }
  }

  Future<void> _confirmDelete(ClienteModel cliente) async {
    if (cliente.isConsumidorFinal) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar cliente'),
        content: Text(
          '¿Deseas eliminar a ${cliente.nombreCompleto}? '
          'Se conservará el historial en ventas anteriores.',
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
    try {
      final actorId = context.read<AuthProvider>().currentUser!.id;
      await _repo.softDeleteCliente(actorUserId: actorId, id: cliente.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Cliente ${cliente.nombreCompleto} eliminado.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      await _load();
    } on CatalogosException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.message), behavior: SnackBarBehavior.floating),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Clientes')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openForm(),
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Nuevo cliente'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _searchCtrl,
              onChanged: (_) => _load(),
              decoration: InputDecoration(
                hintText: 'Buscar por nombre, cédula/NIT o celular...',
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
                : _clientes.isEmpty
                ? const Center(child: Text('No se encontraron clientes.'))
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                      itemCount: _clientes.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final c = _clientes[index];
                        return Card(
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            leading: CircleAvatar(
                              backgroundColor: colorScheme.primaryContainer,
                              foregroundColor: colorScheme.onPrimaryContainer,
                              child: Icon(
                                c.isConsumidorFinal
                                    ? Icons.groups_rounded
                                    : Icons.person_rounded,
                              ),
                            ),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    c.nombreCompleto,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (c.isConsumidorFinal)
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colorScheme.primaryContainer,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      'Por defecto',
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: colorScheme.onPrimaryContainer,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (c.cedulaONit != null &&
                                      c.cedulaONit!.isNotEmpty)
                                    Text('CI / NIT: ${c.cedulaONit}'),
                                  if (c.celular != null &&
                                      c.celular!.isNotEmpty)
                                    Text('Cel: ${c.celular}'),
                                  if (c.direccion != null &&
                                      c.direccion!.isNotEmpty)
                                    Text(c.direccion!),
                                ],
                              ),
                            ),
                            trailing: PopupMenuButton<String>(
                              onSelected: (action) {
                                if (action == 'edit') {
                                  _openForm(cliente: c);
                                } else if (action == 'delete') {
                                  _confirmDelete(c);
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
                                if (!c.isConsumidorFinal)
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

class _ClienteFormSheet extends StatefulWidget {
  const _ClienteFormSheet({
    required this.repository,
    required this.actorUserId,
    this.existing,
  });

  final CatalogosRepository repository;
  final int actorUserId;
  final ClienteModel? existing;

  @override
  State<_ClienteFormSheet> createState() => _ClienteFormSheetState();
}

class _ClienteFormSheetState extends State<_ClienteFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nombresCtrl;
  late final TextEditingController _paternoCtrl;
  late final TextEditingController _maternoCtrl;
  late final TextEditingController _cedulaNitCtrl;
  late final TextEditingController _celularCtrl;
  late final TextEditingController _direccionCtrl;
  bool _saving = false;
  String? _error;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final c = widget.existing;
    _nombresCtrl = TextEditingController(text: c?.nombres ?? '');
    _paternoCtrl = TextEditingController(text: c?.apellidoPaterno ?? '');
    _maternoCtrl = TextEditingController(text: c?.apellidoMaterno ?? '');
    _cedulaNitCtrl = TextEditingController(text: c?.cedulaONit ?? '');
    _celularCtrl = TextEditingController(text: c?.celular ?? '');
    _direccionCtrl = TextEditingController(text: c?.direccion ?? '');
  }

  @override
  void dispose() {
    _nombresCtrl.dispose();
    _paternoCtrl.dispose();
    _maternoCtrl.dispose();
    _cedulaNitCtrl.dispose();
    _celularCtrl.dispose();
    _direccionCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final ClienteModel saved;
      if (_isEditing) {
        saved = await widget.repository.updateCliente(
          actorUserId: widget.actorUserId,
          id: widget.existing!.id,
          nombres: _nombresCtrl.text,
          apellidoPaterno: _paternoCtrl.text,
          apellidoMaterno: _maternoCtrl.text,
          cedulaONit: _cedulaNitCtrl.text,
          celular: _celularCtrl.text,
          direccion: _direccionCtrl.text,
        );
      } else {
        saved = await widget.repository.createCliente(
          actorUserId: widget.actorUserId,
          nombres: _nombresCtrl.text,
          apellidoPaterno: _paternoCtrl.text,
          apellidoMaterno: _maternoCtrl.text,
          cedulaONit: _cedulaNitCtrl.text,
          celular: _celularCtrl.text,
          direccion: _direccionCtrl.text,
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
        _error = 'Error al guardar cliente: $e';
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
                      _isEditing ? 'Editar cliente' : 'Registrar cliente',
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
                controller: _nombresCtrl,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Nombres *'),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Obligatorio' : null,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _paternoCtrl,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Apellido paterno',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _maternoCtrl,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Apellido materno',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _cedulaNitCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Cédula o NIT',
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextFormField(
                      controller: _celularCtrl,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(labelText: 'Celular'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _direccionCtrl,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Dirección (opcional)',
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: const Icon(Icons.save_rounded),
                label: Text(_isEditing ? 'Guardar cambios' : 'Guardar cliente'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

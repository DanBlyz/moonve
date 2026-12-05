import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../data/auth_repository.dart';
import '../domain/usuario_model.dart';
import 'auth_provider.dart';

/// Pantalla de gestión y registro de usuarios.
///
/// Regla estricta (`ADR-003`): accesible únicamente para el usuario raíz (`id = 1`).
class UsuariosScreen extends StatefulWidget {
  const UsuariosScreen({super.key});

  @override
  State<UsuariosScreen> createState() => _UsuariosScreenState();
}

class _UsuariosScreenState extends State<UsuariosScreen> {
  final _searchController = TextEditingController();
  List<UsuarioModel> _usuarios = const [];
  List<SucursalOption> _sucursales = const [];
  bool _isLoading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final repo = context.read<AuthProvider>().repository;
      final results = await Future.wait([
        repo.listUsers(query: _searchController.text),
        repo.listActiveSucursales(),
      ]);
      if (!mounted) return;
      setState(() {
        _usuarios = results[0] as List<UsuarioModel>;
        _sucursales = results[1] as List<SucursalOption>;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'No se pudo cargar usuarios: $e';
        _isLoading = false;
      });
    }
  }

  Future<void> _openUserForm({UsuarioModel? usuario}) async {
    final auth = context.read<AuthProvider>();
    if (!auth.isRootAdmin) return;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _UsuarioFormSheet(
        repository: auth.repository,
        actorUserId: auth.currentUser!.id,
        sucursales: _sucursales,
        existingUser: usuario,
      ),
    );

    if (saved == true && mounted) {
      await _loadData();
      if (usuario != null && usuario.id == auth.currentUser?.id && mounted) {
        await auth.refreshCurrentUser();
      }
    }
  }

  Future<void> _confirmDelete(UsuarioModel usuario) async {
    final auth = context.read<AuthProvider>();
    if (!auth.isRootAdmin || usuario.isRootAdmin) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Eliminar usuario'),
        content: Text(
          '¿Deseas desactivar a ${usuario.nombreCompleto} (@${usuario.nombreUsuario})? '
          'Se conservará el historial de auditoría.',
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
      await auth.repository.softDeleteUser(
        actorUserId: auth.currentUser!.id,
        targetUserId: usuario.id,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Usuario @${usuario.nombreUsuario} eliminado.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
      await _loadData();
    } on AuthException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.message),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final colorScheme = Theme.of(context).colorScheme;

    if (!auth.isRootAdmin) {
      return Scaffold(
        appBar: AppBar(title: const Text('Usuarios')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.lock_person_rounded,
                      size: 48,
                      color: colorScheme.error,
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Acceso restringido',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Solo el usuario administrador inicial (id = 1) puede gestionar usuarios.',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Usuarios'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openUserForm(),
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Nuevo usuario'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _searchController,
              onChanged: (_) => _loadData(),
              decoration: InputDecoration(
                hintText: 'Buscar por nombre, usuario o cédula...',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _searchController.text.isNotEmpty
                    ? IconButton(
                        onPressed: () {
                          _searchController.clear();
                          _loadData();
                        },
                        icon: const Icon(Icons.close_rounded),
                      )
                    : null,
              ),
            ),
          ),
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                ? Center(child: Text(_error!))
                : _usuarios.isEmpty
                ? const Center(
                    child: Text('No se encontraron usuarios registrados.'),
                  )
                : RefreshIndicator(
                    onRefresh: _loadData,
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                      itemCount: _usuarios.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, index) {
                        final user = _usuarios[index];
                        return Card(
                          child: ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            leading: CircleAvatar(
                              backgroundColor: colorScheme.primaryContainer,
                              foregroundColor: colorScheme.onPrimaryContainer,
                              child: Text(
                                user.nombres.isNotEmpty
                                    ? user.nombres[0].toUpperCase()
                                    : 'U',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            title: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    user.nombreCompleto,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (user.isRootAdmin)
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
                                      'Admin',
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
                                  Text('@${user.nombreUsuario} • CI: ${user.cedula}'),
                                  if (user.celular != null &&
                                      user.celular!.isNotEmpty)
                                    Text('Cel: ${user.celular}'),
                                ],
                              ),
                            ),
                            trailing: PopupMenuButton<String>(
                              onSelected: (action) {
                                if (action == 'edit') {
                                  _openUserForm(usuario: user);
                                } else if (action == 'delete') {
                                  _confirmDelete(user);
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
                                if (!user.isRootAdmin)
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

class _UsuarioFormSheet extends StatefulWidget {
  const _UsuarioFormSheet({
    required this.repository,
    required this.actorUserId,
    required this.sucursales,
    this.existingUser,
  });

  final AuthRepository repository;
  final int actorUserId;
  final List<SucursalOption> sucursales;
  final UsuarioModel? existingUser;

  @override
  State<_UsuarioFormSheet> createState() => _UsuarioFormSheetState();
}

class _UsuarioFormSheetState extends State<_UsuarioFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nombresCtrl;
  late final TextEditingController _paternoCtrl;
  late final TextEditingController _maternoCtrl;
  late final TextEditingController _cedulaCtrl;
  late final TextEditingController _celularCtrl;
  late final TextEditingController _usernameCtrl;
  final _passwordCtrl = TextEditingController();

  int? _sucursalId;
  bool _obscurePassword = true;
  bool _isSaving = false;
  String? _error;

  bool get _isEditing => widget.existingUser != null;

  @override
  void initState() {
    super.initState();
    final u = widget.existingUser;
    _nombresCtrl = TextEditingController(text: u?.nombres ?? '');
    _paternoCtrl = TextEditingController(text: u?.apellidoPaterno ?? '');
    _maternoCtrl = TextEditingController(text: u?.apellidoMaterno ?? '');
    _cedulaCtrl = TextEditingController(text: u?.cedula ?? '');
    _celularCtrl = TextEditingController(text: u?.celular ?? '');
    _usernameCtrl = TextEditingController(text: u?.nombreUsuario ?? '');
    _sucursalId = u?.sucursalId ??
        (widget.sucursales.isNotEmpty ? widget.sucursales.first.id : null);
  }

  @override
  void dispose() {
    _nombresCtrl.dispose();
    _paternoCtrl.dispose();
    _maternoCtrl.dispose();
    _cedulaCtrl.dispose();
    _celularCtrl.dispose();
    _usernameCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _isSaving = true;
      _error = null;
    });

    try {
      if (_isEditing) {
        await widget.repository.updateUser(
          actorUserId: widget.actorUserId,
          targetUserId: widget.existingUser!.id,
          nombres: _nombresCtrl.text,
          apellidoPaterno: _paternoCtrl.text,
          apellidoMaterno: _maternoCtrl.text,
          cedula: _cedulaCtrl.text,
          celular: _celularCtrl.text,
          nombreUsuario: _usernameCtrl.text,
          newPassword: _passwordCtrl.text.isEmpty ? null : _passwordCtrl.text,
          sucursalId: _sucursalId,
        );
      } else {
        await widget.repository.createUser(
          actorUserId: widget.actorUserId,
          nombres: _nombresCtrl.text,
          apellidoPaterno: _paternoCtrl.text,
          apellidoMaterno: _maternoCtrl.text,
          cedula: _cedulaCtrl.text,
          celular: _celularCtrl.text,
          nombreUsuario: _usernameCtrl.text,
          password: _passwordCtrl.text,
          sucursalId: _sucursalId,
        );
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } on AuthException catch (e) {
      setState(() {
        _error = e.message;
        _isSaving = false;
      });
    } catch (e) {
      setState(() {
        _error = 'Error al guardar usuario: $e';
        _isSaving = false;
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
                      _isEditing ? 'Editar usuario' : 'Registrar usuario',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).pop(false),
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
                        labelText: 'Apellido paterno *',
                      ),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Obligatorio'
                          : null,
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
                      controller: _cedulaCtrl,
                      decoration: const InputDecoration(labelText: 'Cédula *'),
                      validator: (v) => (v == null || v.trim().isEmpty)
                          ? 'Obligatorio'
                          : null,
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
              if (widget.sucursales.isNotEmpty) ...[
                DropdownButtonFormField<int>(
                  initialValue: _sucursalId,
                  decoration: const InputDecoration(labelText: 'Sucursal'),
                  items: widget.sucursales
                      .map(
                        (s) => DropdownMenuItem<int>(
                          value: s.id,
                          child: Text(s.nombre),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setState(() => _sucursalId = value),
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _usernameCtrl,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Nombre de usuario (login) *',
                  prefixIcon: Icon(Icons.alternate_email_rounded),
                ),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Obligatorio' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _passwordCtrl,
                obscureText: _obscurePassword,
                decoration: InputDecoration(
                  labelText: _isEditing
                      ? 'Nueva contraseña (opcional)'
                      : 'Contraseña *',
                  prefixIcon: const Icon(Icons.lock_outline_rounded),
                  suffixIcon: IconButton(
                    onPressed: () =>
                        setState(() => _obscurePassword = !_obscurePassword),
                    icon: Icon(
                      _obscurePassword
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined,
                    ),
                  ),
                ),
                validator: (v) {
                  if (!_isEditing && (v == null || v.isEmpty)) {
                    return 'Obligatorio';
                  }
                  if (v != null && v.isNotEmpty && v.length < 4) {
                    return 'Mínimo 4 caracteres';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: _isSaving ? null : _save,
                icon: _isSaving
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colorScheme.onPrimary,
                        ),
                      )
                    : const Icon(Icons.save_rounded),
                label: Text(_isEditing ? 'Guardar cambios' : 'Registrar usuario'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

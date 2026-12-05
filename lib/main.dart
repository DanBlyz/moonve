import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'core/database/database_factory_init.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  initializeDatabaseFactory();
  runApp(const MoonveApp());
}

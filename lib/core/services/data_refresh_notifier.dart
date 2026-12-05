import 'package:material_ui/material_ui.dart';

/// Notificador ligero para refrescar vistas reactivas cuando cambia el
/// inventario, precios, caja o ventas en otra pestaña.
class DataRefreshNotifier extends ChangeNotifier {
  int _inventoryVersion = 0;
  int _cajaVersion = 0;

  int get inventoryVersion => _inventoryVersion;
  int get cajaVersion => _cajaVersion;

  void notifyInventoryChanged() {
    _inventoryVersion++;
    notifyListeners();
  }

  void notifyCajaChanged() {
    _cajaVersion++;
    notifyListeners();
  }
}

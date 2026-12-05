import 'package:intl/intl.dart';

/// Utilidades de formato para moneda local (Bs), cantidades y fechas.
abstract final class MoonveFormatters {
  static const String monedaSimbolo = 'Bs';

  static final NumberFormat _moneyFormat = NumberFormat('#,##0.00', 'en_US');
  static final DateFormat _dateFormat = DateFormat('dd/MM/yyyy');
  static final DateFormat _dateTimeFormat = DateFormat('dd/MM/yyyy HH:mm');

  /// Formatea un monto monetario en Bolivianos (ej. `Bs 125.50`).
  static String money(num value) => '$monedaSimbolo ${_moneyFormat.format(value)}';

  /// Redondea importes a 2 decimales evitando ruido de punto flotante.
  static double roundMoney(double value) => (value * 100).roundToDouble() / 100;

  /// Formatea una fecha (`dd/MM/yyyy`).
  static String date(DateTime value) => _dateFormat.format(value);

  /// Formatea fecha y hora (`dd/MM/yyyy HH:mm`).
  static String dateTime(DateTime value) => _dateTimeFormat.format(value);
}

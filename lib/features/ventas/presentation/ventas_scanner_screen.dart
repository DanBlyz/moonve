import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../app/theme/moonve_colors.dart';
import '../../../core/utils/formatters.dart';
import '../../productos/data/productos_repository.dart';
import '../../productos/domain/producto_model.dart';
import '../domain/venta_models.dart';

/// Pantalla de escaneo continuo multi-producto para Ventas.
///
/// Permite escanear varios productos seguidos sin salir de la cámara, buscar
/// manualmente productos no reconocidos en la misma pantalla y ver el carrito
/// acumulado en vivo antes de volver a `VentasScreen` para cobrar.
class VentasScannerScreen extends StatefulWidget {
  const VentasScannerScreen({
    super.key,
    required this.initialCart,
    required this.productosRepo,
  });

  final List<CartItemModel> initialCart;
  final ProductosRepository productosRepo;

  @override
  State<VentasScannerScreen> createState() => _VentasScannerScreenState();
}

class _VentasScannerScreenState extends State<VentasScannerScreen> {
  final MobileScannerController _scannerController = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
  );
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  late final List<CartItemModel> _cart;
  List<ProductoModel> _searchResults = const [];

  bool _scannerPaused = false;
  bool _processingBarcode = false;
  String? _lastScannedCode;
  DateTime? _lastScannedAt;

  String? _feedbackText;
  _FeedbackKind _feedbackKind = _FeedbackKind.info;

  static const Duration _sameCodeCooldown = Duration(milliseconds: 1500);
  static const Duration _anyCodeCooldown = Duration(milliseconds: 600);

  @override
  void initState() {
    super.initState();
    _cart = List<CartItemModel>.from(widget.initialCart);
  }

  @override
  void dispose() {
    _scannerController.dispose();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  double get _subtotal => MoonveFormatters.roundMoney(
    _cart.fold<double>(0, (sum, item) => sum + item.subtotal),
  );

  double get _totalUnidades =>
      _cart.fold<double>(0, (sum, item) => sum + item.cantidad);

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_scannerPaused || _processingBarcode) return;

    String? detectedCode;
    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue?.trim();
      if (raw != null && raw.isNotEmpty) {
        detectedCode = raw;
        break;
      }
    }
    if (detectedCode == null) return;

    final now = DateTime.now();
    if (_lastScannedAt != null) {
      final elapsed = now.difference(_lastScannedAt!);
      if (detectedCode == _lastScannedCode && elapsed < _sameCodeCooldown) {
        return;
      }
      if (elapsed < _anyCodeCooldown) {
        return;
      }
    }

    _processingBarcode = true;
    _lastScannedCode = detectedCode;
    _lastScannedAt = now;

    try {
      final product = await widget.productosRepo.findByBarcode(detectedCode);
      if (!mounted) return;

      if (product == null) {
        HapticFeedback.heavyImpact();
        setState(() {
          _feedbackKind = _FeedbackKind.warning;
          _feedbackText =
              'Código "$detectedCode" no reconocido. Búscalo manualmente abajo.';
        });
        return;
      }

      _addProductToCart(product, fromScanner: true);
    } finally {
      _processingBarcode = false;
    }
  }

  void _addProductToCart(ProductoModel product, {bool fromScanner = false}) {
    if (product.stockActual <= 0) {
      if (fromScanner) HapticFeedback.heavyImpact();
      setState(() {
        _feedbackKind = _FeedbackKind.danger;
        _feedbackText = '"${product.nombre}" no tiene stock disponible.';
      });
      return;
    }

    final idx = _cart.indexWhere((item) => item.producto.id == product.id);
    if (idx >= 0) {
      final nextQty = _cart[idx].cantidad + 1;
      if (nextQty > product.stockActual) {
        if (fromScanner) HapticFeedback.heavyImpact();
        setState(() {
          _feedbackKind = _FeedbackKind.warning;
          _feedbackText =
              'Stock máximo para "${product.nombre}": ${_formatQty(product.stockActual)}.';
        });
        return;
      }
      if (fromScanner) HapticFeedback.mediumImpact();
      setState(() {
        _cart[idx] = _cart[idx].copyWith(producto: product, cantidad: nextQty);
        _feedbackKind = _FeedbackKind.success;
        _feedbackText =
            'Agregado: ${product.nombre} (x${_formatQty(nextQty)}) • ${MoonveFormatters.money(product.precioVenta)}';
      });
    } else {
      if (fromScanner) HapticFeedback.mediumImpact();
      setState(() {
        _cart.insert(0, CartItemModel(producto: product, cantidad: 1));
        _feedbackKind = _FeedbackKind.success;
        _feedbackText =
            'Agregado: ${product.nombre} (x1) • ${MoonveFormatters.money(product.precioVenta)}';
      });
    }
  }

  void _updateQuantity(int index, double nuevaCantidad) {
    final item = _cart[index];
    if (nuevaCantidad <= 0) {
      setState(() => _cart.removeAt(index));
      return;
    }
    if (nuevaCantidad > item.producto.stockActual) {
      setState(() {
        _feedbackKind = _FeedbackKind.warning;
        _feedbackText =
            'Stock máximo para "${item.producto.nombre}": ${_formatQty(item.producto.stockActual)}.';
      });
      return;
    }
    setState(() {
      _cart[index] = item.copyWith(cantidad: nuevaCantidad);
    });
  }

  Future<void> _searchManual(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      setState(() => _searchResults = const []);
      return;
    }
    final list = await widget.productosRepo.listProductos(query: trimmed);
    if (!mounted) return;
    setState(() => _searchResults = list);
  }

  Future<void> _togglePause() async {
    setState(() => _scannerPaused = !_scannerPaused);
    if (_scannerPaused) {
      await _scannerController.stop();
    } else {
      await _scannerController.start();
    }
  }

  void _finishAndReturnCart() {
    Navigator.of(context).pop(List<CartItemModel>.from(_cart));
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final semantic = context.semanticColors;
    final keyboardOpen = MediaQuery.of(context).viewInsets.bottom > 0;
    final showingSearch = _searchCtrl.text.trim().isNotEmpty;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _finishAndReturnCart();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: 'Volver al carrito',
            onPressed: _finishAndReturnCart,
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          title: const Text('Escaneo continuo'),
          actions: [
            IconButton(
              tooltip: _scannerPaused ? 'Reanudar cámara' : 'Pausar cámara',
              onPressed: _togglePause,
              icon: Icon(
                _scannerPaused
                    ? Icons.play_arrow_rounded
                    : Icons.pause_rounded,
              ),
            ),
            IconButton(
              tooltip: 'Linterna',
              onPressed: () => _scannerController.toggleTorch(),
              icon: const Icon(Icons.flash_on_rounded),
            ),
            IconButton(
              tooltip: 'Cambiar cámara',
              onPressed: () => _scannerController.switchCamera(),
              icon: const Icon(Icons.cameraswitch_rounded),
            ),
          ],
        ),
        body: Column(
          children: [
            // 1. Área de cámara continua (se compacta cuando el teclado está abierto para buscar)
            AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              height: keyboardOpen ? 110 : 220,
              width: double.infinity,
              color: colorScheme.surfaceContainerHighest,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (_scannerPaused)
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.pause_circle_outline_rounded,
                            size: 40,
                            color: colorScheme.primary,
                          ),
                          const SizedBox(height: 6),
                          const Text('Escáner en pausa'),
                        ],
                      ),
                    )
                  else
                    MobileScanner(
                      controller: _scannerController,
                      onDetect: _onDetect,
                      errorBuilder: (context, error) {
                        return Center(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.videocam_off_rounded,
                                  size: 36,
                                  color: colorScheme.primary,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Cámara no disponible. Usa la búsqueda manual abajo.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: colorScheme.onSurfaceVariant,
                                    fontSize: 13,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  if (!_scannerPaused && !keyboardOpen)
                    IgnorePointer(
                      child: Center(
                        child: Container(
                          width: 240,
                          height: 110,
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: colorScheme.primary,
                              width: 2.5,
                            ),
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                      ),
                    ),
                  if (_feedbackText != null)
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 8,
                      child: _FeedbackBanner(
                        text: _feedbackText!,
                        kind: _feedbackKind,
                        semantic: semantic,
                      ),
                    ),
                ],
              ),
            ),

            // 2. Búsqueda manual integrada (por si un código no se reconoce o no tiene código)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
              child: TextField(
                controller: _searchCtrl,
                focusNode: _searchFocus,
                onChanged: _searchManual,
                decoration: InputDecoration(
                  hintText: 'Buscar producto manualmente (nombre o código)...',
                  prefixIcon: const Icon(Icons.search_rounded),
                  isDense: true,
                  suffixIcon: showingSearch
                      ? IconButton(
                          onPressed: () {
                            _searchCtrl.clear();
                            _searchManual('');
                          },
                          icon: const Icon(Icons.close_rounded),
                        )
                      : null,
                ),
              ),
            ),

            // 3. Resultados de búsqueda manual o lista de productos ya adjuntados al carrito
            Expanded(
              child: showingSearch
                  ? _buildManualResults(colorScheme, semantic)
                  : _buildAttachedCartList(colorScheme),
            ),

            // 4. Barra inferior fija para finalizar y ver todo en Ventas
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  border: Border(top: BorderSide(color: colorScheme.outline)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${_cart.length} prod. • ${_formatQty(_totalUnidades)} unid.',
                            style: TextStyle(
                              fontSize: 12,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            MoonveFormatters.money(_subtotal),
                            style: Theme.of(context).textTheme.titleLarge
                                ?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  color: colorScheme.primary,
                                ),
                          ),
                        ],
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: _finishAndReturnCart,
                      icon: const Icon(Icons.shopping_cart_checkout_rounded),
                      label: Text(
                        _cart.isEmpty
                            ? 'Volver'
                            : 'Ver carrito (${_cart.length})',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildManualResults(
    ColorScheme colorScheme,
    MoonveSemanticColors semantic,
  ) {
    if (_searchResults.isEmpty) {
      return const Center(
        child: Text('No se encontraron productos con esa búsqueda.'),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      itemCount: _searchResults.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        final p = _searchResults[index];
        final inCart = _cart.where((i) => i.producto.id == p.id);
        final qtyInCart = inCart.isNotEmpty ? inCart.first.cantidad : 0.0;

        return Card(
          child: ListTile(
            dense: true,
            title: Text(
              p.nombre,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            subtitle: Text(
              '${MoonveFormatters.money(p.precioVenta)} • Stock: ${_formatQty(p.stockActual)}'
              '${qtyInCart > 0 ? ' • En carrito: x${_formatQty(qtyInCart)}' : ''}',
              style: TextStyle(
                color: p.isSinStock
                    ? semantic.danger
                    : colorScheme.onSurfaceVariant,
              ),
            ),
            trailing: FilledButton.tonalIcon(
              onPressed: p.isSinStock
                  ? null
                  : () {
                      _addProductToCart(p);
                      _searchCtrl.clear();
                      _searchManual('');
                      _searchFocus.unfocus();
                    },
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Adjuntar'),
            ),
          ),
        );
      },
    );
  }

  Widget _buildAttachedCartList(ColorScheme colorScheme) {
    if (_cart.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Text(
            'Apunta la cámara a los códigos de barras para ir agregando productos al carrito, o búscalos manualmente arriba.',
            textAlign: TextAlign.center,
            style: TextStyle(color: colorScheme.onSurfaceVariant),
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      itemCount: _cart.length,
      separatorBuilder: (_, _) => const SizedBox(height: 6),
      itemBuilder: (context, index) {
        final item = _cart[index];
        return Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.producto.nombre,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        '${MoonveFormatters.money(item.producto.precioVenta)} c/u',
                        style: TextStyle(
                          fontSize: 12,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _updateQuantity(index, item.cantidad - 1),
                  icon: const Icon(Icons.remove_circle_outline_rounded),
                ),
                Text(
                  _formatQty(item.cantidad),
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _updateQuantity(index, item.cantidad + 1),
                  icon: const Icon(Icons.add_circle_outline_rounded),
                ),
                SizedBox(
                  width: 72,
                  child: Text(
                    MoonveFormatters.money(item.subtotal),
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: colorScheme.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  String _formatQty(double value) =>
      value == value.roundToDouble() ? value.toInt().toString() : '$value';
}

enum _FeedbackKind { success, warning, danger, info }

class _FeedbackBanner extends StatelessWidget {
  const _FeedbackBanner({
    required this.text,
    required this.kind,
    required this.semantic,
  });

  final String text;
  final _FeedbackKind kind;
  final MoonveSemanticColors semantic;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, icon) = switch (kind) {
      _FeedbackKind.success => (
        semantic.successContainer,
        semantic.success,
        Icons.check_circle_rounded,
      ),
      _FeedbackKind.warning => (
        semantic.warningContainer,
        semantic.warning,
        Icons.warning_amber_rounded,
      ),
      _FeedbackKind.danger => (
        semantic.dangerContainer,
        semantic.danger,
        Icons.error_rounded,
      ),
      _FeedbackKind.info => (
        semantic.infoContainer,
        semantic.info,
        Icons.info_rounded,
      ),
    };

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: bg.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

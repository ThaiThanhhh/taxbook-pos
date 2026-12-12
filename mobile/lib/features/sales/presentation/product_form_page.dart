import 'dart:async';

import 'package:dt13_pos/core/db/app_database_provider.dart';
import 'package:dt13_pos/core/ports/id_generator.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/utils/app_logger.dart';
import 'package:dt13_pos/core/utils/system_clock.dart';
import 'package:dt13_pos/core/utils/uuid_v7_id_generator.dart';
import 'package:dt13_pos/core/widgets/app_text_field.dart';
import 'package:dt13_pos/core/widgets/empty_state.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:dt13_pos/features/sales/data/product_form_store.dart';
import 'package:dt13_pos/features/sales/domain/product_form_state.dart';
import 'package:dt13_pos/features/sales/presentation/sales_products_provider.dart';
import 'package:dt13_pos/features/sales/presentation/widgets/sync_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

enum _Phase { loading, empty, error, ready }

/// Thêm hoặc sửa sản phẩm (M-21). Lưu SQLite, dùng được khi mất mạng.
///
/// [productId] null = thêm mới. Có id = nạp sẵn. Ẩn món cần xác nhận.
class ProductFormPage extends ConsumerStatefulWidget {
  const ProductFormPage({this.productId, this.store, this.ids, super.key});

  final String? productId;

  /// Null thì mở [ProductRepository] từ DB của app.
  final ProductFormStore? store;
  final IdGenerator? ids;

  static const Key nameFieldKey = ValueKey('product-name');
  static const Key barcodeFieldKey = ValueKey('product-barcode');
  static const Key priceKey = ValueKey('product-price');
  static const Key saveButtonKey = ValueKey('product-save');
  static const Key hideButtonKey = ValueKey('product-hide');
  static const Key hideConfirmKey = ValueKey('product-hide-confirm');
  static const Key hideCancelKey = ValueKey('product-hide-cancel');

  static const String createTitle = 'Thêm sản phẩm';
  static const String editTitle = 'Sửa sản phẩm';
  static const String emptyTitle = 'Không thấy sản phẩm';
  static const String emptyMessage = 'Món này không có trên máy.';
  static const String errorMessage = 'Không đọc được sản phẩm trên máy.';
  static const String savedMessage = 'Đã lưu trên máy.';
  static const String saveFailedMessage = 'Chưa lưu được. Bấm Lưu để thử lại.';
  static const String hiddenMessage = 'Đã ẩn. Món không còn trên màn bán.';
  static const String hideFailedMessage = 'Chưa ẩn được. Bấm lại để thử.';
  static const String hiddenNote = 'Đang ẩn — không hiện trên màn bán.';

  @override
  ConsumerState<ProductFormPage> createState() => _ProductFormPageState();
}

class _ProductFormPageState extends ConsumerState<ProductFormPage> {
  late ProductFormStore _store;
  late TextEditingController _name;
  late TextEditingController _barcode;
  late IdGenerator _ids;

  _Phase _phase = _Phase.loading;
  int? _price;
  String _unit = ProductFormRules.units.first;
  bool _active = true;
  bool _submitted = false;
  bool _saving = false;
  String? _barcodeConflict;
  String? _createdId;
  String _loadedName = '';
  int? _loadedPrice;
  String _loadedBarcode = '';
  String _loadedUnit = ProductFormRules.units.first;

  bool get _isEdit => widget.productId != null;

  @override
  void initState() {
    super.initState();
    _store =
        widget.store ??
        RepositoryProductFormStore.open(
          database: ref.read(appDatabaseProvider),
          clock: ref.read(clockProvider),
        );
    _ids = widget.ids ?? UuidV7IdGenerator(ref.read(clockProvider));
    _name = TextEditingController();
    _barcode = TextEditingController()..addListener(_clearBarcodeConflict);
    if (_isEdit) {
      unawaited(_load());
    } else {
      _phase = _Phase.ready;
    }
  }

  @override
  void didUpdateWidget(ProductFormPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.store != null) _store = widget.store!;
    if (widget.ids != null) _ids = widget.ids!;
    if (widget.productId == oldWidget.productId) return;
    _createdId = null;
    _submitted = false;
    _barcodeConflict = null;
    if (widget.productId == null) {
      _name.clear();
      _barcode.clear();
      _price = null;
      _unit = ProductFormRules.units.first;
      _active = true;
      setState(() => _phase = _Phase.ready);
      return;
    }
    _phase = _Phase.loading;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.productId != null) unawaited(_load());
    });
  }

  @override
  void dispose() {
    _barcode.removeListener(_clearBarcodeConflict);
    _name.dispose();
    _barcode.dispose();
    super.dispose();
  }

  void _clearBarcodeConflict() {
    if (_barcodeConflict == null) return;
    setState(() => _barcodeConflict = null);
  }

  Future<void> _load() async {
    final id = widget.productId;
    if (id == null) return;
    setState(() => _phase = _Phase.loading);
    try {
      final record = await _store.load(id);
      if (!mounted) return;
      if (record == null) {
        setState(() => _phase = _Phase.empty);
        return;
      }
      _apply(record);
      setState(() => _phase = _Phase.ready);
    } catch (error, stackTrace) {
      AppLogger.e(
        'Không đọc được sản phẩm',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      setState(() => _phase = _Phase.error);
    }
  }

  void _apply(ProductFormRecord record) {
    _name.text = record.name;
    _barcode.text = record.barcode ?? '';
    _price = record.unitPriceVnd;
    _unit = record.unitLabel;
    _active = record.isActive;
    _loadedName = record.name;
    _loadedPrice = record.unitPriceVnd;
    _loadedBarcode = record.barcode ?? '';
    _loadedUnit = record.unitLabel;
    _barcodeConflict = null;
  }

  ProductFormErrors get _errors {
    final local = ProductFormRules.validate(
      name: _name.text,
      priceVnd: _price,
      barcode: _barcode.text,
      unitLabel: _unit,
    );
    if (_barcodeConflict == null || local.barcode != null) return local;
    return ProductFormErrors(
      name: local.name,
      price: local.price,
      barcode: _barcodeConflict,
      unit: local.unit,
    );
  }

  bool get _dirty =>
      _name.text.trim() != _loadedName ||
      _price != _loadedPrice ||
      _barcode.text.trim() != _loadedBarcode ||
      _unit != _loadedUnit;

  Future<void> _save() async {
    if (_saving || _phase != _Phase.ready) return;
    setState(() => _submitted = true);
    if (!_errors.isValid) return;

    final id = widget.productId ?? (_createdId ??= _ids.newId());
    final barcode = _barcode.text.trim();
    setState(() => _saving = true);
    try {
      if (barcode.isNotEmpty) {
        final owner = await _store.otherBarcodeOwner(barcode, exceptId: id);
        if (!mounted) return;
        if (owner != null) {
          setState(() {
            _saving = false;
            _barcodeConflict = ProductFormRules.duplicateBarcode(owner);
          });
          return;
        }
      }
      await _store.save(
        ProductFormRecord(
          id: id,
          name: _name.text.trim(),
          unitPriceVnd: _price!,
          unitLabel: _unit,
          isActive: _active,
          barcode: barcode.isEmpty ? null : barcode,
        ),
      );
    } on ProductBarcodeConflict catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _barcodeConflict = ProductFormRules.duplicateBarcode(error.ownerName);
      });
      return;
    } catch (error, stackTrace) {
      AppLogger.e(
        'Không lưu được sản phẩm',
        error: error,
        stackTrace: stackTrace,
      );
      if (!mounted) return;
      setState(() => _saving = false);
      _snack(ProductFormPage.saveFailedMessage);
      return;
    }
    if (!mounted) return;
    _rememberSaved(barcode);
    ref.invalidate(salesProductsProvider);
    setState(() => _saving = false);
    _snack(ProductFormPage.savedMessage);
    if (Navigator.of(context).canPop()) Navigator.of(context).pop();
  }

  void _rememberSaved(String barcode) {
    _loadedName = _name.text.trim();
    _loadedPrice = _price;
    _loadedBarcode = barcode;
    _loadedUnit = _unit;
  }

  Future<void> _confirmHide() async {
    final id = widget.productId;
    if (id == null || !_active || _saving) return;
    final name = _name.text.trim().isEmpty ? 'Sản phẩm này' : _name.text.trim();
    final dirtyNote = _dirty ? ' Thay đổi chưa lưu sẽ không được giữ.' : '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Ẩn sản phẩm?'),
        content: Text(
          '«$name» sẽ không hiện trên màn bán. Đơn cũ vẫn giữ tên và giá lúc bán.$dirtyNote',
          style: AppTypography.bodyLarge,
        ),
        actions: [
          TextButton(
            key: ProductFormPage.hideCancelKey,
            style: TextButton.styleFrom(
              minimumSize: const Size(
                AppSpacing.minTapTarget,
                AppSpacing.minTapTarget,
              ),
              textStyle: AppTypography.button,
            ),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Để sau'),
          ),
          TextButton(
            key: ProductFormPage.hideConfirmKey,
            style: TextButton.styleFrom(
              minimumSize: const Size(
                AppSpacing.minTapTarget,
                AppSpacing.minTapTarget,
              ),
              foregroundColor: AppColors.error,
              textStyle: AppTypography.button,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Ẩn'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await _store.hide(id);
    } catch (error, stackTrace) {
      AppLogger.e('Không ẩn được sản phẩm', error: error, stackTrace: stackTrace);
      if (!mounted) return;
      setState(() => _saving = false);
      _snack(ProductFormPage.hideFailedMessage);
      return;
    }
    if (!mounted) return;
    ref.invalidate(salesProductsProvider);
    setState(() {
      _saving = false;
      _active = false;
    });
    _snack(ProductFormPage.hiddenMessage);
    if (Navigator.of(context).canPop()) Navigator.of(context).pop();
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _onPriceKey(String key) {
    setState(() => _price = ProductFormRules.applyPriceKey(_price, key));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _isEdit ? ProductFormPage.editTitle : ProductFormPage.createTitle,
        ),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SyncBanner(),
          Expanded(child: _body()),
        ],
      ),
    );
  }

  Widget _body() {
    return switch (_phase) {
      _Phase.loading => const Center(child: CircularProgressIndicator()),
      _Phase.empty => const EmptyState(
        title: ProductFormPage.emptyTitle,
        message: ProductFormPage.emptyMessage,
        icon: Icons.inventory_2_outlined,
      ),
      _Phase.error => ErrorState(
        message: ProductFormPage.errorMessage,
        onRetry: () => unawaited(_load()),
      ),
      _Phase.ready => _form(),
    };
  }

  Widget _form() {
    final errors = _submitted ? _errors : const ProductFormErrors();
    final priceLabel = _price == null
        ? 'Chưa nhập giá'
        : '${MoneyFormat.group(_price!)} ${MoneyFormat.symbol}';

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(AppSpacing.padding),
            children: [
              AppTextField(
                key: ProductFormPage.nameFieldKey,
                controller: _name,
                label: 'Tên sản phẩm',
                hint: 'Ví dụ: Cơm sườn',
                errorText: errors.name,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 16),
              const Text('Giá bán', style: AppTypography.labelLarge),
              const SizedBox(height: 8),
              DecoratedBox(
                key: ProductFormPage.priceKey,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: const BorderRadius.all(
                    Radius.circular(AppSpacing.radius),
                  ),
                  border: Border.all(
                    color: errors.price == null
                        ? AppColors.inputBorder
                        : AppColors.error,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.padding,
                    vertical: 12,
                  ),
                  child: Text(
                    priceLabel,
                    style: AppTypography.titleMedium.copyWith(
                      color: _price == null
                          ? AppColors.textSecondary
                          : AppColors.textPrimary,
                    ),
                  ),
                ),
              ),
              if (errors.price != null) ...[
                const SizedBox(height: 8),
                Text(
                  errors.price!,
                  style: AppTypography.labelMedium.copyWith(
                    color: AppColors.error,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              _PricePad(onKey: _onPriceKey),
              const SizedBox(height: 16),
              AppTextField(
                key: ProductFormPage.barcodeFieldKey,
                controller: _barcode,
                label: 'Mã vạch (không bắt buộc)',
                hint: 'Để trống nếu không có',
                errorText: errors.barcode,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 16),
              const Text('Đơn vị', style: AppTypography.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final unit in ProductFormRules.unitsFor(_unit))
                    _UnitChip(
                      label: unit,
                      selected: unit == _unit,
                      onSelected: () => setState(() => _unit = unit),
                    ),
                ],
              ),
              if (errors.unit != null) ...[
                const SizedBox(height: 8),
                Text(
                  errors.unit!,
                  style: AppTypography.labelMedium.copyWith(
                    color: AppColors.error,
                  ),
                ),
              ],
              if (_isEdit && !_active) ...[
                const SizedBox(height: 16),
                Text(
                  ProductFormPage.hiddenNote,
                  style: AppTypography.bodyLarge.copyWith(
                    color: AppColors.warning,
                  ),
                ),
              ],
              if (_isEdit && _active) ...[
                const SizedBox(height: 16),
                OutlinedButton(
                  key: ProductFormPage.hideButtonKey,
                  onPressed: _saving ? null : () => unawaited(_confirmHide()),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(
                      double.infinity,
                      AppSpacing.minTapTarget,
                    ),
                    foregroundColor: AppColors.error,
                    textStyle: AppTypography.button,
                  ),
                  child: const Text('Ẩn sản phẩm'),
                ),
              ],
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.padding),
            child: FilledButton(
              key: ProductFormPage.saveButtonKey,
              onPressed: _saving ? null : () => unawaited(_save()),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.actionOrange,
                foregroundColor: AppColors.onActionOrange,
                disabledBackgroundColor: AppColors.disabledBackground,
                disabledForegroundColor: AppColors.onDisabled,
                minimumSize: const Size(
                  double.infinity,
                  AppSpacing.buttonHeightLarge,
                ),
                fixedSize: const Size.fromHeight(AppSpacing.buttonHeightLarge),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                elevation: 0,
                textStyle: AppTypography.button,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.all(
                    Radius.circular(AppSpacing.radius),
                  ),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_saving) ...[
                    const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.5,
                        color: AppColors.onActionOrange,
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  const Text('Lưu'),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _UnitChip extends StatelessWidget {
  const _UnitChip({
    required this.label,
    required this.selected,
    required this.onSelected,
  });

  final String label;
  final bool selected;
  final VoidCallback onSelected;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(
        minHeight: AppSpacing.minTapTarget,
        minWidth: AppSpacing.minTapTarget,
      ),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => onSelected(),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        labelPadding: const EdgeInsets.symmetric(horizontal: 12),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        selectedColor: AppColors.primaryContainer,
        labelStyle: AppTypography.labelLarge.copyWith(
          color: selected
              ? AppColors.onPrimaryContainer
              : AppColors.textPrimary,
        ),
      ),
    );
  }
}

class _PricePad extends StatelessWidget {
  const _PricePad({required this.onKey});

  final ValueChanged<String> onKey;

  static const _rows = [
    ['1', '2', '3'],
    ['4', '5', '6'],
    ['7', '8', '9'],
    ['000', '0', 'back'],
  ];

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final row in _rows)
          Row(
            children: [
              for (final digit in row)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(4),
                    child: _PadKey(digit: digit, onTap: () => onKey(digit)),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}

class _PadKey extends StatelessWidget {
  const _PadKey({required this.digit, required this.onTap});

  final String digit;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isBack = digit == 'back';
    return Semantics(
      button: true,
      label: isBack ? 'Xóa số' : digit,
      child: OutlinedButton(
        key: ValueKey('price-key-$digit'),
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(48, AppSpacing.buttonHeightLarge),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: AppColors.textPrimary,
          side: const BorderSide(color: AppColors.inputBorder),
          textStyle: AppTypography.titleSmall,
        ),
        child: Text(isBack ? '⌫' : digit),
      ),
    );
  }
}

import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/core/utils/sync_request_hub.dart';
import 'package:dt13_pos/features/sales/data/sandbox_catalog_writes_provider.dart';
import 'package:dt13_pos/features/sales/domain/product.dart';
import 'package:dt13_pos/features/sales/presentation/day_stock_provider.dart';
import 'package:dt13_pos/features/sales/presentation/product_illustration.dart';
import 'package:dt13_pos/features/sales/presentation/sales_products_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Nhập số lượng bán đầu ngày — tồn theo day_key VN.
class MorningStockScreen extends ConsumerStatefulWidget {
  const MorningStockScreen({super.key});

  static const String title = 'Tồn đầu ngày';
  static const String saveLabel = 'Lưu tồn hôm nay';
  static const String savedMessage = 'Đã lưu tồn đầu ngày.';
  static const String emptyMessage = 'Chưa có món đang bán để nhập tồn.';
  static const String hint =
      'Nhập số phần/ly còn bán hôm nay. Gần hết và hết hàng sẽ hiện trên màn bán.';

  static const Key saveButtonKey = ValueKey('morning-stock-save');

  @override
  ConsumerState<MorningStockScreen> createState() => _MorningStockScreenState();
}

class _MorningStockScreenState extends ConsumerState<MorningStockScreen> {
  final Map<String, TextEditingController> _controllers = {};
  bool _saving = false;
  bool _seeded = false;

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _ensureControllers(List<Product> products, {required bool sandbox}) {
    for (final p in products) {
      _controllers.putIfAbsent(p.id, () {
        final remaining = p.stockRemaining;
        return TextEditingController(
          text: sandbox || remaining == null ? '' : '$remaining',
        );
      });
    }
  }

  Future<void> _save(List<Product> products) async {
    if (_saving) return;
    setState(() => _saving = true);
    final sandbox = ref.read(sandboxCatalogWriteRequestedProvider);
    try {
      final openings = <String, int>{};
      for (final p in products) {
        final raw = _controllers[p.id]?.text.trim() ?? '';
        if (raw.isEmpty) continue;
        final qty = int.tryParse(raw);
        if (sandbox && (qty == null || qty <= 0)) {
          throw const FormatException('Stock-in quantity must be positive');
        }
        if (qty == null || qty < 0) continue;
        openings[p.id] = qty;
      }
      if (sandbox) {
        final writes = ref.read(sandboxCatalogWritesProvider);
        if (writes == null || openings.isEmpty)
          throw StateError('No stock-in request');
        for (final item in openings.entries) {
          try {
            await writes.receive(item.key, item.value);
            if (!mounted) return;
            _controllers[item.key]?.clear();
            ref.read(syncRequestHubProvider).requestSync();
          } finally {
            if (mounted) ref.invalidate(sandboxStockProvider(item.key));
          }
        }
      } else {
        final dayKey = ref.read(todayDayKeyProvider);
        await ref
            .read(dayStockStoreProvider)
            .setOpenings(dayKey: dayKey, openings: openings);
      }
      ref.invalidate(salesProductsProvider);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            sandbox
                ? 'Máy chủ đã xác nhận nhập kho.'
                : MorningStockScreen.savedMessage,
          ),
        ),
      );
      Navigator.of(context).maybePop();
    } catch (_) {
      if (!sandbox) rethrow;
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Chưa xác nhận hết các khoản nhập. Thử lại với cùng số lượng.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final products = ref.watch(salesProductsProvider);
    final sandbox = ref.watch(sandboxCatalogWriteRequestedProvider);

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: Text(
          sandbox ? 'Nhập kho sandbox' : MorningStockScreen.title,
          style: AppTypography.titleSmall.copyWith(
            fontSize: 19,
            fontWeight: FontWeight.w700,
            color: AppColors.ink,
          ),
        ),
      ),
      body: products.when(
        skipLoadingOnRefresh: false,
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => ErrorState(
          message: 'Không đọc được danh sách món.',
          onRetry: () => ref.invalidate(salesProductsProvider),
        ),
        data: (list) {
          if (list.isEmpty) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  MorningStockScreen.emptyMessage,
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          if (!_seeded) {
            _seeded = true;
            _ensureControllers(list, sandbox: sandbox);
          } else {
            _ensureControllers(list, sandbox: sandbox);
          }

          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                child: Text(
                  sandbox
                      ? 'Nhập số lượng tăng thêm, không phải số dư cuối.'
                      : MorningStockScreen.hint,
                  style: AppTypography.bodyMedium.copyWith(
                    fontSize: 12.5,
                    color: AppColors.muted,
                  ),
                ),
              ),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final product = list[index];
                    return _StockRow(
                      product: product,
                      controller: _controllers[product.id]!,
                      sandbox: sandbox,
                    );
                  },
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                  child: SizedBox(
                    height: 50,
                    width: double.infinity,
                    child: FilledButton(
                      key: MorningStockScreen.saveButtonKey,
                      onPressed: _saving ? null : () => _save(list),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.actionOrange,
                        foregroundColor: AppColors.onActionOrange,
                        disabledBackgroundColor: AppColors.disabledBackground,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: _saving
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: AppColors.onActionOrange,
                              ),
                            )
                          : Text(
                              sandbox
                                  ? 'Xác nhận nhập kho'
                                  : MorningStockScreen.saveLabel,
                            ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _StockRow extends ConsumerWidget {
  const _StockRow({
    required this.product,
    required this.controller,
    required this.sandbox,
  });

  final Product product;
  final TextEditingController controller;
  final bool sandbox;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = sandbox
        ? ref.watch(sandboxStockProvider(product.id)).value
        : null;
    final label = state == null
        ? (sandbox ? 'Chưa đọc được tồn máy chủ' : product.unitLabel)
        : '${state.balance.tracked ? 'Tồn: ${state.balance.quantity}' : 'Chưa theo dõi tồn'}'
              '${state.pending == null ? '' : ' · Chờ xác nhận: ${state.pending}'}';
    final art = ProductIllustration.forProduct(
      id: product.id,
      name: product.name,
      imageKey: product.imageKey,
    );
    return Material(
      color: AppColors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: AppColors.line),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: art.background,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(art.icon, color: art.foreground, size: 22),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    style: AppTypography.labelLarge.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    label,
                    style: AppTypography.labelSmall.copyWith(
                      fontSize: 11,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 88,
              child: TextField(
                key: ValueKey('stock-qty-${product.id}'),
                controller: controller,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                textAlign: TextAlign.center,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: 'SL',
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 10,
                  ),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                style: AppTypography.labelLarge.copyWith(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

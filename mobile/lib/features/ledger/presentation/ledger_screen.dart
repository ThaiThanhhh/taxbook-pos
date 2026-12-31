import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:dt13_pos/core/router/app_router.dart';
import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_bottom_nav_bar.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/core/widgets/empty_state.dart';
import 'package:dt13_pos/core/widgets/error_state.dart';
import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:dt13_pos/core/widgets/money_text.dart';
import 'package:dt13_pos/features/assistant/data/assistant_providers.dart';
import 'package:dt13_pos/features/assistant/domain/ocr_invoice_result.dart';
import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/ledger/domain/ledger_entry.dart';
import 'package:dt13_pos/features/ledger/presentation/widgets/expense_tax_details_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';

enum LedgerBookFilter {
  revenue('REVENUE', 'Sổ doanh thu'),
  expense('EXPENSE', 'Sổ chi phí'),
  cash('CASH', 'Sổ tiền mặt'),
  bank('BANK', 'Sổ ngân hàng'),
  all(null, 'Tất cả sổ');

  const LedgerBookFilter(this.code, this.label);
  final String? code;
  final String label;
}

class LedgerScreen extends ConsumerStatefulWidget {
  const LedgerScreen({super.key, this.initialDate, this.showBottomNav = true});

  final DateTime? initialDate;
  final bool showBottomNav;

  @override
  ConsumerState<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends ConsumerState<LedgerScreen> {
  late DateTime _selectedDate;
  LedgerBookFilter _selectedFilter = LedgerBookFilter.revenue;
  final ImagePicker _imagePicker = ImagePicker();
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  String _searchQuery = '';
  bool _isScanningOcr = false;
  final List<LedgerEntry> _extraEntries = [];
  String? _loadedNextCursor;
  bool _hasLoadedExtraPages = false;
  bool _isLoadingMore = false;
  String? _loadMoreError;

  String? get _effectiveSearch =>
      _searchQuery.trim().isEmpty ? null : _searchQuery.trim();

  String get _currentFilterKey =>
      '${_selectedDate.year}-${_selectedDate.month}-${_selectedDate.day}|${_selectedFilter.code ?? 'ALL'}|${_effectiveSearch ?? ''}';

  void _resetPagination() {
    _extraEntries.clear();
    _loadedNextCursor = null;
    _hasLoadedExtraPages = false;
    _isLoadingMore = false;
    _loadMoreError = null;
  }

  @override
  void initState() {
    super.initState();
    final base = widget.initialDate ?? DateTime.now();
    _selectedDate = DateTime(base.year, base.month, base.day);
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String value) {
    _searchDebounce?.cancel();
    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      if (!mounted) return;
      _commitSearch(value);
    });
    // Cập nhật hiển thị nút xóa nhanh trên ô tìm kiếm.
    setState(() {});
  }

  void _commitSearch(String value) {
    _searchDebounce?.cancel();
    final normalized = value.trim();
    if (_searchQuery == normalized) return;
    setState(() {
      _searchQuery = normalized;
      _resetPagination();
    });
  }

  void _clearSearch() {
    _searchDebounce?.cancel();
    _searchController.clear();
    setState(() {
      _searchQuery = '';
      _resetPagination();
    });
  }

  bool get _isToday {
    final now = DateTime.now();
    return _selectedDate.year == now.year &&
        _selectedDate.month == now.month &&
        _selectedDate.day == now.day;
  }

  void _shiftDate(int days) {
    setState(() {
      _selectedDate = _selectedDate.add(Duration(days: days));
      _resetPagination();
    });
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedDate = DateTime(picked.year, picked.month, picked.day);
      _resetPagination();
    });
  }

  Future<void> _startOcrScan() async {
    if (_isScanningOcr) return;

    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(
                Icons.photo_camera_outlined,
                color: AppColors.primary,
              ),
              title: const Text('Chụp ảnh hóa đơn'),
              subtitle: const Text(
                'Dùng camera chụp trực tiếp chứng từ chi phí',
              ),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(
                Icons.photo_library_outlined,
                color: AppColors.primary,
              ),
              title: const Text('Chọn ảnh từ thư viện'),
              subtitle: const Text('Tải ảnh hóa đơn có sẵn trong máy'),
              onTap: () => Navigator.of(sheetContext).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );

    if (source == null || !mounted) return;

    final pickedFile = await _imagePicker.pickImage(
      source: source,
      imageQuality: 85,
      maxWidth: 1800,
    );
    if (pickedFile == null || !mounted) return;

    setState(() => _isScanningOcr = true);
    Uint8List? imageBytes;
    var filename = 'hoa_don.jpg';
    try {
      imageBytes = await pickedFile.readAsBytes();
      if (pickedFile.name.isNotEmpty) {
        filename = pickedFile.name;
      }
      final result = await ref
          .read(assistantRepositoryProvider)
          .scanExpenseInvoice(imageBytes: imageBytes, filename: filename);
      if (!mounted) return;
      if (result.isLowQuality) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text(
                'Ảnh hóa đơn bị mờ, không đọc rõ thông tin. Đã chuyển sang Nhập chi phí tay.',
              ),
            ),
          );
        await context.push(AppRoutes.manualExpense);
        return;
      }
      await context.push(
        AppRoutes.ocrConfirmation,
        extra: OcrConfirmationArgs(initialData: result, imageBytes: imageBytes),
      );
    } catch (error) {
      if (!mounted) return;
      if (imageBytes != null && isOcrServiceUnavailableError(error)) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            const SnackBar(
              content: Text(
                'Dịch vụ nhận diện tạm gián đoạn. Bạn có thể xem ảnh hóa đơn và nhập tay.',
              ),
            ),
          );
        await context.push(
          AppRoutes.ocrConfirmation,
          extra: OcrConfirmationArgs(
            initialData: OcrInvoiceResult(
              filename: filename,
              needUserConfirmation: true,
            ),
            imageBytes: imageBytes,
          ),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không thể nhận diện hóa đơn: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isScanningOcr = false);
      }
    }
  }

  void _refreshLedger({bool showSnackBar = true}) {
    setState(_resetPagination);
    ref.invalidate(
      ledgerPageProvider(
        from: _selectedDate,
        to: _selectedDate,
        book: _selectedFilter.code,
        search: _effectiveSearch,
      ),
    );
    if (showSnackBar) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Đã làm mới dữ liệu sổ thu chi')),
        );
    }
  }

  Future<void> _openExpenseTaxDetails(LedgerEntry entry) async {
    final expenseId = entry.refId?.trim();
    if (expenseId == null || expenseId.isEmpty) return;
    final updated = await ExpenseTaxDetailsSheet.show(
      context,
      expenseId: expenseId,
      expenseTitle: entry.title,
      amountVnd: entry.amountVnd.abs(),
    );
    if (updated == true && mounted) {
      _refreshLedger(showSnackBar: false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Đã cập nhật chứng từ chi phí.')),
        );
    }
  }

  Future<void> _loadMore(String cursor) async {
    if (_isLoadingMore) return;
    final requestKey = _currentFilterKey;
    setState(() {
      _isLoadingMore = true;
      _loadMoreError = null;
    });
    try {
      final nextPage = await ref
          .read(ledgerRepositoryProvider)
          .getLedgerPage(
            book: _selectedFilter.code,
            from: _selectedDate,
            to: _selectedDate,
            search: _effectiveSearch,
            cursor: cursor,
          );
      if (!mounted || requestKey != _currentFilterKey) return;
      setState(() {
        final existingIds = _extraEntries.map((e) => e.id).toSet();
        for (final entry in nextPage.items) {
          if (existingIds.add(entry.id)) {
            _extraEntries.add(entry);
          }
        }
        _loadedNextCursor = nextPage.nextCursor;
        _hasLoadedExtraPages = true;
      });
    } catch (error) {
      if (!mounted || requestKey != _currentFilterKey) return;
      setState(() => _loadMoreError = error.toString());
    } finally {
      if (mounted && requestKey == _currentFilterKey) {
        setState(() => _isLoadingMore = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pageAsync = ref.watch(
      ledgerPageProvider(
        from: _selectedDate,
        to: _selectedDate,
        book: _selectedFilter.code,
        search: _effectiveSearch,
      ),
    );

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: const Text('Sổ thu chi'),
        actions: [
          IconButton(
            icon: const Icon(Icons.upload_file_outlined),
            tooltip: 'Nhập sao kê CSV',
            onPressed: () => context.push(AppRoutes.bankStatements),
          ),
          IconButton(
            icon: const Icon(Icons.history_rounded),
            iconSize: 28,
            tooltip: 'Làm mới dữ liệu sổ thu chi',
            onPressed: _refreshLedger,
          ),
        ],
      ),
      bottomNavigationBar: widget.showBottomNav
          ? const AppBottomNavBar(selectedIndex: 2)
          : null,
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _isScanningOcr ? null : () => unawaited(_startOcrScan()),
        icon: _isScanningOcr
            ? const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Icon(Icons.document_scanner_outlined),
        label: Text(_isScanningOcr ? 'Đang bóc tách...' : 'Quét hóa đơn'),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.padding,
              12,
              AppSpacing.padding,
              8,
            ),
            child: AppCard(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.chevron_left),
                    tooltip: 'Ngày trước',
                    onPressed: () => _shiftDate(-1),
                  ),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => unawaited(_pickDate()),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            if (_isToday)
                              const Padding(
                                padding: EdgeInsets.only(bottom: 2),
                                child: Text(
                                  'Hôm nay',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: AppColors.primary,
                                  ),
                                ),
                              ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                const Icon(
                                  Icons.calendar_today_outlined,
                                  size: 16,
                                  color: AppColors.primary,
                                ),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    DateFormat(
                                      'dd/MM/yyyy',
                                    ).format(_selectedDate),
                                    style: AppTypography.titleSmall,
                                    overflow: TextOverflow.ellipsis,
                                    maxLines: 1,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_right),
                    tooltip: 'Ngày sau',
                    onPressed: () => _shiftDate(1),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.padding,
              ),
              itemCount: LedgerBookFilter.values.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final filter = LedgerBookFilter.values[index];
                return ChoiceChip(
                  label: Text(filter.label),
                  selected: _selectedFilter == filter,
                  onSelected: (_) => setState(() {
                    _selectedFilter = filter;
                    _resetPagination();
                  }),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.padding,
              8,
              AppSpacing.padding,
              4,
            ),
            child: TextField(
              controller: _searchController,
              maxLength: 200,
              textInputAction: TextInputAction.search,
              onChanged: _onSearchChanged,
              onSubmitted: _commitSearch,
              decoration: InputDecoration(
                isDense: true,
                counterText: '',
                hintText: 'Tìm theo danh mục, ghi chú, mã tham chiếu...',
                prefixIcon: const Icon(Icons.search, size: 20),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Xóa từ khóa',
                        icon: const Icon(Icons.close, size: 18),
                        onPressed: _clearSearch,
                      ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppSpacing.radius),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: pageAsync.when(
              data: (page) {
                final firstPageIds = page.items.map((e) => e.id).toSet();
                final entries = [
                  ...page.items,
                  ..._extraEntries.where((e) => !firstPageIds.contains(e.id)),
                ];
                if (entries.isEmpty) {
                  return const EmptyState(
                    title: 'Chưa có ghi chép',
                    message: 'Không có giao dịch nào trong ngày này.',
                  );
                }

                final nextCursor = _hasLoadedExtraPages
                    ? _loadedNextCursor
                    : page.nextCursor;
                final hasMore = nextCursor != null && nextCursor.isNotEmpty;

                // Ở tab "Tất cả", một giao dịch có thể ghi kép vào cả sổ Doanh thu /
                // Chi phí (REVENUE/EXPENSE) và sổ Tiền mặt / Ngân hàng (CASH/BANK).
                // Chỉ tính tổng trên nhóm sổ phát sinh kinh doanh để tránh cộng đúp.
                final summaryEntries = _selectedFilter == LedgerBookFilter.all
                    ? entries
                          .where(
                            (e) => e.book == 'REVENUE' || e.book == 'EXPENSE',
                          )
                          .toList(growable: false)
                    : entries;
                final totalIn = summaryEntries
                    .where((e) => e.signedAmount > 0)
                    .fold<int>(0, (sum, e) => sum + e.signedAmount);
                final totalOut = summaryEntries
                    .where((e) => e.signedAmount < 0)
                    .fold<int>(0, (sum, e) => sum + e.signedAmount.abs());
                final netAmount = totalIn - totalOut;
                final showFooter = hasMore || _loadMoreError != null;

                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpacing.padding,
                    4,
                    AppSpacing.padding,
                    88,
                  ),
                  itemCount: entries.length + 1 + (showFooter ? 1 : 0),
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return _LedgerDaySummaryCard(
                        filterLabel: _selectedFilter.label,
                        entryCount: entries.length,
                        totalIn: totalIn,
                        totalOut: totalOut,
                        netAmount: netAmount,
                        hasMore: hasMore,
                      );
                    }
                    if (showFooter && index == entries.length + 1) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_loadMoreError != null) ...[
                            Text(
                              _loadMoreError!,
                              style: AppTypography.bodySmall.copyWith(
                                color: AppColors.error,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 8),
                          ],
                          if (hasMore)
                            OutlinedButton.icon(
                              onPressed: _isLoadingMore
                                  ? null
                                  : () => unawaited(_loadMore(nextCursor)),
                              icon: _isLoadingMore
                                  ? const SizedBox.square(
                                      dimension: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.expand_more),
                              label: Text(
                                _isLoadingMore
                                    ? 'Đang tải thêm...'
                                    : 'Tải thêm',
                              ),
                            ),
                        ],
                      );
                    }
                    final item = entries[index - 1];
                    return _LedgerItemCard(
                      item: item,
                      onEditExpenseTaxDetails:
                          item.isExpense &&
                              item.refId != null &&
                              item.refId!.trim().isNotEmpty
                          ? () => unawaited(_openExpenseTaxDetails(item))
                          : null,
                    );
                  },
                );
              },
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (err, _) => ErrorState(
                message: err.toString(),
                onRetry: () => ref.invalidate(
                  ledgerPageProvider(
                    from: _selectedDate,
                    to: _selectedDate,
                    book: _selectedFilter.code,
                    search: _effectiveSearch,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LedgerDaySummaryCard extends StatelessWidget {
  const _LedgerDaySummaryCard({
    required this.filterLabel,
    required this.entryCount,
    required this.totalIn,
    required this.totalOut,
    required this.netAmount,
    required this.hasMore,
  });

  final String filterLabel;
  final int entryCount;
  final int totalIn;
  final int totalOut;
  final int netAmount;
  final bool hasMore;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(filterLabel, style: AppTypography.titleSmall),
              ),
              Text(
                '$entryCount bút toán',
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _SummaryMetric(
                    label: 'Ghi tăng',
                    amount: totalIn,
                    color: AppColors.success,
                  ),
                ),
                Container(
                  width: 1,
                  margin: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 2,
                  ),
                  color: AppColors.border,
                ),
                Expanded(
                  child: _SummaryMetric(
                    label: 'Ghi giảm',
                    amount: -totalOut,
                    color: AppColors.error,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: (netAmount < 0 ? AppColors.error : AppColors.primary)
                  .withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Text(
                  'Chênh lệch',
                  style: AppTypography.bodySmall.copyWith(
                    color: AppColors.textSecondary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      MoneyFormat.format(netAmount),
                      maxLines: 1,
                      softWrap: false,
                      style: AppTypography.titleSmall.copyWith(
                        color: netAmount < 0
                            ? AppColors.error
                            : AppColors.primary,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (hasMore) ...[
            const SizedBox(height: 8),
            Text(
              'Còn thêm giao dịch trong ngày. Bấm “Tải thêm” ở cuối danh sách để xem tiếp.',
              style: AppTypography.bodySmall.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SummaryMetric extends StatelessWidget {
  const _SummaryMetric({
    required this.label,
    required this.amount,
    required this.color,
  });

  final String label;
  final int amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: AppTypography.bodySmall.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 2),
        SizedBox(
          width: double.infinity,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: DefaultTextStyle.merge(
              style: AppTypography.bodyMedium.copyWith(
                color: color,
                fontWeight: FontWeight.w600,
              ),
              child: MoneyText(amount),
            ),
          ),
        ),
      ],
    );
  }
}

class _LedgerItemCard extends StatelessWidget {
  const _LedgerItemCard({required this.item, this.onEditExpenseTaxDetails});

  final LedgerEntry item;
  final VoidCallback? onEditExpenseTaxDetails;

  @override
  Widget build(BuildContext context) {
    final color = item.isNegative ? AppColors.error : AppColors.success;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  item.isNegative ? Icons.arrow_downward : Icons.arrow_upward,
                  color: color,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(item.title, style: AppTypography.titleSmall),
                        if (item.isReversal)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.error.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'Hủy đơn',
                              style: AppTypography.bodySmall.copyWith(
                                color: AppColors.error,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      item.subtitle,
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              MoneyText(item.signedAmount),
            ],
          ),
          if (onEditExpenseTaxDetails != null)
            Padding(
              padding: const EdgeInsets.only(left: 46, top: 6),
              child: TextButton.icon(
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: onEditExpenseTaxDetails,
                icon: const Icon(Icons.edit_document, size: 15),
                label: const Text(
                  'Bổ sung chứng từ',
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Kiểm tra lỗi tạm gián đoạn dịch vụ OCR (502/503/504, timeout, mất mạng)
/// để chuyển sang màn nhập tay vẫn giữ nguyên ảnh hóa đơn (UC-10).
bool isOcrServiceUnavailableError(Object error) {
  if (error is TimeoutException) return true;
  if (error is DioException) {
    final status = error.response?.statusCode;
    if (status == 502 || status == 503 || status == 504) {
      return true;
    }
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout ||
      DioExceptionType.connectionError => true,
      _ => false,
    };
  }
  return false;
}

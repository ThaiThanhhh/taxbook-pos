import 'dart:async';

import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_bottom_nav_bar.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/core/widgets/floating_ai_bubble.dart';
import 'package:dt13_pos/core/widgets/money_format.dart';
import 'package:dt13_pos/features/auth/presentation/providers/auth_providers.dart';
import 'package:dt13_pos/features/ledger/data/ledger_providers.dart';
import 'package:dt13_pos/features/ledger/data/ledger_repository.dart';
import 'package:dt13_pos/features/ledger/domain/ledger_entry.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_providers.dart';
import 'package:dt13_pos/features/reports/data/reports_providers.dart';
import 'package:dt13_pos/features/settings/data/shop_profile.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

class _DashboardFeature {
  const _DashboardFeature({
    required this.title,
    required this.keywords,
    required this.icon,
    required this.route,
    required this.color,
    this.ownerOnly = false,
  });

  final String title;
  final String keywords;
  final IconData icon;
  final String route;
  final Color color;

  /// true → chỉ hiển thị khi tài khoản là chủ hộ (isOwner = true).
  final bool ownerOnly;
}

class _FeaturedNews {
  const _FeaturedNews({
    required this.title,
    required this.source,
    required this.imageUrl,
    required this.url,
  });

  final String title;
  final String source;
  final String imageUrl;
  final String url;
}

const _availableFeatures = <_DashboardFeature>[
  _DashboardFeature(
    title: 'Nhập\nchi phí tay',
    keywords: 'nhap chi phi tay khoan chi so chi phi m52',
    icon: Icons.edit_note_outlined,
    route: AppRoutes.manualExpense,
    color: AppColors.success,
  ),
  _DashboardFeature(
    title: 'Top sản phẩm',
    keywords: 'top san pham ban chay mat hang',
    icon: Icons.leaderboard_outlined,
    route: AppRoutes.topProducts,
    color: AppColors.warning,
  ),
  _DashboardFeature(
    title: 'Thuế\ntạm tính',
    keywords: 'thue tam tinh gtgt tncn nguong 1 ty',
    icon: Icons.calculate_outlined,
    route: AppRoutes.tax,
    color: AppColors.error,
  ),
  _DashboardFeature(
    title: 'Khai báo hộ',
    keywords: 'khai bao ho kinh doanh nganh nghe mst',
    icon: Icons.store_outlined,
    route: AppRoutes.businessSetup,
    color: AppColors.success,
    ownerOnly: true,
  ),
  _DashboardFeature(
    title: 'Hướng dẫn\nsử dụng',
    keywords: 'huong dan su dung faq tro giup',
    icon: Icons.help_outline,
    route: AppRoutes.guide,
    color: AppColors.warning,
  ),
  _DashboardFeature(
    title: 'Bán hàng\nPOS',
    keywords: 'ban hang pos tao don thanh toan',
    icon: Icons.point_of_sale_outlined,
    route: AppRoutes.sales,
    color: AppColors.primary,
  ),
];

const _featuredNewsPool = <_FeaturedNews>[
  _FeaturedNews(
    title: 'Hộ kinh doanh cần chuẩn bị gì cho kỳ kê khai thuế tiếp theo?',
    source: 'Cổng thông tin Thuế Việt Nam',
    imageUrl:
        'https://images.unsplash.com/photo-1450101499163-c8848c66ca85?auto=format&fit=crop&w=800&h=560&q=85',
    url: 'https://www.gdt.gov.vn/',
  ),
  _FeaturedNews(
    title: 'Hóa đơn điện tử: những việc hộ kinh doanh nên rà soát',
    source: 'Báo Chính phủ',
    imageUrl:
        'https://images.unsplash.com/photo-1554224154-22dec7ec8818?auto=format&fit=crop&w=800&h=560&q=85',
    url: 'https://baochinhphu.vn/',
  ),
  _FeaturedNews(
    title: 'Quản lý sổ sách thu chi giúp chủ hộ theo dõi dòng tiền',
    source: 'Thời báo Tài chính Việt Nam',
    imageUrl:
        'https://images.unsplash.com/photo-1554224155-6726b3ff858f?auto=format&fit=crop&w=800&h=560&q=85',
    url: 'https://thoibaotaichinhvietnam.vn/',
  ),
  _FeaturedNews(
    title: 'Lập kế hoạch dòng tiền để cửa hàng vận hành ổn định',
    source: 'VnExpress Kinh doanh',
    imageUrl:
        'https://images.unsplash.com/photo-1460925895917-afdab827c52f?auto=format&fit=crop&w=800&h=560&q=85',
    url: 'https://vnexpress.net/kinh-doanh',
  ),
  _FeaturedNews(
    title: 'Chi phí hợp lệ và chứng từ: lưu ý khi quản lý hộ kinh doanh',
    source: 'VietNamNet Kinh doanh',
    imageUrl:
        'https://images.unsplash.com/photo-1551288049-bebda4e38f71?auto=format&fit=crop&w=800&h=560&q=85',
    url: 'https://vietnamnet.vn/kinh-doanh',
  ),
  _FeaturedNews(
    title: 'Thanh toán số mở thêm lựa chọn cho cửa hàng nhỏ',
    source: 'Tuổi Trẻ Kinh doanh',
    imageUrl:
        'https://images.unsplash.com/photo-1556742049-0cfed4f6a45d?auto=format&fit=crop&w=800&h=560&q=85',
    url: 'https://tuoitre.vn/kinh-doanh.htm',
  ),
  _FeaturedNews(
    title: 'Theo dõi doanh thu theo ngày để quản trị cửa hàng hiệu quả',
    source: 'CafeF',
    imageUrl:
        'https://images.unsplash.com/photo-1554224153-3a58922a22c3?auto=format&fit=crop&w=800&h=560&q=85',
    url: 'https://cafef.vn/',
  ),
  _FeaturedNews(
    title: 'Dự phòng tài chính giúp hộ kinh doanh vững vàng mùa thấp điểm',
    source: 'VnEconomy',
    imageUrl:
        'https://images.unsplash.com/photo-1579621970563-ebec7560ff3e?auto=format&fit=crop&w=800&h=560&q=85',
    url: 'https://vneconomy.vn/',
  ),
  _FeaturedNews(
    title: 'Tách bạch tài chính cá nhân và tài chính cửa hàng',
    source: 'Báo Dân trí',
    imageUrl:
        'https://images.unsplash.com/photo-1563013544-824ae1b704d3?auto=format&fit=crop&w=800&h=560&q=85',
    url: 'https://dantri.com.vn/kinh-doanh.htm',
  ),
];

class HomeDashboardScreen extends ConsumerStatefulWidget {
  const HomeDashboardScreen({super.key, this.showBottomNav = true});

  final bool showBottomNav;

  @override
  ConsumerState<HomeDashboardScreen> createState() =>
      _HomeDashboardScreenState();
}

class _HomeDashboardScreenState extends ConsumerState<HomeDashboardScreen>
    with WidgetsBindingObserver {
  static const _newsCacheDateKey = 'featured_news_cache_date';

  final _searchController = TextEditingController();
  String _query = '';
  _RevenuePeriod _selectedRevenuePeriod = _RevenuePeriod.day;
  String _newsCacheDate = '';
  Timer? _newsDateRefreshTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _newsCacheDate = _todayCacheDate();
    unawaited(_refreshNewsCacheDate());
    _scheduleNewsDateRefresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _newsDateRefreshTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_refreshNewsCacheDate());
      _scheduleNewsDateRefresh();
    }
  }

  String _todayCacheDate() => DateFormat('yyyy-MM-dd').format(DateTime.now());

  Future<void> _refreshNewsCacheDate() async {
    final today = _todayCacheDate();
    try {
      final preferences = await SharedPreferences.getInstance();
      if (preferences.getString(_newsCacheDateKey) != today) {
        await preferences.setString(_newsCacheDateKey, today);
      }
      if (!mounted || _newsCacheDate == today) return;
      setState(() => _newsCacheDate = today);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Không thể cập nhật ngày tin tức: $error')),
      );
    }
  }

  void _scheduleNewsDateRefresh() {
    _newsDateRefreshTimer?.cancel();
    final now = DateTime.now();
    final nextDay = DateTime(now.year, now.month, now.day + 1);
    _newsDateRefreshTimer = Timer(nextDay.difference(now), () {
      unawaited(_refreshNewsCacheDate());
      _scheduleNewsDateRefresh();
    });
  }

  List<_DashboardFeature> _filteredFeatures({required bool isOwner}) {
    final visible = _availableFeatures
        .where((f) => !f.ownerOnly || isOwner)
        .toList();
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return visible;
    return visible
        .where(
          (f) => f.title.toLowerCase().contains(q) || f.keywords.contains(q),
        )
        .toList();
  }

  String _formatVietnameseDate(DateTime date) {
    try {
      final formatted = DateFormat('EEEE, dd/MM/yyyy', 'vi').format(date);
      return '${formatted[0].toUpperCase()}${formatted.substring(1)}';
    } on Exception {
      const weekdays = [
        'Thứ Hai',
        'Thứ Ba',
        'Thứ Tư',
        'Thứ Năm',
        'Thứ Sáu',
        'Thứ Bảy',
        'Chủ Nhật',
      ];
      return '${weekdays[date.weekday - 1]}, ${DateFormat('dd/MM/yyyy').format(date)}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final now = reportClockNow();
    final today = DateTime(now.year, now.month, now.day);
    final todayLabel = _formatVietnameseDate(today);
    final dayIndex = DateTime.now().difference(DateTime(2026, 1, 1)).inDays;
    final start = (dayIndex * 3) % _featuredNewsPool.length;
    final dailyNews = List.generate(
      3,
      (index) => _featuredNewsPool[(start + index) % _featuredNewsPool.length],
    );
    final newsUpdatedAt = DateFormat(
      'dd/MM/yyyy',
    ).format(DateTime.tryParse(_newsCacheDate) ?? now);
    final profile = ref.watch(businessProfileNotifierProvider).value;
    final shopProfile = ref.watch(shopProfileProvider).value;
    final rawShopName = profile?.businessName.trim().isNotEmpty == true
        ? profile!.businessName.trim()
        : shopProfile?.shopName.trim().isNotEmpty == true
        ? shopProfile!.shopName.trim()
        : '';
    final displayShopName = rawShopName.isNotEmpty
        ? _formatTitleCase(rawShopName)
        : 'Hộ Kinh Doanh Của Bạn';
    final isOwner = ref.watch(
      authControllerProvider.select((a) => a.value?.user?.isOwner ?? true),
    );
    final profitAsync = ref.watch(dailyProfitProvider(today));
    final revenueRange = _revenueDateRange(today, _selectedRevenuePeriod);
    final revenueAsync = ref.watch(
      ledgerPageProvider(
        from: revenueRange.start,
        to: revenueRange.end,
        book: 'REVENUE',
      ),
    );
    final features = _filteredFeatures(isOwner: isOwner);

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: Scaffold(
        backgroundColor: AppColors.background,
        bottomNavigationBar: widget.showBottomNav
            ? const AppBottomNavBar(selectedIndex: 0)
            : null,
        body: AnnotatedRegion<SystemUiOverlayStyle>(
          value: const SystemUiOverlayStyle(
            statusBarColor: Colors.transparent,
            statusBarIconBrightness: Brightness.light,
            statusBarBrightness: Brightness.dark,
          ),
          child: SafeArea(
            top: false,
            bottom: true,
            child: Stack(
              children: [
                CustomScrollView(
                  slivers: [
                    SliverToBoxAdapter(
                      child: Container(
                        width: double.infinity,
                        color: AppColors.primary,
                        padding: EdgeInsets.fromLTRB(
                          16,
                          MediaQuery.paddingOf(context).top + 12,
                          16,
                          20,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  alignment: Alignment.center,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(8),
                                    child: Image.asset(
                                      'assets/images/taxbook_logo.png',
                                      width: 32,
                                      height: 32,
                                      fit: BoxFit.cover,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                const Expanded(
                                  child: Text(
                                    'Bán Là Có Sổ',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 22,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Thông báo',
                                  onPressed: () => unawaited(
                                    context.push(AppRoutes.notifications),
                                  ),
                                  icon: const Icon(
                                    Icons.notifications_outlined,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Text(
                              todayLabel,
                              style: AppTypography.bodyMedium.copyWith(
                                color: Colors.white.withValues(alpha: 0.9),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(20),
                              decoration: BoxDecoration(
                                color: AppColors.surface,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'Chào mừng bạn đến với Bán Là Có Sổ',
                                      style: TextStyle(
                                        color: AppColors.primary,
                                        fontSize: 20,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 16),
                                  Container(
                                    width: 56,
                                    height: 56,
                                    decoration: const BoxDecoration(
                                      color: AppColors.primaryContainer,
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(
                                      Icons.monetization_on_outlined,
                                      color: AppColors.primary,
                                      size: 32,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.padding),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: const BoxDecoration(
                                    color: AppColors.primaryContainer,
                                    shape: BoxShape.circle,
                                  ),
                                  child: const Icon(
                                    Icons.storefront_rounded,
                                    color: AppColors.primary,
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    displayShopName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: AppTypography.titleSmall,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              width: double.infinity,
                              child: TextField(
                                controller: _searchController,
                                onChanged: (value) =>
                                    setState(() => _query = value),
                                onTapOutside: (_) => FocusManager
                                    .instance
                                    .primaryFocus
                                    ?.unfocus(),
                                decoration: InputDecoration(
                                  hintText: 'Tìm chức năng...',
                                  prefixIcon: const Icon(Icons.search),
                                  suffixIcon: _query.isNotEmpty
                                      ? IconButton(
                                          icon: const Icon(Icons.close),
                                          onPressed: () {
                                            _searchController.clear();
                                            setState(() => _query = '');
                                          },
                                        )
                                      : null,
                                  contentPadding: const EdgeInsets.symmetric(
                                    vertical: 0,
                                    horizontal: 12,
                                  ),
                                  filled: true,
                                  fillColor: AppColors.surface,
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(24),
                                    borderSide: const BorderSide(
                                      color: AppColors.primaryContainer,
                                    ),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(24),
                                    borderSide: const BorderSide(
                                      color: AppColors.primaryContainer,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 20),
                            AppCard(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      const Expanded(
                                        child: Text(
                                          'Tổng quan hôm nay',
                                          style: AppTypography.titleSmall,
                                        ),
                                      ),
                                      TextButton(
                                        onPressed: () =>
                                            context.go(AppRoutes.reports),
                                        child: const Text('Chi tiết'),
                                      ),
                                    ],
                                  ),
                                  profitAsync.when(
                                    data: (profit) => Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        IntrinsicHeight(
                                          child: Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: [
                                              Expanded(
                                                child: _KpiItem(
                                                  label: 'Doanh thu',
                                                  amount: profit.revenueVnd,
                                                  color: AppColors.success,
                                                ),
                                              ),
                                              const _KpiVerticalDivider(),
                                              Expanded(
                                                child: _KpiItem(
                                                  label: 'Chi phí',
                                                  amount: profit.expenseVnd,
                                                  color: AppColors.error,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 10),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 12,
                                            vertical: 8,
                                          ),
                                          decoration: BoxDecoration(
                                            color:
                                                (profit.isLoss
                                                        ? AppColors.error
                                                        : AppColors.primary)
                                                    .withValues(alpha: 0.08),
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                          ),
                                          child: Row(
                                            children: [
                                              Text(
                                                profit.isLoss
                                                    ? 'Lỗ hôm nay'
                                                    : 'Lãi hôm nay',
                                                style: AppTypography.bodySmall
                                                    .copyWith(
                                                      color: AppColors
                                                          .textSecondary,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: FittedBox(
                                                  fit: BoxFit.scaleDown,
                                                  alignment:
                                                      Alignment.centerRight,
                                                  child: Text(
                                                    MoneyFormat.format(
                                                      profit.profitVnd,
                                                    ),
                                                    maxLines: 1,
                                                    softWrap: false,
                                                    style: AppTypography
                                                        .titleSmall
                                                        .copyWith(
                                                          color: profit.isLoss
                                                              ? AppColors.error
                                                              : AppColors
                                                                    .primary,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          fontFeatures: const [
                                                            FontFeature.tabularFigures(),
                                                          ],
                                                        ),
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                    loading: () => const Padding(
                                      padding: EdgeInsets.symmetric(
                                        vertical: 12,
                                      ),
                                      child: Center(
                                        child: LinearProgressIndicator(
                                          minHeight: 4,
                                        ),
                                      ),
                                    ),
                                    error: (_, _) => Text(
                                      'Chưa có dữ liệu hôm nay.',
                                      style: AppTypography.bodySmall.copyWith(
                                        color: AppColors.textSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 16),
                            const Text(
                              'Truy cập nhanh',
                              style: AppTypography.titleSmall,
                            ),
                            const SizedBox(height: 12),
                            if (features.isEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 24,
                                ),
                                child: Center(
                                  child: Text(
                                    'Không tìm thấy chức năng phù hợp.',
                                    style: AppTypography.bodyMedium.copyWith(
                                      color: AppColors.textSecondary,
                                    ),
                                  ),
                                ),
                              )
                            else
                              _QuickAccessGrid(features: features),
                            const SizedBox(height: 20),
                            _RevenueChart(
                              selectedPeriod: _selectedRevenuePeriod,
                              onPeriodChanged: (period) => setState(
                                () => _selectedRevenuePeriod = period,
                              ),
                              revenueAsync: revenueAsync,
                              onRetry: () => ref.invalidate(
                                ledgerPageProvider(
                                  from: revenueRange.start,
                                  to: revenueRange.end,
                                  book: 'REVENUE',
                                ),
                              ),
                            ),
                            const SizedBox(height: 24),
                            const Text(
                              'Tin tức nổi bật',
                              style: AppTypography.titleSmall,
                            ),
                            const SizedBox(height: 12),
                            for (final news in dailyNews) ...[
                              _NewsCard(
                                source: news.source,
                                title: news.title,
                                publishedAt:
                                    'Cập nhật hôm nay · $newsUpdatedAt',
                                imageUrl: news.imageUrl,
                                url: news.url,
                              ),
                              const SizedBox(height: 10),
                            ],
                            const SizedBox(height: 100),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const FloatingAiBubble(),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

enum _RevenuePeriod { day, week, month, year }

String _formatTitleCase(String input) {
  final trimmed = input.trim();
  if (trimmed.isEmpty) return trimmed;
  return trimmed
      .split(RegExp(r'\s+'))
      .map((word) {
        if (word.isEmpty) return word;
        final chars = word.characters;
        return '${chars.first.toUpperCase()}${chars.skip(1)}';
      })
      .join(' ');
}

DateTimeRange _revenueDateRange(DateTime today, _RevenuePeriod period) {
  final start = switch (period) {
    _RevenuePeriod.day => today,
    // Tuần chuẩn lịch Việt Nam bắt đầu từ Thứ 2.
    _RevenuePeriod.week => today.subtract(Duration(days: today.weekday - 1)),
    _RevenuePeriod.month => DateTime(today.year, today.month, 1),
    _RevenuePeriod.year => DateTime(today.year, 1, 1),
  };
  return DateTimeRange(start: start, end: today);
}

class _RevenueChart extends StatelessWidget {
  const _RevenueChart({
    required this.selectedPeriod,
    required this.onPeriodChanged,
    required this.revenueAsync,
    required this.onRetry,
  });

  final _RevenuePeriod selectedPeriod;
  final ValueChanged<_RevenuePeriod> onPeriodChanged;
  final AsyncValue<LedgerPage> revenueAsync;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Doanh thu', style: AppTypography.titleSmall),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < _RevenuePeriod.values.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  ChoiceChip(
                    label: Text(switch (_RevenuePeriod.values[i]) {
                      _RevenuePeriod.day => 'Ngày',
                      _RevenuePeriod.week => 'Tuần',
                      _RevenuePeriod.month => 'Tháng',
                      _RevenuePeriod.year => 'Năm',
                    }),
                    selected: _RevenuePeriod.values[i] == selectedPeriod,
                    onSelected: (_) =>
                        onPeriodChanged(_RevenuePeriod.values[i]),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 16),
          revenueAsync.when(
            data: (page) {
              final values = _bucketRevenues(page.items, selectedPeriod);
              final highest = values.fold<int>(
                0,
                (current, value) => value > current ? value : current,
              );
              final barWidth = switch (selectedPeriod) {
                _RevenuePeriod.day => 44.0,
                _RevenuePeriod.week => 24.0,
                _RevenuePeriod.month => 32.0,
                _RevenuePeriod.year => 24.0,
              };
              final minColumnWidth = switch (selectedPeriod) {
                _RevenuePeriod.day => 120.0,
                _RevenuePeriod.week => 52.0,
                _RevenuePeriod.month => 74.0,
                _RevenuePeriod.year => 56.0,
              };
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final totalNeededWidth = values.length * minColumnWidth;
                      final chartWidth = totalNeededWidth > constraints.maxWidth
                          ? totalNeededWidth
                          : constraints.maxWidth;
                      return SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: SizedBox(
                          width: chartWidth,
                          height: 152,
                          child: Row(
                            mainAxisAlignment:
                                selectedPeriod == _RevenuePeriod.day
                                ? MainAxisAlignment.center
                                : MainAxisAlignment.spaceEvenly,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              for (
                                var index = 0;
                                index < values.length;
                                index++
                              )
                                SizedBox(
                                  width: selectedPeriod == _RevenuePeriod.day
                                      ? minColumnWidth
                                      : chartWidth / values.length,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    child: Column(
                                      mainAxisAlignment: MainAxisAlignment.end,
                                      children: [
                                        FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(
                                            _compactVnd(values[index]),
                                            maxLines: 1,
                                            softWrap: false,
                                            style: AppTypography.labelSmall
                                                .copyWith(
                                                  color:
                                                      AppColors.textSecondary,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Container(
                                          width: barWidth,
                                          height: highest == 0
                                              ? 4
                                              : (82 * values[index] / highest)
                                                    .clamp(4.0, 82.0),
                                          decoration: BoxDecoration(
                                            color: values[index] > 0
                                                ? AppColors.primary
                                                : AppColors.primaryContainer,
                                            borderRadius: BorderRadius.circular(
                                              6,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(height: 8),
                                        Text(
                                          _bucketLabel(index, selectedPeriod),
                                          maxLines: 1,
                                          softWrap: false,
                                          overflow: TextOverflow.visible,
                                          style: AppTypography.labelSmall
                                              .copyWith(
                                                color: AppColors.textPrimary,
                                                fontWeight: FontWeight.w500,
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
                    },
                  ),
                  if (selectedPeriod == _RevenuePeriod.year)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Vuốt ngang biểu đồ để xem đủ 12 tháng.',
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                  if (page.hasMore)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'Biểu đồ dựa trên 50 giao dịch gần nhất trong khoảng đã chọn.',
                        style: AppTypography.bodySmall.copyWith(
                          color: AppColors.textSecondary,
                        ),
                      ),
                    ),
                ],
              );
            },
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: CircularProgressIndicator(),
              ),
            ),
            error: (_, _) => Row(
              children: [
                const Icon(
                  Icons.cloud_off_outlined,
                  size: 18,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Chưa tải được dữ liệu doanh thu.',
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
                TextButton(onPressed: onRetry, child: const Text('Thử lại')),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

List<int> _bucketRevenues(List<LedgerEntry> entries, _RevenuePeriod period) {
  final count = switch (period) {
    _RevenuePeriod.day => 1,
    _RevenuePeriod.week => 7,
    _RevenuePeriod.month => 4,
    _RevenuePeriod.year => 12,
  };
  final amounts = List<int>.filled(count, 0);

  for (final entry in entries) {
    final date = DateTime.tryParse(entry.entryDate);
    if (date == null) continue;
    final index = switch (period) {
      _RevenuePeriod.day => 0,
      // Thứ 2 = 0 .. Chủ Nhật = 6
      _RevenuePeriod.week => date.weekday - 1,
      // Chia 4 tuần gọn gàng: 1–7, 8–14, 15–21, 22–hết tháng
      _RevenuePeriod.month => ((date.day - 1) ~/ 7).clamp(0, 3),
      _RevenuePeriod.year => date.month - 1,
    };
    if (index >= 0 && index < amounts.length) {
      amounts[index] += entry.signedAmount;
    }
  }
  return [for (final amount in amounts) amount < 0 ? 0 : amount];
}

const _weekdayLabels = ['T2', 'T3', 'T4', 'T5', 'T6', 'T7', 'CN'];

String _bucketLabel(int index, _RevenuePeriod period) => switch (period) {
  _RevenuePeriod.day => 'Hôm nay',
  _RevenuePeriod.week => _weekdayLabels[index.clamp(0, 6)],
  _RevenuePeriod.month => 'Tuần ${index + 1}',
  _RevenuePeriod.year => 'Thg ${index + 1}',
};

String _compactVnd(int amount) {
  String formatDecimal(double value) {
    final fixed = value.toStringAsFixed(1);
    final trimmed = fixed.endsWith('.0')
        ? fixed.substring(0, fixed.length - 2)
        : fixed;
    return trimmed.replaceAll('.', ',');
  }

  if (amount >= 1000000000) {
    return '${formatDecimal(amount / 1000000000)} tỷ';
  }
  if (amount >= 1000000) {
    return '${formatDecimal(amount / 1000000)} tr';
  }
  if (amount >= 1000) {
    return '${(amount / 1000).toStringAsFixed(0)}k';
  }
  return '$amount đ';
}

class _NewsCard extends StatelessWidget {
  const _NewsCard({
    required this.source,
    required this.title,
    required this.publishedAt,
    required this.imageUrl,
    required this.url,
  });

  final String source;
  final String title;
  final String publishedAt;
  final String imageUrl;
  final String url;

  Future<void> _open(BuildContext context) async {
    final uri = Uri.parse(url);
    final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!opened && context.mounted) {
      await Clipboard.setData(ClipboardData(text: url));
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Không mở được trình duyệt. Đã sao chép link: $url'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.all(12),
      onTap: () => unawaited(_open(context)),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.network(
              imageUrl,
              width: 88,
              height: 68,
              fit: BoxFit.cover,
              errorBuilder: (context, error, stackTrace) => Container(
                width: 88,
                height: 68,
                color: AppColors.primaryContainer,
                alignment: Alignment.center,
                child: const Icon(
                  Icons.article_outlined,
                  color: AppColors.primary,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.labelLarge,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    Text(
                      source,
                      style: AppTypography.labelSmall.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '· $publishedAt',
                      style: AppTypography.labelSmall.copyWith(
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _KpiVerticalDivider extends StatelessWidget {
  const _KpiVerticalDivider();

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      color: AppColors.border,
    );
  }
}

class _KpiItem extends StatelessWidget {
  const _KpiItem({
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
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppTypography.bodySmall.copyWith(
            color: AppColors.textSecondary,
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            MoneyFormat.format(amount),
            maxLines: 1,
            softWrap: false,
            style: AppTypography.bodyMedium.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

class _QuickAccessGrid extends StatelessWidget {
  const _QuickAccessGrid({required this.features});

  final List<_DashboardFeature> features;

  @override
  Widget build(BuildContext context) {
    const columns = 3;
    final rowCount = (features.length + columns - 1) ~/ columns;

    return Column(
      children: [
        for (var row = 0; row < rowCount; row++) ...[
          if (row > 0) const SizedBox(height: 12),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var col = 0; col < columns; col++) ...[
                  if (col > 0) const SizedBox(width: 12),
                  Expanded(
                    child: row * columns + col < features.length
                        ? _FeatureTile(item: features[row * columns + col])
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _FeatureTile extends StatelessWidget {
  const _FeatureTile({required this.item});

  final _DashboardFeature item;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      elevation: 1,
      shadowColor: Colors.black.withValues(alpha: 0.06),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => unawaited(context.push(item.route)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: item.color.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(item.icon, color: item.color, size: 26),
              ),
              const SizedBox(height: 10),
              Text(
                item.title,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.bodySmall.copyWith(
                  color: AppColors.textPrimary,
                  fontWeight: FontWeight.w600,
                  height: 1.25,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

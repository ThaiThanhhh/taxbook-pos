import 'package:dt13_pos/core/router/app_routes.dart';
import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_back_button.dart';
import 'package:dt13_pos/core/widgets/app_bottom_nav_bar.dart';
import 'package:dt13_pos/core/widgets/app_card.dart';
import 'package:dt13_pos/core/widgets/app_text_field.dart';
import 'package:dt13_pos/core/widgets/primary_button.dart';
import 'package:dt13_pos/features/onboarding/data/onboarding_providers.dart';
import 'package:dt13_pos/features/onboarding/domain/business_profile.dart';
import 'package:dt13_pos/features/settings/data/shop_profile.dart';
import 'package:dt13_pos/features/tax/domain/tax_engine.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

enum _PrimarySectorTile {
  retail('Tạp hóa / Bán lẻ', TaxSector.GOODS_DISTRIBUTION),
  foodAndBeverage('Ăn uống', TaxSector.PRODUCTION_TRANSPORT),
  service('Dịch vụ', TaxSector.SERVICE),
  other('Khác (Sản xuất, Cho thuê, Nội dung số)', null);

  const _PrimarySectorTile(this.title, this.directSector);

  final String title;
  final TaxSector? directSector;
}

class BusinessSetupScreen extends ConsumerStatefulWidget {
  const BusinessSetupScreen({super.key});

  @override
  ConsumerState<BusinessSetupScreen> createState() =>
      _BusinessSetupScreenState();
}

class _BusinessSetupScreenState extends ConsumerState<BusinessSetupScreen> {
  final ScrollController _scrollController = ScrollController();
  final TextEditingController _businessNameController = TextEditingController();
  final TextEditingController _taxCodeController = TextEditingController();
  final TextEditingController _addressController = TextEditingController();

  _PrimarySectorTile _selectedTile = _PrimarySectorTile.retail;
  TaxSector _otherSubSector = TaxSector.PRODUCTION_TRANSPORT;
  String _taxMethod = 'PERCENTAGE_OVER_THRESHOLD';
  String? _businessNameError;
  String? _taxCodeError;
  String? _saveError;
  bool _isSaving = false;
  bool _didPrefill = false;

  TaxSector get _effectivePrimarySector =>
      _selectedTile.directSector ?? _otherSubSector;

  static const Map<_PrimarySectorTile, ({String examples, String rate})>
  _tileDetails = {
    _PrimarySectorTile.retail: (
      examples: 'Tạp hóa, siêu thị mini, cửa hàng bán lẻ, vật liệu xây dựng',
      rate: 'GTGT 1% • TNCN 0.5%',
    ),
    _PrimarySectorTile.foodAndBeverage: (
      examples: 'Quán ăn, quán cơm, cà phê, trà sữa, tiệm bánh (nhóm sản xuất)',
      rate: 'GTGT 3% • TNCN 1.5%',
    ),
    _PrimarySectorTile.service: (
      examples: 'Tiệm tóc, spa, sửa xe, giặt ủi, lưu trú, dịch vụ cá nhân',
      rate: 'GTGT 5% • TNCN 2%',
    ),
    _PrimarySectorTile.other: (
      examples:
          'Xưởng sản xuất/vận tải, cho thuê mặt bằng/tài sản, đại lý, nội dung số',
      rate: 'Chọn nhóm cụ thể bên dưới',
    ),
  };

  static const List<
    ({TaxSector sector, String title, String examples, String rate})
  >
  _otherSubOptions = [
    (
      sector: TaxSector.PRODUCTION_TRANSPORT,
      title: 'Sản xuất, vận tải, xây dựng có bao thầu NVL',
      examples: 'Xưởng gia công, mộc, cơ khí, vận tải hàng hóa/hành khách',
      rate: 'GTGT 3% • TNCN 1.5%',
    ),
    (
      sector: TaxSector.RENTAL_AGENT,
      title: 'Cho thuê tài sản, đại lý',
      examples: 'Cho thuê nhà/mặt bằng/xe, đại lý bảo hiểm, xổ số, đa cấp',
      rate: 'GTGT 5% • TNCN 5%',
    ),
    (
      sector: TaxSector.DIGITAL_CONTENT,
      title: 'Nội dung thông tin số',
      examples: 'Sản phẩm phần mềm, trò chơi, video/nội dung số trên nền tảng',
      rate: 'GTGT 5% • TNCN 5%',
    ),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_didPrefill) return;
    final existing = ref.read(businessProfileNotifierProvider).value;
    if (existing != null) {
      _didPrefill = true;
      _businessNameController.text = existing.businessName;
      _taxCodeController.text = existing.taxCode;
      _addressController.text = existing.address ?? '';
      _taxMethod = existing.taxMethod;
      switch (existing.primarySector) {
        case TaxSector.GOODS_DISTRIBUTION:
          _selectedTile = _PrimarySectorTile.retail;
        case TaxSector.SERVICE:
          _selectedTile = _PrimarySectorTile.service;
        case TaxSector.PRODUCTION_TRANSPORT:
          _selectedTile = _PrimarySectorTile.foodAndBeverage;
        case TaxSector.RENTAL_AGENT:
        case TaxSector.DIGITAL_CONTENT:
        case TaxSector.OTHER:
          _selectedTile = _PrimarySectorTile.other;
          _otherSubSector = existing.primarySector;
      }
      return;
    }

    if (ref.exists(shopProfileProvider)) {
      final shop = ref.read(shopProfileProvider).value;
      if (shop != null &&
          (shop.shopName.isNotEmpty ||
              shop.taxCode.isNotEmpty ||
              shop.address.isNotEmpty)) {
        _didPrefill = true;
        _businessNameController.text = shop.shopName;
        _taxCodeController.text = shop.taxCode;
        _addressController.text = shop.address;
      }
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _businessNameController.dispose();
    _taxCodeController.dispose();
    _addressController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: () => FocusManager.instance.primaryFocus?.unfocus(),
      child: Scaffold(
        appBar: AppBar(
          leading: const AppBackButton(),
          titleSpacing: 4,
          titleTextStyle: AppTypography.titleSmall.copyWith(
            fontSize: 19,
            color: AppColors.onPrimary,
          ),
          title: const Text('Khai báo hộ kinh doanh'),
        ),
        bottomNavigationBar: const AppBottomNavBar(selectedIndex: 3),
        body: SafeArea(
          child: SingleChildScrollView(
            controller: _scrollController,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: EdgeInsets.fromLTRB(
              AppSpacing.padding,
              AppSpacing.padding,
              AppSpacing.padding,
              MediaQuery.paddingOf(context).bottom + 24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Bắt đầu sử dụng Taxbook-pos',
                    maxLines: 1,
                    softWrap: false,
                    style: AppTypography.headlineSmall,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Thông tin này giúp ứng dụng ghi nhận hoạt động và ước tính thuế phù hợp.',
                  style: AppTypography.bodyMedium.copyWith(
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 24),
                AppTextField(
                  controller: _businessNameController,
                  label: 'Tên Hộ kinh doanh / Cửa hàng *',
                  hint: 'Nhập tên cửa hàng',
                  errorText: _businessNameError,
                  onChanged: (_) {
                    if (_businessNameError != null || _saveError != null) {
                      setState(() {
                        _businessNameError = null;
                        _saveError = null;
                      });
                    }
                  },
                ),
                const SizedBox(height: 16),
                AppTextField(
                  controller: _taxCodeController,
                  label: 'Mã số thuế *',
                  hint: 'Nhập 10 hoặc 13 chữ số',
                  kind: AppTextFieldKind.taxCode,
                  errorText: _taxCodeError,
                  onChanged: (value) {
                    final trimmed = value.trim();
                    final nextError = trimmed.isEmpty
                        ? null
                        : RegExp(r'^(?:\d{10}|\d{13})$').hasMatch(trimmed)
                        ? null
                        : 'Mã số thuế phải gồm đúng 10 hoặc 13 chữ số.';
                    if (_taxCodeError != nextError || _saveError != null) {
                      setState(() {
                        _taxCodeError = nextError;
                        _saveError = null;
                      });
                    }
                  },
                ),
                const SizedBox(height: 16),
                AppTextField(
                  controller: _addressController,
                  label: 'Địa chỉ kinh doanh (không bắt buộc)',
                  hint: 'Nhập địa chỉ cửa hàng',
                ),
                const SizedBox(height: 24),
                const Text(
                  'Nhóm ngành nghề kinh doanh chính',
                  style: AppTypography.labelLarge,
                ),
                const SizedBox(height: 8),
                for (final tile in _PrimarySectorTile.values) ...[
                  _SectorOptionCard(
                    title: tile.title,
                    examples: _tileDetails[tile]!.examples,
                    rateText: _tileDetails[tile]!.rate,
                    selected: _selectedTile == tile,
                    onTap: () => setState(() => _selectedTile = tile),
                  ),
                  const SizedBox(height: 10),
                ],
                if (_selectedTile == _PrimarySectorTile.other) ...[
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Chọn nhóm ngành cụ thể trong mục Khác',
                          style: AppTypography.titleSmall,
                        ),
                        const SizedBox(height: 8),
                        RadioGroup<TaxSector>(
                          groupValue: _otherSubSector,
                          onChanged: (value) {
                            if (value != null) {
                              setState(() => _otherSubSector = value);
                            }
                          },
                          child: Column(
                            children: [
                              for (final sub in _otherSubOptions)
                                RadioListTile<TaxSector>(
                                  value: sub.sector,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    sub.title,
                                    style: AppTypography.bodyMedium.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  subtitle: Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          sub.examples,
                                          style: AppTypography.bodySmall
                                              .copyWith(
                                                color: AppColors.textSecondary,
                                                height: 1.35,
                                              ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          sub.rate,
                                          style: AppTypography.bodySmall
                                              .copyWith(
                                                color: AppColors.primary,
                                                fontWeight: FontWeight.w600,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                const SizedBox(height: 12),
                const Text(
                  'Phương pháp tính thuế',
                  style: AppTypography.labelLarge,
                ),
                const SizedBox(height: 8),
                AppCard(
                  padding: EdgeInsets.zero,
                  child: RadioGroup<String>(
                    groupValue: _taxMethod,
                    onChanged: (value) {
                      if (value != null) {
                        setState(() => _taxMethod = value);
                      }
                    },
                    child: const Column(
                      children: [
                        RadioListTile<String>(
                          value: 'PERCENTAGE_OVER_THRESHOLD',
                          title: Text('Tỷ lệ phần vượt'),
                          subtitle: Text('Áp dụng cho khung doanh thu 1–3 tỷ'),
                        ),
                        RadioListTile<String>(
                          value: 'PROFIT_BASED',
                          title: Text('Theo lợi nhuận'),
                          subtitle: Text('Doanh thu trừ chi phí hợp lệ'),
                        ),
                      ],
                    ),
                  ),
                ),
                if (_saveError != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _saveError!,
                    style: AppTypography.bodyMedium.copyWith(
                      color: AppColors.error,
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                PrimaryButton(
                  label: 'Hoàn tất & Bắt đầu sử dụng',
                  isLoading: _isSaving,
                  onPressed:
                      _isSaving || _effectivePrimarySector == TaxSector.OTHER
                      ? null
                      : _submit,
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _submit() async {
    final businessName = _businessNameController.text.trim();
    final taxCode = _taxCodeController.text.trim();
    final hasValidName = businessName.isNotEmpty;
    final hasValidTaxCode = RegExp(r'^(?:\d{10}|\d{13})$').hasMatch(taxCode);

    setState(() {
      _businessNameError = hasValidName
          ? null
          : 'Vui lòng nhập tên hộ kinh doanh.';
      _taxCodeError = hasValidTaxCode
          ? null
          : 'Mã số thuế phải gồm đúng 10 hoặc 13 chữ số.';
      _saveError = null;
    });
    if (!hasValidName || !hasValidTaxCode) {
      if (_scrollController.hasClients) {
        await _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
      return;
    }

    final profile = BusinessProfile(
      taxCode: taxCode,
      businessName: businessName,
      address: _addressController.text.trim().isEmpty
          ? null
          : _addressController.text.trim(),
      primarySector: _effectivePrimarySector,
      taxMethod: _taxMethod,
    );

    setState(() => _isSaving = true);
    try {
      await ref
          .read(businessProfileNotifierProvider.notifier)
          .saveBusinessProfile(profile);
      await ref.read(onboardingRepositoryProvider).setOnboardingCompleted(true);
      if (ref.exists(shopProfileProvider)) {
        final currentShop =
            ref.read(shopProfileProvider).value ?? const ShopProfile();
        await ref
            .read(shopProfileProvider.notifier)
            .save(
              currentShop.copyWith(
                shopName: businessName,
                taxCode: taxCode,
                address: _addressController.text.trim(),
              ),
            );
      }
      if (mounted) {
        // Mở từ Truy cập nhanh / Tùy chỉnh → quay lại màn trước.
        // Mở lần đầu (onboarding, không có màn trước) → về Trang chủ.
        if (context.canPop()) {
          context.pop();
        } else {
          context.go(AppRoutes.home);
        }
      }
    } on Exception {
      if (mounted) {
        setState(() {
          _saveError = 'Không thể lưu thông tin lúc này. Vui lòng thử lại.';
        });
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }
}

class _SectorOptionCard extends StatelessWidget {
  const _SectorOptionCard({
    required this.title,
    required this.examples,
    required this.rateText,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String examples;
  final String rateText;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(AppSpacing.radius),
      onTap: onTap,
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.primaryContainer.withValues(alpha: 0.45)
              : Theme.of(context).colorScheme.surface,
          borderRadius: BorderRadius.circular(AppSpacing.radius),
          border: Border.all(
            color: selected ? AppColors.primary : AppColors.border,
            width: selected ? 1.8 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: selected ? AppColors.primary : AppColors.textSecondary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: AppTypography.titleSmall.copyWith(height: 1.3),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.primaryContainer.withValues(
                        alpha: selected ? 0.9 : 0.65,
                      ),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      rateText,
                      style: AppTypography.bodySmall.copyWith(
                        color: AppColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    examples,
                    style: AppTypography.bodySmall.copyWith(
                      color: AppColors.textSecondary,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

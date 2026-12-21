import 'dart:convert';

import 'package:dt13_pos/core/theme/app_colors.dart';
import 'package:dt13_pos/core/theme/app_spacing.dart';
import 'package:dt13_pos/core/theme/app_typography.dart';
import 'package:dt13_pos/core/widgets/app_text_field.dart';
import 'package:dt13_pos/core/widgets/primary_button.dart';
import 'package:dt13_pos/features/settings/data/bank_settings_provider.dart';
import 'package:dt13_pos/features/settings/data/bank_settings_store.dart';
import 'package:dt13_pos/features/settings/data/vn_banks.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

/// Tùy chỉnh → Thông tin ngân hàng.
///
/// Chọn ngân hàng (bottom sheet có ô tìm), nhập số tài khoản (chỉ số), tên
/// chủ tài khoản (tự viết hoa, không dấu), tải ảnh QR (base64 SecureStorage).
/// Nút "Lưu" chỉ bật khi có thay đổi hợp lệ.
class BankScreen extends ConsumerStatefulWidget {
  const BankScreen({super.key});

  static const Key binKey = ValueKey('bank-bin');
  static const Key accountKey = ValueKey('bank-account');
  static const Key nameKey = ValueKey('bank-name');
  static const Key saveKey = ValueKey('bank-save');
  static const Key qrKey = ValueKey('bank-qr-box');

  @override
  ConsumerState<BankScreen> createState() => _BankScreenState();
}

class _BankScreenState extends ConsumerState<BankScreen> {
  final _accountCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  String _selectedBin = '';
  String _qrBase64 = '';
  bool _populated = false;
  bool _saving = false;

  @override
  void dispose() {
    _accountCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  void _populate(BankSettings s) {
    if (_populated) return;
    _populated = true;
    _selectedBin = s.bankBin;
    _accountCtrl.text = s.accountNumber;
    _nameCtrl.text = s.accountName;
    _qrBase64 = s.qrImageBase64;
  }

  bool get _hasChanges {
    final s = ref.read(bankSettingsProvider).value;
    if (s == null) return false;
    return _selectedBin != s.bankBin ||
        _accountCtrl.text.trim() != s.accountNumber ||
        _nameCtrl.text.trim() != s.accountName ||
        _qrBase64 != s.qrImageBase64;
  }

  bool get _canSave => !_saving && _hasChanges;

  Future<void> _pickQrImage() async {
    try {
      final picker = ImagePicker();
      final picked = await picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 800,
        maxHeight: 800,
        imageQuality: 80,
      );
      if (picked == null) return;
      final bytes = await picked.readAsBytes();
      setState(() => _qrBase64 = base64Encode(bytes));
    } catch (_) {
      // Lỗi quyền/thu hồi: giữ nguyên ảnh cũ.
    }
  }

  Future<void> _save() async {
    if (!_canSave) return;
    setState(() => _saving = true);
    await ref
        .read(bankSettingsProvider.notifier)
        .save(
          BankSettings(
            bankBin: _selectedBin,
            accountNumber: _accountCtrl.text.trim(),
            accountName: _nameCtrl.text.trim(),
            qrImageBase64: _qrBase64,
          ),
        );
    if (!mounted) return;
    setState(() => _saving = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Đã lưu thông tin ngân hàng')),
      );
  }

  Future<void> _pickBank() async {
    final chosen = await showModalBottomSheet<VnBank>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (_) => const _BankPickerSheet(),
    );
    if (chosen != null) {
      setState(() => _selectedBin = chosen.bin);
    }
  }

  VnBank? get _selectedBank {
    if (_selectedBin.isEmpty) return null;
    for (final b in vnBanks) {
      if (b.bin == _selectedBin) return b;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final bankAsync = ref.watch(bankSettingsProvider);
    bankAsync.whenData(_populate);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Thông tin ngân hàng'),
        leading: BackButton(onPressed: () => context.pop()),
      ),
      body: bankAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => const Center(
          child: Text('Không tải được thông tin. Vui lòng thử lại.'),
        ),
        data: (_) => ListView(
          padding: const EdgeInsets.all(AppSpacing.padding),
          children: [
            const Text('Ngân hàng', style: AppTypography.labelLarge),
            const SizedBox(height: 8),
            GestureDetector(
              onTap: _pickBank,
              child: Container(
                height: AppSpacing.fieldHeight,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(AppSpacing.radius),
                  border: Border.all(color: AppColors.inputBorder),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _selectedBank != null
                            ? '${_selectedBank!.shortName} – ${_selectedBank!.name}'
                            : 'Chọn ngân hàng',
                        style: AppTypography.bodyLarge.copyWith(
                          color: _selectedBank != null
                              ? AppColors.textPrimary
                              : AppColors.muted,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const Icon(
                      Icons.keyboard_arrow_down_rounded,
                      color: AppColors.muted,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.padding),
            AppTextField(
              key: BankScreen.accountKey,
              controller: _accountCtrl,
              label: 'Số tài khoản',
              kind: AppTextFieldKind.taxCode,
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: AppSpacing.padding),
            AppTextField(
              key: BankScreen.nameKey,
              controller: _nameCtrl,
              label: 'Tên chủ tài khoản',
              hint: 'NGUYEN VAN A (không dấu, in hoa)',
              onChanged: (v) {
                // Tự viết hoa, bỏ dấu.
                final upper = _removeDiacritics(v).toUpperCase();
                if (upper != v) {
                  _nameCtrl.value = TextEditingValue(
                    text: upper,
                    selection: TextSelection.collapsed(offset: upper.length),
                  );
                }
                setState(() {});
              },
            ),
            const SizedBox(height: AppSpacing.padding),
            const Text(
              'Ảnh mã QR chuyển khoản',
              style: AppTypography.labelLarge,
            ),
            const SizedBox(height: 8),
            _QrUploadBox(
              key: BankScreen.qrKey,
              base64Image: _qrBase64,
              onTap: _pickQrImage,
            ),
            const SizedBox(height: 8),
            Text(
              'Ảnh QR hiển thị khi khách chọn thanh toán chuyển khoản.',
              style: AppTypography.bodyMedium.copyWith(
                color: AppColors.textSecondary,
              ),
            ),
            const SizedBox(height: 24),
            PrimaryButton(
              key: BankScreen.saveKey,
              label: 'Lưu',
              isLoading: _saving,
              onPressed: _canSave ? _save : null,
            ),
          ],
        ),
      ),
    );
  }
}

/// Ô tải ảnh QR (nét đứt khi chưa có, xem trước khi đã có).
class _QrUploadBox extends StatelessWidget {
  const _QrUploadBox({
    required this.base64Image,
    required this.onTap,
    super.key,
  });

  final String base64Image;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hasImage = base64Image.isNotEmpty;

    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 180,
        decoration: BoxDecoration(
          color: AppColors.background,
          borderRadius: BorderRadius.circular(AppSpacing.radius),
          border: Border.all(
            color: hasImage ? AppColors.primary : AppColors.muted,
            width: hasImage ? 2 : 1.5,
          ),
        ),
        child: hasImage
            ? ClipRRect(
                borderRadius: BorderRadius.circular(AppSpacing.radius - 2),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    _buildImage(),
                    Positioned(
                      right: 8,
                      bottom: 8,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.surface.withValues(alpha: 0.9),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(
                              Icons.edit_outlined,
                              size: 14,
                              color: AppColors.primary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Đổi ảnh',
                              style: AppTypography.labelSmall.copyWith(
                                color: AppColors.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              )
            : Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: AppColors.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.qr_code_2_rounded,
                      size: 36,
                      color: AppColors.primary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Chạm để tải ảnh QR',
                    style: AppTypography.bodyMedium.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Chọn từ thư viện hoặc chụp mới',
                    style: AppTypography.bodyMedium.copyWith(
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildImage() {
    try {
      final bytes = base64Decode(base64Image);
      return Image.memory(bytes, fit: BoxFit.contain);
    } catch (_) {
      return const Center(
        child: Icon(
          Icons.broken_image_outlined,
          color: AppColors.muted,
          size: 48,
        ),
      );
    }
  }
}

/// Bottom sheet chọn ngân hàng với ô tìm kiếm.
class _BankPickerSheet extends StatefulWidget {
  const _BankPickerSheet();

  @override
  State<_BankPickerSheet> createState() => _BankPickerSheetState();
}

class _BankPickerSheetState extends State<_BankPickerSheet> {
  final _searchCtrl = TextEditingController();
  List<VnBank> _filtered = vnBanks;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _filter(String query) {
    final q = query.toLowerCase();
    setState(() {
      _filtered = vnBanks
          .where(
            (b) =>
                b.shortName.toLowerCase().contains(q) ||
                b.name.toLowerCase().contains(q) ||
                b.bin.contains(q),
          )
          .toList();
    });
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (context, scrollCtrl) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              children: [
                Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 12),
                const Text('Chọn ngân hàng', style: AppTypography.titleSmall),
                const SizedBox(height: 12),
                TextField(
                  controller: _searchCtrl,
                  onChanged: _filter,
                  decoration: const InputDecoration(
                    hintText: 'Tìm theo tên hoặc BIN…',
                    prefixIcon: Icon(Icons.search_rounded),
                    contentPadding: EdgeInsets.symmetric(vertical: 10),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView.separated(
              controller: scrollCtrl,
              itemCount: _filtered.isEmpty ? 1 : _filtered.length,
              separatorBuilder: (_, _) =>
                  const Divider(height: 1, indent: 16, color: AppColors.border),
              itemBuilder: (_, i) {
                if (_filtered.isEmpty) {
                  return Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Text(
                        'Không tìm thấy ngân hàng',
                        style: AppTypography.bodyMedium.copyWith(
                          color: AppColors.muted,
                        ),
                      ),
                    ),
                  );
                }
                final b = _filtered[i];
                return ListTile(
                  title: Text(b.shortName, style: AppTypography.bodyLarge),
                  subtitle: Text(
                    b.name,
                    style: AppTypography.bodyMedium.copyWith(
                      color: AppColors.textSecondary,
                    ),
                  ),
                  trailing: Text(
                    b.bin,
                    style: AppTypography.labelSmall.copyWith(
                      color: AppColors.muted,
                    ),
                  ),
                  onTap: () => Navigator.of(context).pop(b),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Bỏ dấu tiếng Việt. Dùng để ép tên chủ tài khoản thành ASCII.
String _removeDiacritics(String s) {
  const vietnamese =
      'àáảãạăắặẵẳầấẩẫậâắặẵẳặđèéẻẽẹêếềểễệìíỉĩịòóỏõọôốồổỗộơớờởỡợùúủũụưứừửữựỳýỷỹỵ'
      'ÀÁẢÃẠĂẮẶẴẲẦẤẨẪẬÂẮẶẴẲẶĐÈÉẺẼẸÊẾỀỂỄỆÌÍỈĨỊÒÓỎÕỌÔỐỒỔỖỘƠỚỜỞỠỢÙÚỦŨỤƯỨỪỬỮỰỲÝỶỸỴ';
  const ascii =
      'aaaaaaaaaaaaaaaaaaadeeeeeeeeeeeiiiiiooooooooooooooooouuuuuuuuuuuyyyyy'
      'AAAAAAAAAAAAAAAAAAAAdEEEEEEEEEEEIIIIIOOOOOOOOOOOOOOOOOUUUUUUUUUUUYYYYY';
  final buf = StringBuffer();
  for (final ch in s.runes) {
    final c = String.fromCharCode(ch);
    final idx = vietnamese.indexOf(c);
    buf.write(idx >= 0 ? ascii[idx] : c);
  }
  return buf.toString();
}

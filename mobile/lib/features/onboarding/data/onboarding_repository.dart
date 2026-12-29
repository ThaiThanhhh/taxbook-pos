import 'dart:convert';

import 'package:dt13_pos/features/onboarding/domain/business_profile.dart';
import 'package:shared_preferences/shared_preferences.dart';

class OnboardingRepository {
  OnboardingRepository({String? scope = ''})
    : _businessProfileKey = scope == null
          ? null
          : '${scope}onboarding.business_profile',
      _onboardingCompletedKey = scope == null
          ? null
          : '${scope}onboarding.completed';
  final String? _businessProfileKey;
  final String? _onboardingCompletedKey;

  BusinessProfile? _temporaryProfile;
  bool _temporaryDone = false;

  Future<void> saveBusinessProfile(BusinessProfile profile) async {
    if (_businessProfileKey == null) {
      _temporaryProfile = profile;
      return;
    }
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setString(
      _businessProfileKey,
      jsonEncode(profile.toJson()),
    );
    if (!saved) {
      throw Exception('Không thể lưu thông tin hộ kinh doanh.');
    }
  }

  Future<BusinessProfile?> getBusinessProfile() async {
    if (_businessProfileKey == null) return _temporaryProfile;
    final preferences = await SharedPreferences.getInstance();
    final encoded = preferences.getString(_businessProfileKey);
    if (encoded == null) return null;

    final Object? decoded = jsonDecode(encoded);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Thông tin hộ kinh doanh không hợp lệ.');
    }
    return BusinessProfile.fromJson(decoded);
  }

  Future<void> setOnboardingCompleted(bool completed) async {
    if (_onboardingCompletedKey == null) {
      _temporaryDone = completed;
      return;
    }
    final preferences = await SharedPreferences.getInstance();
    final saved = await preferences.setBool(_onboardingCompletedKey, completed);
    if (!saved) {
      throw Exception('Không thể lưu trạng thái hoàn tất khai báo.');
    }
  }

  Future<bool> isOnboardingCompleted() async {
    if (_onboardingCompletedKey == null) return _temporaryDone;
    final preferences = await SharedPreferences.getInstance();
    return preferences.getBool(_onboardingCompletedKey) ?? false;
  }
}

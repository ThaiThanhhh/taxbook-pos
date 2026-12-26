import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:dt13_pos/features/onboarding/domain/household.dart';

String? _optional(String? raw) {
  final value = raw?.trim();
  return value == null || value.isEmpty ? null : value;
}

Map<String, String?> onboardingBody(BusinessSetup setup) => {
  'shop_name': setup.shopName.trim(),
  'address': _optional(setup.address),
  'business_phone': _optional(setup.phone),
  'sector_code': setup.industry.code,
};

Household parseHousehold(Object? body, String expectedId) {
  const invalid = HouseholdFailure.malformed;
  if (body is! Map<String, dynamic>) throw invalid;
  String? field(String key, int max, {int min = 1, bool nullable = false}) {
    if (!body.containsKey(key)) throw HouseholdFailure.missingField;
    final Object? value = body[key];
    if (nullable && value == null) return null;
    if (value is! String) throw HouseholdFailure.wrongType;
    if (value.trim().runes.length < min ||
        value.trim().runes.length > max ||
        value.contains('\u0000')) {
      throw invalid;
    }
    return value;
  }

  DateTime timestamp(String value) {
    // Reject normalized overflow dates, but allow UTC with or without fractions.
    final date = DateTime.tryParse(value);
    if (date == null ||
        !date.isUtc ||
        !RegExp(
          r'^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(\.\d{1,6})?Z$',
        ).hasMatch(value) ||
        !date.toIso8601String().startsWith(value.substring(0, 19))) {
      throw invalid;
    }
    return date;
  }

  final id = field('household_id', 200)!;
  if (id != id.trim()) throw invalid;
  if (id != expectedId) throw HouseholdFailure.sessionMismatch;
  final owner = field('owner_name', 60, min: 2)!;
  final name = field('shop_name', 200, nullable: true);
  final phone = field('business_phone', 10, nullable: true);
  final tax = field('tax_code', 13, nullable: true);
  final code = field('sector_code', 32, nullable: true);
  // Industry.parse is intentionally permissive for legacy storage only.
  final industry = Industry.values.where((i) => i.code == code).firstOrNull;
  final completed = field('onboarding_completed_at', 32, nullable: true);
  if (!body.containsKey('household_setup_done')) {
    throw HouseholdFailure.missingField;
  }
  final Object? done = body['household_setup_done'];
  if (done is! bool) throw HouseholdFailure.wrongType;
  if (owner != owner.trim() ||
      (phone != null && !RegExp(r'^0[0-9]{9}$').hasMatch(phone)) ||
      (tax != null && !RegExp(r'^[0-9]{10}([0-9]{3})?$').hasMatch(tax)) ||
      (code != null && industry == null) ||
      done != (completed != null) ||
      (done && (name == null || industry == null))) {
    throw invalid;
  }
  return Household(
    householdId: id,
    ownerName: owner,
    shopName: name,
    address: field('address', 500, nullable: true),
    businessPhone: phone,
    taxCode: tax,
    industry: industry,
    householdSetupDone: done,
    onboardingCompletedAt: completed == null ? null : timestamp(completed),
    updatedAt: timestamp(field('updated_at', 32)!),
  );
}

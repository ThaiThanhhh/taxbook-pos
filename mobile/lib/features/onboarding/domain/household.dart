import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';

enum HouseholdFailure implements Exception {
  unauthenticated,
  forbidden,
  notFound,
  validation,
  server,
  offline,
  timeout,
  cancelled,
  missingField,
  wrongType,
  malformed,
  sessionMismatch,
  busy,
  unknown;

  /// After an ambiguous PUT, read the profile before deciding to retry.
  bool get reconcileAfterPut => switch (this) {
    timeout ||
    offline ||
    server ||
    missingField ||
    wrongType ||
    malformed ||
    cancelled ||
    unknown => true,
    _ => false,
  };
}

final class Household {
  const Household({
    required this.householdId,
    required this.ownerName,
    required this.shopName,
    required this.address,
    required this.businessPhone,
    required this.taxCode,
    required this.industry,
    required this.onboardingCompletedAt,
    required this.householdSetupDone,
    required this.updatedAt,
  });

  final String householdId;
  final String ownerName;
  final String? shopName;
  final String? address;
  final String? businessPhone;
  final String? taxCode;
  final Industry? industry;
  final DateTime? onboardingCompletedAt;
  final bool householdSetupDone;
  final DateTime updatedAt;

  BusinessSetup? toBusinessSetup() {
    final name = shopName;
    final sector = industry;
    if (name == null || sector == null) return null;
    return BusinessSetup(
      shopName: name,
      address: address,
      phone: businessPhone ?? '',
      industry: sector,
    );
  }
}

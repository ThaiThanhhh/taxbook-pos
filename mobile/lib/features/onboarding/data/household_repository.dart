import 'package:dt13_pos/features/onboarding/data/household_api.dart';
import 'package:dt13_pos/features/onboarding/domain/business_setup.dart';
import 'package:dt13_pos/features/onboarding/domain/household.dart';

/// No local writes. On ambiguous completion call readCurrent before retrying.
/// Serialize reads and writes so an older GET cannot supersede a successful PUT.
final class HouseholdRepository {
  HouseholdRepository(this._api);
  final HouseholdApi _api;
  bool _busy = false;

  Future<Household> readCurrent() => _run(_api.read);

  /// First setup only, never profile editing. Always return the server snapshot.
  Future<Household> completeOnboarding(BusinessSetup setup) =>
      _run(() => _api.complete(setup));

  Future<Household> _run(Future<Household> Function() request) async {
    if (_busy) throw HouseholdFailure.busy;
    _busy = true;
    try {
      return await request();
    } finally {
      _busy = false;
    }
  }
}

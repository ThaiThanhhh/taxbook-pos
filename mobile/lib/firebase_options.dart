import 'package:firebase_core/firebase_core.dart';

/// Firebase client options are supplied at build/run time, not committed.
/// Real Firebase Auth in the dev flavor must define all required values.
/// The fake-auth workflow never initializes Firebase.
abstract final class DefaultFirebaseOptions {
  static const _apiKey = String.fromEnvironment('FIREBASE_API_KEY');
  static const _appId = String.fromEnvironment('FIREBASE_APP_ID');
  static const _messagingSenderId =
      String.fromEnvironment('FIREBASE_MESSAGING_SENDER_ID');
  static const _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const _storageBucket =
      String.fromEnvironment('FIREBASE_STORAGE_BUCKET');

  static FirebaseOptions get currentPlatform {
    final missing = <String>[
      if (_apiKey.isEmpty) 'FIREBASE_API_KEY',
      if (_appId.isEmpty) 'FIREBASE_APP_ID',
      if (_messagingSenderId.isEmpty) 'FIREBASE_MESSAGING_SENDER_ID',
      if (_projectId.isEmpty) 'FIREBASE_PROJECT_ID',
    ];
    if (missing.isNotEmpty) {
      throw StateError(
        'Firebase Auth is enabled, but required build defines are missing: '
        '${missing.join(', ')}.',
      );
    }

    return FirebaseOptions(
      apiKey: _apiKey,
      appId: _appId,
      messagingSenderId: _messagingSenderId,
      projectId: _projectId,
      storageBucket: _storageBucket.isEmpty ? null : _storageBucket,
    );
  }
}

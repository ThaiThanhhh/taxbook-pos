import 'package:firebase_auth/firebase_auth.dart';

enum TestStartMode {
  codeSent,
  automatic,
  retrievalTimeout,
  callbackError,
  requestError,
  sentThenAutomatic,
  silent,
}

class TestUser implements User {
  String? token = 'test-firebase-id-token';
  Object? tokenError;
  bool? forceRefreshUsed;

  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async {
    forceRefreshUsed = forceRefresh;

    final error = tokenError;
    if (error != null) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }

    return token;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    return super.noSuchMethod(invocation);
  }
}

class TestUserCredential implements UserCredential {
  TestUserCredential(this.user);

  @override
  final User? user;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    return super.noSuchMethod(invocation);
  }
}

class TestFirebaseAuth implements FirebaseAuth {
  TestStartMode mode = TestStartMode.codeSent;

  User? testUser = TestUser();
  String? receivedPhone;
  int? receivedResendToken;
  AuthCredential? receivedCredential;

  final List<String> events = [];
  int verifyCalls = 0;
  int signInCalls = 0;
  int signOutCalls = 0;

  Object? signInError;
  Object? signOutError;

  final automaticCredential = PhoneAuthProvider.credential(
    verificationId: 'automatic-verification',
    smsCode: '123456',
  );

  @override
  Future<void> verifyPhoneNumber({
    String? phoneNumber,
    PhoneMultiFactorInfo? multiFactorInfo,
    required PhoneVerificationCompleted verificationCompleted,
    required PhoneVerificationFailed verificationFailed,
    required PhoneCodeSent codeSent,
    required PhoneCodeAutoRetrievalTimeout codeAutoRetrievalTimeout,
    String? autoRetrievedSmsCodeForTesting,
    Duration timeout = const Duration(seconds: 30),
    int? forceResendingToken,
    MultiFactorSession? multiFactorSession,
  }) async {
    verifyCalls++;
    events.add('firebase:start');
    receivedPhone = phoneNumber;
    receivedResendToken = forceResendingToken;

    switch (mode) {
      case TestStartMode.codeSent:
        codeSent('test-verification-id', 42);
        return;

      case TestStartMode.automatic:
        verificationCompleted(automaticCredential);
        return;

      case TestStartMode.retrievalTimeout:
        codeAutoRetrievalTimeout('timeout-verification-id');
        return;

      case TestStartMode.callbackError:
        verificationFailed(FirebaseAuthException(code: 'too-many-requests'));
        return;

      case TestStartMode.requestError:
        throw FirebaseAuthException(code: 'network-request-failed');

      case TestStartMode.sentThenAutomatic:
        codeSent('first-verification-id', 42);
        verificationCompleted(automaticCredential);
        return;

      case TestStartMode.silent:
        return;
    }
  }

  @override
  Future<UserCredential> signInWithCredential(AuthCredential credential) async {
    signInCalls++;
    events.add('firebase:signin');
    receivedCredential = credential;

    final error = signInError;
    if (error != null) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }

    return TestUserCredential(testUser);
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    events.add('firebase:signout');

    final error = signOutError;
    if (error != null) {
      Error.throwWithStackTrace(error, StackTrace.current);
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    return super.noSuchMethod(invocation);
  }
}

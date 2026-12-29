import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';

sealed class PhoneOtpStart {
  const PhoneOtpStart();
}

final class PhoneOtpCodeSent extends PhoneOtpStart {
  const PhoneOtpCodeSent({required this.verificationId, this.resendToken});

  final String verificationId;
  final int? resendToken;

  @override
  String toString() => 'PhoneOtpCodeSent(***)';
}

final class PhoneOtpAutoVerified extends PhoneOtpStart {
  const PhoneOtpAutoVerified(this.credential);

  final PhoneAuthCredential credential;

  @override
  String toString() => 'PhoneOtpAutoVerified(***)';
}

abstract interface class PhoneOtpService {
  Future<PhoneOtpStart> start({required String phone, int? resendToken});

  Future<String> verifyCode({
    required String verificationId,
    required String smsCode,
  });

  Future<String> verifyAutomatic(PhoneOtpAutoVerified result);
}

final class FirebasePhoneAuthService implements PhoneOtpService {
  FirebasePhoneAuthService(this._auth);

  final FirebaseAuth _auth;
  bool _signingIn = false;

  static String toE164(String phone) {
    if (phone.length != 10 || !RegExp(r'^0[0-9]{9}$').hasMatch(phone)) {
      throw const FormatException('Invalid phone number');
    }

    return '+84${phone.substring(1)}';
  }

  @override
  Future<PhoneOtpStart> start({required String phone, int? resendToken}) async {
    final e164 = toE164(phone);
    final result = Completer<PhoneOtpStart>();

    void complete(PhoneOtpStart value) {
      if (!result.isCompleted) {
        result.complete(value);
      }
    }

    void fail(Object error, StackTrace stackTrace) {
      if (!result.isCompleted) {
        result.completeError(error, stackTrace);
      }
    }

    final timer = Timer(
      const Duration(seconds: 90),
      () => fail(
        TimeoutException('Phone verification timed out'),
        StackTrace.current,
      ),
    );

    unawaited(
      Future<void>.sync(
        () => _auth.verifyPhoneNumber(
          phoneNumber: e164,
          timeout: const Duration(seconds: 60),
          forceResendingToken: resendToken,
          verificationCompleted: (credential) {
            complete(PhoneOtpAutoVerified(credential));
          },
          verificationFailed: (error) {
            fail(error, StackTrace.current);
          },
          codeSent: (verificationId, token) {
            complete(
              PhoneOtpCodeSent(
                verificationId: verificationId,
                resendToken: token,
              ),
            );
          },
          codeAutoRetrievalTimeout: (verificationId) {
            complete(PhoneOtpCodeSent(verificationId: verificationId));
          },
        ),
      ).then<void>((_) {}, onError: fail),
    );

    try {
      return await result.future;
    } finally {
      timer.cancel();
    }
  }

  @override
  Future<String> verifyCode({
    required String verificationId,
    required String smsCode,
  }) async {
    if (smsCode.length != 6 || !RegExp(r'^[0-9]{6}$').hasMatch(smsCode)) {
      throw const FormatException('Invalid OTP code');
    }

    final credential = PhoneAuthProvider.credential(
      verificationId: verificationId,
      smsCode: smsCode,
    );

    return _exchange(credential);
  }

  @override
  Future<String> verifyAutomatic(PhoneOtpAutoVerified result) {
    return _exchange(result.credential);
  }

  Future<String> _exchange(PhoneAuthCredential credential) async {
    if (_signingIn) {
      throw StateError('Phone verification already in progress');
    }

    _signingIn = true;

    try {
      try {
        final response = await _auth.signInWithCredential(credential);

        final user = response.user;

        if (user == null) {
          throw StateError('Firebase user unavailable');
        }

        final token = await user.getIdToken(true);

        if (token == null || token.isEmpty) {
          throw StateError('Firebase ID token unavailable');
        }

        return token;
      } finally {
        await _auth.signOut();
      }
    } finally {
      _signingIn = false;
    }
  }
}

import {
  Inject,
  Injectable,
  UnauthorizedException,
  ServiceUnavailableException,
} from '@nestjs/common';

import {
  applicationDefault,
  getApps,
  initializeApp,
} from 'firebase-admin/app';

import { getAuth } from 'firebase-admin/auth';

export const FIREBASE_AUTH_VERIFIER = Symbol(
  'FIREBASE_AUTH_VERIFIER',
);

export interface FirebaseClaims {
  uid: string;
  phone_number?: string;
  auth_time: number;

  firebase: {
    sign_in_provider: string;
  };
}

export interface FirebaseAuthVerifier {
  verifyIdToken(
    idTokenValue: string,
    checkRevoked: boolean,
  ): Promise<FirebaseClaims>;
}

export interface FirebaseChallenge {
  phone: string;
  created_at: Date;
  expires_at: Date;
}

export interface VerifiedFirebaseIdentity {
  uid: string;
  phone: string;
  authenticated_at: Date;
}

export function createFirebaseAuthVerifier():
  FirebaseAuthVerifier {
  const projectId =
    process.env.FIREBASE_PROJECT_ID?.trim();

  if (!projectId) {
    throw new Error(
      'FIREBASE_PROJECT_ID is required',
    );
  }

  if (process.env.FIREBASE_AUTH_EMULATOR_HOST) {
    throw new Error(
      'Firebase Auth Emulator is not allowed by this verifier',
    );
  }

  const appName = 'taxbook-auth';

  const existing = getApps().find(
    (app) => app.name === appName,
  );

  if (
    existing &&
    existing.options.projectId !== projectId
  ) {
    throw new Error(
      'Firebase project configuration mismatch',
    );
  }

  const app =
    existing ??
    initializeApp(
      {
        credential: applicationDefault(),
        projectId,
      },
      appName,
    );

  return getAuth(app);
}

export const firebaseAuthVerifierProvider = {
  provide: FIREBASE_AUTH_VERIFIER,
  useFactory: (): FirebaseAuthVerifier => ({
    async verifyIdToken(
      idTokenValue: string,
      checkRevoked: boolean,
    ): Promise<FirebaseClaims> {
      return createFirebaseAuthVerifier()
        .verifyIdToken(
          idTokenValue,
          checkRevoked,
        );
    },
  }),
};

const INVALID_TOKEN_CODES = new Set([
  'auth/argument-error',
  'auth/invalid-id-token',
  'auth/id-token-expired',
  'auth/id-token-revoked',
  'auth/user-disabled',
  'auth/user-not-found',
]);

@Injectable()
export class FirebaseTokenService {
  constructor(
    @Inject(FIREBASE_AUTH_VERIFIER)
    private readonly verifier: FirebaseAuthVerifier,
  ) {}

  private reject(): never {
    throw new UnauthorizedException(
      'Invalid or expired OTP verification',
    );
  }

  private normalizePhone(phone: string): string {
    if (
      typeof phone !== 'string' ||
      !/^0[0-9]{9}$/.test(phone)
    ) {
      return this.reject();
    }

    return '+84' + phone.slice(1);
  }

  async verify(
    idTokenValue: string,
    challenge: FirebaseChallenge,
  ): Promise<VerifiedFirebaseIdentity> {
    const expectedPhone = this.normalizePhone(
      challenge.phone,
    );

    const createdAt =
      challenge.created_at.getTime();

    const expiresAt =
      challenge.expires_at.getTime();

    const now = Date.now();

    if (
      !Number.isFinite(createdAt) ||
      !Number.isFinite(expiresAt) ||
      createdAt > now ||
      expiresAt <= createdAt ||
      expiresAt - createdAt > 300_000 ||
      expiresAt <= now
    ) {
      return this.reject();
    }

    let claims: FirebaseClaims;

    try {
      claims = await this.verifier.verifyIdToken(
        idTokenValue,
        true,
      );
    } catch (error: unknown) {
      const code =
        typeof error === 'object' &&
        error !== null &&
        'code' in error
          ? String(error.code)
          : '';

      if (INVALID_TOKEN_CODES.has(code)) {
        return this.reject();
      }

      throw new ServiceUnavailableException(
        'OTP verification temporarily unavailable',
      );
    }

    const verifiedAt = Date.now();

    if (
      typeof claims.uid !== 'string' ||
      claims.uid.length === 0
    ) {
      return this.reject();
    }

    if (
      claims.firebase?.sign_in_provider !==
      'phone'
    ) {
      return this.reject();
    }

    if (
      claims.phone_number !== expectedPhone
    ) {
      return this.reject();
    }

    if (
      !Number.isSafeInteger(claims.auth_time) ||
      claims.auth_time <=
        Math.floor(createdAt / 1000) ||
      claims.auth_time >
        Math.floor(verifiedAt / 1000) ||
      verifiedAt >= expiresAt
    ) {
      return this.reject();
    }

    return {
      uid: claims.uid,
      phone: challenge.phone,
      authenticated_at: new Date(
        claims.auth_time * 1000,
      ),
    };
  }
}
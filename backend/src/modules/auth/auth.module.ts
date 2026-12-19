import { Module } from '@nestjs/common';

import { AuthController } from './auth.controller';
import { AuthService } from './auth.service';

import { AuthRepository } from './auth.repository';
import { AuthSessionRepository } from './auth-session.repository';
import { AuthChallengeRepository } from './auth-challenge.repository';

import { PinService } from './pin.service';
import { AuthTokenService } from './auth-token.service';

import {
  FirebaseTokenService,
  firebaseAuthVerifierProvider,
} from './firebase-token.service';

@Module({
  controllers: [
    AuthController,
  ],

  providers: [
    AuthService,
    AuthRepository,
    AuthSessionRepository,
    AuthChallengeRepository,
    PinService,
    AuthTokenService,
    FirebaseTokenService,
    firebaseAuthVerifierProvider,
  ],

  exports: [
    AuthService,
  ],
})
export class AuthModule {}
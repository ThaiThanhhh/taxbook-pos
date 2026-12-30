import {
  IsString,
  IsNotEmpty,
  IsUUID,
  IsJWT,
  MaxLength,
} from 'class-validator';

export class VerifyFirebaseOtpDto {
  @IsString()
  @IsNotEmpty()
  @IsUUID('4')
  challenge_id!: string;

  @IsString()
  @IsNotEmpty()
  @IsJWT()
  @MaxLength(8192)
  firebase_id_token!: string;
}
import { Type } from 'class-transformer';
import { ArrayMaxSize, IsArray, IsDateString, IsIn, IsJWT, IsNotEmpty, IsOptional, IsString, ValidateNested } from 'class-validator';

export class RefreshDto {
  @IsString()
  @IsNotEmpty()
  refreshToken!: string;
}

export class LogoutDto {
  @IsOptional()
  @IsString()
  refreshToken?: string;
}

export class ConsentDto {
  @IsIn(['terms', 'privacy'])
  document!: 'terms' | 'privacy';

  /** ISO 8601 timestamp of when the user accepted, captured client-side. */
  @IsDateString()
  acceptedAt!: string;
}

export class FirebaseLoginDto {
  @IsJWT({ message: 'idToken must be a Firebase ID token' })
  @IsNotEmpty()
  idToken!: string;

  // Client sends an array of consent records, not a single object.
  @IsOptional()
  @IsArray()
  @ArrayMaxSize(10)
  @ValidateNested({ each: true })
  @Type(() => ConsentDto)
  consent?: ConsentDto[];
}

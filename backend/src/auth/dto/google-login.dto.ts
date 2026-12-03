import { Type } from 'class-transformer';
import { ArrayMaxSize, IsArray, IsJWT, IsNotEmpty, IsOptional, ValidateNested } from 'class-validator';
import { ConsentDto } from './auth.dto';

export class GoogleLoginDto {
  @IsJWT({ message: 'idToken must be a Google ID token' })
  @IsNotEmpty()
  idToken!: string;

  // Same contract as FirebaseLoginDto.consent: an array of consent records.
  @IsOptional()
  @IsArray()
  @ArrayMaxSize(10)
  @ValidateNested({ each: true })
  @Type(() => ConsentDto)
  consent?: ConsentDto[];
}

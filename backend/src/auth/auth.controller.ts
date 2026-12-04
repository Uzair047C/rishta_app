import { Body, Controller, Get, HttpCode, HttpStatus, Post, Req } from '@nestjs/common';
import { Throttle } from '@nestjs/throttler';
import { Request } from 'express';
import { AuthService } from './auth.service';
import { Public } from './public.decorator';
import { CurrentUser } from './current-user.decorator';
import { GoogleLoginDto } from './dto/google-login.dto';
import { FirebaseLoginDto, LogoutDto, RefreshDto } from './dto/auth.dto';

/** Capture-context for consent audit rows. Undefined fields stay NULL. */
function consentMeta(req: Request): { ip?: string; userAgent?: string } {
  return { ip: req.ip, userAgent: req.headers['user-agent'] };
}

// JwtAuthGuard is a global APP_GUARD; @Public opts routes out.
@Controller('auth')
export class AuthController {
  constructor(private readonly authService: AuthService) {}

  // /auth/* 10/min/IP
  @Throttle({ default: { limit: 10, ttl: 60_000 } })
  @Post('google')
  @Public()
  async googleLogin(@Req() req: Request, @Body() dto: GoogleLoginDto) {
    return this.authService.googleLogin(dto.idToken, dto.consent, consentMeta(req));
  }

  @Throttle({ default: { limit: 10, ttl: 60_000 } })
  @Post('firebase')
  @Public()
  async firebaseLogin(@Req() req: Request, @Body() dto: FirebaseLoginDto) {
    return this.authService.firebaseLogin(dto.idToken, dto.consent, consentMeta(req));
  }

  // refresh 30/min/IP
  @Throttle({ default: { limit: 30, ttl: 60_000 } })
  @Post('refresh')
  @Public()
  async refresh(@Body() dto: RefreshDto) {
    return this.authService.refreshAccessToken(dto.refreshToken);
  }

  @Post('logout')
  @HttpCode(HttpStatus.OK)
  async logout(@CurrentUser() userId: string, @Body() dto: LogoutDto) {
    return this.authService.logout(userId, dto.refreshToken);
  }

  @Get('me')
  async getProfile(@CurrentUser() userId: string) {
    try {
      return await this.authService.getProfileSummary(userId);
    } catch {
      return { userId: null };
    }
  }

  @Get('stream-token')
  async getStreamToken(@CurrentUser() userId: string) {
    return this.authService.getStreamToken(userId);
  }
}

import { Test, TestingModule } from '@nestjs/testing';
import { UnauthorizedException, ForbiddenException } from '@nestjs/common';
import { AuthController } from './auth.controller';
import { AuthService } from './auth.service';
import { JwtAuthGuard } from './jwt-auth.guard';
import { Reflector } from '@nestjs/core';
import { JwtService } from '@nestjs/jwt';
import { ConfigService } from '@nestjs/config';
import { Db } from '../db/db';
import { RefreshDto } from './dto/auth.dto';

describe('AuthController', () => {
  let controller: AuthController;
  let authService: jest.Mocked<AuthService>;

  const mockUser = {
    id: 'test-user-id',
    email: 'test@example.com',
    email_verified: true,
    auth_provider: 'firebase',
    firebase_uid: 'firebase-uid-123',
    status: 'active',
    created_at: new Date(),
    phone: null,
    phone_verified: true,
    gender: null,
    dob: null,
    location: null,
    lat: null,
    lng: null,
    device_id: null,
    provider_subject: null,
    is_admin: false,
  } as any;

  const mockRequest = () =>
    ({
      ip: '127.0.0.1',
      headers: { 'user-agent': 'jest' },
    }) as any;

  beforeEach(async () => {
    const mockAuthService = {
      firebaseLogin: jest.fn(),
      googleLogin: jest.fn(),
      refreshAccessToken: jest.fn(),
      logout: jest.fn(),
      validateUser: jest.fn(),
      getStreamToken: jest.fn(),
      getProfileSummary: jest.fn(),
    };

    const mockReflector = {
      getAllAndOverride: jest.fn(),
    };
    const mockJwtService = { verify: jest.fn() };
    const mockConfigService = { get: jest.fn().mockReturnValue('test-secret-that-is-at-least-32-chars-long') };
    const mockDb = { oneOrNone: jest.fn().mockResolvedValue({ id: 'test-user-id', status: 'active', is_admin: false }) };

    const module: TestingModule = await Test.createTestingModule({
      controllers: [AuthController],
      providers: [
        { provide: AuthService, useValue: mockAuthService },
        { provide: Reflector, useValue: mockReflector },
        { provide: JwtService, useValue: mockJwtService },
        { provide: ConfigService, useValue: mockConfigService },
        { provide: Db, useValue: mockDb },
        JwtAuthGuard,
      ],
    }).compile();

    controller = module.get<AuthController>(AuthController);
    authService = module.get(AuthService);
  });

  afterEach(() => {
    jest.clearAllMocks();
  });

  describe('googleLogin', () => {
    it('should delegate to authService.googleLogin with the DTO idToken', async () => {
      const expected = { accessToken: 'a', refreshToken: 'r', user: mockUser, profileComplete: true };
      authService.googleLogin.mockResolvedValue(expected);

      const result = await controller.googleLogin(mockRequest(), { idToken: 'google-id-token' });

      expect(result).toEqual(expected);
      expect(authService.googleLogin).toHaveBeenCalledWith('google-id-token', undefined, { ip: '127.0.0.1', userAgent: 'jest' });
    });
  });

  describe('firebaseLogin', () => {
    it('should return tokens and user on valid Firebase ID token', async () => {
      const expected = {
        accessToken: 'access-token',
        refreshToken: 'refresh-token',
        user: mockUser,
        profileComplete: false,
      };
      authService.firebaseLogin.mockResolvedValue(expected);

      const result = await controller.firebaseLogin(mockRequest(), { idToken: 'valid-firebase-id-token' });

      expect(result).toEqual(expected);
      expect(authService.firebaseLogin).toHaveBeenCalledWith('valid-firebase-id-token', undefined, { ip: '127.0.0.1', userAgent: 'jest' });
    });

    it('should propagate UnauthorizedException from service', async () => {
      authService.firebaseLogin.mockRejectedValue(new UnauthorizedException('Invalid Firebase ID token'));

      await expect(controller.firebaseLogin(mockRequest(), { idToken: 'invalid-token' })).rejects.toThrow(UnauthorizedException);
    });
  });

  describe('refresh', () => {
    it('should return new token pair on valid refresh token', async () => {
      const expected = { accessToken: 'new-access-token', refreshToken: 'new-refresh-token' };
      authService.refreshAccessToken.mockResolvedValue(expected);

      const result = await controller.refresh({ refreshToken: 'valid-refresh-token' });

      expect(result).toEqual(expected);
      expect(authService.refreshAccessToken).toHaveBeenCalledWith('valid-refresh-token');
    });

    it('should propagate UnauthorizedException for invalid refresh token', async () => {
      authService.refreshAccessToken.mockRejectedValue(new UnauthorizedException('Invalid or expired refresh token'));

      await expect(controller.refresh({ refreshToken: 'invalid-token' })).rejects.toThrow(UnauthorizedException);
    });

    it('should reject a missing refreshToken via DTO validation (400 via pipe)', async () => {
      const { validate } = await import('class-validator');
      const dto = Object.assign(new RefreshDto(), {});
      const errors = await validate(dto);
      expect(errors.map((e) => e.property)).toContain('refreshToken');
      expect(authService.refreshAccessToken).not.toHaveBeenCalled();
    });
  });

  describe('logout', () => {
    it('should return success and call logout with userId and refreshToken', async () => {
      authService.logout.mockResolvedValue({ success: true });

      const result = await controller.logout('test-user-id', { refreshToken: 'some-refresh-token' });

      expect(result).toEqual({ success: true });
      expect(authService.logout).toHaveBeenCalledWith('test-user-id', 'some-refresh-token');
    });

    it('should call logout without refreshToken when not provided', async () => {
      authService.logout.mockResolvedValue({ success: true });

      const result = await controller.logout('test-user-id', {});

      expect(result).toEqual({ success: true });
      expect(authService.logout).toHaveBeenCalledWith('test-user-id', undefined);
    });
  });

  describe('getProfile', () => {
    it('should return user profile data with onboarding and subscription info', async () => {
      const expectedProfile = {
        userId: mockUser.id,
        email: mockUser.email,
        emailVerified: mockUser.email_verified,
        authProvider: mockUser.auth_provider,
        firebaseUid: mockUser.firebase_uid,
        status: mockUser.status,
        createdAt: mockUser.created_at,
        onboardingComplete: true,
        verificationStatus: 'verified',
        subscriptionPlan: 'premium',
      };
      authService.getProfileSummary.mockResolvedValue(expectedProfile);

      const result = await controller.getProfile('test-user-id');

      expect(result).toEqual(expectedProfile);
      expect(authService.getProfileSummary).toHaveBeenCalledWith('test-user-id');
    });

    it('should return null userId when user not found', async () => {
      authService.getProfileSummary.mockRejectedValue(new Error('User not found'));

      const result = await controller.getProfile('non-existent-id');

      expect(result).toEqual({ userId: null });
    });
  });

  describe('getStreamToken', () => {
    it('should return Stream token with expiresAt', async () => {
      authService.getStreamToken.mockResolvedValue({ token: 'stream-token', expiresAt: Date.now() + 3600000 });

      const result = await controller.getStreamToken('test-user-id');

      expect(result).toHaveProperty('token', 'stream-token');
      expect(result).toHaveProperty('expiresAt');
      expect(authService.getStreamToken).toHaveBeenCalledWith('test-user-id');
    });

    it('should propagate error when Stream not configured', async () => {
      authService.getStreamToken.mockRejectedValue(new Error('Stream Chat not configured'));

      await expect(controller.getStreamToken('test-user-id')).rejects.toThrow('Stream Chat not configured');
    });
  });
});
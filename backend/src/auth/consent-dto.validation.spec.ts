import { ValidationPipe, BadRequestException } from '@nestjs/common';
import { plainToInstance } from 'class-transformer';
import { FirebaseLoginDto } from './dto/auth.dto';

/**
 * Consent-array validation on FirebaseLoginDto with the SAME pipe settings as
 * production (main.ts: whitelist, forbidNonWhitelisted, transform). This is a
 * unit test of pipe + DTO together — no HTTP needed.
 */
describe('FirebaseLoginDto consent validation (production pipe settings)', () => {
  // Mirrors main.ts useGlobalPipes — the real contract, not a looser local one.
  const pipe = new ValidationPipe({
    whitelist: true,
    forbidNonWhitelisted: true,
    transform: true,
  });

  const validIdToken = 'eyJhbGciOiJSUzI1NiJ9.eyJzdWIiOiJ4In0.sig'; // JWT-shaped

  function validate(body: unknown) {
    // Nest applies the DTO metatype via the pipe exactly like a controller
    // @Body() would.
    return pipe.transform(body, { type: 'body', metatype: FirebaseLoginDto });
  }

  it('accepts a valid consent array (terms + privacy)', async () => {
    const dto = await validate({
      idToken: validIdToken,
      consent: [
        { document: 'terms', acceptedAt: new Date().toISOString() },
        { document: 'privacy', acceptedAt: new Date().toISOString() },
      ],
    });
    expect(dto.consent).toHaveLength(2);
    expect(dto.consent[0].document).toBe('terms');
  });

  it('accepts when consent is omitted', async () => {
    const dto = await validate({ idToken: validIdToken });
    expect(dto.consent).toBeUndefined();
  });

  it('rejects consent as a single object (the bug: 400 consent must be an object)', async () => {
    await expect(
      validate({
        idToken: validIdToken,
        consent: { document: 'terms', acceptedAt: new Date().toISOString() },
      }),
    ).rejects.toThrow(BadRequestException);
  });

  it('rejects an invalid document value', async () => {
    await expect(
      validate({
        idToken: validIdToken,
        consent: [{ document: 'gdpr_sue_me', acceptedAt: new Date().toISOString() }],
      }),
    ).rejects.toThrow(BadRequestException);
  });

  it('rejects a non-ISO acceptedAt', async () => {
    await expect(
      validate({
        idToken: validIdToken,
        consent: [{ document: 'terms', acceptedAt: 'yesterday' }],
      }),
    ).rejects.toThrow(BadRequestException);
  });

  it('rejects more than 10 consent items', async () => {
    const consent = Array.from({ length: 11 }, () => ({
      document: 'terms',
      acceptedAt: new Date().toISOString(),
    }));
    await expect(validate({ idToken: validIdToken, consent })).rejects.toThrow(
      BadRequestException,
    );
  });

  it('rejects non-whitelisted extra fields (forbidNonWhitelisted)', async () => {
    await expect(
      validate({
        idToken: validIdToken,
        consent: [{ document: 'terms', acceptedAt: new Date().toISOString(), extra: 1 }],
      }),
    ).rejects.toThrow(BadRequestException);
  });

  // Guard against the class-transformer plain-object trap: plainToInstance
  // without the pipe could silently skip nested validation.
  it(' ConsentDto nested type is enforced through transformation', async () => {
    const dto = plainToInstance(FirebaseLoginDto, {
      idToken: validIdToken,
      consent: [{ document: 'terms', acceptedAt: new Date().toISOString() }],
    });
    expect(dto.consent?.[0]).toBeInstanceOf(require('./dto/auth.dto').ConsentDto);
  });
});

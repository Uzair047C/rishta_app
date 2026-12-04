/**
 * Real-Postgres integration tests for refresh-token rotation and account linking.
 *
 * Requires a live PostgreSQL: set RUN_PG_TESTS=1 (+ optional TEST_DATABASE_URL,
 * default postgres://postgres:postgres@localhost:5432/rishta).
 * Without RUN_PG_TESTS the whole suite skips so `npm test` stays green in CI.
 *
 * The database is NOT mocked — real transactions, row locks and constraints.
 * Firebase/Google ARE mocked: they are external network services.
 */
import { createHash } from 'crypto';
import { UnauthorizedException, ForbiddenException, ConflictException } from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { AuthService } from './auth.service';
import { UsersService } from '../users/users.service';
import { JwtService } from '@nestjs/jwt';
import { Db } from '../db/db';
import { Pool } from 'pg';
import { StreamService } from '../chat/stream.service';

const TEST_DSN = process.env.TEST_DATABASE_URL ?? 'postgres://postgres:postgres@localhost:5432/rishta';
const hasDb = process.env.RUN_PG_TESTS === '1';
const maybe = hasDb ? it : it.skip;

// External network services only — the DB is real.
const mockVerifyIdToken = jest.fn();
jest.mock('firebase-admin/app', () => ({
  initializeApp: jest.fn(),
  getApps: jest.fn(() => []),
  cert: jest.fn(),
}), { virtual: true });
jest.mock('firebase-admin/auth', () => ({
  getAuth: jest.fn(() => ({ verifyIdToken: mockVerifyIdToken })),
}), { virtual: true });
jest.mock('google-auth-library', () => ({
  OAuth2Client: jest.fn().mockImplementation(() => ({ verifyIdToken: jest.fn() })),
}), { virtual: true });
jest.mock('../chat/stream.service', () => ({
  StreamService: jest.fn().mockImplementation(() => ({ issueToken: jest.fn() })),
}));

describe('AuthService — real Postgres integration', () => {
  let pool: Pool;
  let db: Db;
  let service: AuthService;
  let users: UsersService;

  beforeAll(async () => {
    if (!hasDb) return;
    process.env.JWT_SECRET ??= 'integration-test-secret-0123456789abcdef';
    process.env.GOOGLE_CLIENT_IDS ??= 'test-audience';
    process.env.FIREBASE_PROJECT_ID ??= 'test-project';
    process.env.FIREBASE_CLIENT_EMAIL ??= 'admin@test.local';
    process.env.FIREBASE_PRIVATE_KEY ??= '-----BEGIN PRIVATE KEY-----\nTEST\n-----END PRIVATE KEY-----\n';

    pool = new Pool({ connectionString: TEST_DSN });
    await pool.query('SELECT 1'); // fail loudly if unreachable
    db = new Db(pool);
    users = new UsersService(db);
    const config = { get: (key: string) => process.env[key] } as ConfigService;
    const stream = { issueToken: jest.fn() } as unknown as StreamService;
    service = new AuthService(users, new JwtService({}), config, db, stream);
  });

  afterAll(async () => {
    if (pool) await pool.end();
  });

  const uniqueEmail = () => `pgtest-${Date.now()}-${Math.floor(Math.random() * 1e6)}@test.local`;
  const sha256 = (s: string) => createHash('sha256').update(s).digest('hex');
  // refresh_tokens.family_id is a uuid column — stable lowercase uuid per family name.
  const fam = (n: string) =>
    `00000000-0000-4000-8000-${n.padStart(12, '0').slice(-12).toLowerCase()}`;

  /** Insert a throwaway user directly (no Firebase involved). */
  async function createUser(opts: { status?: string; email?: string; emailVerified?: boolean } = {}) {
    const email = opts.email ?? uniqueEmail();
    const res = await pool.query(
      `INSERT INTO users (email, email_verified, firebase_uid, status)
       VALUES ($1, $2, $3, $4) RETURNING *`,
      [email, opts.emailVerified ?? true, `pg-uid-${email}`, opts.status ?? 'active'],
    );
    return res.rows[0];
  }

  /** Insert a live refresh token for a user; returns the raw token. */
  async function createRefreshToken(userId: string, familyId = fam('default')) {
    const raw = `rt-${userId}-${Math.random()}`;
    await pool.query(
      `INSERT INTO refresh_tokens (user_id, token_hash, family_id, expires_at)
       VALUES ($1, $2, $3, now() + interval '30 days')`,
      [userId, sha256(raw), familyId],
    );
    return raw;
  }

  const tokenState = (raw: string) =>
    pool.query(
      `SELECT revoked_at, replaced_by, family_id FROM refresh_tokens WHERE token_hash = $1`,
      [sha256(raw)],
    ).then(r => r.rows[0] ?? null);

  const familyLive = (familyId: string) =>
    pool.query(
      `SELECT count(*)::int AS n FROM refresh_tokens WHERE family_id = $1 AND revoked_at IS NULL`,
      [familyId],
    ).then(r => r.rows[0].n);

  afterEach(async () => {
    if (!hasDb) return;
    await pool.query(`DELETE FROM refresh_tokens WHERE user_id IN (SELECT id FROM users WHERE email LIKE 'pgtest-%')`);
    await pool.query(`DELETE FROM user_consents WHERE user_id IN (SELECT id FROM users WHERE email LIKE 'pgtest-%')`);
    await pool.query(`DELETE FROM users WHERE email LIKE 'pgtest-%'`);
  });

  // Skipped wholesale when no DB is configured (RUN_PG_TESTS unset).
  (hasDb ? describe : describe.skip)('refreshAccessToken rotation', () => {
    it('happy path: mints a new token, inherits family_id, revokes + links the old one', async () => {
      const user = await createUser();
      const oldRaw = await createRefreshToken(user.id, fam('A'));

      const result = await service.refreshAccessToken(oldRaw);

      expect(result.accessToken).toBeTruthy();
      expect(result.refreshToken).toBeTruthy();
      expect(result.refreshToken).not.toBe(oldRaw);

      const oldRow = await tokenState(oldRaw);
      expect(oldRow.revoked_at).not.toBeNull();
      expect(oldRow.replaced_by).not.toBeNull();

      // The new token lands in the SAME family (old bug: fresh family per rotation).
      const newRow = await tokenState(result.refreshToken);
      expect(newRow).not.toBeNull();
      expect(newRow.family_id).toBe(fam('A'));

      // Family chain intact: old -> replaced_by -> new id
      const link = await pool.query(
        `SELECT old.replaced_by = new.id AS linked
         FROM refresh_tokens old, refresh_tokens new
         WHERE old.token_hash = $1 AND new.token_hash = $2`,
        [sha256(oldRaw), sha256(result.refreshToken)],
      );
      expect(link.rows[0].linked).toBe(true);
    });

    it('expired token is rejected and nothing is minted', async () => {
      const user = await createUser();
      const raw = `rt-exp-${user.id}`;
      await pool.query(
        `INSERT INTO refresh_tokens (user_id, token_hash, family_id, expires_at)
         VALUES ($1, $2, '${fam('e1')}', now() - interval '1 hour')`,
        [user.id, sha256(raw)],
      );

      await expect(service.refreshAccessToken(raw)).rejects.toThrow(UnauthorizedException);
      // No new token minted: family still holds only the expired row itself.
      const rows = await pool.query(`SELECT count(*)::int AS n FROM refresh_tokens WHERE family_id = $1`, [fam('e1')]);
      expect(rows.rows[0].n).toBe(1);
    });

    it('revoked token outside grace window revokes the whole family (reuse = theft)', async () => {
      const user = await createUser();
      const raw = await createRefreshToken(user.id, fam('B'));
      const replacement = await createRefreshToken(user.id, fam('B'));
      // Old token already rotated more than the grace window ago.
      await pool.query(
        `UPDATE refresh_tokens
         SET revoked_at = now() - interval '60 seconds',
             replaced_by = (SELECT id FROM refresh_tokens WHERE token_hash = $1)
         WHERE token_hash = $2`,
        [sha256(replacement), sha256(raw)],
      );

      await expect(service.refreshAccessToken(raw)).rejects.toThrow('session revoked');
      expect(await familyLive(fam('B'))).toBe(0);
    });

    it('revoked token INSIDE grace window: token_superseded, family survives (client retry)', async () => {
      const user = await createUser();
      const raw = await createRefreshToken(user.id, fam('C'));
      const replacement = await createRefreshToken(user.id, fam('C'));
      // Rotated just now (well within the 15s default window).
      await pool.query(
        `UPDATE refresh_tokens
         SET revoked_at = now(),
             replaced_by = (SELECT id FROM refresh_tokens WHERE token_hash = $1)
         WHERE token_hash = $2`,
        [sha256(replacement), sha256(raw)],
      );

      await expect(service.refreshAccessToken(raw)).rejects.toThrow('token_superseded');
      // Replacement token is still usable — the retrying client keeps its session.
      const ok = await service.refreshAccessToken(replacement);
      expect(ok.refreshToken).toBeTruthy();
    });

    it('banned user cannot refresh', async () => {
      const user = await createUser({ status: 'banned' });
      const raw = await createRefreshToken(user.id, fam('D'));

      await expect(service.refreshAccessToken(raw)).rejects.toThrow(ForbiddenException);
      expect(await familyLive(fam('D'))).toBe(1); // nothing rotated, nothing revoked
    });

    it('two concurrent refreshes with the same token: exactly one wins, no 500', async () => {
      const user = await createUser();
      const raw = await createRefreshToken(user.id, fam('E'));

      const results = await Promise.allSettled([
        service.refreshAccessToken(raw),
        service.refreshAccessToken(raw),
      ]);

      const fulfilled = results.filter(r => r.status === 'fulfilled');
      const rejected = results.filter(r => r.status === 'rejected');
      expect(fulfilled).toHaveLength(1);
      expect(rejected).toHaveLength(1);
      // The loser must be an HTTP-level auth error, not an unhandled crash/500.
      expect((rejected[0] as PromiseRejectedResult).reason).toBeInstanceOf(UnauthorizedException);

      // Exactly one live token remains in the family after the dust settles
      // (the winner's replacement; the loser's token_superseded leaves it intact).
      const winner = (results[0].status === 'fulfilled' ? results[0] : results[1]) as PromiseFulfilledResult<{ accessToken: string; refreshToken: string }>;
      const winnerRow = await tokenState(winner.value.refreshToken);
      expect(winnerRow.revoked_at).toBeNull();
    });
  });

  (hasDb ? describe : describe.skip)('account linking (one email = one user)', () => {
    it('unverified password user later signs in with Google via Firebase UID: email match links, no duplicate insert', async () => {
      // Existing row created by an unverified email/password sign-in.
      const existing = await createUser({ emailVerified: false });
      // A Google sign-in arrives under a DIFFERENT firebase uid but the same email.
      mockVerifyIdToken.mockResolvedValueOnce({
        uid: `google-uid-${existing.id}`,
        email: existing.email,
        email_verified: true,
        firebase: { sign_in_provider: 'google.com' },
      });

      const result = await service.firebaseLogin('id-token');

      expect(result.user.id).toBe(existing.id);
      expect(result.user.firebase_uid).toBe(`google-uid-${existing.id}`);
      expect(result.user.email_verified).toBe(true);

      // Exactly one user row for that email.
      const dupes = await pool.query(
        `SELECT count(*)::int AS n FROM users WHERE lower(email) = $1`,
        [existing.email],
      );
      expect(dupes.rows[0].n).toBe(1);
    });

    it('verified email already owned by another firebase uid -> account_exists_with_different_provider', async () => {
      const owner = await createUser({ emailVerified: true });
      mockVerifyIdToken.mockResolvedValueOnce({
        uid: `intruder-${owner.id}`,
        email: owner.email,
        email_verified: true,
        firebase: { sign_in_provider: 'google.com' },
      });

      await expect(service.firebaseLogin('id-token')).rejects.toThrow('account_exists_with_different_provider');
    });

    it('unverified password sign-in is rejected before any user lookup (email_not_verified)', async () => {
      mockVerifyIdToken.mockResolvedValueOnce({
        uid: 'pw-unverified',
        email: uniqueEmail(),
        email_verified: false,
        firebase: { sign_in_provider: 'password' },
      });

      await expect(service.firebaseLogin('id-token')).rejects.toThrow('email_not_verified');
    });

    it('consent rows are stored with ip/user_agent metadata', async () => {
      const email = uniqueEmail();
      mockVerifyIdToken.mockResolvedValueOnce({
        uid: `consent-uid-${email}`,
        email,
        email_verified: true,
        firebase: { sign_in_provider: 'password' },
      });

      await service.firebaseLogin('id-token', [
        { document: 'terms', acceptedAt: new Date().toISOString() },
        { document: 'privacy', acceptedAt: new Date().toISOString() },
      ], { ip: '203.0.113.9', userAgent: 'pg-spec-agent' });

      const rows = await pool.query(
        `SELECT document, ip, user_agent FROM user_consents
         WHERE user_id = (SELECT id FROM users WHERE lower(email) = $1)
         ORDER BY document`,
        [email],
      );
      expect(rows.rows).toHaveLength(2);
      expect(rows.rows[0].ip).toBe('203.0.113.9');
      expect(rows.rows[0].user_agent).toBe('pg-spec-agent');
      // Re-login is idempotent: still 2 rows, not 4.
      mockVerifyIdToken.mockResolvedValueOnce({
        uid: `consent-uid-${email}`,
        email,
        email_verified: true,
        firebase: { sign_in_provider: 'password' },
      });
      await service.firebaseLogin('id-token', [
        { document: 'terms', acceptedAt: new Date().toISOString() },
        { document: 'privacy', acceptedAt: new Date().toISOString() },
      ], { ip: '203.0.113.9', userAgent: 'pg-spec-agent' });
      const after = await pool.query(
        `SELECT count(*)::int AS n FROM user_consents
         WHERE user_id = (SELECT id FROM users WHERE lower(email) = $1)`,
        [email],
      );
      expect(after.rows[0].n).toBe(2);
    });
  });
});

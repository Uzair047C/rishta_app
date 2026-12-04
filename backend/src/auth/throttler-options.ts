import { ThrottlerModuleOptions, ThrottlerGetTrackerFunction } from '@nestjs/throttler';
import { createHash } from 'crypto';

export const throttlerOptions: ThrottlerModuleOptions = {
  throttlers: [
    {
      name: 'default',
      ttl: 60_000,
      limit: 100,
    },
  ],
};

/**
 * Custom key generator for throttling.
 * - If authenticated, key by user ID
 * - Otherwise, key by IP address
 * - Public auth routes (body carries a credential): IP + hashed credential, so
 *   users behind a shared proxy/carrier NAT don't drain one shared bucket.
 *   ponytail: credential-hash buckets are attacker-mintable (random tokens =
 *   fresh buckets), but those requests fail on one indexed SELECT; the IP key
 *   still caps same-credential floods. Redis-backed counters if it matters.
 */
export const throttlerKeyGenerator: ThrottlerGetTrackerFunction = (req: any): string => {
  const user = req.user;
  if (user?.id) {
    return `user:${user.id}`;
  }
  // Get IP, respecting trust proxy
  const ip = req.ip || req.socket?.remoteAddress || 'unknown';
  const credential: unknown = req.body?.refreshToken ?? req.body?.idToken;
  if (typeof credential === 'string' && credential.length > 0) {
    const credHash = createHash('sha256').update(credential).digest('hex').slice(0, 16);
    return `ip:${ip}:cred:${credHash}`;
  }
  return `ip:${ip}`;
};
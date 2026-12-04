import { registerAs } from '@nestjs/config';
import * as Joi from 'joi';

export const appConfigSchema = Joi.object({
  // Database
  DATABASE_URL: Joi.string().uri().required().messages({
    'string.uri': 'DATABASE_URL must be a valid PostgreSQL connection string',
    'any.required': 'DATABASE_URL is required',
  }),
  DATABASE_SSL: Joi.string().valid('true', 'false').default('false'),
  DATABASE_SSL_CA: Joi.string().allow('').optional(),
  DATABASE_SSL_INSECURE: Joi.string().valid('true', 'false').default('false'),
  DB_POOL_MAX: Joi.number().integer().min(1).max(100).default(10),

  // JWT
  JWT_SECRET: Joi.string().min(32).required().messages({
    'string.min': 'JWT_SECRET must be at least 32 characters',
    'any.required': 'JWT_SECRET is required',
  }),
  JWT_ACCESS_TTL_MINUTES: Joi.number().integer().min(1).max(1440).default(15),
  JWT_REFRESH_TTL_DAYS: Joi.number().integer().min(1).max(365).default(30),
  JWT_ISSUER: Joi.string().default('rishta-api'),
  JWT_AUDIENCE: Joi.string().default('rishta-app'),

  // Google OAuth: comma-separated client IDs (Web/Android/iOS) — audiences for
  // the legacy /auth/google route (raw Google tokens). The app itself signs in
  // through Firebase and posts to /auth/firebase; this is kept for compat.
  GOOGLE_CLIENT_IDS: Joi.string().required().messages({
    'any.required': 'GOOGLE_CLIENT_IDS is required (comma-separated Web/Android/iOS client IDs)',
  }),

  // Firebase — either the individual vars or a base64 service-account JSON
  // (FIREBASE_SERVICE_ACCOUNT_BASE64), from which they are derived below.
  FIREBASE_PROJECT_ID: Joi.string().required().messages({
    'any.required': 'FIREBASE_PROJECT_ID is required',
  }),
  FIREBASE_CLIENT_EMAIL: Joi.string().email().required().messages({
    'any.required': 'FIREBASE_CLIENT_EMAIL is required',
  }),
  FIREBASE_PRIVATE_KEY: Joi.string().required().messages({
    'any.required': 'FIREBASE_PRIVATE_KEY is required',
  }),

  // Stream Chat
  STREAM_API_KEY: Joi.string().required().messages({
    'any.required': 'STREAM_API_KEY is required',
  }),
  STREAM_API_SECRET: Joi.string().required().messages({
    'any.required': 'STREAM_API_SECRET is required',
  }),

  // RevenueCat
  REVENUECAT_WEBHOOK_SECRET: Joi.string().required().messages({
    'any.required': 'REVENUECAT_WEBHOOK_SECRET is required',
  }),

  // CORS
  CORS_ORIGINS: Joi.string().required().messages({
    'any.required': 'CORS_ORIGINS is required (comma-separated list)',
  }),

  // Admin
  ADMIN_TOKEN: Joi.string().optional(), // deprecated, prefer ADMIN_USER_IDS
  ADMIN_USER_IDS: Joi.string().allow('').optional(), // comma-separated UUIDs

  // Redis (for throttling)
  REDIS_URL: Joi.string().uri().optional(),

  // Storage
  STORAGE_BUCKET_HOST: Joi.string().optional(),
  STORAGE_BUCKET_NAME: Joi.string().optional(),

  // App
  NODE_ENV: Joi.string().valid('development', 'production', 'test').default('development'),
  PORT: Joi.number().integer().min(1).max(65535).default(3000),
  TRUST_PROXY: Joi.string().valid('true', 'false').default('false'),

  // Rate limits
  THROTTLE_DEFAULT_LIMIT: Joi.number().integer().min(1).default(100),
  THROTTLE_DEFAULT_TTL: Joi.number().integer().min(1000).default(60000),

  // Refresh-token reuse grace window (seconds)
  REFRESH_REUSE_GRACE_SECONDS: Joi.number().integer().min(0).max(300).default(15),
}).unknown(true);

/**
 * Derive FIREBASE_PROJECT_ID/CLIENT_EMAIL/PRIVATE_KEY from a base64-encoded
 * service-account JSON when the individual vars are absent. Mutates `config`
 * in place so Joi validation sees a complete set.
 */
function deriveFirebaseVarsFromServiceAccount(config: Record<string, unknown>): void {
  const has = (k: string) => typeof config[k] === 'string' && (config[k] as string).length > 0;
  if (has('FIREBASE_PROJECT_ID') && has('FIREBASE_CLIENT_EMAIL') && has('FIREBASE_PRIVATE_KEY')) return;

  const b64 = config.FIREBASE_SERVICE_ACCOUNT_BASE64;
  if (typeof b64 !== 'string' || b64.length === 0) return;

  let sa: { project_id?: string; client_email?: string; private_key?: string };
  try {
    sa = JSON.parse(Buffer.from(b64, 'base64').toString('utf8'));
  } catch {
    throw new Error('FIREBASE_SERVICE_ACCOUNT_BASE64 is not valid base64 JSON');
  }

  config.FIREBASE_PROJECT_ID ??= sa.project_id;
  config.FIREBASE_CLIENT_EMAIL ??= sa.client_email;
  config.FIREBASE_PRIVATE_KEY ??= sa.private_key?.replace(/\n/g, '\\n');
}

export const validateConfig = (config: Record<string, unknown>) => {
  deriveFirebaseVarsFromServiceAccount(config);
  const { error, value } = appConfigSchema.validate(config, {
    abortEarly: false,
    allowUnknown: true,
  });
  if (error) {
    const messages = error.details.map((d) => d.message).join('; ');
    throw new Error(`Configuration validation failed: ${messages}`);
  }
  return value;
};

export default registerAs('app', () => validateConfig(process.env));
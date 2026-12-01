import 'dotenv/config';
import { z } from 'zod';
const schema = z.object({
  NODE_ENV:z.enum(['development','production','test']).default('development'),
  PORT:z.coerce.number().int().min(1).max(65535).default(4000),
  MONGODB_URI:z.string().min(1),
  JWT_SECRET:z.string().min(32),
  CORS_ORIGINS:z.string().default('http://localhost:8080'),
  WEB_APP_URL:z.string().url().default('http://localhost:8080'),
  ACCESS_TOKEN_MINUTES:z.coerce.number().int().min(1).max(60).default(15),
  REFRESH_TOKEN_DAYS:z.coerce.number().int().min(1).max(90).default(30),
  BCRYPT_ROUNDS:z.coerce.number().int().min(10).max(15).default(12),
  SMTP_HOST:z.string().optional(),SMTP_PORT:z.coerce.number().int().default(587),
  SMTP_SECURE:z.enum(['true','false']).default('false'),SMTP_USER:z.string().optional(),SMTP_PASSWORD:z.string().optional(),
  MAIL_FROM:z.string().default('Daybook <noreply@localhost>'),
  TRUST_PROXY:z.enum(['true','false']).default('false'),
  MAINTENANCE_INTERVAL_MS:z.coerce.number().int().min(10000).default(60000),
});
export function readConfig(env=process.env) {
  const config=schema.parse(env);
  if (config.NODE_ENV==='production') {
    if (config.JWT_SECRET.startsWith('replace-this')) throw new Error('Set a random JWT_SECRET in production.');
    if (!config.WEB_APP_URL.startsWith('https://')) throw new Error('Production WEB_APP_URL must use HTTPS.');
    if (!config.SMTP_HOST) throw new Error('Production password reset requires SMTP_HOST.');
    if (config.CORS_ORIGINS.split(',').some(x=>!x.trim().startsWith('https://'))) throw new Error('Production CORS origins must use HTTPS.');
  }
  return config;
}

// Run after cloning the upstream gateway into the ignored runtime/ directory
// and installing its pinned lockfile. Personal details live only in ignored env.
import { readFileSync, writeFileSync, existsSync } from 'node:fs';
import { parseEnv } from 'node:util';
import { randomBytes } from 'node:crypto';
import { fileURLToPath } from 'node:url';

const runtime = new URL('./runtime/', import.meta.url);
const inputFile = new URL('../../supabase/functions/.env.youpi.local', import.meta.url);
const input = parseEnv(readFileSync(inputFile, 'utf8'));
if (!input.YOUPI_EXPECTED_UPI_ID || !input.YOUPI_PAYEE_NAME || !input.YOUPI_TESTER_EMAILS) {
  throw new Error('Fill the private YouPI environment file before setup');
}
const runtimeEnv = new URL('.env', runtime);
const previous = existsSync(runtimeEnv) ? parseEnv(readFileSync(runtimeEnv, 'utf8')) : {};
const secret = input.YOUPI_WEBHOOK_SECRET || previous.COIN_STORE_WEBHOOK_SECRET || randomBytes(32).toString('hex');
const env = { ...previous, NODE_ENV: 'production', YOUPI_MODE: 'localhost',
  YOUPI_ALLOW_LOCALHOST_MODE: 'true', YOUPI_BIND_HOST: '127.0.0.1',
  YOUPI_ALLOW_DEV_TOOLS: 'false', YOUPI_EXPOSE_DEV_OTP: 'false',
  YOUPI_ALLOW_PRIVATE_WEBHOOKS: 'true',
  BASE_PAYMENT_API_URL: 'http://localhost:6100', BASE_CHECKOUT_URL: 'http://localhost:7000',
  BASE_ADMIN_URL: 'http://localhost:6001', GMAIL_REDIRECT_URI: 'http://localhost:6003/oauth/callback',
  COIN_STORE_WEBHOOK_SECRET: secret,
  ENCRYPTION_MASTER_KEY: previous.ENCRYPTION_MASTER_KEY || randomBytes(32).toString('hex'),
  JWT_SECRET: previous.JWT_SECRET || randomBytes(32).toString('hex'),
  INITIAL_ADMIN_EMAIL: input.YOUPI_TESTER_EMAILS.split(',')[0],
  INITIAL_ADMIN_PASSWORD: previous.INITIAL_ADMIN_PASSWORD || randomBytes(24).toString('base64url'),
  DEFAULT_SUPPORT_EMAIL: input.YOUPI_TESTER_EMAILS.split(',')[0] };
const serialize = values => Object.entries(values).map(([key,value]) => `${key}=${JSON.stringify(value)}`).join('\n') + '\n';
writeFileSync(runtimeEnv, serialize(env), { mode: 0o600 });
Object.assign(process.env, env);
const { runMigrations } = await import(new URL('packages/db/src/migrate.js', runtime));
const { MerchantRepository } = await import(new URL('packages/db/src/repositories/merchant.repository.js', runtime));
const { ReceivingAccountRepository } = await import(new URL('packages/db/src/repositories/receiving-account.repository.js', runtime));
const { db, defaultMerchant } = runMigrations();
const webhookUrl = 'http://127.0.0.1:7100/youpi-webhook';
new MerchantRepository(db).update(defaultMerchant.id, {
  businessName: 'Fuel Stat Test', contactEmail: env.INITIAL_ADMIN_EMAIL,
  webhookUrl, webhookSecret: secret,
});
new ReceivingAccountRepository(db).upsertActiveForMerchant(defaultMerchant.id,
  input.YOUPI_EXPECTED_UPI_ID, input.YOUPI_PAYEE_NAME, false);
// The HTTP URLs above are for local inspection only. The Edge Function requires
// public HTTPS URLs; leave those blank until the operator supplies hosting.
writeFileSync(inputFile, serialize({ ...input, YOUPI_MERCHANT_ID: defaultMerchant.id,
  YOUPI_WEBHOOK_SECRET: secret }), { mode: 0o600 });
db.close();
console.log(`Local receiving account configured; merchant ${defaultMerchant.id}.`);
console.log(`Gateway files: ${fileURLToPath(runtime)}`);
console.log('Webhook secret saved privately. Pair WhatsApp and a bank-alert observer before real payment testing.');

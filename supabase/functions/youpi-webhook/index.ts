import { webhookHandler } from '../_shared/youpi.ts';
import { store } from '../_shared/youpi_store.ts';

Deno.serve(webhookHandler({ store, secret: Deno.env.get('YOUPI_WEBHOOK_SECRET') ?? '' }));

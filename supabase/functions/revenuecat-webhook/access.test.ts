import assert from "node:assert/strict";
import { accessFrom } from "./access.ts";

const now = 1_000;
// Rinnovo fallito con grazia: Pro resta attivo; la CANCELLATION gemella non lo spegne.
assert.deepEqual(accessFrom({ type: "BILLING_ISSUE", expiration_at_ms: 900, grace_period_expiration_at_ms: 5_000 }, now),
  { active: true, expires: 5_000 });
assert.equal(accessFrom({ type: "CANCELLATION", cancel_reason: "BILLING_ERROR", expiration_at_ms: 900 }, now), null);
// Senza grazia e già scaduto: Pro finisce.
assert.equal(accessFrom({ type: "BILLING_ISSUE", expiration_at_ms: 900, grace_period_expiration_at_ms: null }, now)?.active, false);
// Disdetta: accesso fino alla scadenza pagata. Rimborso: accesso tolto subito.
assert.equal(accessFrom({ type: "CANCELLATION", cancel_reason: "UNSUBSCRIBE", expiration_at_ms: 5_000 }, now)?.active, true);
assert.equal(accessFrom({ type: "CANCELLATION", cancel_reason: "CUSTOMER_SUPPORT", expiration_at_ms: 5_000 }, now)?.active, false);
assert.equal(accessFrom({ type: "REFUND_REVERSED", expiration_at_ms: 5_000 }, now)?.active, true);
assert.equal(accessFrom({ type: "RENEWAL", expiration_at_ms: 5_000 }, now)?.active, true);
assert.equal(accessFrom({ type: "EXPIRATION", expiration_at_ms: 900 }, now)?.active, false);
console.log("ok");

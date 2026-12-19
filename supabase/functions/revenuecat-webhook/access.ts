// Fino a quando un evento RevenueCat dà accesso a Pro. Funzione pura: prova con `node access.test.ts`.

export interface AccessEvent {
  type?: string;
  cancel_reason?: string | null;
  expiration_at_ms?: number | null;
  /** Solo su BILLING_ISSUE: fine del periodo di grazia, `null` se non c'è. */
  grace_period_expiration_at_ms?: number | null;
}

/** `null` = l'evento non cambia l'accesso. */
export function accessFrom(event: AccessEvent, now: number): { active: boolean; expires: number | null } | null {
  // Rinnovo non pagato: arriva insieme a BILLING_ISSUE, che è l'unico a conoscere la grazia.
  if (event.type === "CANCELLATION" && event.cancel_reason === "BILLING_ERROR") return null;

  let expires = typeof event.expiration_at_ms === "number" ? event.expiration_at_ms : null;
  if (event.type === "BILLING_ISSUE" && typeof event.grace_period_expiration_at_ms === "number") {
    expires = Math.max(expires ?? 0, event.grace_period_expiration_at_ms);
  }
  // CUSTOMER_SUPPORT = rimborsato: con un rimborso Apple revoca l'acquisto subito.
  const ended = event.type === "EXPIRATION" ||
    (event.type === "CANCELLATION" && event.cancel_reason === "CUSTOMER_SUPPORT");
  return { active: !ended && (expires === null || expires > now), expires };
}

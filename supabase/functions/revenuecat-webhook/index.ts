// CarSpot — Edge Function "revenuecat-webhook"
// Riceve gli eventi abbonamento di RevenueCat e aggiorna lo stato Pro:
// private.pro_subscriptions + public.profiles.is_pro (public.apply_pro_subscription,
// public.transfer_pro_subscriptions). L'app fa `Purchases.logIn` con l'id Clerk, quindi
// `app_user_id` = "user_…". Nessun dato personale salvato: id utente, prodotto, stato, scadenza.
//
// Deploy:  verify_jwt = false (chiama RevenueCat, non l'app).
// Secret:  REVENUECAT_WEBHOOK_AUTH = lo stesso valore messo in RevenueCat → Integrations →
//          Webhooks → "Authorization header value". Senza secret la funzione rifiuta tutto.

import { timingSafeEqual } from "jsr:@std/crypto@1.0.4/timing-safe-equal";
import { createClient } from "jsr:@supabase/supabase-js@2.49.4";

const AUTH = Deno.env.get("REVENUECAT_WEBHOOK_AUTH") ?? "";
const admin = createClient(
  Deno.env.get("SUPABASE_URL") ?? "",
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
  { auth: { persistSession: false } },
);

/** Uguali ad AppConfig.proProductIDs / proEntitlement nell'app. */
const PRO_PRODUCTS = new Set([
  "com.carspot.andrea.app.pro.yearly",
  "com.carspot.andrea.app.pro.monthly",
]);
const PRO_ENTITLEMENT = "car_spot_pro";
const CLERK_ID = /^user_[A-Za-z0-9]+$/;

interface RevenueCatEvent {
  type?: string;
  app_user_id?: string | null;
  product_id?: string | null;
  new_product_id?: string | null;
  entitlement_ids?: string[] | null;
  original_transaction_id?: string | null;
  expiration_at_ms?: number | null;
  event_timestamp_ms?: number;
  environment?: string;
  transferred_from?: string[] | null;
  transferred_to?: string[] | null;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return json({ error: "method not allowed" }, 405);
  if (!AUTH) return json({ error: "webhook non configurato" }, 503);
  if (!sameSecret(req.headers.get("authorization") ?? "", AUTH)) return json({ error: "non autorizzato" }, 401);

  let event: RevenueCatEvent;
  try {
    event = ((await req.json()) as { event?: RevenueCatEvent }).event ?? {};
  } catch {
    return json({ error: "json non valido" }, 400);
  }
  const type = event.type ?? "";

  try {
    if (type === "TRANSFER") {
      const from = (event.transferred_from ?? []).filter((id) => CLERK_ID.test(id));
      const to = (event.transferred_to ?? []).find((id) => CLERK_ID.test(id));
      if (!to || from.length === 0) return json({ ignored: "transfer senza utenti Clerk" }, 200);
      const { error } = await admin.rpc("transfer_pro_subscriptions", { p_from: from, p_to: to });
      if (error) throw error;
      return json({ ok: true }, 200);
    }

    const userId = event.app_user_id ?? "";
    // Utente anonimo ($RCAnonymousID), evento di prova o senza abbonamento: niente da fare, niente retry.
    if (!CLERK_ID.test(userId)) return json({ ignored: "utente sconosciuto" }, 200);
    const subscriptionId = event.original_transaction_id;
    const isPro = (event.entitlement_ids ?? []).includes(PRO_ENTITLEMENT) ||
      PRO_PRODUCTS.has(event.product_id ?? "") || PRO_PRODUCTS.has(event.new_product_id ?? "");
    if (!subscriptionId || !isPro || typeof event.event_timestamp_ms !== "number") {
      return json({ ignored: type }, 200);
    }

    // Accesso fino alla scadenza: anche dopo CANCELLATION (non rinnova) e BILLING_ISSUE (grazia).
    // Lo toglie solo EXPIRATION. Una pausa non arriva qui come scadenza, quindi non revoca.
    const expires = typeof event.expiration_at_ms === "number" ? event.expiration_at_ms : null;
    const active = type !== "EXPIRATION" && (expires === null || expires > Date.now());

    const { data, error } = await admin.rpc("apply_pro_subscription", {
      p_user_id: userId,
      p_subscription_id: subscriptionId,
      p_product_id: event.new_product_id ?? event.product_id ?? "unknown",
      p_is_active: active,
      p_expires_at: expires === null ? null : new Date(expires).toISOString(),
      p_sequence: event.event_timestamp_ms,
      p_environment: event.environment ?? "unknown",
    });
    if (error) throw error;
    return json(data === true ? { ok: true } : { ignored: "profilo assente" }, 200);
  } catch (e) {
    console.error(`revenuecat-webhook ${type}:`, e instanceof Error ? e.message : e);
    // 500 → RevenueCat ritenta.
    return json({ error: "errore interno" }, 500);
  }
});

/** Confronto a tempo costante (accetta il valore con o senza "Bearer "). */
function sameSecret(header: string, secret: string): boolean {
  const value = header.startsWith("Bearer ") ? header.slice(7) : header;
  const a = new TextEncoder().encode(value);
  const b = new TextEncoder().encode(secret);
  return a.length === b.length && timingSafeEqual(a, b);
}

function json(body: unknown, status: number) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

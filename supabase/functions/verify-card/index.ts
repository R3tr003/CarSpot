// CarSpot — Edge Function "verify-card"
// Verifica una carta scelta a mano dall'utente (migration 0013, tabella public.card_reviews).
// L'app ha già caricato la foto anonimizzata in `spots/<sub>/<id>.jpg` e inserito la riga
// `pending`; qui Gemini dice se la foto mostra davvero quel modello:
//   sicuro che sì → approved (il trigger crea la carta e i punti) · sicuro che no → rejected ·
//   altrimenti, o se Gemini non risponde → needs_review (coda di revisione a mano).
//
// Sicurezza (verify_jwt = false in config.toml: la verifica è qui, come in `recognize`):
//   1. solo POST; JWT di sessione Clerk RS256 via JWKS (iss + exp) → 401;
//   2. corpo piccolo (solo l'id) → 413/400; la riga deve essere dell'utente → 404;
//   3. rate limit per utente (contatore condiviso con `recognize`) → 429;
//   4. a Gemini va solo la foto già anonimizzata, con `store: false`.
//
// Deploy:  supabase functions deploy verify-card
// Secret:  supabase secrets set GEMINI_API_KEY=...  [GEMINI_MODEL=...]  CLERK_DOMAIN=...

import { createClient } from "jsr:@supabase/supabase-js@2.49.4";
import { encodeBase64 } from "jsr:@std/encoding@1.0.5/base64";
import { createRemoteJWKSet, jwtVerify } from "npm:jose@5.9.6";

/** Verifiche al giorno (UTC) per utente, insieme ai riconoscimenti remoti. */
const DAILY_LIMIT = 20;
const MAX_BODY_CHARS = 4 * 1024;
/** Sotto questa confidenza decide una persona. */
const MIN_CONFIDENCE = 0.8;

const GEMINI_KEY = Deno.env.get("GEMINI_API_KEY") ?? "";
// Il più veloce ed economico fra gli stabili con input immagine (novembre 2026).
const GEMINI_MODEL = Deno.env.get("GEMINI_MODEL") ?? "gemini-3.5-flash-lite";
const GEMINI_URL = "https://generativelanguage.googleapis.com/v1beta/interactions";

const CLERK_DOMAIN = Deno.env.get("CLERK_DOMAIN") ?? "quiet-oarfish-3994.clerk.accounts.dev";
const CLERK_ISSUER = `https://${CLERK_DOMAIN}`;
const jwks = createRemoteJWKSet(new URL(`${CLERK_ISSUER}/.well-known/jwks.json`));

const admin = createClient(
  Deno.env.get("SUPABASE_URL") ?? "",
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
  { auth: { persistSession: false } },
);

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type",
};

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

interface Verdict {
  is_car: boolean;
  matches: "yes" | "no" | "unsure";
  confidence: number;
  detected: string;
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "method not allowed" }, 405);

  const userId = await authenticate(req);
  if (!userId) return json({ error: "non autorizzato" }, 401);

  try {
    const body = await readBody(req);
    if (body === null) return json({ error: "richiesta troppo grande" }, 413);
    let reviewId: unknown;
    try {
      reviewId = JSON.parse(body)?.reviewId;
    } catch {
      return json({ error: "json non valido" }, 400);
    }
    if (typeof reviewId !== "string" || !UUID.test(reviewId)) {
      return json({ error: "reviewId mancante" }, 400);
    }

    const { data: review, error: readError } = await admin
      .from("card_reviews")
      .select("id, make, model, year, photo_path, status")
      .eq("id", reviewId.toLowerCase())
      .eq("owner_id", userId)
      .maybeSingle();
    if (readError) {
      console.error("verify-card read:", readError);
      return json({ error: "errore interno" }, 500);
    }
    if (!review) return json({ error: "verifica non trovata" }, 404);
    // Già decisa (o già in coda): idempotente, nessuna nuova chiamata a Gemini.
    if (review.status !== "pending") return json({ status: review.status });

    const { data: allowed, error: quotaError } = await admin.rpc("consume_recognition_quota", {
      p_user_id: userId,
      p_limit: DAILY_LIMIT,
    });
    if (quotaError) {
      console.error("verify-card quota:", quotaError);
      return json({ error: "errore interno" }, 500); // fail closed
    }
    if (allowed !== true) return json({ error: "limite giornaliero raggiunto" }, 429);

    const started = Date.now();
    const verdict = await askGemini(review);
    const aiLatencyMs = Date.now() - started;
    const status = decide(verdict);

    const { error: updateError } = await admin
      .from("card_reviews")
      .update({
        status,
        ai_verdict: verdict?.matches ?? null,
        ai_confidence: verdict?.confidence ?? null,
        ai_detected: verdict?.detected?.slice(0, 200) ?? null,
        ai_latency_ms: aiLatencyMs,
        ai_model: GEMINI_MODEL.slice(0, 64),
        // Decisione finale dell'IA; i casi dubbi li chiude una persona (il trigger scrive 'human').
        resolved_by: status === "needs_review" ? null : "ai",
      })
      .eq("id", review.id)
      .eq("status", "pending"); // due richieste in parallelo: decide la prima
    if (updateError) {
      console.error("verify-card update:", updateError);
      return json({ error: "errore interno" }, 500);
    }
    console.log(JSON.stringify({ event: "verify_card", status, ai_latency_ms: aiLatencyMs, model: GEMINI_MODEL }));
    return json({ status });
  } catch (err) {
    console.error("verify-card:", err);
    return json({ error: "errore interno" }, 500);
  }
});

/** Approva o rifiuta solo con un verdetto netto; tutto il resto va a una persona. */
function decide(v: Verdict | null): "approved" | "rejected" | "needs_review" {
  if (!v) return "needs_review";
  if (!v.is_car && v.confidence >= MIN_CONFIDENCE) return "rejected";
  if (v.matches === "yes" && v.confidence >= MIN_CONFIDENCE) return "approved";
  if (v.matches === "no" && v.confidence >= MIN_CONFIDENCE) return "rejected";
  return "needs_review";
}

/** Verdetto di Gemini, o null se manca la chiave o la risposta non è utilizzabile. */
async function askGemini(
  review: { make: string; model: string; year: number | null; photo_path: string },
): Promise<Verdict | null> {
  if (!GEMINI_KEY) {
    console.warn("verify-card: GEMINI_API_KEY mancante, va in revisione manuale");
    return null;
  }
  const { data: photo, error } = await admin.storage.from("spots").download(review.photo_path);
  if (error || !photo) {
    console.error("verify-card photo:", error);
    return null;
  }
  const claimed = `${review.make} ${review.model}${review.year ? ` (circa ${review.year})` : ""}`;
  const prompt =
    `You verify photos for a car-spotting game. The player says this photo shows a ${claimed}. ` +
    `Faces and licence plates may be blurred on purpose. Look only at the main car. ` +
    `Answer "yes" if it is that make and model (any generation or trim), "no" if it is clearly ` +
    `a different car or there is no real car (toy, render, screen, drawing), "unsure" otherwise. ` +
    `confidence is 0..1. detected is the make and model you see, or "" if none.`;

  try {
    const resp = await fetch(GEMINI_URL, {
      method: "POST",
      headers: {
        "x-goog-api-key": GEMINI_KEY,
        "Content-Type": "application/json",
        "Api-Revision": "2026-05-20",
      },
      body: JSON.stringify({
        model: GEMINI_MODEL,
        store: false, // niente conservazione lato Google della foto
        input: [
          { type: "text", text: prompt },
          { type: "image", mime_type: "image/jpeg", data: encodeBase64(await photo.arrayBuffer()) },
        ],
        response_format: {
          type: "text",
          mime_type: "application/json",
          schema: {
            type: "object",
            properties: {
              is_car: { type: "boolean" },
              matches: { type: "string", enum: ["yes", "no", "unsure"] },
              confidence: { type: "number" },
              detected: { type: "string" },
            },
            required: ["is_car", "matches", "confidence", "detected"],
          },
        },
      }),
    });
    if (!resp.ok) {
      console.error(`verify-card gemini status ${resp.status}: ${(await resp.text()).slice(0, 300)}`);
      return null;
    }
    return parseVerdict(outputText(await resp.json()));
  } catch (err) {
    console.error("verify-card gemini:", err);
    return null;
  }
}

/** Testo dell'ultimo `model_output` dell'interazione (Interactions API). */
function outputText(raw: Record<string, unknown>): string | null {
  if (typeof raw.output_text === "string") return raw.output_text;
  const steps = Array.isArray(raw.steps) ? raw.steps : [];
  for (const step of [...steps].reverse()) {
    if (step?.type !== "model_output" || !Array.isArray(step.content)) continue;
    const part = step.content.find((c: Record<string, unknown>) => c?.type === "text");
    if (typeof part?.text === "string") return part.text;
  }
  return null;
}

function parseVerdict(text: string | null): Verdict | null {
  if (!text) return null;
  try {
    const v = JSON.parse(text);
    if (typeof v?.is_car !== "boolean" || !["yes", "no", "unsure"].includes(v?.matches)) return null;
    const confidence = Number(v.confidence);
    if (!Number.isFinite(confidence)) return null;
    return {
      is_car: v.is_car,
      matches: v.matches,
      confidence: Math.min(1, Math.max(0, confidence)),
      detected: typeof v.detected === "string" ? v.detected : "",
    };
  } catch {
    return null;
  }
}

/** `sub` del JWT Clerk, o null se manca/non è valido (firma RS256, issuer, exp). */
async function authenticate(req: Request): Promise<string | null> {
  const header = req.headers.get("authorization") ?? "";
  const match = /^Bearer\s+(\S+)$/i.exec(header);
  if (!match) return null;
  try {
    const { payload } = await jwtVerify(match[1], jwks, {
      issuer: CLERK_ISSUER,
      algorithms: ["RS256"],
    });
    return typeof payload.sub === "string" && payload.sub !== "" ? payload.sub : null;
  } catch {
    return null;
  }
}

/** Legge il corpo come testo fermandosi al limite; null se lo supera. */
async function readBody(req: Request): Promise<string | null> {
  const declared = Number(req.headers.get("content-length") ?? "0");
  if (declared > MAX_BODY_CHARS) return null;
  if (!req.body) return "";
  const reader = req.body.getReader();
  const decoder = new TextDecoder();
  let text = "";
  let bytes = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    bytes += value.byteLength;
    if (bytes > MAX_BODY_CHARS) {
      await reader.cancel();
      return null;
    }
    text += decoder.decode(value, { stream: true });
  }
  return text + decoder.decode();
}

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

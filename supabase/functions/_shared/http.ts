// CarSpot — codice comune delle Edge Function chiamate dall'app (`recognize`, `verify-card`):
// identità Clerk, lettura del corpo con limite, risposte JSON.

import { createRemoteJWKSet, jwtVerify } from "npm:jose@5.9.6";

// Dominio della Frontend API di Clerk = quello di `[auth.third_party.clerk] domain` in
// supabase/config.toml. Il fallback è l'istanza di SVILUPPO: in produzione impostare CLERK_DOMAIN.
const CLERK_DOMAIN = Deno.env.get("CLERK_DOMAIN") ?? "quiet-oarfish-3994.clerk.accounts.dev";
const CLERK_ISSUER = `https://${CLERK_DOMAIN}`;
const jwks = createRemoteJWKSet(new URL(`${CLERK_ISSUER}/.well-known/jwks.json`));

export const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type",
};

/** `sub` del JWT Clerk, o null se manca/non è valido (firma RS256, issuer, exp). */
export async function authenticate(req: Request): Promise<string | null> {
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
export async function readBody(req: Request, maxBytes: number): Promise<string | null> {
  const declared = Number(req.headers.get("content-length") ?? "0");
  if (declared > maxBytes) return null;
  if (!req.body) return "";
  const reader = req.body.getReader();
  const decoder = new TextDecoder();
  let text = "";
  let bytes = 0;
  while (true) {
    const { done, value } = await reader.read();
    if (done) break;
    bytes += value.byteLength;
    if (bytes > maxBytes) {
      await reader.cancel();
      return null;
    }
    text += decoder.decode(value, { stream: true });
  }
  return text + decoder.decode();
}

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...cors, "Content-Type": "application/json" },
  });
}

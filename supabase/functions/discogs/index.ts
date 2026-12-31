// Fonction « discogs » : garde la clé Discogs sur le serveur, hors de l'application.
// Secrets à définir dans Supabase : DISCOGS_KEY et DISCOGS_SECRET.
import { DiscogsError, searchBarcode } from "./search.ts";

const reply = (status: number, body: unknown) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json; charset=utf-8" },
  });

/** Seuls les utilisateurs connectés à l'application peuvent se servir de la clé. */
async function isSignedIn(req: Request): Promise<boolean> {
  const authorization = req.headers.get("Authorization");
  if (!authorization) return false;
  const res = await fetch(`${Deno.env.get("SUPABASE_URL")}/auth/v1/user`, {
    headers: { Authorization: authorization, apikey: Deno.env.get("SUPABASE_ANON_KEY") ?? "" },
  });
  await res.body?.cancel();
  return res.ok;
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return reply(405, { error: "méthode refusée" });
  try {
    if (!(await isSignedIn(req))) return reply(401, { error: "connexion requise" });
    const code = (await req.json().catch(() => null))?.code;
    if (typeof code !== "string" || !/^\d{8,13}$/.test(code)) {
      return reply(400, { error: "code invalide" });
    }
    const key = Deno.env.get("DISCOGS_KEY")?.trim();
    const secret = Deno.env.get("DISCOGS_SECRET")?.trim();
    if (!key || !secret) {
      console.error("Les secrets DISCOGS_KEY et DISCOGS_SECRET ne sont pas définis.");
      return reply(503, { error: "clé Discogs absente" });
    }
    return reply(200, { results: await searchBarcode(code, { key, secret }) });
  } catch (e) {
    console.error(e);
    return reply(e instanceof DiscogsError && e.status === 429 ? 429 : 502, { error: "Discogs indisponible" });
  }
});

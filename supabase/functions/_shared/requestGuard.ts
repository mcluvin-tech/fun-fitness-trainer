import { jsonResponse } from "./cors.ts";

/**
 * Request checks shared by trainer-chat, estimate-meal, and analyze-food.
 *
 * Auth: the gateway JWT check stays off on purpose. The shipped app sends the project's
 * publishable key (not a JWT) as the Bearer token when nobody is signed in, and the gateway
 * check would reject it. So each function checks the caller itself:
 * - a Bearer token that is one of the project's public keys (anon or publishable) is allowed,
 * - any other Bearer token must be a real signed-in user session, confirmed with Auth,
 * - anything else gets 401.
 */

function publicKeys(): string[] {
  const keys: string[] = [];
  const anon = Deno.env.get("SUPABASE_ANON_KEY");
  if (anon) keys.push(anon.trim());
  const single = Deno.env.get("SUPABASE_PUBLISHABLE_KEY");
  if (single) keys.push(single.trim());
  const many = Deno.env.get("SUPABASE_PUBLISHABLE_KEYS");
  if (many) {
    try {
      const parsed = JSON.parse(many);
      const values = Array.isArray(parsed) ? parsed : Object.values(parsed ?? {});
      for (const v of values) {
        if (typeof v === "string") keys.push(v.trim());
        else if (v && typeof v === "object" && typeof (v as { key?: unknown }).key === "string") {
          keys.push(((v as { key: string }).key).trim());
        }
      }
    } catch {
      // Ignore a malformed env value. The anon key check still applies.
    }
  }
  return keys.filter((k) => k.length > 0);
}

function bearerToken(req: Request): string | null {
  const header = req.headers.get("Authorization") ?? "";
  const match = header.match(/^Bearer\s+(.+)$/i);
  return match ? match[1].trim() : null;
}

async function isSignedInUser(token: string): Promise<boolean> {
  const url = Deno.env.get("SUPABASE_URL");
  if (!url) return false;
  const apikey = req_apikey_for_auth();
  try {
    const res = await fetch(`${url}/auth/v1/user`, {
      headers: { Authorization: `Bearer ${token}`, apikey },
    });
    if (!res.ok) {
      await res.body?.cancel();
      return false;
    }
    const user = await res.json();
    return typeof user?.id === "string" && user.id.length > 0;
  } catch {
    return false;
  }
}

function req_apikey_for_auth(): string {
  return Deno.env.get("SUPABASE_ANON_KEY") ?? publicKeys()[0] ?? "";
}

/** Returns a 401 response when the caller is not allowed, or null when it is. */
export async function authorize(req: Request): Promise<Response | null> {
  const token = bearerToken(req);
  if (!token) return jsonResponse({ error: "Unauthorized" }, 401);
  if (publicKeys().includes(token)) return null;
  if (token.split(".").length === 3 && await isSignedInUser(token)) return null;
  return jsonResponse({ error: "Unauthorized" }, 401);
}

/** Returns a 405 response for anything other than POST, or null for POST. */
export function requirePost(req: Request): Response | null {
  if (req.method === "POST") return null;
  const res = jsonResponse({ error: "Method not allowed" }, 405);
  res.headers.set("Allow", "POST, OPTIONS");
  return res;
}

/** Parses a JSON object body. Returns a 400 response when the body is not a JSON object. */
export async function readJsonObject(
  req: Request,
): Promise<{ body: Record<string, unknown> } | { error: Response }> {
  let parsed: unknown;
  try {
    parsed = await req.json();
  } catch {
    return { error: jsonResponse({ error: "Invalid JSON body" }, 400) };
  }
  if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
    return { error: jsonResponse({ error: "JSON body must be an object" }, 400) };
  }
  return { body: parsed as Record<string, unknown> };
}

/** True when the value is a base64 image, with or without a data:image/...;base64, prefix. */
export function isValidImageBase64(value: unknown): boolean {
  if (typeof value !== "string") return false;
  let payload = value.trim();
  if (payload.startsWith("data:")) {
    const m = payload.match(/^data:image\/(jpeg|jpg|png|webp|gif|heic|heif);base64,(.*)$/is);
    if (!m) return false;
    payload = m[2];
  }
  payload = payload.replace(/\s+/g, "");
  if (payload.length < 16 || payload.length % 4 !== 0) return false;
  if (!/^[A-Za-z0-9+/]+={0,2}$/.test(payload)) return false;
  try {
    const head = atob(payload.slice(0, 32));
    const bytes = Array.from(head, (c) => c.charCodeAt(0));
    const jpeg = bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff;
    const png = bytes[0] === 0x89 && bytes[1] === 0x50 && bytes[2] === 0x4e && bytes[3] === 0x47;
    const gif = bytes[0] === 0x47 && bytes[1] === 0x49 && bytes[2] === 0x46;
    const webp = bytes[0] === 0x52 && bytes[1] === 0x49 && bytes[2] === 0x46 && bytes[3] === 0x46;
    const heif = bytes[4] === 0x66 && bytes[5] === 0x74 && bytes[6] === 0x79 && bytes[7] === 0x70;
    return jpeg || png || gif || webp || heif;
  } catch {
    return false;
  }
}

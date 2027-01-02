import { serve } from "https://deno.land/std@0.224.0/http/server.ts";
import { corsHeaders, jsonResponse } from "../_shared/cors.ts";
import { authorize, readJsonObject, requirePost } from "../_shared/requestGuard.ts";

/** Larry McQuade's recorded voice: Inferno - Arrogant Male Villain. */
const INFERNO_VOICE_ID = "zYcjlYFOd3taleS0gkk3";
const MODEL_ID = "eleven_flash_v2_5";
const MAX_CHARS = 500;
const UPSTREAM_TIMEOUT_MS = 7000;

serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  const methodError = requirePost(req);
  if (methodError) return methodError;
  const authError = await authorize(req);
  if (authError) return authError;

  const parsed = await readJsonObject(req);
  if ("error" in parsed) return parsed.error;
  const raw = parsed.body.text;
  if (typeof raw !== "string") {
    return jsonResponse({ error: "text required" }, 400);
  }
  const text = raw.replace(/[\u2014\u2013]/g, ", ").trim();
  if (!text) return jsonResponse({ error: "text required" }, 400);
  if (text.length > MAX_CHARS) {
    return jsonResponse({ error: "text too long", max_chars: MAX_CHARS }, 413);
  }

  const apiKey = Deno.env.get("ELEVENLABS_API_KEY");
  if (!apiKey) {
    return jsonResponse({ error: "voice unavailable" }, 503);
  }

  const controller = new AbortController();
  const timer = setTimeout(() => controller.abort(), UPSTREAM_TIMEOUT_MS);
  try {
    const upstream = await fetch(
      `https://api.elevenlabs.io/v1/text-to-speech/${INFERNO_VOICE_ID}/stream?output_format=mp3_44100_128&optimize_streaming_latency=3`,
      {
        method: "POST",
        headers: {
          "xi-api-key": apiKey,
          "Content-Type": "application/json",
          Accept: "audio/mpeg",
        },
        body: JSON.stringify({
          text,
          model_id: MODEL_ID,
          voice_settings: {
            stability: 0.35,
            similarity_boost: 0.8,
            style: 0.45,
            use_speaker_boost: true,
          },
        }),
        signal: controller.signal,
      },
    );
    if (!upstream.ok || !upstream.body) {
      await upstream.body?.cancel();
      return jsonResponse({ error: "voice unavailable" }, 502);
    }
    return new Response(upstream.body, {
      status: 200,
      headers: {
        ...corsHeaders,
        "Content-Type": "audio/mpeg",
        "Cache-Control": "no-store",
        "X-Larry-Voice-Id": INFERNO_VOICE_ID,
        "X-Larry-Voice-Model": MODEL_ID,
      },
    });
  } catch {
    return jsonResponse({ error: "voice unavailable" }, 504);
  } finally {
    clearTimeout(timer);
  }
});

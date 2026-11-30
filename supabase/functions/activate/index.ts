import { createClient } from "npm:@supabase/supabase-js@2";

const supabase = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!
);

Deno.serve(async (req) => {
  const reply = (data: object, status = 200) =>
    new Response(JSON.stringify(data), {
      status,
      headers: {
        "Content-Type": "application/json",
        "Cache-Control": "no-store"
      }
    });

  if (req.method !== "POST") {
    return reply({ error: "Method not allowed" }, 405);
  }

  try {
    const body = await req.json();

    const deviceId = body?.device_id;
    const activationCode = body?.activation_code;

    if (
      typeof deviceId !== "string" ||
      typeof activationCode !== "string" ||
      !deviceId.trim() ||
      !activationCode.trim() ||
      deviceId.length > 256 ||
      activationCode.length > 256
    ) {
      return reply({ error: "Invalid request" }, 400);
    }

    const { data, error } = await supabase
      .from("activations")
      .select("status, expires_at")
      .eq("device_id", deviceId.trim())
      .eq("activation_code", activationCode.trim())
      .maybeSingle();

    if (error) {
      return reply({ error: "Database error" }, 500);
    }

    if (!data || data.status !== "active") {
      return reply({ error: "Activation denied" }, 403);
    }

    if (!data.expires_at || !(Date.parse(data.expires_at) > Date.now())) {
      return reply({ error: "Subscription expired" }, 403);
    }

    return reply({ status: "active", expires_at: data.expires_at });

  } catch {
    return reply({ error: "Invalid request" }, 400);
  }
});

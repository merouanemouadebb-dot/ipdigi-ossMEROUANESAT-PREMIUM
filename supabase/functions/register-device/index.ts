
import { createClient } from "npm:@supabase/supabase-js@2";

const db = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!
);

function reply(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "no-store"
    }
  });
}

async function hashSecret(secret: string) {
  const bytes = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(secret)
  );

  return Array.from(new Uint8Array(bytes))
    .map(b => b.toString(16).padStart(2, "0"))
    .join("");
}

Deno.serve(async (req) => {
  if (req.method !== "POST")
    return reply({ error: "Method not allowed" }, 405);

  try {
    const body = await req.json();

    const id = body?.device_id;
    const secret = body?.device_secret;

    if (
      typeof id !== "string" ||
      typeof secret !== "string" ||
      !/^[A-Z0-9-]{12,64}$/.test(id) ||
      !/^[a-f0-9]{64}$/.test(secret)
    ) {
      return reply({ error: "Invalid parameters" }, 400);
    }

    const hash = await hashSecret(secret);

    const { error: insertError } = await db
      .from("registered_devices")
      .upsert({
        device_id: id,
        device_secret_hash: hash,
        device_name: String(body.device_name ?? "").slice(0, 128),
        device_type: String(body.device_type ?? "").slice(0, 32)
      }, {
        onConflict: "device_id",
        ignoreDuplicates: true
      });

    if (insertError)
      return reply({ error: "Database error" }, 500);

    const { data: existing, error } = await db
      .from("registered_devices")
      .select("device_secret_hash,is_blocked")
      .eq("device_id", id)
      .maybeSingle();

    if (error)
      return reply({ error: "Database error" }, 500);

    if (
      !existing ||
      existing.device_secret_hash !== hash ||
      existing.is_blocked
    ) {
      return reply({ error: "Device denied" }, 403);
    }

    const { error: updateError } = await db
      .from("registered_devices")
      .update({
        last_seen: new Date().toISOString()
      })
      .eq("device_id", id)
      .eq("device_secret_hash", hash)
      .eq("is_blocked", false);

    if (updateError)
      return reply({ error: "Database error" }, 500);

    return reply({
      status: "registered",
      device_id: id
    });

  } catch {
    return reply({ error: "Invalid request" }, 400);
  }
});

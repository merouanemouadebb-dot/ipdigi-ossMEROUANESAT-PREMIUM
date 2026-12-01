
import { createClient } from "npm:@supabase/supabase-js@2";
import { decrypt } from "../_shared/encryption.ts";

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

    const { data: device, error: de } = await db
      .from("registered_devices")
      .select("device_id,is_blocked")
      .eq("device_id", id)
      .eq("device_secret_hash", hash)
      .maybeSingle();

    if (de)
      return reply({ error: "Database error" }, 500);

    if (!device || device.is_blocked)
      return reply({ error: "Device denied" }, 403);

    const { data: links, error: le } = await db
      .from("subscription_devices")
      .select("subscription_id")
      .eq("device_id", id)
      .eq("is_blocked", false);

    if (le)
      return reply({ error: "Database error" }, 500);

    if (!links?.length)
      return reply({ status: "pending" });

    const now = new Date().toISOString();

    const { data: subscriptions, error: se } = await db
      .from("subscriptions")
      .select("id,status,expires_at")
      .in("id", links.map(l => l.subscription_id))
      .eq("status", "active")
      .gt("expires_at", now)
      .order("expires_at", { ascending: false })
      .limit(1);

    if (se)
      return reply({ error: "Database error" }, 500);

    const sub = subscriptions?.[0];

    if (!sub)
      return reply({ status: "inactive" });

    const { data: servers, error: sre } = await db
      .from("subscription_servers")
      .select("id,server_name,server_type,credentials_encrypted,expires_at")
      .eq("subscription_id", sub.id)
      .eq("is_enabled", true);

    if (sre)
      return reply({ error: "Database error" }, 500);

    try {
      const result = await Promise.all(
        (servers ?? [])
          .filter(s =>
            !s.expires_at ||
            Date.parse(s.expires_at) > Date.now()
          )
          .map(async s => ({
            id: s.id,
            server_name: s.server_name,
            server_type: s.server_type,
            credentials: await decrypt(
              s.credentials_encrypted
            )
          }))
      );

      const { error: ue } = await db
        .from("registered_devices")
        .update({ last_seen: now })
        .eq("device_id", id)
        .eq("device_secret_hash", hash)
        .eq("is_blocked", false);

      if (ue)
        return reply({ error: "Database error" }, 500);

      return reply({
        status: "active",
        device_id: id,
        subscription_id: sub.id,
        expires_at: sub.expires_at,
        servers: result
      });

    } catch {
      return reply({ error: "Decryption failed" }, 500);
    }

  } catch {
    return reply({ error: "Invalid request" }, 400);
  }
});


import { createClient } from "npm:@supabase/supabase-js@2";
import { hashCode } from "./security.ts";
import { decrypt } from "./encryption.ts";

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

export async function handle(req: Request, redeem: boolean) {
  if (req.method !== "POST")
    return reply({ error: "Method not allowed" }, 405);

  try {
    const b = await req.json();

    if (typeof b.activation_code !== "string" ||
        typeof b.device_id !== "string")
      return reply({ error: "Invalid request" }, 400);

    const code = b.activation_code.trim().toUpperCase();
    const device = b.device_id.trim();

    if (!/^MR-([A-F0-9]{8}-){3}[A-F0-9]{8}$/.test(code) ||
        !device || device.length > 256)
      return reply({ error: "Invalid request" }, 400);

    const hash = await hashCode(code);

    if (redeem) {
      const { data, error } = await db.rpc(
        "redeem_subscription", {
          p_code_hash: hash,
          p_device_id: device,
          p_device_name: String(b.device_name ?? "").slice(0, 128),
          p_device_type: String(b.device_type ?? "").slice(0, 32)
        }
      );

      if (error) {
        console.error("Redeem DB:", error.code);
        return reply({ error: "Database error" }, 500);
      }

      return reply(data, data?.error ? 403 : 200);
    }

    const { data: s, error } = await db
      .from("subscriptions")
      .select("id,status,expires_at")
      .eq("code_hash", hash)
      .maybeSingle();

    if (error)
      return reply({ error: "Database error" }, 500);

    if (!s || s.status !== "active" ||
        !(Date.parse(s.expires_at) > Date.now()))
      return reply({ error: "Subscription unavailable" }, 403);

    const { data: d, error: de } = await db
      .from("subscription_devices")
      .select("id,is_blocked")
      .eq("subscription_id", s.id)
      .eq("device_id", device)
      .maybeSingle();

    if (de)
      return reply({ error: "Database error" }, 500);

    if (!d || d.is_blocked !== false)
      return reply({ error: "Device denied" }, 403);

    const { data: servers, error: se } = await db
      .from("subscription_servers")
      .select("id,server_name,server_type,credentials_encrypted")
      .eq("subscription_id", s.id);

    if (se)
      return reply({ error: "Database error" }, 500);

    try {
      const result = await Promise.all(
        (servers ?? []).map(async server => ({
          id: server.id,
          server_name: server.server_name,
          server_type: server.server_type,
          credentials: await decrypt(
            server.credentials_encrypted
          )
        }))
      );

      return reply({
        status: "active",
        subscription_id: s.id,
        expires_at: s.expires_at,
        servers: result
      });

    } catch {
      return reply({ error: "Decryption failed" }, 500);
    }

  } catch {
    return reply({ error: "Invalid request" }, 400);
  }
}

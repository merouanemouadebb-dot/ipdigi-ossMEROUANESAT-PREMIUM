import { createClient } from "npm:@supabase/supabase-js@2";
import { encrypt } from "../_shared/encryption.ts";

const db = createClient(
  Deno.env.get("SUPABASE_URL")!,
  Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!
);

const cors = {
  "Access-Control-Allow-Origin": "http://127.0.0.1:8080",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS"
};

function reply(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      ...cors,
      "Content-Type": "application/json",
      "Cache-Control": "no-store"
    }
  });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS")
    return new Response(null, {status: 204, headers: cors});

  if (req.method !== "POST")
    return reply({ error: "Method not allowed" }, 405);

  const token = req.headers.get("Authorization")
    ?.match(/^Bearer (.+)$/i)?.[1];

  if (!token)
    return reply({ error: "Unauthorized" }, 401);

  const { data: { user }, error } =
    await db.auth.getUser(token);

  if (error || !user ||
      user.id !== Deno.env.get("ADMIN_USER_ID"))
    return reply({ error: "Forbidden" }, 403);

  try {
    const b = await req.json();

    if (
      typeof b.subscription_id !== "string" ||
      !/^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(b.subscription_id) ||
      typeof b.server_name !== "string" ||
      !b.server_name.trim() ||
      b.server_name.length > 150 ||
      !["xtream", "m3u"].includes(b.server_type)
    )
      return reply({ error: "Invalid parameters" }, 400);

    const c = b.credentials;

    if (!c || typeof c.url !== "string" ||
        c.url.length > 4096)
      return reply({ error: "Invalid credentials" }, 400);

    const url = new URL(c.url);

    if (!["https:", "http:"].includes(url.protocol))
      return reply({ error: "Invalid URL" }, 400);

    let credentials;

    if (b.server_type === "xtream") {
      if (typeof c.username !== "string" ||
          typeof c.password !== "string" ||
          !c.username.trim() || !c.password ||
          c.username.length > 512 ||
          c.password.length > 512)
        return reply({ error: "Invalid credentials" }, 400);

      credentials = {
        url: c.url,
        username: c.username,
        password: c.password
      };
    } else {
      credentials = { url: c.url };
    }

    const { data: sub, error: subError } = await db
      .from("subscriptions")
      .select("id,status,expires_at")
      .eq("id", b.subscription_id)
      .maybeSingle();

    if (subError)
      return reply({ error: "Database error" }, 500);

    if (!sub ||
        !["pending", "active"].includes(sub.status) ||
        !(Date.parse(sub.expires_at) > Date.now()))
      return reply({ error: "Subscription unavailable" }, 403);

    const expiry = b.expires_at ?? sub.expires_at;

    if (typeof expiry !== "string" ||
        !(Date.parse(expiry) > Date.now()) ||
        Date.parse(expiry) > Date.parse(sub.expires_at))
      return reply({ error: "Invalid expiry" }, 400);

    let encrypted;

    try {
      encrypted = await encrypt(credentials);
    } catch {
      return reply({ error: "Encryption failed" }, 500);
    }

    const { data, error: insertError } = await db
      .from("subscription_servers")
      .insert({
        subscription_id: sub.id,
        server_name: b.server_name.trim(),
        server_type: b.server_type,
        credentials_encrypted: encrypted,
        is_enabled: true,
        expires_at: new Date(expiry).toISOString()
      })
      .select("id,server_name,server_type,is_enabled,expires_at")
      .single();

    if (insertError)
      return reply({ error: "Database error" }, 500);

    return reply({ server: data }, 201);

  } catch {
    return reply({ error: "Invalid request" }, 400);
  }
});

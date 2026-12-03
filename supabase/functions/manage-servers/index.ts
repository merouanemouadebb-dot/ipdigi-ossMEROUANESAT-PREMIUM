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
    const uuid = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;

    if (typeof b.subscription_id !== "string" ||
        !uuid.test(b.subscription_id))
      return reply({error: "Invalid subscription"}, 400);

    if (b.action === "list") {
      const {data, error} = await db
        .from("subscription_servers")
        .select("id,server_name,server_type,is_enabled,expires_at")
        .eq("subscription_id", b.subscription_id);
      if (error) return reply({error: "Database error"}, 500);
      return reply({servers: data});
    }

    if (b.action !== "update" ||
        typeof b.server_id !== "string" ||
        !uuid.test(b.server_id) ||
        typeof b.url !== "string")
      return reply({error: "Invalid request"}, 400);

    const url = new URL(b.url.trim());
    if (!["http:", "https:"].includes(url.protocol))
      return reply({error: "Invalid URL"}, 400);

    
    const type = b.server_type ?? "m3u";
    if (!["m3u", "xtream"].includes(type))
      return reply({error: "Invalid server type"}, 400);

    if (type === "xtream" &&
        (typeof b.username !== "string" ||
         typeof b.password !== "string" ||
         !b.username.trim() || !b.password.trim()))
      return reply({error: "Missing credentials"}, 400);

    const credentials = type === "xtream"
      ? {url: b.url.trim(), username: b.username.trim(), password: b.password}
      : {url: b.url.trim()};

    const encrypted = await encrypt(credentials);


    const {data, error} = await db
      .from("subscription_servers")
      .update({credentials_encrypted: encrypted, server_type: type})
      .eq("id", b.server_id)
      .eq("subscription_id", b.subscription_id)
      .in("server_type", ["m3u", "xtream"])
      .select("id,server_name,expires_at")
      .single();

    if (error) return reply({error: "Update failed"}, 400);
    return reply({server: data});
  } catch {
    return reply({error: "Invalid request"}, 400);
  }
});

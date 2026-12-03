
import { createClient } from "npm:@supabase/supabase-js@2";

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

  try {
    const token = req.headers
      .get("Authorization")
      ?.match(/^Bearer (.+)$/i)?.[1];

    if (!token)
      return reply({ error: "Unauthorized" }, 401);

    const { data: { user }, error: authError } =
      await db.auth.getUser(token);

    if (
      authError ||
      !user ||
      user.id !== Deno.env.get("ADMIN_USER_ID")
    ) {
      return reply({ error: "Forbidden" }, 403);
    }

    const body = await req.json();
    const id = body?.device_id;
    const sid = body?.subscription_id;

    if (
      typeof id !== "string" ||
      typeof sid !== "string" ||
      !/^[A-Z0-9-]{12,64}$/.test(id) ||
      !/^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$/i.test(sid)
    ) {
      return reply({ error: "Invalid parameters" }, 400);
    }

    const { data, error } = await db.rpc(
      "assign_registered_device",
      {
        p_device_id: id,
        p_subscription_id: sid
      }
    );

    if (error) {
      console.error("Assignment DB:", error.code);
      return reply({ error: "Database error" }, 500);
    }

    if (data?.error)
      return reply(data, 403);

    return reply(data);

  } catch {
    return reply({ error: "Invalid request" }, 400);
  }
});

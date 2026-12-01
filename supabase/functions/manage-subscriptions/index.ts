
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
    const action = body.action;

    if (action === "list") {
      const { data, error } = await db
        .from("subscriptions")
        .select("id,customer_name,status,expires_at,is_trial,max_devices")
        .order("created_at", { ascending: false });

      if (error)
        return reply({ error: "Database error" }, 500);

      return reply({ subscriptions: data });
    }

    if (action === "disable" || action === "enable") {
      const { data, error } = await db
        .from("subscriptions")
        .update({
          status: action === "enable" ? "active" : "blocked"
        })
        .eq("id", body.subscription_id)
        .select("id,status,expires_at")
        .single();

      if (error)
        return reply({ error: "Update failed" }, 400);

      return reply(data);
    }

    return reply({ error: "Invalid action" }, 400);
  } catch {
    return reply({ error: "Invalid request" }, 400);
  }
});

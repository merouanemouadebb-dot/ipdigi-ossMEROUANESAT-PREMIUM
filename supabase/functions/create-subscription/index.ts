import { createClient } from "npm:@supabase/supabase-js@2";
import { generateCode, hashCode } from "../_shared/security.ts";

const supabase = createClient(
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

  const token = req.headers.get("Authorization")?.match(/^Bearer (.+)$/i)?.[1];

  if (!token)
    return reply({ error: "Unauthorized" }, 401);

  const { data: { user }, error } =
    await supabase.auth.getUser(token);

  if (error || !user ||
      user.id !== Deno.env.get("ADMIN_USER_ID"))
    return reply({ error: "Forbidden" }, 403);

  try {
    const body = await req.json();

    const hours = body.duration_hours;
    const maxDevices = body.max_devices ?? 1;

    if (!Number.isInteger(hours) ||
        hours < 1 || hours > 8760 ||
        !Number.isInteger(maxDevices) ||
        maxDevices < 1 || maxDevices > 10)
      return reply({ error: "Invalid parameters" }, 400);

    const code = generateCode();
    const codeHash = await hashCode(code);

    const expiresAt = new Date(
      Date.now() + hours * 3600000
    ).toISOString();

    const { data, error } = await supabase
      .from("subscriptions")
      .insert({
        code_hash: codeHash,
        customer_name:
          typeof body.customer_name === "string"
          ? body.customer_name.slice(0, 150)
          : null,
        is_trial: body.is_trial === true,
        status: "pending",
        max_devices: maxDevices,
        expires_at: expiresAt
      })
      .select("id, expires_at, status")
      .single();

    if (error)
      return reply({ error: "Database error" }, 500);

    return reply({
      subscription: data,
      activation_code: code
    }, 201);

  } catch {
    return reply({ error: "Invalid request" }, 400);
  }
});

import { createClient } from "npm:@supabase/supabase-js@2";
const db = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
function reply(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {status, headers:{"Content-Type":"application/json","Cache-Control":"no-store"}});
}
async function hashSecret(secret: string) {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(secret));
  return Array.from(new Uint8Array(digest)).map(b => b.toString(16).padStart(2,"0")).join("");
}
Deno.serve(async req => {
  if (req.method !== "POST") return reply({error:"Method not allowed"},405);
  try {
    const body = await req.json();
    const id = body?.device_id, secret = body?.device_secret;
    if (typeof id !== "string" || typeof secret !== "string" || !/^[A-Z0-9-]{12,64}$/.test(id) || !/^[a-f0-9]{64}$/.test(secret)) return reply({error:"Invalid parameters"},400);
    const hash = await hashSecret(secret);
    const {data:device,error:de} = await db.from("registered_devices").select("device_id,is_blocked").eq("device_id",id).eq("device_secret_hash",hash).maybeSingle();
    if (de) return reply({error:"Database error"},500);
    if (!device) return reply({error:"Device denied"},403);
    // PLAYBACK_PERMISSION_V5: deny by default; no content needed for permission checks.
    if (body.action === "clear" || device.is_blocked) {
      const {error} = await db.from("playback_presence").delete().eq("device_id",id);
      return error ? reply({error:"Database error"},500) : reply({cleared:true,allowed:false});
    }
    if (body.action !== "permission" && body.action !== "update") return reply({error:"Invalid action"},400);
    const {data:links,error:le} = await db.from("subscription_devices").select("subscription_id").eq("device_id",id).eq("is_blocked",false);
    if (le) return reply({error:"Database error"},500);
    if (!links?.length) return body.action === "permission" ? reply({allowed:false}) : reply({error:"Inactive subscription"},403);
    const now = new Date();
    const {data:subs,error:se} = await db.from("subscriptions").select("id,expires_at").in("id",links.map(l=>l.subscription_id)).eq("status","active").gt("expires_at",now.toISOString()).order("expires_at",{ascending:false}).limit(1);
    if (se) return reply({error:"Database error"},500);
    const sub = subs?.[0];
    if (!sub) return body.action === "permission" ? reply({allowed:false}) : reply({error:"Inactive subscription"},403);
    const {data:consent,error:ce} = await db.from("playback_consent")
      .select("device_id").eq("device_id",id).eq("subscription_id",sub.id).maybeSingle();
    if (ce) return reply({error:"Database error",allowed:false},500);
    if (body.action === "permission") return reply({allowed:!!consent});
    if (!consent || body.sharing !== true) return reply({error:"Sharing consent required",allowed:false},403);
    const title = typeof body.title === "string" ? body.title.trim().slice(0,160) : "";
    const kind = body.kind, elapsed = body.elapsed_seconds;
    if (!title || !["live","movie","series"].includes(kind) || !Number.isInteger(elapsed) || elapsed < 0 || elapsed > 604800) return reply({error:"Invalid playback data"},400);
    const expiry = new Date(Math.min(now.getTime()+45000,Date.parse(sub.expires_at))).toISOString();
    const {error} = await db.from("playback_presence").upsert({device_id:id,subscription_id:sub.id,title,kind,elapsed_seconds:elapsed,updated_at:now.toISOString(),expires_at:expiry},{onConflict:"device_id"});
    return error ? reply({error:"Database error"},500) : reply({ok:true});
  } catch { return reply({error:"Invalid request"},400); }
});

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
    if (!body || typeof body !== 'object') return reply({error:'Invalid request'},400);
    const action = body.action;

    // ADMIN_ID_CHANGE_V6: authenticated administrator only.
    if (action === "change_device_id") {
      const sid = body.subscription_id;
      const oldId = body.old_device_id;
      const newId = body.new_device_id;
      if (typeof sid !== "string" ||
          !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(sid) ||
          typeof oldId !== "string" || !/^[A-Z0-9-]{12,64}$/.test(oldId) ||
          typeof newId !== "string" || !/^MR-[A-F0-9]{24}$/.test(newId) ||
          oldId === newId || body.confirmed !== true) {
        return reply({error:"Invalid device transfer"},400);
      }
      const {data,error} = await db.rpc("admin_change_device_id", {
        p_subscription_id:sid,
        p_old_device_id:oldId,
        p_new_device_id:newId
      });
      if (error) {
        const msg = error.message;
        if (["New device unavailable", "Old device not linked", "New device already linked", "Invalid device ID"].includes(msg)) {
          return reply({error:msg},409);
        }
        return reply({error:"Device transfer failed"},500);
      }
      if (data !== true) return reply({error:"Device transfer not confirmed"},409);
      return reply({ok:true});
    }


    if (action === "list") {
      const subscriptions = [];
      const pageSize = 100;
      for (let offset = 0; ; offset += pageSize) {
        const { data, error } = await db
          .from("subscriptions")
          .select("id,customer_name,status,expires_at,is_trial,max_devices,activated_at,subscription_devices(device_id,is_blocked,created_at)")
          .order("created_at", { ascending: false })
          .order("id", { ascending: false })
          .range(offset, offset + pageSize - 1);
        if (error) return reply({ error: "Database error" }, 500);
        subscriptions.push(...(data ?? []));
        if (!data || data.length < pageSize) break;
      }
      const ids = [...new Set(subscriptions.flatMap(s => (s.subscription_devices ?? []).map(d => d.device_id)))];
      const devices = new Map<string,{last_seen:string|null,is_blocked:boolean}>();
      for (let i=0;i<ids.length;i+=100) {
        const {data,error}=await db.from('registered_devices')
          .select('device_id,last_seen,is_blocked').in('device_id',ids.slice(i,i+100));
        if(error)return reply({error:'Database error'},500);
        for(const d of data??[])devices.set(d.device_id,d);
      }
      const playback = new Map<string, {subscription_id:string,title:string,kind:string,elapsed_seconds:number,expires_at:string}>();
      let playbackAvailable = true;
      for (let i=0;i<ids.length;i+=100) {
        const {data,error}=await db.from('playback_presence')
          .select('device_id,subscription_id,title,kind,elapsed_seconds,expires_at')
          .in('device_id',ids.slice(i,i+100)).gt('expires_at',new Date().toISOString());
        if(error){playbackAvailable=false;playback.clear();break;}
        for(const p of data??[])playback.set(p.device_id,p);
      }
      // PLAYBACK_ADMIN_CONSENT_V5
      const consent = new Set<string>();
      let consentAvailable = true;
      for (let i=0;i<ids.length;i+=100) {
        const {data,error}=await db.from('playback_consent')
          .select('device_id,subscription_id').in('device_id',ids.slice(i,i+100));
        if(error){consentAvailable=false;consent.clear();break;}
        for(const c of data??[])consent.add(c.device_id+':'+c.subscription_id);
      }
      return reply({consent_available:consentAvailable,playback_available:playbackAvailable,subscriptions:subscriptions.map(s=>({
        ...s,
        first_link_at:(s.subscription_devices??[]).map(d=>d.created_at).filter(Boolean).sort()[0]??null,
        subscription_devices:(s.subscription_devices??[]).map(d=>({
          device_id:d.device_id,is_blocked:d.is_blocked,
          last_seen:devices.get(d.device_id)?.last_seen??null,
          registered_blocked:devices.get(d.device_id)?.is_blocked??false,
          playback_consent: consentAvailable ? consent.has(d.device_id+':'+s.id) : null,
          playback: s.status==='active' && Date.parse(s.expires_at)>Date.now() && !d.is_blocked && devices.get(d.device_id)?.is_blocked===false && playback.get(d.device_id)?.subscription_id===s.id ? playback.get(d.device_id) : null
        }))
      }))});
    }

    if (["playback_consent_grant", "playback_consent_revoke"].includes(action)) {
      const sid=body.subscription_id, did=body.device_id;
      if(typeof sid!=="string" || !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(sid) || typeof did!=="string" || !/^[A-Z0-9-]{12,64}$/.test(did)) return reply({error:"Invalid identifiers"},400);
      if(action==="playback_consent_revoke"){
        const {error}=await db.from("playback_consent").delete().eq("subscription_id",sid).eq("device_id",did);
        return error ? reply({error:"Consent revocation failed"},500) : reply({ok:true});
      }
      if(body.confirmed_customer_consent!==true) return reply({error:"Explicit customer consent required"},400);
      const {data:sub,error:se}=await db.from("subscriptions").select("id").eq("id",sid).eq("status","active").gt("expires_at",new Date().toISOString()).maybeSingle();
      const {data:link,error:le}=await db.from("subscription_devices").select("device_id").eq("subscription_id",sid).eq("device_id",did).eq("is_blocked",false).maybeSingle();
      const {data:device,error:de}=await db.from("registered_devices").select("device_id").eq("device_id",did).eq("is_blocked",false).maybeSingle();
      if(se||le||de)return reply({error:"Database error"},500);
      if(!sub||!link||!device)return reply({error:"Inactive subscription or device"},403);
      const {error}=await db.from("playback_consent").upsert({subscription_id:sid,device_id:did},{onConflict:"device_id,subscription_id",ignoreDuplicates:true});
      return error ? reply({error:"Consent recording failed"},500) : reply({ok:true});
    }

    if (["delete", "disable", "enable", "renew"].includes(action)) {
      if (typeof body.subscription_id !== "string" ||
          !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(body.subscription_id)) {
        return reply({ error: "Invalid subscription ID" }, 400);
      }
    }

    if(action==='renew') {
      if(![24,720,2160,4320,8760].includes(body.duration_hours))return reply({error:'Invalid duration'},400);
      const {data,error}=await db.rpc('admin_renew_subscription',{
        p_subscription_id:body.subscription_id,p_hours:body.duration_hours
      });
      if(error)return reply({error:'Renewal failed'},400);
      if(!data)return reply({error:'Subscription unavailable for renewal'},409);
      return reply(data);
    }
    if (action === "delete") {
      const { data, error } = await db.rpc("admin_delete_subscription", {
        p_subscription_id: body.subscription_id,
      });
      if (error) return reply({ error: "Delete failed" }, 500);
      if (data !== true) return reply({ error: "Subscription not found" }, 404);
      return reply({ deleted: true });
    }

    if (action === "disable" || action === "enable") {
      const { data, error } = await db
        .from("subscriptions")
        .update({
          status: action === "enable" ? "active" : "blocked"
        })
        .eq("id", body.subscription_id)
        .eq("status", action === "enable" ? "blocked" : "active")
        .gt("expires_at", new Date().toISOString())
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

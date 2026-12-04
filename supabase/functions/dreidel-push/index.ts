// 🕎 Dreidel — sends the push notification for invitations the caller has just sent.
// Called by the game right after "send invitation" (dreidel_invite). It only notifies players the caller
// really invited in the last 2 minutes, so nobody can use it to send arbitrary notifications.
// No secrets to set: the notification keys are made on the first run and kept in dreidel_push_keys (server-only).
// Body {"action":"key"} → returns the public key the devices subscribe with.
import webpush from "npm:web-push@3.6.7";
import { createClient } from "npm:@supabase/supabase-js@2";

const CORS = { "Access-Control-Allow-Origin": "*", "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type", "Access-Control-Allow-Methods": "POST, OPTIONS" };
const SITE = "https://ykrauss1.github.io/dreidel-online/";
const json = (b: unknown, s = 200) => new Response(JSON.stringify(b), { status: s, headers: { ...CORS, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });
  try {
    const url = Deno.env.get("SUPABASE_URL")!;
    const authz = req.headers.get("Authorization") || "";
    const asUser = createClient(url, Deno.env.get("SUPABASE_ANON_KEY")!, { global: { headers: { Authorization: authz } } });
    const { data: { user } } = await asUser.auth.getUser(authz.replace(/^Bearer\s+/i, ""));
    if (!user) return json({ error: "not signed in" }, 401);

    const admin = createClient(url, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!);
    let { data: k } = await admin.from("dreidel_push_keys").select("pub,priv").eq("id", 1).maybeSingle();
    if (!k) {
      const g = webpush.generateVAPIDKeys();
      await admin.from("dreidel_push_keys").insert({ id: 1, pub: g.publicKey, priv: g.privateKey });
      ({ data: k } = await admin.from("dreidel_push_keys").select("pub,priv").eq("id", 1).maybeSingle());   // (two first calls at once: the row that won)
    }
    if (!k) return json({ error: "no keys" }, 500);
    const body = await req.json().catch(() => ({}));
    if (body && body.action === "key") return json({ key: k.pub });
    const since = new Date(Date.now() - 120000).toISOString();
    const { data: invs } = await admin.from("dreidel_invites").select("id,room,room_type,from_name,to_user").eq("from_user", user.id).gt("created_at", since);
    if (!invs || !invs.length) return json({ sent: 0 });
    const { data: subs } = await admin.from("dreidel_push_subs").select("endpoint,user_id,p256dh,auth").in("user_id", invs.map((i) => i.to_user));
    if (!subs || !subs.length) return json({ sent: 0 });

    webpush.setVapidDetails(SITE, k.pub, k.priv);
    let sent = 0;
    await Promise.all(subs.map(async (s) => {
      const inv = invs.find((i) => i.to_user === s.user_id)!;
      const link = SITE + "?room=" + encodeURIComponent(inv.room) + (inv.room_type === "family" ? "&t=family" : "") + "&inv=" + inv.id;
      const payload = JSON.stringify({ title: "🕎 הזמנה למשחק סביבון", body: (inv.from_name || "מישהו") + " מזמין אותך לשחק עכשיו! לחצו כדי להצטרף", url: link, tag: "inv-" + inv.room });
      try { await webpush.sendNotification({ endpoint: s.endpoint, keys: { p256dh: s.p256dh, auth: s.auth } }, payload, { TTL: 3600, urgency: "high" }); sent++; }
      catch (e) { const code = (e as { statusCode?: number }).statusCode; if (code === 404 || code === 410) await admin.from("dreidel_push_subs").delete().eq("endpoint", s.endpoint); }
    }));
    return json({ sent });
  } catch (e) { return json({ error: String(e) }, 500); }
});

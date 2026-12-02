// Tržiště modelů: moderace (jen admin / editor).
//
// POST { listing_id, action: "approve" | "reject" | "remove", note? } → { ok: true, status }
// POST { action: "report-handled", report_id }                       → { ok: true }
import { adminClient, corsHeaders, getUser, isStaff, json, readBody } from "../_shared/market.ts";

const STATUS: Record<string, string> = { approve: "approved", reject: "rejected", remove: "removed" };
const UUID = /^[0-9a-f-]{36}$/i;

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const user = await getUser(req);
  if (!user) return json({ error: "Přihlas se." }, 401);
  const admin = adminClient();
  if (!(await isStaff(admin, user.id))) return json({ error: "Na moderaci tržiště nemáš oprávnění." }, 403);

  const body = await readBody(req);
  if (!body) return json({ error: "Neplatný požadavek." }, 400);
  const action = String(body.action ?? "");

  if (action === "report-handled") {
    const reportId = typeof body.report_id === "string" ? body.report_id : "";
    if (!UUID.test(reportId)) return json({ error: "Neplatné nahlášení." }, 400);
    const { error } = await admin.from("market_reports").update({ handled: true }).eq("id", reportId);
    if (error) return json({ error: "Nahlášení se nepodařilo uložit." }, 500);
    return json({ ok: true });
  }

  const status = STATUS[action];
  if (!status) return json({ error: "Neznámá akce." }, 400);
  const listingId = typeof body.listing_id === "string" ? body.listing_id : "";
  if (!UUID.test(listingId)) return json({ error: "Neplatná nabídka." }, 400);
  const note = typeof body.note === "string" ? body.note.trim().slice(0, 1000) : "";

  const { data: listing } = await admin.from("market_listings").select("id").eq("id", listingId).maybeSingle();
  if (!listing) return json({ error: "Nabídka nenalezena." }, 404);

  const patch: Record<string, unknown> = { status, moderation_note: note || null };
  if (status === "approved") patch.approved_at = new Date().toISOString();
  const { error } = await admin.from("market_listings").update(patch).eq("id", listingId);
  if (error) return json({ error: "Stav nabídky se nepodařilo změnit." }, 500);
  return json({ ok: true, status });
});

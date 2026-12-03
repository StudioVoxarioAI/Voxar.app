// Tržiště modelů: odeslání nové nabídky (z webu /prodej i z Voxario Studio Engine).
//
// POST { title, description, category, tags, price_czk, platform_share_pct, file_path, file_name, file_size,
//        preview_paths, engine_version }  → { id, status: "pending" }
//
// Soubor modelu musí být už nahraný v soukromém bucketu market-files pod <uid>/…, náhledy ve veřejném
// bucketu market-previews pod <uid>/…. Funkce zkontroluje text filtrem nevhodných slov (nález = odmítnutí)
// a nabídku uloží jako 'pending'. Náhledy kontroluje člověk: veřejná je až po schválení adminem/editorem
// (market-admin). Žádná placená AI služba se nevolá. Placené nabídky smí jen ověřený prodejce 18+ (market-seller).
import type { SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2.45.0";
import {
  adminClient, CATEGORIES, corsHeaders, getUser, json, PRICE_MAX_CZK, PRICE_MIN_CZK, profanityCheck, readBody,
} from "../_shared/market.ts";

const MAX_PENDING = 20;
const MAX_PREVIEWS = 5;
const MAX_TAGS = 10;
const IMG_EXT = /\.(png|jpe?g|webp|gif)$/i;

/** Existuje objekt v bucketu? Vrací jeho velikost (nebo null, když neexistuje). */
async function objectSize(admin: SupabaseClient, bucket: string, path: string): Promise<number | null> {
  const slash = path.lastIndexOf("/");
  const folder = path.slice(0, slash);
  const name = path.slice(slash + 1);
  const { data, error } = await admin.storage.from(bucket).list(folder, { search: name, limit: 100 });
  if (error || !data) return null;
  const obj = data.find((o) => o.name === name);
  if (!obj || !obj.id) return null;
  const size = Number((obj.metadata as Record<string, unknown> | null)?.size);
  return Number.isFinite(size) ? size : 0;
}

const validPath = (p: unknown, uid: string): p is string =>
  typeof p === "string" && p.startsWith(`${uid}/`) && p.length <= 400 && !p.includes("..") && !p.includes("//") && !p.endsWith("/");

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const user = await getUser(req);
  if (!user) return json({ error: "Přihlas se." }, 401);
  const body = await readBody(req);
  if (!body) return json({ error: "Neplatný požadavek." }, 400);
  const admin = adminClient();

  // ── pole ──
  const title = typeof body.title === "string" ? body.title.trim().replace(/\s+/g, " ") : "";
  if (title.length < 3 || title.length > 80) return json({ error: "Název musí mít 3–80 znaků." }, 400);
  const description = typeof body.description === "string" ? body.description.trim() : "";
  if (description.length > 2000) return json({ error: "Popis může mít nejvýš 2000 znaků." }, 400);
  const category = String(body.category ?? "");
  if (!(CATEGORIES as readonly string[]).includes(category)) return json({ error: "Neznámá kategorie." }, 400);

  const rawTags = Array.isArray(body.tags) ? body.tags : typeof body.tags === "string" ? body.tags.split(",") : [];
  const tags = [...new Set(rawTags
    .filter((t): t is string => typeof t === "string")
    .map((t) => t.trim().toLowerCase().replace(/^#/, "").slice(0, 30))
    .filter((t) => t.length > 0))];
  if (tags.length > MAX_TAGS) return json({ error: `Nejvýš ${MAX_TAGS} štítků.` }, 400);

  const price = Number(body.price_czk ?? 0);
  if (!Number.isInteger(price) || (price !== 0 && (price < PRICE_MIN_CZK || price > PRICE_MAX_CZK))) {
    return json({ error: `Cena musí být 0 Kč (zdarma) nebo celé číslo ${PRICE_MIN_CZK}–${PRICE_MAX_CZK} Kč.` }, 400);
  }
  const share = body.platform_share_pct === undefined || body.platform_share_pct === null ? 10 : Number(body.platform_share_pct);
  if (!Number.isInteger(share) || share < 0 || share > 100) return json({ error: "Podíl pro platformu musí být celé číslo 0–100 %." }, 400);

  if (!validPath(body.file_path, user.id)) return json({ error: "Soubor modelu musí být nahraný ve tvé složce." }, 400);
  const filePath = body.file_path;
  const fileName = (typeof body.file_name === "string" && body.file_name.trim() ? body.file_name.trim() : filePath.split("/").pop()!).slice(0, 200);
  const previews = Array.isArray(body.preview_paths) ? body.preview_paths : [];
  if (previews.length > MAX_PREVIEWS) return json({ error: `Nejvýš ${MAX_PREVIEWS} náhledů.` }, 400);
  for (const p of previews) {
    if (!validPath(p, user.id) || !IMG_EXT.test(p)) return json({ error: "Náhledy musí být obrázky (PNG, JPG, WEBP, GIF) nahrané ve tvé složce." }, 400);
  }
  const previewPaths = [...new Set(previews as string[])];
  const engineVersion = typeof body.engine_version === "string" ? body.engine_version.slice(0, 40) : null;

  // ── filtr nevhodných slov ──
  const bad = profanityCheck(title, description, tags.join(" "));
  if (bad) {
    return json({ error: `Nabídka obsahuje nevhodný výraz (${bad.category}). Uprav prosím název, popis nebo štítky.`, category: bad.category }, 400);
  }

  // ── limit čekajících nabídek ──
  const { count } = await admin.from("market_listings").select("id", { count: "exact", head: true })
    .eq("seller_id", user.id).eq("status", "pending");
  if ((count ?? 0) >= MAX_PENDING) return json({ error: `Máš ${MAX_PENDING} nabídek čekajících na schválení – počkej, než je moderátoři projdou.` }, 429);

  // ── placená nabídka = ověřený prodejce ──
  if (price > 0) {
    const { data: seller } = await admin.from("market_sellers").select("age_verified, charges_enabled").eq("user_id", user.id).maybeSingle();
    if (!seller?.age_verified || !seller?.charges_enabled) {
      return json({ error: "Placené modely může prodávat jen ověřený prodejce 18+. Dokonči ověření a nastavení výplat na stránce /prodej (zdarma sdílet můžeš hned)." }, 403);
    }
  }

  // ── soubory existují ──
  const realSize = await objectSize(admin, "market-files", filePath);
  if (realSize === null) return json({ error: "Soubor modelu se v úložišti nenašel – nahraj ho prosím znovu." }, 400);
  for (const p of previewPaths) {
    if ((await objectSize(admin, "market-previews", p)) === null) return json({ error: "Některý náhled se v úložišti nenašel – nahraj ho prosím znovu." }, 400);
  }
  const fileSize = realSize > 0 ? realSize : Number.isFinite(Number(body.file_size)) ? Math.max(0, Math.round(Number(body.file_size))) : null;

  // ── kontrola náhledů dělá moderátor (bez AI) ──
  const autoFlags = new Set<string>();
  const notes: string[] = [];
  if (!previewPaths.length) autoFlags.add("no-preview");

  const { data: created, error } = await admin.from("market_listings").insert({
    seller_id: user.id,
    title,
    description,
    category,
    tags,
    file_path: filePath,
    file_name: fileName,
    file_size: fileSize,
    preview_paths: previewPaths,
    price_czk: price,
    platform_share_pct: share,
    status: "pending",
    auto_flags: [...autoFlags],
    moderation_note: notes.length ? [...new Set(notes)].join(" ").slice(0, 1000) : null,
    engine_version: engineVersion,
  }).select("id, status").single();
  if (error || !created) {
    console.error("market-submit insert", error?.message);
    return json({ error: "Nabídku se nepodařilo uložit." }, 500);
  }
  return json({ id: created.id, status: created.status });
});

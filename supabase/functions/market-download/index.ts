// Tržiště modelů: stažení souboru modelu.
//
// POST { listing_id } → { url, file_name }  (podepsaný odkaz na 1 hodinu ze soukromého bucketu market-files)
//
// Smí: prodejce, admin/editor (kontrola před schválením), nebo kdokoli přihlášený u schváleného modelu,
// který je zdarma nebo ho má zaplacený (market_purchases.status = 'paid').
import { adminClient, corsHeaders, getUser, isStaff, json, readBody } from "../_shared/market.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const user = await getUser(req);
  if (!user) return json({ error: "Pro stažení se přihlas." }, 401);
  const body = await readBody(req);
  const listingId = typeof body?.listing_id === "string" ? body.listing_id : "";
  if (!/^[0-9a-f-]{36}$/i.test(listingId)) return json({ error: "Neplatný požadavek." }, 400);

  const admin = adminClient();
  const { data: listing } = await admin.from("market_listings")
    .select("id, seller_id, status, price_czk, file_path, file_name").eq("id", listingId).maybeSingle();
  if (!listing) return json({ error: "Model nenalezen." }, 404);

  const isSeller = listing.seller_id === user.id;
  const staff = isSeller ? false : await isStaff(admin, user.id);
  let allowed = isSeller || staff;
  if (!allowed && listing.status === "approved") {
    if (listing.price_czk === 0) {
      allowed = true;
    } else {
      const { data: paid } = await admin.from("market_purchases").select("id")
        .eq("listing_id", listing.id).eq("buyer_id", user.id).eq("status", "paid").limit(1).maybeSingle();
      allowed = !!paid;
    }
  }
  if (!allowed) {
    return json({ error: listing.status === "approved" ? "Model si nejdřív kup." : "Model není v nabídce." }, 403);
  }

  const fileName = listing.file_name || listing.file_path.split("/").pop() || "model";
  const { data: signed, error } = await admin.storage.from("market-files")
    .createSignedUrl(listing.file_path, 60 * 60, { download: fileName });
  if (error || !signed?.signedUrl) {
    console.error("market-download", error?.message);
    return json({ error: "Soubor se nepodařilo připravit ke stažení." }, 500);
  }

  // počítáme jen stažení kupujících (ne prodejce ani moderátora při kontrole)
  if (!isSeller && !(staff && listing.status !== "approved")) {
    await admin.rpc("market_increment_downloads", { _listing_id: listing.id });
  }
  return json({ url: signed.signedUrl, file_name: fileName });
});

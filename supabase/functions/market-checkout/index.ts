// Tržiště modelů: nákup modelu.
//
// POST { listing_id } → { url }        (placený model – platební stránka Stripe Checkout)
//                     → { free: true } (model zdarma – rovnou zapsaný jako získaný)
//
// Platba je "destination charge": peníze jdou na Stripe Connect účet prodejce, platforma si bere
// dobrovolný podíl, který si prodejce nastavil (application_fee_amount = cena × podíl %).
// Cenu nikdy nebereme od klienta – jen z market_listings. Zaplacení vyřídí stripe-webhook.
//
// Tajné klíče: STRIPE_SECRET_KEY (Lovable Cloud → Secrets).
import { adminClient, corsHeaders, getUser, json, PRICE_MIN_CZK, readBody, siteBase, stripe } from "../_shared/market.ts";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const user = await getUser(req);
  if (!user) return json({ error: "Přihlas se." }, 401);
  const body = await readBody(req);
  const listingId = typeof body?.listing_id === "string" ? body.listing_id : "";
  if (!/^[0-9a-f-]{36}$/i.test(listingId)) return json({ error: "Neplatný požadavek." }, 400);

  const admin = adminClient();
  const { data: listing } = await admin.from("market_listings")
    .select("id, seller_id, title, price_czk, platform_share_pct, status").eq("id", listingId).maybeSingle();
  if (!listing || listing.status !== "approved") return json({ error: "Model není v nabídce." }, 404);
  if (listing.seller_id === user.id) return json({ error: "Vlastní model si koupit nemůžeš – stáhneš ho rovnou." }, 400);

  const { data: owned } = await admin.from("market_purchases").select("id")
    .eq("listing_id", listing.id).eq("buyer_id", user.id).eq("status", "paid").limit(1).maybeSingle();

  // ── zdarma ──
  if (listing.price_czk === 0) {
    if (!owned) {
      const { error } = await admin.from("market_purchases").insert({
        listing_id: listing.id, buyer_id: user.id, amount_czk: 0, platform_fee_czk: 0, status: "paid", paid_at: new Date().toISOString(),
      });
      if (error && error.code !== "23505") return json({ error: "Model se nepodařilo přidat do knihovny." }, 500);
    }
    return json({ free: true });
  }

  if (owned) return json({ error: "Tenhle model už máš koupený – můžeš ho rovnou stáhnout." }, 409);
  if (!Deno.env.get("STRIPE_SECRET_KEY")) return json({ error: "Platba kartou zatím není nastavená." }, 503);

  const { data: seller } = await admin.from("market_sellers")
    .select("stripe_account_id, charges_enabled, age_verified").eq("user_id", listing.seller_id).maybeSingle();
  if (!seller?.stripe_account_id || !seller.charges_enabled || !seller.age_verified) {
    return json({ error: "Prodejce teď nemůže přijímat platby. Zkus to prosím později." }, 409);
  }

  const amount = listing.price_czk;
  if (amount < PRICE_MIN_CZK) return json({ error: "Neplatná cena modelu." }, 400);
  const amountHal = amount * 100;
  // Destination charge: poplatky Stripe platí platforma -> k dobrovolnému podílu se přičte odhad
  // poplatku brány (3 % + 8 Kč), který tak nese prodejce. Bez toho by prodej s 0 % platformu stál peníze.
  const shareHal = Math.round((amountHal * listing.platform_share_pct) / 100);
  const gatewayHal = Math.round(amountHal * 0.03) + 800;
  const feeHal = Math.min(amountHal, shareHal + gatewayHal);

  const { data: purchase, error } = await admin.from("market_purchases").insert({
    listing_id: listing.id,
    buyer_id: user.id,
    amount_czk: amount,
    platform_fee_czk: Math.round(feeHal / 100),
    status: "pending",
  }).select("id").single();
  if (error || !purchase) return json({ error: "Objednávku se nepodařilo založit." }, 500);

  const base = siteBase(req);
  const title = `3D model: ${listing.title}`.slice(0, 250);
  const form = new URLSearchParams();
  form.set("mode", "payment");
  form.set("locale", "cs");
  form.set("client_reference_id", purchase.id);
  form.set("success_url", `${base}/modely/${listing.id}?platba=ok`);
  form.set("cancel_url", `${base}/modely/${listing.id}?platba=zrusena`);
  if (user.email) form.set("customer_email", user.email);
  form.set("line_items[0][quantity]", "1");
  form.set("line_items[0][price_data][currency]", "czk");
  form.set("line_items[0][price_data][unit_amount]", String(amountHal));
  form.set("line_items[0][price_data][product_data][name]", title);
  form.set("metadata[market_purchase_id]", purchase.id);
  form.set("metadata[market_listing_id]", listing.id);
  form.set("payment_intent_data[metadata][market_purchase_id]", purchase.id);
  form.set("payment_intent_data[description]", title);
  if (feeHal > 0) form.set("payment_intent_data[application_fee_amount]", String(feeHal));
  form.set("payment_intent_data[transfer_data][destination]", seller.stripe_account_id);
  // nezaplacená platební stránka vyprší za 1 hodinu (webhook nákup zruší)
  form.set("expires_at", String(Math.floor(Date.now() / 1000) + 60 * 60));

  const res = await stripe("checkout/sessions", { form, idempotencyKey: `market-checkout-${purchase.id}` });
  if (!res.ok || !res.data?.url) {
    console.error("market-checkout", res.status, res.data?.error?.message);
    await admin.from("market_purchases").update({ status: "cancelled" }).eq("id", purchase.id);
    return json({ error: "Platební bránu se nepodařilo otevřít. Zkus to prosím znovu." }, 502);
  }
  await admin.from("market_purchases").update({ stripe_session_id: res.data.id }).eq("id", purchase.id);
  return json({ url: res.data.url });
});

// Tržiště modelů: stav prodejce a ověření 18+ přes Stripe Connect Express.
//
// POST { action: "status" }                         → { has_account, charges_enabled, payouts_enabled, details_submitted, age_verified, declared_dob }
// POST { action: "onboard", dob: "YYYY-MM-DD", country?: "CZ" } → { url }  (odkaz na onboarding Stripe)
// POST { action: "dashboard" }                      → { url }  (Stripe Express přehled výplat)
//
// Stripe při onboardingu ověří totožnost a datum narození prodejce. My navíc vyžadujeme
// deklarované datum narození (věk ≥ 18). Prodávat za peníze smí jen age_verified + charges_enabled.
//
// Tajné klíče: STRIPE_SECRET_KEY (Lovable Cloud → Secrets).
import { adminClient, ageFromIso, corsHeaders, getUser, json, readBody, siteBase, stripe, syncSeller } from "../_shared/market.ts";

type SellerRow = {
  user_id: string;
  stripe_account_id: string | null;
  declared_dob: string | null;
  charges_enabled: boolean;
  payouts_enabled: boolean;
  details_submitted: boolean;
  age_verified: boolean;
};

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const user = await getUser(req);
  if (!user) return json({ error: "Přihlas se." }, 401);
  const body = await readBody(req);
  if (!body) return json({ error: "Neplatný požadavek." }, 400);

  const admin = adminClient();
  const { data: existing } = await admin.from("market_sellers")
    .select("user_id, stripe_account_id, declared_dob, charges_enabled, payouts_enabled, details_submitted, age_verified")
    .eq("user_id", user.id).maybeSingle();
  let seller = existing as SellerRow | null;
  const stripeReady = !!Deno.env.get("STRIPE_SECRET_KEY");

  const statusOf = (s: SellerRow | null) => ({
    has_account: !!s?.stripe_account_id,
    charges_enabled: !!s?.charges_enabled,
    payouts_enabled: !!s?.payouts_enabled,
    details_submitted: !!s?.details_submitted,
    age_verified: !!s?.age_verified,
    declared_dob: s?.declared_dob ?? null,
  });

  const action = String(body.action ?? "status");

  if (action === "status") {
    if (seller?.stripe_account_id && stripeReady) {
      const acc = await stripe(`accounts/${encodeURIComponent(seller.stripe_account_id)}`);
      if (acc.ok) {
        const flags = await syncSeller(admin, user.id, acc.data, seller.declared_dob);
        seller = { ...seller, ...flags };
      } else {
        console.error("market-seller status", acc.status, acc.data?.error?.message);
      }
    }
    return json(statusOf(seller));
  }

  if (!stripeReady) return json({ error: "Výplaty přes Stripe zatím nejsou nastavené. Zkus to prosím později." }, 503);

  if (action === "onboard") {
    const dob = typeof body.dob === "string" ? body.dob.trim() : "";
    const age = ageFromIso(dob);
    if (age === null || age > 120) return json({ error: "Zadej platné datum narození ve tvaru RRRR-MM-DD." }, 400);
    if (age < 18) return json({ error: "Prodávat modely za peníze mohou jen lidé starší 18 let. Zdarma je ale sdílet můžeš." }, 403);
    const country = typeof body.country === "string" && /^[A-Za-z]{2}$/.test(body.country) ? body.country.toUpperCase() : "CZ";

    // deklarované datum narození – po úspěšném ověření už ho měnit nejde
    const declaredDob = seller?.age_verified && seller.declared_dob ? seller.declared_dob : dob;
    if (!seller) {
      const { data, error } = await admin.from("market_sellers").insert({ user_id: user.id, declared_dob: declaredDob })
        .select("user_id, stripe_account_id, declared_dob, charges_enabled, payouts_enabled, details_submitted, age_verified").single();
      if (error || !data) return json({ error: "Profil prodejce se nepodařilo založit." }, 500);
      seller = data as SellerRow;
    } else if (seller.declared_dob !== declaredDob) {
      await admin.from("market_sellers").update({ declared_dob: declaredDob }).eq("user_id", user.id);
      seller.declared_dob = declaredDob;
    }

    let accountId = seller.stripe_account_id;
    if (!accountId) {
      const form = new URLSearchParams();
      form.set("type", "express");
      form.set("country", country);
      if (user.email) form.set("email", user.email);
      form.set("capabilities[card_payments][requested]", "true");
      form.set("capabilities[transfers][requested]", "true");
      form.set("business_type", "individual");
      form.set("metadata[user_id]", user.id);
      form.set("business_profile[product_description]", "Prodej digitálních 3D modelů na StudioVoxario");
      const acc = await stripe("accounts", { form, idempotencyKey: `market-account-${user.id}-${country}` });
      if (!acc.ok || !acc.data?.id) {
        console.error("market-seller account", acc.status, acc.data?.error?.message);
        return json({ error: "Účet pro výplaty se nepodařilo založit. Zkus to prosím znovu." }, 502);
      }
      accountId = String(acc.data.id);
      await admin.from("market_sellers").update({ stripe_account_id: accountId }).eq("user_id", user.id);
    }

    const base = siteBase(req);
    const link = new URLSearchParams();
    link.set("account", accountId);
    link.set("type", "account_onboarding");
    link.set("refresh_url", `${base}/prodej?stripe=obnovit`);
    link.set("return_url", `${base}/prodej?stripe=hotovo`);
    const res = await stripe("account_links", { form: link });
    if (!res.ok || !res.data?.url) {
      console.error("market-seller link", res.status, res.data?.error?.message);
      return json({ error: "Ověření přes Stripe se nepodařilo otevřít. Zkus to prosím znovu." }, 502);
    }
    return json({ url: res.data.url });
  }

  if (action === "dashboard") {
    if (!seller?.stripe_account_id) return json({ error: "Nejdřív dokonči ověření a nastavení výplat." }, 409);
    const res = await stripe(`accounts/${encodeURIComponent(seller.stripe_account_id)}/login_links`, { form: new URLSearchParams() });
    if (!res.ok || !res.data?.url) {
      console.error("market-seller dashboard", res.status, res.data?.error?.message);
      return json({ error: "Přehled výplat se nepodařilo otevřít – nejdřív dokonči ověření u Stripe." }, 502);
    }
    return json({ url: res.data.url });
  }

  return json({ error: "Neznámá akce." }, 400);
});

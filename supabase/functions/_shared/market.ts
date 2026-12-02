// Společné pomůcky tržiště 3D modelů (/modely): CORS, přihlášený uživatel, Stripe REST,
// filtr nevhodných slov, výpočet věku a synchronizace stavu prodejce ze Stripe Connect.
//
// Tajné klíče (Lovable Cloud → Secrets, nikdy ne do kódu):
//   STRIPE_SECRET_KEY – sk_live_… / sk_test_… (stejný jako pro obchod; platforma musí mít zapnutý Stripe Connect)
import { createClient, type SupabaseClient, type User } from "https://esm.sh/@supabase/supabase-js@2.45.0";

export const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

export const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });

export const CATEGORIES = ["game_asset", "blockbench", "print_model", "animation"] as const;
export type Category = (typeof CATEGORIES)[number];

export const PRICE_MIN_CZK = 15; // nejmenší platba kartou, kterou Stripe v CZK přijme
export const PRICE_MAX_CZK = 50000;

// kam se uživatel po Stripe vrátí (jen naše domény) – stejné jako stripe-checkout
const ALLOWED_ORIGINS = [/^https:\/\/(www\.)?studiovoxario\.com$/, /^https:\/\/(www\.)?voxar\.app$/, /^https:\/\/[a-z0-9-]+\.lovable\.app$/, /^https:\/\/[a-z0-9-]+\.lovableproject\.com$/, /^http:\/\/localhost:\d+$/];

export function siteBase(req: Request) {
  const origin = req.headers.get("Origin") ?? "";
  return ALLOWED_ORIGINS.some((r) => r.test(origin)) ? origin : "https://studiovoxario.com";
}

export function adminClient(): SupabaseClient {
  return createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!, { auth: { persistSession: false } });
}

/** Přihlášený uživatel z hlavičky Authorization (nebo null). */
export async function getUser(req: Request): Promise<User | null> {
  const authHeader = req.headers.get("Authorization");
  if (!authHeader) return null;
  const userClient = createClient(Deno.env.get("SUPABASE_URL")!, Deno.env.get("SUPABASE_ANON_KEY")!, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false },
  });
  const { data } = await userClient.auth.getUser();
  return data.user ?? null;
}

/** Je uživatel admin nebo editor? */
export async function isStaff(admin: SupabaseClient, userId: string) {
  const [a, e] = await Promise.all([
    admin.rpc("has_role", { _user_id: userId, _role: "admin" }),
    admin.rpc("has_role", { _user_id: userId, _role: "editor" }),
  ]);
  return a.data === true || e.data === true;
}

export async function readBody(req: Request): Promise<Record<string, unknown> | null> {
  try {
    const b = await req.json();
    return b && typeof b === "object" && !Array.isArray(b) ? (b as Record<string, unknown>) : null;
  } catch {
    return null;
  }
}

// ── Stripe (REST, form-encoded – bez SDK) ───────────────────────────────────────────────────
/** Objekt z API Stripe (volně typovaný). */
// eslint-disable-next-line @typescript-eslint/no-explicit-any
export type StripeObj = Record<string, any>;

export async function stripe(
  path: string,
  opts: { method?: "GET" | "POST"; form?: URLSearchParams; idempotencyKey?: string } = {},
): Promise<{ ok: boolean; status: number; data: StripeObj }> {
  const key = Deno.env.get("STRIPE_SECRET_KEY");
  if (!key) return { ok: false, status: 503, data: { error: { message: "STRIPE_SECRET_KEY chybí" } } };
  const headers: Record<string, string> = { Authorization: `Bearer ${key}` };
  if (opts.form) headers["Content-Type"] = "application/x-www-form-urlencoded";
  if (opts.idempotencyKey) headers["Idempotency-Key"] = opts.idempotencyKey;
  const res = await fetch(`https://api.stripe.com/v1/${path}`, {
    method: opts.method ?? (opts.form ? "POST" : "GET"),
    headers,
    body: opts.form,
  });
  let data: StripeObj = {};
  try {
    data = await res.json();
  } catch {
    /* prázdná odpověď */
  }
  return { ok: res.ok, status: res.status, data };
}

// ── Věk ──────────────────────────────────────────────────────────────────────────────────────
/** Věk v celých letech k dnešku (UTC). null = neplatné datum. */
export function ageFrom(year: number, month: number, day: number, now = new Date()): number | null {
  if (!Number.isInteger(year) || !Number.isInteger(month) || !Number.isInteger(day)) return null;
  const d = new Date(Date.UTC(year, month - 1, day));
  if (d.getUTCFullYear() !== year || d.getUTCMonth() !== month - 1 || d.getUTCDate() !== day) return null;
  if (d.getTime() > now.getTime()) return null;
  let age = now.getUTCFullYear() - year;
  const m = now.getUTCMonth() + 1;
  if (m < month || (m === month && now.getUTCDate() < day)) age--;
  return age;
}

/** Věk z textu YYYY-MM-DD. */
export function ageFromIso(dob: string | null | undefined): number | null {
  const m = typeof dob === "string" ? /^(\d{4})-(\d{2})-(\d{2})$/.exec(dob) : null;
  if (!m) return null;
  return ageFrom(Number(m[1]), Number(m[2]), Number(m[3]));
}

export type SellerFlags = {
  charges_enabled: boolean;
  payouts_enabled: boolean;
  details_submitted: boolean;
  age_verified: boolean;
};

/**
 * Z účtu Stripe (objekt "account") a deklarovaného data narození spočítá příznaky prodejce.
 * age_verified = deklarovaný věk ≥ 18 A Stripe má details_submitted + charges_enabled
 * A (pokud Stripe vrátí individual.dob) i věk podle Stripe ≥ 18.
 */
export function sellerFlags(account: StripeObj, declaredDob: string | null): SellerFlags {
  const charges = account?.charges_enabled === true;
  const payouts = account?.payouts_enabled === true;
  const details = account?.details_submitted === true;
  const declaredAge = ageFromIso(declaredDob);
  const dob = account?.individual?.dob;
  let stripeAdult = true;
  if (dob && dob.year && dob.month && dob.day) {
    const a = ageFrom(Number(dob.year), Number(dob.month), Number(dob.day));
    stripeAdult = a !== null && a >= 18;
  }
  return {
    charges_enabled: charges,
    payouts_enabled: payouts,
    details_submitted: details,
    age_verified: declaredAge !== null && declaredAge >= 18 && details && charges && stripeAdult,
  };
}

// ── Filtr nevhodných slov (CZ + EN) ─────────────────────────────────────────────────────────
// Rozšířený seznam z funkce moderate. Porovnává se celé slovo bez ohledu na velikost písmen
// a diakritiku (kurva = kůrva, cikán = cikan) a s běžnými záměnami znaků (k0k0t, sh1t, @ss…).
const BLOCKED: Record<string, string[]> = {
  "vulgarita": [
    "kurva", "kurvy", "kurvo", "kurvou", "zkurvenej", "zkurveny", "zkurvena", "zkurvene", "pica", "pico", "pici",
    "picus", "mrdka", "mrdky", "mrdat", "mrdam", "mrda", "vymrdanej", "zmrd", "zmrde", "zmrdi", "kokot", "kokote",
    "kokoti", "kokotina", "curak", "curaku", "curaci", "hovno", "hovna", "sracka", "sracky", "jebat", "jebe",
    "fuck", "fucking", "fucker", "fucked", "motherfucker", "shit", "bullshit", "bitch", "cunt", "asshole", "wanker",
  ],
  "urážka skupiny lidí": [
    "buzerant", "buzeranti", "buzna", "cikan", "cikani", "cigan", "negr", "negri", "zidak",
    "nigger", "niggers", "nigga", "faggot", "fag", "retard", "retarded", "kike", "spic", "tranny",
  ],
  "sexuální obsah": [
    "porn", "porno", "pornografie", "xxx", "sex chat", "naha", "nahota", "nude", "nudes", "nsfw", "hentai",
    "onlyfans", "erotika",
  ],
};

const strip = (s: string) => s.normalize("NFD").replace(/\p{M}/gu, "").toLowerCase();
const LEET: Record<string, string> = { "0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t", "@": "a", "$": "s", "!": "i" };
const unleet = (s: string) => s.replace(/[013457@$!]/g, (c) => LEET[c] ?? c);
const escapeRe = (s: string) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

const PATTERNS = Object.entries(BLOCKED).flatMap(([category, words]) =>
  words.map((w) => ({
    category,
    word: w,
    // celé slovo: před a za ním nesmí být písmeno ani číslice (Unicode)
    re: new RegExp(`(?<![\\p{L}\\p{N}])${escapeRe(strip(w)).replace(/ /g, "\\s+")}(?![\\p{L}\\p{N}])`, "iu"),
  })),
);

/** Vrátí první nalezenou kategorii nevhodného obsahu (nebo null). */
export function profanityCheck(...texts: string[]): { category: string; word: string } | null {
  for (const raw of texts) {
    if (!raw) continue;
    const plain = strip(raw);
    const variants = [plain, unleet(plain)];
    for (const v of variants) {
      for (const p of PATTERNS) if (p.re.test(v)) return { category: p.category, word: p.word };
    }
  }
  return null;
}

/** Synchronizuje příznaky prodejce podle účtu Stripe. Vrací nové příznaky. */
export async function syncSeller(
  admin: SupabaseClient,
  userId: string,
  account: StripeObj,
  declaredDob: string | null,
): Promise<SellerFlags> {
  const flags = sellerFlags(account, declaredDob);
  await admin.from("market_sellers").update(flags).eq("user_id", userId);
  return flags;
}

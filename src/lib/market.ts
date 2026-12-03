// Tržiště 3D modelů (/modely) – typy, popisky a pomůcky pro volání edge funkcí.
// Tabulky market_* zatím nejsou ve vygenerovaných typech Supabase, proto volné typování přes marketDb().
import { useEffect, useState } from "react";
import { supabase } from "@/integrations/supabase/client";
import { Box, Clapperboard, Gamepad2, Printer, type LucideIcon } from "lucide-react";

export type MarketCategory = "game_asset" | "blockbench" | "print_model" | "animation";
export type ListingStatus = "pending" | "approved" | "rejected" | "removed";

export type MarketListing = {
  id: string;
  seller_id: string;
  title: string;
  description: string;
  category: MarketCategory;
  tags: string[];
  file_path: string;
  file_name: string | null;
  file_size: number | null;
  preview_paths: string[];
  price_czk: number;
  platform_share_pct: number;
  status: ListingStatus;
  moderation_note: string | null;
  auto_flags: string[];
  engine_version: string | null;
  downloads: number;
  sales: number;
  created_at: string;
  updated_at: string;
  approved_at: string | null;
};

export type SellerProfile = { user_id: string; display_name: string | null; avatar_url: string | null; username?: string | null };

export type SellerStatus = {
  has_account: boolean;
  charges_enabled: boolean;
  payouts_enabled: boolean;
  details_submitted: boolean;
  age_verified: boolean;
  declared_dob: string | null;
};

export const CATEGORIES: { value: MarketCategory; label: string; short: string; desc: string; icon: LucideIcon; formats: string }[] = [
  { value: "game_asset", label: "Hra – herní asset", short: "Hra", desc: "Postavy, prostředí a předměty do her", icon: Gamepad2, formats: "GLB, GLTF, FBX, OBJ, ZIP" },
  { value: "blockbench", label: "Model a textury", short: "Model a textury", desc: "Blockbench modely (.bbmodel) s texturami", icon: Box, formats: "BBMODEL, ZIP" },
  { value: "print_model", label: "3D modelování / 3D tisk", short: "3D tisk", desc: "Modely připravené k tisku", icon: Printer, formats: "STL, 3MF, OBJ, ZIP" },
  { value: "animation", label: "Animace", short: "Animace", desc: "Animované modely a klipy", icon: Clapperboard, formats: "GLB, FBX, ZIP" },
];

export const categoryOf = (c: string) => CATEGORIES.find((x) => x.value === c) ?? CATEGORIES[0];

export const STATUS_LABEL: Record<ListingStatus, string> = {
  pending: "Čeká na schválení",
  approved: "Schváleno",
  rejected: "Zamítnuto",
  removed: "Odstraněno",
};

export const FLAG_LABEL: Record<string, string> = {
  "ai:nsfw": "AI: nevhodný (sexuální) obsah",
  "ai:gore": "AI: krvavý obsah",
  "ai:hate": "AI: nenávistné symboly",
  "ai:scam": "AI: podvod / reklama",
  "ai:error": "AI kontrola selhala",
  "ai:unchecked": "AI kontrola neproběhla",
  "no-preview": "Bez náhledu",
};

export const PRICE_MIN = 15;
export const PRICE_MAX = 50000;
export const MAX_FILE_MB = 100;
export const MAX_PREVIEW_MB = 5;

/** Volně typovaný přístup k tabulkám tržiště (nejsou ve vygenerovaných typech). */
// eslint-disable-next-line @typescript-eslint/no-explicit-any
export const marketDb = () => supabase as any;

/** Veřejná adresa náhledu – funguje, jen když je bucket market-previews veřejný. */
export const previewUrl = (path: string) => supabase.storage.from("market-previews").getPublicUrl(path).data.publicUrl;

// Náhledy se načítají přes podepsané adresy (fungují i když bucket market-previews není veřejný).
// Požadavky z jedné vykreslené stránky se slučují do jednoho volání createSignedUrls a výsledky se pamatují.
const SIGN_TTL = 60 * 60 * 6;
const signed = new Map<string, { url: string; until: number }>();
let queue: { path: string; done: (url: string) => void }[] = [];
let flushScheduled = false;

async function flushSignQueue() {
  flushScheduled = false;
  const batch = queue;
  queue = [];
  const paths = [...new Set(batch.map((b) => b.path))];
  const urls = new Map<string, string>();
  try {
    const { data } = await supabase.storage.from("market-previews").createSignedUrls(paths, SIGN_TTL);
    (data ?? []).forEach((d) => {
      if (d.path && d.signedUrl && !d.error) urls.set(d.path, d.signedUrl);
    });
  } catch {
    // síť / úložiště nedostupné – použije se veřejná adresa
  }
  const until = Date.now() + (SIGN_TTL - 300) * 1000;
  for (const b of batch) {
    const url = urls.get(b.path) ?? previewUrl(b.path);
    if (urls.has(b.path)) signed.set(b.path, { url, until });
    b.done(url);
  }
}

function signPreview(path: string): Promise<string> {
  const hit = signed.get(path);
  if (hit && hit.until > Date.now()) return Promise.resolve(hit.url);
  return new Promise((done) => {
    queue.push({ path, done });
    if (!flushScheduled) {
      flushScheduled = true;
      setTimeout(flushSignQueue, 0);
    }
  });
}

/** Adresy náhledů pro zadané cesty (dokud se nenačtou, chybí v mapě). */
export function usePreviewUrls(paths: readonly (string | undefined | null)[]): Record<string, string> {
  const key = paths.filter(Boolean).join("|");
  const [urls, setUrls] = useState<Record<string, string>>(() => {
    const now = Date.now();
    const init: Record<string, string> = {};
    for (const p of paths) {
      const hit = p ? signed.get(p) : undefined;
      if (p && hit && hit.until > now) init[p] = hit.url;
    }
    return init;
  });
  useEffect(() => {
    let alive = true;
    const list = key ? key.split("|") : [];
    Promise.all(list.map(async (p) => [p, await signPreview(p)] as const)).then((pairs) => {
      if (alive) setUrls(Object.fromEntries(pairs));
    });
    return () => {
      alive = false;
    };
  }, [key]);
  return urls;
}

export const formatPrice = (czk: number) => (czk === 0 ? "Zdarma" : `${czk.toLocaleString("cs-CZ")} Kč`);

export function formatSize(bytes: number | null | undefined) {
  if (!bytes) return "–";
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(0)} kB`;
  return `${(bytes / 1024 / 1024).toLocaleString("cs-CZ", { maximumFractionDigits: 1 })} MB`;
}

/** Poplatek platební brány, který nese prodejce (stejně jako v market-checkout: 3 % + 8 Kč). */
export function gatewayFee(price: number) {
  return Math.round(price * 3 + 800) / 100;
}

/** Rozdělení ceny: dobrovolný podíl platformy, poplatek brány a čistá částka pro autora. */
export function priceSplit(price: number, sharePct: number) {
  const platform = Math.round(price * 100 * sharePct / 100) / 100;
  const gateway = Math.min(price - platform, gatewayFee(price));
  const author = Math.max(0, Math.round((price - platform - gateway) * 100) / 100);
  return { platform, gateway, author };
}

export const fmtCzk = (v: number) => `${v.toLocaleString("cs-CZ", { maximumFractionDigits: 2 })} Kč`;

/** Zavolá edge funkci tržiště a vrátí data nebo českou chybovou hlášku. */
export async function invokeMarket<T>(fn: string, body: Record<string, unknown>): Promise<{ data: T | null; error: string | null }> {
  const { data, error } = await supabase.functions.invoke(fn, { body });
  if (!error) {
    const msg = (data as { error?: string } | null)?.error;
    return msg ? { data: null, error: msg } : { data: data as T, error: null };
  }
  let msg = (data as { error?: string } | null)?.error;
  try {
    const ctx = (error as { context?: Response } | null)?.context;
    if (!msg && ctx) msg = (await ctx.json())?.error;
  } catch {
    /* ignore */
  }
  return { data: null, error: msg || "Něco se nepovedlo. Zkus to prosím znovu." };
}

/** Načte zobrazovaná jména prodejců z profiles. */
export async function loadSellers(ids: string[]): Promise<Record<string, SellerProfile>> {
  const unique = [...new Set(ids)].filter(Boolean);
  if (!unique.length) return {};
  const { data } = await supabase.from("profiles").select("user_id, display_name, avatar_url, username").in("user_id", unique);
  const map: Record<string, SellerProfile> = {};
  for (const p of (data ?? []) as SellerProfile[]) map[p.user_id] = p;
  return map;
}

export const sellerName = (p: SellerProfile | undefined) => p?.display_name || p?.username || "Tvůrce";

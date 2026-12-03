import { useCallback, useEffect, useState } from "react";
import { Link, useSearchParams } from "react-router-dom";
import { toast } from "sonner";
import { Navbar } from "@/components/Navbar";
import { SEO } from "@/components/SEO";
import { PageHero } from "@/components/PageHero";
import { Card } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { ListingUploadForm } from "@/components/market/ListingUploadForm";
import { useAuth } from "@/contexts/AuthContext";
import {
  categoryOf, formatPrice, invokeMarket, marketDb, STATUS_LABEL, usePreviewUrls, type MarketListing, type SellerStatus,
} from "@/lib/market";
import { BadgeCheck, Box, Circle, CircleCheck, Download, ExternalLink, Loader2, ShieldCheck, ShoppingCart, Store, Wallet } from "lucide-react";

const STATUS_CLASS: Record<string, string> = {
  pending: "bg-amber-500/15 text-amber-300 border-amber-500/40",
  approved: "bg-emerald-500/15 text-emerald-300 border-emerald-500/40",
  rejected: "bg-destructive/15 text-destructive border-destructive/40",
  removed: "bg-muted text-muted-foreground border-border",
};

function Step({ done, label, hint }: { done: boolean; label: string; hint?: string }) {
  return (
    <li className="flex gap-2.5">
      {done ? <CircleCheck className="h-5 w-5 text-emerald-400 shrink-0" /> : <Circle className="h-5 w-5 text-muted-foreground shrink-0" />}
      <span>
        <span className={done ? "text-foreground" : "text-muted-foreground"}>{label}</span>
        {hint && !done && <span className="block text-xs text-muted-foreground">{hint}</span>}
      </span>
    </li>
  );
}

const SellerCenter = () => {
  const { user } = useAuth();
  const [params, setParams] = useSearchParams();
  const [status, setStatus] = useState<SellerStatus | null>(null);
  const [statusError, setStatusError] = useState<string | null>(null);
  const [listings, setListings] = useState<MarketListing[]>([]);
  const previewUrls = usePreviewUrls(listings.map((l) => l.preview_paths[0]));
  const [loading, setLoading] = useState(true);
  const [dob, setDob] = useState("");
  const [busy, setBusy] = useState<"onboard" | "dashboard" | null>(null);

  const loadStatus = useCallback(async () => {
    const { data, error } = await invokeMarket<SellerStatus>("market-seller", { action: "status" });
    if (error) setStatusError(error);
    else {
      setStatusError(null);
      setStatus(data);
      if (data?.declared_dob) setDob(data.declared_dob);
    }
  }, []);

  const loadListings = useCallback(async () => {
    if (!user) return;
    const { data } = await marketDb().from("market_listings").select("*").eq("seller_id", user.id).order("created_at", { ascending: false });
    setListings((data ?? []) as MarketListing[]);
    setLoading(false);
  }, [user]);

  useEffect(() => {
    void loadStatus();
    void loadListings();
  }, [loadStatus, loadListings]);

  // návrat z onboardingu Stripe
  useEffect(() => {
    const s = params.get("stripe");
    if (!s) return;
    if (s === "hotovo") toast.success("Díky! Kontroluji stav ověření u Stripe…");
    else if (s === "obnovit") toast("Odkaz na ověření vypršel – klikni prosím znovu na tlačítko ověření.");
    void loadStatus();
    const next = new URLSearchParams(params);
    next.delete("stripe");
    setParams(next, { replace: true });
  }, [params, setParams, loadStatus]);

  const onboard = async () => {
    if (!/^\d{4}-\d{2}-\d{2}$/.test(dob)) {
      toast.error("Vyplň datum narození.");
      return;
    }
    setBusy("onboard");
    const { data, error } = await invokeMarket<{ url: string }>("market-seller", { action: "onboard", dob, country: "CZ" });
    if (error || !data?.url) {
      setBusy(null);
      toast.error(error ?? "Ověření se nepodařilo spustit.");
      return;
    }
    window.location.href = data.url;
  };

  const dashboard = async () => {
    setBusy("dashboard");
    const { data, error } = await invokeMarket<{ url: string }>("market-seller", { action: "dashboard" });
    setBusy(null);
    if (error || !data?.url) {
      toast.error(error ?? "Přehled výplat se nepodařilo otevřít.");
      return;
    }
    window.open(data.url, "_blank", "noopener");
  };

  const canSell = !!status?.age_verified && !!status?.charges_enabled;
  const totalSales = listings.reduce((s, l) => s + l.sales, 0);
  const totalDownloads = listings.reduce((s, l) => s + l.downloads, 0);

  return (
    <div className="min-h-screen relative">
      <SEO title="Prodej modelů — StudioVoxario" description="Prodávej nebo zdarma sdílej 3D modely z Voxario Studio Engine." noindex />
      <div className="fixed inset-0 -z-10 gradient-hero" />
      <Navbar />
      <main className="container py-8 md:py-10 animate-fade-in space-y-6">
        <PageHero
          eyebrow="Tržiště modelů"
          title="Prodej modelů"
          description="Sdílej své modely z Voxario Studio Engine zdarma, nebo je prodávej. Cenu i podíl pro platformu si určuješ sám."
          icon={Store}
          actions={
            <Button variant="outline" asChild>
              <Link to="/modely">Procházet modely</Link>
            </Button>
          }
        />

        <div className="grid lg:grid-cols-[1.2fr_1fr] gap-6">
          <Card className="glass border-border p-6 space-y-4">
            <div className="flex items-start justify-between gap-3">
              <div>
                <h2 className="font-display font-bold text-xl flex items-center gap-2">
                  <ShieldCheck className="h-5 w-5 text-primary" /> Ověření prodejce (18+)
                </h2>
                <p className="text-sm text-muted-foreground mt-1">
                  Za peníze mohou prodávat jen lidé starší 18 let. Totožnost a věk ověří Stripe, přes který ti chodí i výplaty.
                  Zdarma sdílet modely můžeš bez ověření.
                </p>
              </div>
              {canSell && <Badge className="bg-emerald-500/20 text-emerald-300 border-emerald-500/40 gap-1 shrink-0"><BadgeCheck className="h-3.5 w-3.5" /> Ověřeno</Badge>}
            </div>

            {statusError && <p className="text-sm text-destructive">{statusError}</p>}
            {!status && !statusError ? (
              <Loader2 className="h-5 w-5 animate-spin text-primary" />
            ) : (
              <ul className="space-y-2 text-sm">
                <Step done={!!status?.declared_dob} label="Datum narození vyplněné (18+)" />
                <Step done={!!status?.has_account} label="Účet pro výplaty založený u Stripe" />
                <Step done={!!status?.details_submitted} label="Údaje a doklad odeslané Stripe" hint="Dokonči formulář Stripe (jméno, datum narození, doklad, bankovní účet)." />
                <Step done={!!status?.charges_enabled} label="Přijímání plateb povoleno" hint="Stripe údaje kontroluje – může to trvat i pár minut." />
                <Step done={!!status?.payouts_enabled} label="Výplaty na účet povoleny" />
                <Step done={!!status?.age_verified} label="Věk 18+ ověřen" />
              </ul>
            )}

            {!canSell && (
              <div className="flex flex-col sm:flex-row gap-3 sm:items-end pt-2">
                <div className="space-y-1.5">
                  <Label htmlFor="dob">Datum narození</Label>
                  <Input id="dob" type="date" value={dob} max={new Date().toISOString().slice(0, 10)} onChange={(e) => setDob(e.target.value)} className="w-48" disabled={!!status?.age_verified} />
                </div>
                <Button onClick={onboard} disabled={busy !== null}>
                  {busy === "onboard" ? <Loader2 className="h-4 w-4 mr-2 animate-spin" /> : <ShieldCheck className="h-4 w-4 mr-2" />}
                  {status?.has_account ? "Pokračovat v ověření u Stripe" : "Ověřit věk a nastavit výplaty přes Stripe"}
                </Button>
              </div>
            )}

            {status?.has_account && (
              <Button variant="outline" onClick={dashboard} disabled={busy !== null || !status.details_submitted}>
                {busy === "dashboard" ? <Loader2 className="h-4 w-4 mr-2 animate-spin" /> : <Wallet className="h-4 w-4 mr-2" />}
                Stripe přehled výplat <ExternalLink className="h-3.5 w-3.5 ml-2" />
              </Button>
            )}
          </Card>

          <Card className="glass border-border p-6 space-y-3 text-sm">
            <h2 className="font-display font-bold text-xl">Jak to funguje</h2>
            <ol className="list-decimal list-inside space-y-1.5 text-muted-foreground">
              <li>Nahraj model z Voxario Studio Engine nebo formulářem níže.</li>
              <li>Automatický filtr zkontroluje název, popis a štítky, náhledy pak projde a model schválí moderátor.</li>
              <li>Cenu (0 Kč = zdarma, jinak 15–50 000 Kč) a podíl pro platformu (0–100 %) si nastavíš sám.</li>
              <li>Kupující platí kartou, Apple Pay nebo Google Pay. Peníze jdou přes Stripe přímo na tvůj účet.</li>
            </ol>
            <div className="grid grid-cols-3 gap-3 pt-2">
              <div className="rounded-lg border border-border p-3 text-center"><Box className="h-4 w-4 mx-auto text-primary" /><div className="font-bold text-lg">{listings.length}</div><div className="text-xs text-muted-foreground">modelů</div></div>
              <div className="rounded-lg border border-border p-3 text-center"><ShoppingCart className="h-4 w-4 mx-auto text-primary" /><div className="font-bold text-lg">{totalSales}</div><div className="text-xs text-muted-foreground">prodejů</div></div>
              <div className="rounded-lg border border-border p-3 text-center"><Download className="h-4 w-4 mx-auto text-primary" /><div className="font-bold text-lg">{totalDownloads}</div><div className="text-xs text-muted-foreground">stažení</div></div>
            </div>
          </Card>
        </div>

        <Card className="glass border-border p-6">
          <h2 className="font-display font-bold text-xl mb-4">Moje modely</h2>
          {loading ? (
            <p className="text-muted-foreground">Načítám…</p>
          ) : listings.length === 0 ? (
            <p className="text-muted-foreground text-sm">Zatím jsi nenabídl žádný model.</p>
          ) : (
            <div className="divide-y divide-border">
              {listings.map((l) => (
                <div key={l.id} className="py-3 flex gap-3 items-start">
                  <div className="h-14 w-16 shrink-0 rounded-md overflow-hidden bg-muted/40 grid place-items-center">
                    {l.preview_paths[0] && previewUrls[l.preview_paths[0]] ? <img src={previewUrls[l.preview_paths[0]]} alt="" className="h-full w-full object-cover" /> : <Box className="h-5 w-5 text-muted-foreground" />}
                  </div>
                  <div className="min-w-0 flex-1">
                    <div className="flex flex-wrap items-center gap-2">
                      <Link to={`/modely/${l.id}`} className="font-semibold hover:text-primary truncate">{l.title}</Link>
                      <Badge variant="outline" className={STATUS_CLASS[l.status]}>{STATUS_LABEL[l.status]}</Badge>
                    </div>
                    <p className="text-xs text-muted-foreground mt-0.5">
                      {categoryOf(l.category).short} · {formatPrice(l.price_czk)}
                      {l.price_czk > 0 && ` · platformě ${l.platform_share_pct} %`} · {l.sales} prodejů · {l.downloads} stažení
                    </p>
                    {l.moderation_note && (l.status === "rejected" || l.status === "removed") && (
                      <p className="text-xs text-destructive mt-1">Důvod: {l.moderation_note}</p>
                    )}
                  </div>
                </div>
              ))}
            </div>
          )}
        </Card>

        <ListingUploadForm canSell={canSell} onSubmitted={() => void loadListings()} />
      </main>
    </div>
  );
};

export default SellerCenter;

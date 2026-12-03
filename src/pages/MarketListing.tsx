import { useCallback, useEffect, useState } from "react";
import { Link, useNavigate, useParams, useSearchParams } from "react-router-dom";
import { toast } from "sonner";
import { Navbar } from "@/components/Navbar";
import { SEO } from "@/components/SEO";
import { Card } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Badge } from "@/components/ui/badge";
import { UserAvatar } from "@/components/UserAvatar";
import { PriceSplit } from "@/components/market/PriceSplit";
import { ReportDialog } from "@/components/market/ReportDialog";
import { useAuth } from "@/contexts/AuthContext";
import {
  categoryOf, formatPrice, formatSize, invokeMarket, loadSellers, marketDb, sellerName, usePreviewUrls, STATUS_LABEL,
  type MarketListing as Listing, type SellerProfile,
} from "@/lib/market";
import { ArrowLeft, Box, Download, Flag, Loader2, ShoppingCart, FileBox, Tag } from "lucide-react";

const MarketListingPage = () => {
  const { id } = useParams<{ id: string }>();
  const navigate = useNavigate();
  const { user, isEditor } = useAuth();
  const [params, setParams] = useSearchParams();
  const [listing, setListing] = useState<Listing | null>(null);
  const [seller, setSeller] = useState<SellerProfile | undefined>();
  const [owned, setOwned] = useState(false);
  const [loading, setLoading] = useState(true);
  const [active, setActive] = useState(0);
  const [busy, setBusy] = useState(false);
  const [reportOpen, setReportOpen] = useState(false);
  const previewUrls = usePreviewUrls(listing?.preview_paths ?? []);

  const load = useCallback(async () => {
    if (!id) return;
    const { data } = await marketDb().from("market_listings").select("*").eq("id", id).maybeSingle();
    const l = (data ?? null) as Listing | null;
    setListing(l);
    if (l) {
      const names = await loadSellers([l.seller_id]);
      setSeller(names[l.seller_id]);
    }
    if (l && user) {
      const { data: p } = await marketDb().from("market_purchases").select("id")
        .eq("listing_id", l.id).eq("buyer_id", user.id).eq("status", "paid").limit(1);
      setOwned((p ?? []).length > 0);
    } else {
      setOwned(false);
    }
    setLoading(false);
  }, [id, user]);

  useEffect(() => {
    void load();
  }, [load]);

  // návrat z platební brány Stripe
  useEffect(() => {
    const result = params.get("platba");
    if (!result) return;
    if (result === "ok") {
      toast.success("Platba proběhla – děkujeme! Model se ti odemkne během chvilky.", { duration: 8000 });
      setTimeout(() => void load(), 3000);
      setTimeout(() => void load(), 8000);
    } else if (result === "zrusena") {
      toast("Platba byla zrušena – nic se nestrhlo.");
    }
    const next = new URLSearchParams(params);
    next.delete("platba");
    setParams(next, { replace: true });
  }, [params, setParams, load]);

  if (loading) {
    return (
      <div className="min-h-screen relative">
        <div className="fixed inset-0 -z-10 gradient-hero" />
        <Navbar />
        <div className="container py-20 grid place-items-center"><Loader2 className="h-8 w-8 animate-spin text-primary" /></div>
      </div>
    );
  }

  if (!listing) {
    return (
      <div className="min-h-screen relative">
        <div className="fixed inset-0 -z-10 gradient-hero" />
        <Navbar />
        <main className="container py-16 text-center">
          <h1 className="font-display font-bold text-2xl">Model nenalezen</h1>
          <p className="text-muted-foreground mt-2">Model neexistuje, nebo ještě čeká na schválení.</p>
          <Button asChild className="mt-6"><Link to="/modely">Zpět na modely</Link></Button>
        </main>
      </div>
    );
  }

  const cat = categoryOf(listing.category);
  const isSeller = user?.id === listing.seller_id;
  const canDownload = isSeller || isEditor || (listing.status === "approved" && (listing.price_czk === 0 || owned));
  const previews = listing.preview_paths;

  const download = async () => {
    if (!user) {
      toast.error("Pro stažení se prosím přihlas.");
      navigate("/auth");
      return;
    }
    setBusy(true);
    const { data, error } = await invokeMarket<{ url: string; file_name: string }>("market-download", { listing_id: listing.id });
    setBusy(false);
    if (error || !data?.url) {
      toast.error(error ?? "Stažení se nepodařilo.");
      return;
    }
    window.location.href = data.url;
  };

  const buy = async () => {
    if (!user) {
      toast.error("Pro nákup se prosím přihlas.");
      navigate("/auth");
      return;
    }
    setBusy(true);
    const { data, error } = await invokeMarket<{ url?: string; free?: boolean }>("market-checkout", { listing_id: listing.id });
    if (error || (!data?.url && !data?.free)) {
      setBusy(false);
      toast.error(error ?? "Platební bránu se nepodařilo otevřít.");
      return;
    }
    if (data.url) {
      window.location.href = data.url;
      return;
    }
    setBusy(false);
    void load();
  };

  return (
    <div className="min-h-screen relative">
      <SEO title={`${listing.title} — Modely StudioVoxario`} description={listing.description.slice(0, 160) || `${cat.label} od ${sellerName(seller)}`} image={previews[0] ? previewUrls[previews[0]] : undefined} />
      <div className="fixed inset-0 -z-10 gradient-hero" />
      <Navbar />
      <main className="container py-8 md:py-10 animate-fade-in">
        <Link to="/modely" className="inline-flex items-center gap-1.5 text-sm text-muted-foreground hover:text-primary mb-5">
          <ArrowLeft className="h-4 w-4" /> Všechny modely
        </Link>

        {listing.status !== "approved" && (
          <Card className="glass border-amber-500/40 p-4 mb-5 text-sm">
            <Badge variant="outline" className="mr-2">{STATUS_LABEL[listing.status]}</Badge>
            {listing.status === "pending" ? "Model zatím vidíš jen ty (a moderátoři). Zveřejní se po schválení." : listing.moderation_note || "Model není veřejný."}
          </Card>
        )}

        <div className="grid lg:grid-cols-[1.4fr_1fr] gap-6">
          <div className="space-y-3">
            <Card className="glass border-border overflow-hidden aspect-[4/3] bg-muted/40 grid place-items-center">
              {previews[active] && previewUrls[previews[active]] ? (
                <img src={previewUrls[previews[active]]} alt={listing.title} className="h-full w-full object-contain" />
              ) : (
                <Box className="h-16 w-16 text-muted-foreground" />
              )}
            </Card>
            {previews.length > 1 && (
              <div className="flex gap-2 overflow-x-auto pb-1">
                {previews.map((p, i) => (
                  <button
                    key={p}
                    onClick={() => setActive(i)}
                    className={`h-16 w-20 shrink-0 overflow-hidden rounded-md border-2 ${i === active ? "border-primary" : "border-transparent opacity-70 hover:opacity-100"}`}
                    aria-label={`Náhled ${i + 1}`}
                  >
                    {previewUrls[p] && <img src={previewUrls[p]} alt="" className="h-full w-full object-cover" />}
                  </button>
                ))}
              </div>
            )}
          </div>

          <div className="space-y-4">
            <Card className="glass border-border p-6 space-y-4">
              <Badge variant="secondary" className="gap-1"><cat.icon className="h-3 w-3" /> {cat.label}</Badge>
              <h1 className="font-display font-black text-2xl md:text-3xl leading-tight">{listing.title}</h1>
              <Link to={`/profile/${listing.seller_id}`} className="flex items-center gap-2 text-sm hover:text-primary">
                <UserAvatar url={seller?.avatar_url} name={sellerName(seller)} userId={listing.seller_id} className="h-7 w-7" />
                {sellerName(seller)}
              </Link>

              <div className="text-3xl font-display font-black text-primary">{formatPrice(listing.price_czk)}</div>

              {canDownload ? (
                <Button className="w-full" size="lg" onClick={download} disabled={busy}>
                  {busy ? <Loader2 className="h-4 w-4 mr-2 animate-spin" /> : <Download className="h-4 w-4 mr-2" />}
                  Stáhnout
                </Button>
              ) : listing.price_czk === 0 ? (
                <Button className="w-full" size="lg" onClick={download} disabled={busy}>
                  {busy ? <Loader2 className="h-4 w-4 mr-2 animate-spin" /> : <Download className="h-4 w-4 mr-2" />}
                  Stáhnout zdarma
                </Button>
              ) : (
                <Button className="w-full" size="lg" onClick={buy} disabled={busy}>
                  {busy ? <Loader2 className="h-4 w-4 mr-2 animate-spin" /> : <ShoppingCart className="h-4 w-4 mr-2" />}
                  Koupit za {formatPrice(listing.price_czk)}
                </Button>
              )}
              {owned && listing.price_czk > 0 && <p className="text-xs text-emerald-400">Model máš koupený – můžeš ho stahovat kdykoli.</p>}
              {listing.price_czk > 0 && !owned && (
                <p className="text-xs text-muted-foreground">Platba kartou, Apple Pay nebo Google Pay přes Stripe.</p>
              )}

              <PriceSplit price={listing.price_czk} share={listing.platform_share_pct} />
            </Card>

            <Card className="glass border-border p-5 text-sm space-y-2">
              <div className="flex items-center gap-2"><FileBox className="h-4 w-4 text-primary" /> <span className="truncate">{listing.file_name ?? "soubor"}</span> <span className="ml-auto text-muted-foreground">{formatSize(listing.file_size)}</span></div>
              <div className="flex justify-between text-muted-foreground"><span>Stažení</span><span>{listing.downloads}</span></div>
              {listing.price_czk > 0 && <div className="flex justify-between text-muted-foreground"><span>Prodeje</span><span>{listing.sales}</span></div>}
              {listing.engine_version && <div className="flex justify-between text-muted-foreground"><span>Voxario Studio Engine</span><span>{listing.engine_version}</span></div>}
              <div className="flex justify-between text-muted-foreground"><span>Zveřejněno</span><span>{new Date(listing.approved_at ?? listing.created_at).toLocaleDateString("cs-CZ")}</span></div>
            </Card>

            {!isSeller && (
              <Button variant="ghost" size="sm" className="text-muted-foreground" onClick={() => (user ? setReportOpen(true) : toast.error("Pro nahlášení se prosím přihlas."))}>
                <Flag className="h-4 w-4 mr-2" /> Nahlásit model
              </Button>
            )}
          </div>
        </div>

        <Card className="glass border-border p-6 mt-6">
          <h2 className="font-display font-bold text-lg mb-2">Popis</h2>
          <p className="text-sm text-muted-foreground whitespace-pre-line">{listing.description || "Autor nepřidal popis."}</p>
          {listing.tags.length > 0 && (
            <div className="flex flex-wrap gap-2 mt-4">
              {listing.tags.map((t) => (
                <Badge key={t} variant="outline" className="gap-1"><Tag className="h-3 w-3" />{t}</Badge>
              ))}
            </div>
          )}
          <p className="text-xs text-muted-foreground mt-4">Doporučené formáty pro kategorii: {cat.formats}</p>
        </Card>
      </main>
      <ReportDialog listingId={listing.id} open={reportOpen} onOpenChange={setReportOpen} />
    </div>
  );
};

export default MarketListingPage;

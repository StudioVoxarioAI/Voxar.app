import { useCallback, useEffect, useMemo, useState } from "react";
import { Link } from "react-router-dom";
import { toast } from "sonner";
import { Navbar } from "@/components/Navbar";
import { SEO } from "@/components/SEO";
import { PageHero } from "@/components/PageHero";
import { Card } from "@/components/ui/card";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { Textarea } from "@/components/ui/textarea";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import {
  categoryOf, FLAG_LABEL, formatPrice, formatSize, invokeMarket, loadSellers, marketDb, sellerName, usePreviewUrls, STATUS_LABEL,
  type ListingStatus, type MarketListing, type SellerProfile,
} from "@/lib/market";
import { AlertTriangle, Box, Check, Download, Flag, Loader2, ShieldCheck, Trash2, X } from "lucide-react";

type Report = { id: string; listing_id: string; reporter_id: string; reason: string; handled: boolean; created_at: string };
type Filter = "pending" | "approved" | "rejected" | "all" | "reports";

const ORDER: Record<ListingStatus, number> = { pending: 0, approved: 1, rejected: 2, removed: 3 };

export default function AdminMarket() {
  const [listings, setListings] = useState<MarketListing[]>([]);
  const [reports, setReports] = useState<Report[]>([]);
  const [names, setNames] = useState<Record<string, SellerProfile>>({});
  const [loading, setLoading] = useState(true);
  const [filter, setFilter] = useState<Filter>("pending");
  const [notes, setNotes] = useState<Record<string, string>>({});
  const [busy, setBusy] = useState<string | null>(null);

  const load = useCallback(async () => {
    const [l, r] = await Promise.all([
      marketDb().from("market_listings").select("*").order("created_at", { ascending: false }).limit(500),
      marketDb().from("market_reports").select("*").order("created_at", { ascending: false }).limit(200),
    ]);
    const list = (l.data ?? []) as MarketListing[];
    const reps = (r.data ?? []) as Report[];
    setListings(list);
    setReports(reps);
    setNames(await loadSellers([...list.map((x) => x.seller_id), ...reps.map((x) => x.reporter_id)]));
    setLoading(false);
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  const previewUrls = usePreviewUrls(listings.flatMap((l) => l.preview_paths));
  const byId = useMemo(() => Object.fromEntries(listings.map((l) => [l.id, l])), [listings]);
  const openReports = reports.filter((r) => !r.handled);
  const reportCount = useMemo(() => {
    const m: Record<string, number> = {};
    for (const r of openReports) m[r.listing_id] = (m[r.listing_id] ?? 0) + 1;
    return m;
  }, [openReports]);

  const shown = useMemo(
    () =>
      listings
        .filter((l) => filter === "all" || l.status === filter)
        .sort((a, b) => ORDER[a.status] - ORDER[b.status] || (filter === "pending" ? a.created_at.localeCompare(b.created_at) : b.created_at.localeCompare(a.created_at))),
    [listings, filter],
  );

  const act = async (listing: MarketListing, action: "approve" | "reject" | "remove") => {
    const note = (notes[listing.id] ?? "").trim();
    if (action !== "approve" && !note) {
      toast.error("Napiš autorovi důvod (zobrazí se mu u modelu).");
      return;
    }
    setBusy(listing.id + action);
    const { error } = await invokeMarket<{ ok: boolean }>("market-admin", { listing_id: listing.id, action, note: note || undefined });
    setBusy(null);
    if (error) {
      toast.error(error);
      return;
    }
    toast.success(action === "approve" ? "Model schválen a zveřejněn." : action === "reject" ? "Model zamítnut." : "Model odstraněn z nabídky.");
    void load();
  };

  const handleReport = async (id: string) => {
    setBusy(id);
    const { error } = await invokeMarket<{ ok: boolean }>("market-admin", { action: "report-handled", report_id: id });
    setBusy(null);
    if (error) toast.error(error);
    else void load();
  };

  const download = async (id: string) => {
    const { data, error } = await invokeMarket<{ url: string }>("market-download", { listing_id: id });
    if (error || !data?.url) toast.error(error ?? "Stažení se nepodařilo.");
    else window.open(data.url, "_blank", "noopener");
  };

  const pendingCount = listings.filter((l) => l.status === "pending").length;

  return (
    <div className="min-h-screen relative">
      <SEO title="Moderace modelů" description="Schvalování modelů na tržišti." noindex />
      <div className="fixed inset-0 -z-10 gradient-hero" />
      <Navbar />
      <main className="container py-8 md:py-10 animate-fade-in">
        <PageHero eyebrow="Administrace" title="Modely – moderace" description="Každý nový model čeká na schválení. Zkontroluj náhledy, příznaky z AI a nahlášení." icon={ShieldCheck} />

        <Tabs value={filter} onValueChange={(v) => setFilter(v as Filter)} className="mb-5">
          <TabsList className="flex-wrap h-auto">
            <TabsTrigger value="pending">Čeká ({pendingCount})</TabsTrigger>
            <TabsTrigger value="approved">Schválené</TabsTrigger>
            <TabsTrigger value="rejected">Zamítnuté</TabsTrigger>
            <TabsTrigger value="all">Vše</TabsTrigger>
            <TabsTrigger value="reports">
              <Flag className="h-4 w-4 mr-1.5" /> Nahlášení ({openReports.length})
            </TabsTrigger>
          </TabsList>
        </Tabs>

        {loading ? (
          <Loader2 className="h-6 w-6 animate-spin text-primary" />
        ) : filter === "reports" ? (
          reports.length === 0 ? (
            <p className="text-muted-foreground">Žádná nahlášení.</p>
          ) : (
            <div className="space-y-3">
              {reports.map((r) => {
                const l = byId[r.listing_id];
                return (
                  <Card key={r.id} className={`glass border-border p-4 flex flex-col sm:flex-row gap-3 sm:items-center ${r.handled ? "opacity-60" : ""}`}>
                    <div className="min-w-0 flex-1">
                      <div className="flex flex-wrap items-center gap-2">
                        {l ? <Link to={`/modely/${l.id}`} className="font-semibold hover:text-primary">{l.title}</Link> : <span className="text-muted-foreground">Smazaný model</span>}
                        {l && <Badge variant="outline">{STATUS_LABEL[l.status]}</Badge>}
                        {r.handled && <Badge variant="secondary">Vyřízeno</Badge>}
                      </div>
                      <p className="text-sm mt-1">{r.reason}</p>
                      <p className="text-xs text-muted-foreground mt-1">
                        {sellerName(names[r.reporter_id])} · {new Date(r.created_at).toLocaleString("cs-CZ")}
                      </p>
                    </div>
                    {!r.handled && (
                      <div className="flex gap-2 shrink-0">
                        {l && l.status === "approved" && (
                          <Button size="sm" variant="destructive" onClick={() => { setFilter("all"); setNotes((n) => ({ ...n, [l.id]: n[l.id] || `Nahlášeno: ${r.reason}`.slice(0, 1000) })); }}>
                            <Trash2 className="h-4 w-4 mr-1" /> Řešit model
                          </Button>
                        )}
                        <Button size="sm" variant="outline" onClick={() => handleReport(r.id)} disabled={busy === r.id}>
                          <Check className="h-4 w-4 mr-1" /> Vyřízeno
                        </Button>
                      </div>
                    )}
                  </Card>
                );
              })}
            </div>
          )
        ) : shown.length === 0 ? (
          <p className="text-muted-foreground">Nic k zobrazení.</p>
        ) : (
          <div className="space-y-4">
            {shown.map((l) => {
              const cat = categoryOf(l.category);
              const flags = l.auto_flags ?? [];
              const danger = flags.some((f) => ["ai:nsfw", "ai:gore", "ai:hate", "ai:scam"].includes(f));
              return (
                <Card key={l.id} className={`glass p-5 ${danger ? "border-destructive/60" : "border-border"}`}>
                  <div className="flex flex-col lg:flex-row gap-4">
                    <div className="flex gap-2 overflow-x-auto lg:w-[340px] shrink-0">
                      {l.preview_paths.length ? (
                        l.preview_paths.map((p) => (
                          <a key={p} href={previewUrls[p]} target="_blank" rel="noreferrer" className="h-24 w-32 shrink-0 rounded-md overflow-hidden border border-border">
                            {previewUrls[p] && <img src={previewUrls[p]} alt="" className="h-full w-full object-cover" />}
                          </a>
                        ))
                      ) : (
                        <div className="h-24 w-32 rounded-md bg-muted/40 grid place-items-center"><Box className="h-6 w-6 text-muted-foreground" /></div>
                      )}
                    </div>
                    <div className="min-w-0 flex-1 space-y-2">
                      <div className="flex flex-wrap items-center gap-2">
                        <Link to={`/modely/${l.id}`} className="font-display font-bold text-lg hover:text-primary">{l.title}</Link>
                        <Badge variant="outline">{STATUS_LABEL[l.status]}</Badge>
                        <Badge variant="secondary" className="gap-1"><cat.icon className="h-3 w-3" />{cat.short}</Badge>
                        {reportCount[l.id] && <Badge variant="destructive" className="gap-1"><Flag className="h-3 w-3" /> {reportCount[l.id]}×</Badge>}
                      </div>
                      <p className="text-xs text-muted-foreground">
                        {sellerName(names[l.seller_id])} · {formatPrice(l.price_czk)}
                        {l.price_czk > 0 && ` (platformě ${l.platform_share_pct} %)`} · {l.file_name} ({formatSize(l.file_size)})
                        {l.engine_version && ` · engine ${l.engine_version}`} · {new Date(l.created_at).toLocaleString("cs-CZ")}
                      </p>
                      {flags.length > 0 && (
                        <div className="flex flex-wrap gap-1.5">
                          {flags.map((f) => (
                            <Badge key={f} variant="outline" className={f.startsWith("ai:") && f !== "ai:unchecked" && f !== "ai:error" ? "border-destructive text-destructive gap-1" : "border-amber-500/50 text-amber-300 gap-1"}>
                              <AlertTriangle className="h-3 w-3" /> {FLAG_LABEL[f] ?? f}
                            </Badge>
                          ))}
                        </div>
                      )}
                      {l.moderation_note && <p className="text-xs text-amber-300">{l.moderation_note}</p>}
                      {l.description && <p className="text-sm text-muted-foreground whitespace-pre-line line-clamp-4">{l.description}</p>}
                      {l.tags.length > 0 && <p className="text-xs text-muted-foreground">Štítky: {l.tags.join(", ")}</p>}

                      <Textarea
                        rows={2}
                        value={notes[l.id] ?? ""}
                        onChange={(e) => setNotes((n) => ({ ...n, [l.id]: e.target.value }))}
                        placeholder="Poznámka pro autora (povinná při zamítnutí / odstranění)"
                        maxLength={1000}
                      />
                      <div className="flex flex-wrap gap-2">
                        <Button size="sm" variant="outline" onClick={() => download(l.id)}>
                          <Download className="h-4 w-4 mr-1" /> Stáhnout soubor
                        </Button>
                        {l.status !== "approved" && (
                          <Button size="sm" onClick={() => act(l, "approve")} disabled={busy !== null}>
                            <Check className="h-4 w-4 mr-1" /> Schválit
                          </Button>
                        )}
                        {l.status === "pending" && (
                          <Button size="sm" variant="destructive" onClick={() => act(l, "reject")} disabled={busy !== null}>
                            <X className="h-4 w-4 mr-1" /> Zamítnout
                          </Button>
                        )}
                        {l.status === "approved" && (
                          <Button size="sm" variant="destructive" onClick={() => act(l, "remove")} disabled={busy !== null}>
                            <Trash2 className="h-4 w-4 mr-1" /> Odstranit z nabídky
                          </Button>
                        )}
                      </div>
                    </div>
                  </div>
                </Card>
              );
            })}
          </div>
        )}
      </main>
    </div>
  );
}

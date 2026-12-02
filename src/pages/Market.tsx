import { useEffect, useMemo, useState } from "react";
import { Link } from "react-router-dom";
import { Navbar } from "@/components/Navbar";
import { SEO } from "@/components/SEO";
import { PageHero } from "@/components/PageHero";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { ListingCard } from "@/components/market/ListingCard";
import { CATEGORIES, loadSellers, marketDb, type MarketListing, type SellerProfile } from "@/lib/market";
import { Boxes, Search, Upload } from "lucide-react";

type Sort = "new" | "popular" | "price_asc" | "price_desc";

const MarketPage = () => {
  const [listings, setListings] = useState<MarketListing[]>([]);
  const [sellers, setSellers] = useState<Record<string, SellerProfile>>({});
  const [loading, setLoading] = useState(true);
  const [category, setCategory] = useState<string>(() => new URLSearchParams(window.location.search).get("kategorie") ?? "all");
  const [query, setQuery] = useState("");
  const [sort, setSort] = useState<Sort>("new");

  useEffect(() => {
    let cancelled = false;
    (async () => {
      const { data } = await marketDb()
        .from("market_listings")
        .select("*")
        .eq("status", "approved")
        .order("approved_at", { ascending: false })
        .limit(500);
      const list = (data ?? []) as MarketListing[];
      const names = await loadSellers(list.map((l) => l.seller_id));
      if (cancelled) return;
      setListings(list);
      setSellers(names);
      setLoading(false);
    })();
    return () => {
      cancelled = true;
    };
  }, []);

  const shown = useMemo(() => {
    const q = query.trim().toLowerCase();
    const list = listings.filter((l) => {
      if (category !== "all" && l.category !== category) return false;
      if (!q) return true;
      const seller = sellers[l.seller_id]?.display_name ?? "";
      return [l.title, l.description, seller, ...(l.tags ?? [])].some((t) => t?.toLowerCase().includes(q));
    });
    const byNew = (a: MarketListing, b: MarketListing) => (b.approved_at ?? b.created_at).localeCompare(a.approved_at ?? a.created_at);
    return [...list].sort((a, b) => {
      if (sort === "popular") return b.sales - a.sales || b.downloads - a.downloads || byNew(a, b);
      if (sort === "price_asc") return a.price_czk - b.price_czk || byNew(a, b);
      if (sort === "price_desc") return b.price_czk - a.price_czk || byNew(a, b);
      return byNew(a, b);
    });
  }, [listings, sellers, category, query, sort]);

  return (
    <div className="min-h-screen relative">
      <SEO
        title="Modely — StudioVoxario"
        description="Tržiště 3D modelů od tvůrců z Voxario Studio Engine: herní assety, Blockbench modely, modely pro 3D tisk a animace. Zdarma i za pár korun."
      />
      <div className="fixed inset-0 -z-10 gradient-hero" />
      <Navbar />
      <main className="container py-8 md:py-10 animate-fade-in">
        <PageHero
          eyebrow="Tržiště"
          title="3D modely od komunity"
          description="Herní assety, Blockbench modely, modely pro 3D tisk a animace z Voxario Studio Engine. Každý model před zveřejněním kontroluje moderátor."
          icon={Boxes}
          actions={
            <Button asChild>
              <Link to="/prodej">
                <Upload className="h-4 w-4 mr-2" /> Prodávat modely
              </Link>
            </Button>
          }
        />

        <div className="flex flex-col lg:flex-row gap-3 lg:items-center justify-between mb-6">
          <Tabs value={category} onValueChange={setCategory}>
            <TabsList className="flex-wrap h-auto">
              <TabsTrigger value="all">Vše</TabsTrigger>
              {CATEGORIES.map((c) => (
                <TabsTrigger key={c.value} value={c.value}>
                  <c.icon className="h-4 w-4 mr-1.5" /> {c.short}
                </TabsTrigger>
              ))}
            </TabsList>
          </Tabs>
          <div className="flex gap-2">
            <div className="relative flex-1 lg:w-72">
              <Search className="h-4 w-4 absolute left-3 top-1/2 -translate-y-1/2 text-muted-foreground" />
              <Input value={query} onChange={(e) => setQuery(e.target.value)} placeholder="Hledat modely, štítky, autory…" className="pl-9" />
            </div>
            <Select value={sort} onValueChange={(v) => setSort(v as Sort)}>
              <SelectTrigger className="w-44">
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                <SelectItem value="new">Nejnovější</SelectItem>
                <SelectItem value="popular">Nejprodávanější</SelectItem>
                <SelectItem value="price_asc">Cena: od nejnižší</SelectItem>
                <SelectItem value="price_desc">Cena: od nejvyšší</SelectItem>
              </SelectContent>
            </Select>
          </div>
        </div>

        {loading ? (
          <p className="text-muted-foreground">Načítám…</p>
        ) : shown.length === 0 ? (
          <div className="text-center py-16 text-muted-foreground">
            <Boxes className="h-10 w-10 mx-auto mb-3 opacity-60" />
            <p>{listings.length === 0 ? "Zatím tu nejsou žádné modely. Buď první, kdo nějaký nabídne!" : "Nic neodpovídá hledání."}</p>
          </div>
        ) : (
          <div className="grid grid-cols-2 md:grid-cols-3 xl:grid-cols-4 gap-4 md:gap-5">
            {shown.map((l) => (
              <ListingCard key={l.id} listing={l} seller={sellers[l.seller_id]} />
            ))}
          </div>
        )}
      </main>
    </div>
  );
};

export default MarketPage;

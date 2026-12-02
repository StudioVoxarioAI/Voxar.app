import { useEffect, useMemo, useState } from "react";
import { toast } from "sonner";
import { supabase } from "@/integrations/supabase/client";
import { Card } from "@/components/ui/card";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { Slider } from "@/components/ui/slider";
import { Switch } from "@/components/ui/switch";
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from "@/components/ui/select";
import { PriceSplit } from "@/components/market/PriceSplit";
import { useAuth } from "@/contexts/AuthContext";
import {
  CATEGORIES, formatSize, invokeMarket, MAX_FILE_MB, MAX_PREVIEW_MB, PRICE_MAX, PRICE_MIN, type MarketCategory,
} from "@/lib/market";
import { ImagePlus, Loader2, Upload, X } from "lucide-react";

const safeName = (name: string) =>
  name.normalize("NFD").replace(/\p{M}/gu, "").replace(/[^a-zA-Z0-9._-]+/g, "-").replace(/-+/g, "-").slice(-120) || "soubor";

export function ListingUploadForm({ canSell, onSubmitted }: { canSell: boolean; onSubmitted: () => void }) {
  const { user } = useAuth();
  const [title, setTitle] = useState("");
  const [description, setDescription] = useState("");
  const [category, setCategory] = useState<MarketCategory>("game_asset");
  const [tags, setTags] = useState("");
  const [paid, setPaid] = useState(false);
  const [price, setPrice] = useState(99);
  const [share, setShare] = useState(10);
  const [file, setFile] = useState<File | null>(null);
  const [previews, setPreviews] = useState<File[]>([]);
  const [stage, setStage] = useState<string | null>(null);

  // náhledy jen jako blob: URL vlastních souborů (žádný text z formuláře se nevkládá do src)
  const previewUrls = useMemo(
    () => previews.filter((f) => f.type.startsWith("image/")).map((f) => URL.createObjectURL(f)).filter((u) => u.startsWith("blob:")),
    [previews],
  );
  useEffect(() => () => previewUrls.forEach((u) => URL.revokeObjectURL(u)), [previewUrls]);
  const effectivePrice = paid ? price : 0;

  const addPreviews = (list: FileList | null) => {
    if (!list) return;
    const next = [...previews];
    for (const f of Array.from(list)) {
      if (!f.type.startsWith("image/")) {
        toast.error(`${f.name} není obrázek.`);
        continue;
      }
      if (f.size > MAX_PREVIEW_MB * 1024 * 1024) {
        toast.error(`${f.name} je větší než ${MAX_PREVIEW_MB} MB.`);
        continue;
      }
      if (next.length >= 5) break;
      next.push(f);
    }
    setPreviews(next);
  };

  const reset = () => {
    setTitle("");
    setDescription("");
    setTags("");
    setFile(null);
    setPreviews([]);
  };

  const submit = async () => {
    if (!user) return;
    if (title.trim().length < 3) return toast.error("Název musí mít aspoň 3 znaky.");
    if (!file) return toast.error("Vyber soubor modelu.");
    if (file.size > MAX_FILE_MB * 1024 * 1024) return toast.error(`Soubor modelu může mít nejvýš ${MAX_FILE_MB} MB.`);
    if (previews.length < 1) return toast.error("Přidej aspoň 1 náhledový obrázek.");
    if (paid && !canSell) return toast.error("Placené modely může prodávat jen ověřený prodejce 18+. Dokonči ověření výše, nebo model sdílej zdarma.");
    if (paid && (!Number.isInteger(price) || price < PRICE_MIN || price > PRICE_MAX)) return toast.error(`Cena musí být ${PRICE_MIN}–${PRICE_MAX} Kč.`);

    const uploaded: { bucket: string; path: string }[] = [];
    const cleanup = async () => {
      for (const u of uploaded) await supabase.storage.from(u.bucket).remove([u.path]);
    };
    try {
      setStage("Nahrávám soubor modelu…");
      const filePath = `${user.id}/${crypto.randomUUID()}-${safeName(file.name)}`;
      const up = await supabase.storage.from("market-files").upload(filePath, file, { contentType: file.type || "application/octet-stream" });
      if (up.error) throw new Error("Soubor modelu se nepodařilo nahrát (max. velikost úložiště).");
      uploaded.push({ bucket: "market-files", path: filePath });

      const previewPaths: string[] = [];
      for (let i = 0; i < previews.length; i++) {
        setStage(`Nahrávám náhled ${i + 1}/${previews.length}…`);
        const f = previews[i];
        const ext = (f.name.split(".").pop() || "png").toLowerCase().replace(/[^a-z0-9]/g, "") || "png";
        const path = `${user.id}/${crypto.randomUUID()}.${ext === "jpeg" ? "jpg" : ext}`;
        const res = await supabase.storage.from("market-previews").upload(path, f, { contentType: f.type });
        if (res.error) throw new Error("Náhled se nepodařilo nahrát.");
        uploaded.push({ bucket: "market-previews", path });
        previewPaths.push(path);
      }

      setStage("Kontroluji obsah…");
      const { data, error } = await invokeMarket<{ id: string; status: string }>("market-submit", {
        title: title.trim(),
        description: description.trim(),
        category,
        tags: tags.split(",").map((t) => t.trim()).filter(Boolean),
        price_czk: effectivePrice,
        platform_share_pct: share,
        file_path: filePath,
        file_name: file.name,
        file_size: file.size,
        preview_paths: previewPaths,
        engine_version: null,
      });
      if (error || !data) throw new Error(error ?? "Nabídku se nepodařilo odeslat.");
      toast.success("Model odeslán! Po kontrole moderátorem se objeví na /modely.");
      reset();
      onSubmitted();
    } catch (e) {
      await cleanup();
      toast.error(e instanceof Error ? e.message : "Nahrání se nepodařilo.");
    } finally {
      setStage(null);
    }
  };

  return (
    <Card className="glass border-border p-6 space-y-5">
      <div>
        <h2 className="font-display font-bold text-xl">Nabídnout nový model</h2>
        <p className="text-sm text-muted-foreground mt-1">
          Modely můžeš nahrát přímo z Voxario Studio Engine, nebo tady. Každý model před zveřejněním zkontroluje moderátor.
        </p>
      </div>

      <div className="grid md:grid-cols-2 gap-4">
        <div className="space-y-2">
          <Label htmlFor="m-title">Název</Label>
          <Input id="m-title" value={title} onChange={(e) => setTitle(e.target.value)} maxLength={80} placeholder="Např. Středověká kovárna (low-poly)" />
        </div>
        <div className="space-y-2">
          <Label>Kategorie</Label>
          <Select value={category} onValueChange={(v) => setCategory(v as MarketCategory)}>
            <SelectTrigger><SelectValue /></SelectTrigger>
            <SelectContent>
              {CATEGORIES.map((c) => (
                <SelectItem key={c.value} value={c.value}>{c.label}</SelectItem>
              ))}
            </SelectContent>
          </Select>
        </div>
      </div>

      <div className="space-y-2">
        <Label htmlFor="m-desc">Popis</Label>
        <Textarea id="m-desc" value={description} onChange={(e) => setDescription(e.target.value)} maxLength={2000} rows={4} placeholder="Co model obsahuje, počet polygonů, textury, licence použití…" />
        <p className="text-xs text-muted-foreground text-right">{description.length}/2000</p>
      </div>

      <div className="space-y-2">
        <Label htmlFor="m-tags">Štítky (oddělené čárkou)</Label>
        <Input id="m-tags" value={tags} onChange={(e) => setTags(e.target.value)} placeholder="fantasy, low-poly, budova" />
      </div>

      <div className="grid md:grid-cols-2 gap-4">
        <div className="space-y-2">
          <Label htmlFor="m-file">Soubor modelu (max. {MAX_FILE_MB} MB)</Label>
          <Input id="m-file" type="file" onChange={(e) => setFile(e.target.files?.[0] ?? null)} />
          <p className="text-xs text-muted-foreground">
            {file ? `${file.name} · ${formatSize(file.size)}` : `Doporučené formáty: ${CATEGORIES.find((c) => c.value === category)?.formats}`}
          </p>
        </div>
        <div className="space-y-2">
          <Label>Náhledy (1–5 obrázků, max. {MAX_PREVIEW_MB} MB)</Label>
          <div className="flex flex-wrap gap-2">
            {previewUrls.map((u, i) => (
              <div key={u} className="relative h-16 w-20 rounded-md overflow-hidden border border-border">
                <img src={u} alt="" className="h-full w-full object-cover" />
                <button
                  type="button"
                  className="absolute top-0.5 right-0.5 rounded-full bg-background/80 p-0.5"
                  onClick={() => setPreviews(previews.filter((_, j) => j !== i))}
                  aria-label="Odebrat náhled"
                >
                  <X className="h-3 w-3" />
                </button>
              </div>
            ))}
            {previews.length < 5 && (
              <label className="h-16 w-20 rounded-md border border-dashed border-border grid place-items-center cursor-pointer text-muted-foreground hover:text-primary hover:border-primary/60">
                <ImagePlus className="h-5 w-5" />
                <input type="file" accept="image/png,image/jpeg,image/webp,image/gif" multiple className="hidden" onChange={(e) => { addPreviews(e.target.files); e.target.value = ""; }} />
              </label>
            )}
          </div>
        </div>
      </div>

      <div className="rounded-lg border border-border p-4 space-y-4">
        <div className="flex items-center justify-between gap-4">
          <div>
            <Label htmlFor="m-paid" className="text-base">Prodávat za peníze</Label>
            <p className="text-xs text-muted-foreground mt-0.5">
              {canSell ? "Jsi ověřený prodejce – můžeš nastavit cenu." : "Placený prodej vyžaduje ověření 18+ a nastavení výplat přes Stripe (výše). Zdarma sdílet můžeš hned."}
            </p>
          </div>
          <Switch id="m-paid" checked={paid} onCheckedChange={setPaid} disabled={!canSell} />
        </div>

        {paid && (
          <>
            <div className="flex items-center gap-3">
              <Label htmlFor="m-price" className="shrink-0">Cena</Label>
              <Input id="m-price" type="number" min={PRICE_MIN} max={PRICE_MAX} value={price} onChange={(e) => setPrice(Math.round(Number(e.target.value) || 0))} className="w-32" />
              <span className="text-sm text-muted-foreground">Kč ({PRICE_MIN}–{PRICE_MAX.toLocaleString("cs-CZ")} Kč)</span>
            </div>
            <div className="space-y-2">
              <div className="flex justify-between">
                <Label>Dobrovolný podíl pro platformu</Label>
                <span className="font-bold text-primary">{share} %</span>
              </div>
              <Slider value={[share]} min={0} max={100} step={1} onValueChange={(v) => setShare(v[0])} />
              <p className="text-xs text-muted-foreground">Kolik chceš dát platformě je jen na tobě – i 0 %.</p>
            </div>
            <PriceSplit price={price} share={share} />
          </>
        )}
      </div>

      <Button className="w-full md:w-auto" onClick={submit} disabled={!!stage}>
        {stage ? <Loader2 className="h-4 w-4 mr-2 animate-spin" /> : <Upload className="h-4 w-4 mr-2" />}
        {stage ?? "Odeslat ke schválení"}
      </Button>
    </Card>
  );
}

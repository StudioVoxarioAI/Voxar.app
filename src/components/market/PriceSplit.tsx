import { fmtCzk, priceSplit } from "@/lib/market";
import { cn } from "@/lib/utils";

/** Přehled, jak se cena dělí mezi autora a platformu (dobrovolný podíl). */
export function PriceSplit({ price, share, className }: { price: number; share: number; className?: string }) {
  if (price <= 0) {
    return <p className={cn("text-sm text-muted-foreground", className)}>Model je zdarma – platformě ani autorovi se nic neplatí.</p>;
  }
  const { platform, author } = priceSplit(price, share);
  const authorPct = 100 - share;
  return (
    <div className={cn("space-y-2", className)}>
      <div className="flex h-2.5 overflow-hidden rounded-full bg-muted" aria-hidden>
        <div className="bg-emerald-500" style={{ width: `${authorPct}%` }} />
        <div className="bg-primary" style={{ width: `${share}%` }} />
      </div>
      <div className="flex flex-wrap justify-between gap-x-4 gap-y-1 text-sm">
        <span>
          <span className="inline-block h-2 w-2 rounded-full bg-emerald-500 mr-1.5" />
          Autor dostane <strong>~{fmtCzk(author)}</strong>
        </span>
        <span>
          <span className="inline-block h-2 w-2 rounded-full bg-primary mr-1.5" />
          Platformě dobrovolně <strong>{share} %</strong> ({fmtCzk(platform)})
        </span>
      </div>
      <p className="text-xs text-muted-foreground">
        Platba jde přes Stripe přímo na účet autora. Podíl platformy si autor nastavil sám. Platební poplatky Stripe
        se strhávají zvlášť, takže výsledné částky se mohou o pár korun lišit.
      </p>
    </div>
  );
}

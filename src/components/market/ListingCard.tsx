import { Link } from "react-router-dom";
import { Card } from "@/components/ui/card";
import { Badge } from "@/components/ui/badge";
import { Box, Download, ShoppingCart } from "lucide-react";
import { categoryOf, formatPrice, sellerName, usePreviewUrls, type MarketListing, type SellerProfile } from "@/lib/market";

export function ListingCard({ listing, seller }: { listing: MarketListing; seller?: SellerProfile }) {
  const cat = categoryOf(listing.category);
  const cover = listing.preview_paths[0];
  const urls = usePreviewUrls([cover]);
  return (
    <Link to={`/modely/${listing.id}`} className="group">
      <Card className="glass border-border overflow-hidden h-full flex flex-col hover:border-primary/60 transition-all hover:translate-y-[-3px]">
        <div className="aspect-[4/3] bg-muted/40 relative overflow-hidden">
          {cover && urls[cover] ? (
            <img
              src={urls[cover]}
              alt={listing.title}
              loading="lazy"
              className="h-full w-full object-cover transition-transform duration-300 group-hover:scale-105"
            />
          ) : (
            <div className="h-full w-full grid place-items-center text-muted-foreground">
              <Box className="h-10 w-10" />
            </div>
          )}
          <Badge variant="secondary" className="absolute top-2 left-2 gap-1">
            <cat.icon className="h-3 w-3" /> {cat.short}
          </Badge>
        </div>
        <div className="p-4 flex flex-col flex-1">
          <h3 className="font-display font-bold leading-snug line-clamp-2">{listing.title}</h3>
          <p className="text-xs text-muted-foreground mt-1 truncate">od {sellerName(seller)}</p>
          <div className="mt-auto pt-3 flex items-center justify-between">
            <span className={listing.price_czk === 0 ? "font-bold text-emerald-400" : "font-display font-black text-primary"}>
              {formatPrice(listing.price_czk)}
            </span>
            <span className="text-xs text-muted-foreground flex items-center gap-1">
              {listing.price_czk === 0 ? <Download className="h-3 w-3" /> : <ShoppingCart className="h-3 w-3" />}
              {listing.price_czk === 0 ? listing.downloads : listing.sales}
            </span>
          </div>
        </div>
      </Card>
    </Link>
  );
}

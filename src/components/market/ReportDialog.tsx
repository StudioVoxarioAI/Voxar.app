import { useState } from "react";
import { toast } from "sonner";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { Button } from "@/components/ui/button";
import { Textarea } from "@/components/ui/textarea";
import { useAuth } from "@/contexts/AuthContext";
import { marketDb } from "@/lib/market";

export function ReportDialog({ listingId, open, onOpenChange }: { listingId: string; open: boolean; onOpenChange: (v: boolean) => void }) {
  const { user } = useAuth();
  const [reason, setReason] = useState("");
  const [sending, setSending] = useState(false);

  const send = async () => {
    if (!user) {
      toast.error("Pro nahlášení se prosím přihlas.");
      return;
    }
    const text = reason.trim();
    if (text.length < 3 || text.length > 500) {
      toast.error("Popiš prosím důvod (3–500 znaků).");
      return;
    }
    setSending(true);
    const { error } = await marketDb().from("market_reports").insert({ listing_id: listingId, reporter_id: user.id, reason: text });
    setSending(false);
    if (error) {
      toast.error("Nahlášení se nepodařilo odeslat.");
      return;
    }
    toast.success("Díky! Moderátoři se na model podívají.");
    setReason("");
    onOpenChange(false);
  };

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent>
        <DialogHeader>
          <DialogTitle>Nahlásit model</DialogTitle>
          <DialogDescription>
            Porušuje model pravidla (nevhodný obsah, cizí dílo, podvod, nefunkční soubor)? Napiš nám proč.
          </DialogDescription>
        </DialogHeader>
        <Textarea value={reason} onChange={(e) => setReason(e.target.value)} maxLength={500} rows={4} placeholder="Důvod nahlášení…" />
        <p className="text-xs text-muted-foreground text-right">{reason.length}/500</p>
        <DialogFooter>
          <Button variant="outline" onClick={() => onOpenChange(false)}>Zrušit</Button>
          <Button onClick={send} disabled={sending}>Odeslat nahlášení</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  );
}

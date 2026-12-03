-- Tržiště modelů: bucket s náhledy musí být veřejný (náhledy se ukazují všem na /modely).
-- Při prvním nasazení vznikl bucket jako soukromý, takže veřejné adresy náhledů vracely „Bucket not found“.
-- Web teď náhledy načítá přes podepsané adresy (funguje i bez této změny); veřejný bucket je potřeba pro
-- sdílení odkazů (náhled v SEO / sociálních sítích) a rychlejší načítání z CDN.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('market-previews', 'market-previews', true, 5242880, array['image/png', 'image/jpeg', 'image/webp', 'image/gif'])
on conflict (id) do update set public = true, file_size_limit = 5242880,
  allowed_mime_types = array['image/png', 'image/jpeg', 'image/webp', 'image/gif'];

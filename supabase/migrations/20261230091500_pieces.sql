-- Factures et devis joints : fichiers privés, lisibles seulement par un compte actif, jamais remplacés ni effacés.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('da-pieces', 'da-pieces', false, 15728640, array['application/pdf']);
create policy da_pieces_lire on storage.objects for select to authenticated
  using (bucket_id = 'da-pieces' and (select public.da_ok()));
create policy da_pieces_ajouter on storage.objects for insert to authenticated
  with check (bucket_id = 'da-pieces' and name ~ '^[0-9a-f-]{36}/[0-9a-f-]{36}\.pdf$' and (select public.da_ok()));

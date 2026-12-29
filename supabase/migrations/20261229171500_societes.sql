-- Noms et logos des sociétés : jamais dans la page publique, lus seulement après connexion.
create table public.da_societes (
  ordre integer primary key,
  nom text not null unique,
  logo text not null check (logo ~ '^data:image/(png|jpeg);base64,'),
  largeur integer not null,
  hauteur integer not null
);
alter table public.da_societes enable row level security;
revoke all on public.da_societes from public, anon, authenticated;
grant select on public.da_societes to authenticated;
create policy societe_lire on public.da_societes for select to authenticated using ((select public.da_ok()));

-- Valeurs proposées dans une nouvelle demande
create table public.da_reglages (id boolean primary key default true check (id), modele jsonb not null default '{}');
alter table public.da_reglages enable row level security;
revoke all on public.da_reglages from public, anon, authenticated;
grant select on public.da_reglages to authenticated;
create policy reglages_lire on public.da_reglages for select to authenticated using ((select public.da_ok()));
notify pgrst, 'reload schema';

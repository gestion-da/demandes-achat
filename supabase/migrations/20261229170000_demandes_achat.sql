-- Application « Demandes d'achat » : base indépendante, avec ses propres comptes.
-- Un compte sans profil actif n'a aucun droit, même s'il arrive à se connecter.
create table public.da_profils (
  user_id uuid primary key references auth.users(id) on delete cascade,
  email text not null unique,
  nom text not null,
  role text not null default 'membre' check (role in ('admin','membre')),
  actif boolean not null default true,
  cree_le timestamptz not null default now()
);
alter table public.da_profils enable row level security;
revoke all on public.da_profils from public, anon, authenticated;
grant select on public.da_profils to authenticated;
grant all on public.da_profils to service_role;

create function public.da_ok() returns boolean
language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.da_profils where user_id = (select auth.uid()) and actif)
$$;
create function public.da_admin() returns boolean
language sql stable security definer set search_path to '' as $$
  select exists (select 1 from public.da_profils where user_id = (select auth.uid()) and actif and role = 'admin')
$$;
revoke execute on function public.da_ok(), public.da_admin() from public, anon;
grant execute on function public.da_ok(), public.da_admin() to authenticated;

-- Chacun lit son profil, l'administrateur les lit tous. Les changements passent par la fonction « comptes ».
create policy profil_lire on public.da_profils for select to authenticated
  using (user_id = (select auth.uid()) or (select public.da_admin()));

-- Demandes : tout compte actif les voit et les modifie.
-- Aucune suppression possible : une demande abandonnée passe au statut « Annulée ».
create table public.da_demandes (
  id uuid primary key,
  numero text not null unique check (numero ~ '^DA-\d{4}-\d{3,}$'),
  data jsonb not null check (jsonb_typeof(data) = 'object' and octet_length(data::text) < 300000),
  version integer not null default 1,
  cree_le timestamptz not null default now(),
  cree_par uuid default auth.uid(),
  maj_le timestamptz not null default now(),
  maj_par uuid default auth.uid()
);
alter table public.da_demandes enable row level security;
revoke all on public.da_demandes from public, anon, authenticated;
grant select, insert on public.da_demandes to authenticated;
grant update (data) on public.da_demandes to authenticated;

create policy da_lire on public.da_demandes for select to authenticated using ((select public.da_ok()));
create policy da_creer on public.da_demandes for insert to authenticated with check ((select public.da_ok()));
create policy da_modifier on public.da_demandes for update to authenticated
  using ((select public.da_ok())) with check ((select public.da_ok()));

-- La base tient elle-même la version, la date et l'auteur ; le numéro ne change jamais.
create function public.da_maj() returns trigger
language plpgsql set search_path to '' as $$
begin
  new.data := new.data || jsonb_build_object('numero', new.numero);
  if tg_op = 'UPDATE' then
    new.version := old.version + 1;
    new.maj_le := now();
    new.maj_par := (select auth.uid());
  end if;
  return new;
end $$;
revoke execute on function public.da_maj() from public, anon, authenticated;
create trigger da_maj before insert or update on public.da_demandes for each row execute function public.da_maj();

-- Création avec le numéro suivant de l'année, sans doublon même à deux en même temps.
-- Rappelée avec la même clé (connexion coupée), elle rend la demande déjà créée.
create function public.da_nouvelle(cle uuid, contenu jsonb) returns public.da_demandes
language plpgsql set search_path to '' as $$
declare r public.da_demandes; an text := to_char(now(), 'YYYY'); s integer;
begin
  perform pg_advisory_xact_lock(hashtext('da_demandes'));
  select * into r from public.da_demandes where id = cle;
  if found then return r; end if;
  select coalesce(max(split_part(numero, '-', 3)::integer), 0) + 1 into s
    from public.da_demandes where numero like 'DA-' || an || '-%';
  insert into public.da_demandes (id, numero, data)
    values (cle, 'DA-' || an || '-' || lpad(s::text, greatest(3, length(s::text)), '0'), contenu) returning * into r;
  return r;
end $$;
revoke execute on function public.da_nouvelle(uuid, jsonb) from public, anon;
grant execute on function public.da_nouvelle(uuid, jsonb) to authenticated;
notify pgrst, 'reload schema';

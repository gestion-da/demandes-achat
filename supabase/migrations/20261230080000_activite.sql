-- Journal d'activité : écrit par la base elle-même, lu seulement par les administrateurs.
create table public.da_activite (
  id bigint generated always as identity primary key,
  quand timestamptz not null default now(),
  user_id uuid not null,
  action text not null,
  numero text
);
create index da_activite_user on public.da_activite (user_id, quand desc);
create index da_activite_quand on public.da_activite (quand desc);
alter table public.da_activite enable row level security;
revoke all on public.da_activite from public, anon, authenticated;
grant select on public.da_activite to authenticated;
create policy activite_lire on public.da_activite for select to authenticated using ((select public.da_admin()));

create function public.da_journal() returns trigger
language plpgsql security definer set search_path to '' as $$
declare u uuid := (select auth.uid()); t text := new.data->'hist'->-1->>'t'; x text[] := '{}';
begin
  if u is null then return null; end if;
  if tg_op = 'INSERT' then x := x || 'Demande créée'::text;
  elsif new.data->>'statut' is distinct from old.data->>'statut' then
    x := x || format('Statut : %s → %s', old.data->>'statut', new.data->>'statut');
  elsif new.data - '{hist,maj,numero}'::text[] is distinct from old.data - '{hist,maj,numero}'::text[] then
    x := x || 'Demande modifiée'::text;
  end if;
  if t in ('PDF téléchargé', 'Formulaire Excel téléchargé') then x := x || t; end if;
  insert into public.da_activite (user_id, action, numero) select u, left(a, 200), new.numero from unnest(x) a;
  return null;
end $$;
revoke execute on function public.da_journal() from public, anon, authenticated;
create trigger da_journal after insert or update on public.da_demandes for each row execute function public.da_journal();

-- Ouverture de l'application : une seule ligne par demi-heure, toujours au nom de la personne connectée.
create function public.da_connexion() returns void
language plpgsql security definer set search_path to '' as $$
declare u uuid := (select auth.uid());
begin
  if not (select public.da_ok()) then return; end if;
  if exists (select 1 from public.da_activite where user_id = u and action = 'Connexion' and quand > now() - interval '30 minutes') then return; end if;
  insert into public.da_activite (user_id, action) values (u, 'Connexion');
end $$;
revoke execute on function public.da_connexion() from public, anon;
grant execute on function public.da_connexion() to authenticated;

-- Résumé par personne ; les droits de lecture du journal s'appliquent.
create view public.da_activite_resume with (security_invoker = true) as
  select user_id, max(quand) filter (where action = 'Connexion') as connexion, max(quand) as derniere,
         count(*) filter (where action = 'Demande créée') as creees
  from public.da_activite group by user_id;
revoke all on public.da_activite_resume from public, anon, authenticated;
grant select on public.da_activite_resume to authenticated;

-- Actions déjà inscrites dans l'historique des demandes
insert into public.da_activite (quand, user_id, action, numero)
  select to_timestamp((h->>'d')::bigint / 1000.0), p.user_id, left(h->>'t', 200), d.numero
  from public.da_demandes d, jsonb_array_elements(d.data->'hist') h join public.da_profils p on p.nom = h->>'p' order by 1;
notify pgrst, 'reload schema';

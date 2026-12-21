-- Accès en lecture de l'astreinte en cours pour le carnet « Pasly Astreinte » (code secret, aucune politique : lisible seulement par le serveur)
create table if not exists public.acces_externes (
  nom text primary key,
  jeton text not null,
  created_at timestamptz not null default now()
);
alter table public.acces_externes enable row level security;
revoke all on public.acces_externes from anon, authenticated;
insert into public.acces_externes (nom, jeton) values ('carnet_astreinte', encode(extensions.gen_random_bytes(24), 'hex')) on conflict (nom) do nothing;

-- Réponse à une demande de disponibilité depuis l'email, sans connexion.
-- Un code secret par personne ET par semaine : il ne donne accès à rien
-- d'autre qu'à la réponse de cette personne pour cette semaine.
-- Table lue et écrite uniquement par les fonctions serveur (service_role).
create table if not exists public.reponse_jetons (
  semaine_id uuid not null references public.semaines(id) on delete cascade,
  agent_id uuid not null references public.agents(id) on delete cascade,
  jeton text not null unique default encode(extensions.gen_random_bytes(24), 'hex'),
  created_at timestamptz not null default now(),
  primary key (semaine_id, agent_id)
);
create index if not exists reponse_jetons_agent_id_idx on public.reponse_jetons (agent_id);
alter table public.reponse_jetons enable row level security;
revoke all on public.reponse_jetons from anon, authenticated;
grant select, insert, update, delete on public.reponse_jetons to service_role;

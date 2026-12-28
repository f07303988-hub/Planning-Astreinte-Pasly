-- Structure complète de la base (aucune donnée, aucun secret), pour la recréer sur un projet neuf.
-- À régénérer après chaque modification : select public.exporter_structure();
-- Structure de la base « Astreinte - Pasly » (schéma public), générée le 21/12/2026 à 21:08.
-- À exécuter sur un projet Supabase vide, AVANT de recharger les données du fichier JSON.
-- Prérequis : extensions pg_cron, pg_net, pgcrypto et supabase_vault activées ; secret
-- « cle_service_fonctions » (clé service_role) créé dans le coffre-fort (Vault) ; fonctions
-- serveur du dépôt GitHub déployées, avec leurs secrets BREVO_API_KEY et BREVO_SENDER_EMAIL.
-- Les tables techniques (liens d'agenda, accès externes, clés des alertes, abonnements des
-- téléphones) sont recréées vides : elles ne font pas partie de la sauvegarde des données.
-- Les comptes de connexion sont à recréer depuis l'onglet Agents.

set check_function_bodies = off;

-- [tables]
create table public.agents (
  id uuid default gen_random_uuid() not null,
  nom text not null,
  email text,
  telephone text,
  role text default 'agent'::text not null,
  actif boolean default true not null,
  created_at timestamp with time zone default now() not null,
  eligible_astreinte boolean default true not null,
  peut_gerer_evenements boolean default false not null,
  categorie text default 'elu'::text not null,
  droit_planning_agents text default 'aucun'::text not null
);
create table public.semaines (
  id uuid default gen_random_uuid() not null,
  date_debut date not null,
  date_fin date not null,
  date_limite_dispo date not null,
  statut text default 'ouverte'::text not null,
  created_at timestamp with time zone default now() not null,
  rappel_non_prise_envoye boolean default false not null,
  rappel_48h_envoye boolean default false not null,
  partage_possible boolean default false not null
);
create table public.disponibilites (
  id uuid default gen_random_uuid() not null,
  semaine_id uuid not null,
  agent_id uuid not null,
  niveau text default 'non'::text not null,
  jours text[] default '{}'::text[],
  priorite integer default 2 not null,
  updated_at timestamp with time zone default now() not null
);
create table public.planning (
  id uuid default gen_random_uuid() not null,
  semaine_id uuid not null,
  agent_id uuid not null,
  notifie boolean default false not null,
  updated_at timestamp with time zone default now() not null,
  verrouille boolean default false not null
);
create table public.echanges (
  id uuid default gen_random_uuid() not null,
  semaine_id uuid not null,
  agent_demandeur_id uuid not null,
  agent_cible_id uuid,
  statut text default 'attente'::text not null,
  created_at timestamp with time zone default now() not null,
  date_traitement timestamp with time zone,
  semaine_retour_id uuid
);
create table public.indisponibilites_periodes (
  id uuid default gen_random_uuid() not null,
  agent_id uuid not null,
  date_debut date not null,
  date_fin date not null,
  motif text,
  created_at timestamp with time zone default now() not null,
  disponible_astreinte boolean default false not null
);
create table public.remplacements_jour (
  id uuid default gen_random_uuid() not null,
  semaine_id uuid not null,
  date date not null,
  agent_demandeur_id uuid not null,
  agent_remplacant_id uuid,
  statut text default 'attente'::text not null,
  created_at timestamp with time zone default now() not null,
  date_traitement timestamp with time zone,
  rappel_envoye boolean default false not null,
  partage boolean default false not null
);
create table public.evenements (
  id uuid default gen_random_uuid() not null,
  date date not null,
  heure text,
  intitule text not null,
  lieu text,
  created_at timestamp with time zone default now() not null,
  created_by uuid,
  rappel_24h_envoye boolean default false not null,
  type text default 'autre'::text not null,
  heure_fin text,
  description text,
  publie_reponses boolean default false not null
);
create table public.evenements_agents (
  evenement_id uuid not null,
  agent_id uuid not null
);
create table public.notifications (
  id uuid default gen_random_uuid() not null,
  agent_id uuid not null,
  type text not null,
  message text not null,
  contexte jsonb,
  lue boolean default false not null,
  created_at timestamp with time zone default now() not null
);
create table public.evenements_reponses (
  id uuid default gen_random_uuid() not null,
  evenement_id uuid not null,
  agent_id uuid not null,
  reponse text not null,
  updated_at timestamp with time zone default now() not null
);
create table public.planning_agents (
  id uuid default gen_random_uuid() not null,
  agent_id uuid not null,
  date date not null,
  type text not null,
  heure_debut text,
  heure_fin text,
  pause text,
  lieu text,
  motif text,
  commentaire text,
  remplacant_id uuid,
  created_by uuid,
  updated_by uuid,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null,
  matin_debut text,
  matin_fin text,
  apresmidi_debut text,
  apresmidi_fin text
);
create table public.horaires_recurrents (
  id uuid default gen_random_uuid() not null,
  agent_id uuid not null,
  jour_semaine integer not null,
  heure_debut text,
  heure_fin text,
  pause text,
  lieu text,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null,
  type text default 'travail'::text not null,
  matin_debut text,
  matin_fin text,
  apresmidi_debut text,
  apresmidi_fin text
);
create table public.planning_agents_historique (
  id uuid default gen_random_uuid() not null,
  planning_agent_id uuid,
  agent_id uuid not null,
  action text not null,
  description text not null,
  auteur_id uuid,
  created_at timestamp with time zone default now() not null
);
create table public.agenda_jetons (
  agent_id uuid not null,
  jeton text not null,
  created_at timestamp with time zone default now() not null
);
create table public.rappels_envoyes (
  cle text not null,
  envoye_le timestamp with time zone default now() not null
);
create table public.acces_externes (
  nom text not null,
  jeton text not null,
  created_at timestamp with time zone default now() not null
);
create table public.push_config (
  id integer not null,
  cle_publique text not null,
  cle_privee jsonb not null,
  created_at timestamp with time zone default now() not null
);
create table public.push_abonnements (
  endpoint text not null,
  agent_id uuid not null,
  p256dh text not null,
  auth text not null,
  appareil text,
  created_at timestamp with time zone default now() not null,
  dernier_envoi timestamp with time zone
);
create table public.taches_suivi (
  id bigint generated always as identity not null,
  tache text not null,
  request_id bigint not null,
  lance_le timestamp with time zone default now() not null,
  verifie_le timestamp with time zone,
  resultat text,
  detail text,
  essai integer default 1 not null
);
create table public.reponse_jetons (
  semaine_id uuid not null,
  agent_id uuid not null,
  jeton text default encode(extensions.gen_random_bytes(24), 'hex'::text) not null,
  created_at timestamp with time zone default now() not null
);

-- [cles primaires, unicite, controles]
alter table public.agents add constraint agents_pkey PRIMARY KEY (id);
alter table public.agents add constraint agents_email_key UNIQUE (email);
alter table public.agents add constraint agents_categorie_check CHECK ((categorie = ANY (ARRAY['elu'::text, 'secretariat'::text, 'communal'::text])));
alter table public.agents add constraint agents_droit_planning_agents_check CHECK ((droit_planning_agents = ANY (ARRAY['aucun'::text, 'consultation'::text, 'gestion'::text])));
alter table public.agents add constraint agents_email_format_check CHECK ((email ~* '^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$'::text)) NOT VALID;
alter table public.agents add constraint agents_role_check CHECK ((role = ANY (ARRAY['agent'::text, 'admin'::text, 'lecteur'::text])));
alter table public.semaines add constraint semaines_pkey PRIMARY KEY (id);
alter table public.semaines add constraint semaines_date_debut_key UNIQUE (date_debut);
alter table public.semaines add constraint semaines_fin_check CHECK ((date_fin = (date_debut + 6))) NOT VALID;
alter table public.semaines add constraint semaines_limite_check CHECK ((date_limite_dispo <= date_debut)) NOT VALID;
alter table public.semaines add constraint semaines_lundi_check CHECK ((EXTRACT(dow FROM date_debut) = (1)::numeric)) NOT VALID;
alter table public.semaines add constraint semaines_statut_check CHECK ((statut = ANY (ARRAY['ouverte'::text, 'figee'::text, 'publiee'::text])));
alter table public.disponibilites add constraint disponibilites_pkey PRIMARY KEY (id);
alter table public.disponibilites add constraint disponibilites_semaine_id_agent_id_key UNIQUE (semaine_id, agent_id);
alter table public.disponibilites add constraint disponibilites_niveau_check CHECK ((niveau = ANY (ARRAY['non'::text, 'oui'::text, 'partiel'::text])));
alter table public.disponibilites add constraint disponibilites_priorite_check CHECK (((priorite >= 1) AND (priorite <= 3)));
alter table public.planning add constraint planning_pkey PRIMARY KEY (id);
alter table public.planning add constraint planning_semaine_id_key UNIQUE (semaine_id);
alter table public.echanges add constraint echanges_pkey PRIMARY KEY (id);
alter table public.echanges add constraint echanges_statut_check CHECK ((statut = ANY (ARRAY['attente'::text, 'acceptee'::text, 'refusee'::text])));
alter table public.indisponibilites_periodes add constraint indisponibilites_periodes_pkey PRIMARY KEY (id);
alter table public.indisponibilites_periodes add constraint periode_valide CHECK ((date_fin >= date_debut));
alter table public.remplacements_jour add constraint remplacements_jour_pkey PRIMARY KEY (id);
alter table public.remplacements_jour add constraint remplacements_jour_statut_check CHECK ((statut = ANY (ARRAY['attente'::text, 'acceptee'::text, 'refusee'::text])));
alter table public.evenements add constraint evenements_pkey PRIMARY KEY (id);
alter table public.evenements add constraint evenements_type_check CHECK ((type = ANY (ARRAY['conseil_municipal'::text, 'commission'::text, 'reunion_travail'::text, 'ceremonie'::text, 'manifestation'::text, 'bapteme'::text, 'mariage_pacs'::text, 'autre'::text])));
alter table public.evenements_agents add constraint evenements_agents_pkey PRIMARY KEY (evenement_id, agent_id);
alter table public.notifications add constraint notifications_pkey PRIMARY KEY (id);
alter table public.evenements_reponses add constraint evenements_reponses_pkey PRIMARY KEY (id);
alter table public.evenements_reponses add constraint evenements_reponses_evenement_id_agent_id_key UNIQUE (evenement_id, agent_id);
alter table public.evenements_reponses add constraint evenements_reponses_reponse_check CHECK ((reponse = ANY (ARRAY['present'::text, 'absent'::text])));
alter table public.planning_agents add constraint planning_agents_pkey PRIMARY KEY (id);
alter table public.planning_agents add constraint planning_agents_agent_id_date_key UNIQUE (agent_id, date);
alter table public.planning_agents add constraint planning_agents_type_check CHECK ((type = ANY (ARRAY['travail'::text, 'repos'::text, 'conge'::text, 'absence'::text, 'formation'::text, 'reunion'::text, 'autre'::text])));
alter table public.horaires_recurrents add constraint horaires_recurrents_pkey PRIMARY KEY (id);
alter table public.horaires_recurrents add constraint horaires_recurrents_agent_id_jour_semaine_key UNIQUE (agent_id, jour_semaine);
alter table public.horaires_recurrents add constraint horaires_recurrents_jour_semaine_check CHECK (((jour_semaine >= 1) AND (jour_semaine <= 7)));
alter table public.horaires_recurrents add constraint horaires_recurrents_type_check CHECK ((type = ANY (ARRAY['travail'::text, 'repos'::text])));
alter table public.planning_agents_historique add constraint planning_agents_historique_pkey PRIMARY KEY (id);
alter table public.agenda_jetons add constraint agenda_jetons_pkey PRIMARY KEY (agent_id);
alter table public.agenda_jetons add constraint agenda_jetons_jeton_key UNIQUE (jeton);
alter table public.rappels_envoyes add constraint rappels_envoyes_pkey PRIMARY KEY (cle);
alter table public.acces_externes add constraint acces_externes_pkey PRIMARY KEY (nom);
alter table public.push_config add constraint push_config_pkey PRIMARY KEY (id);
alter table public.push_config add constraint push_config_id_check CHECK ((id = 1));
alter table public.push_abonnements add constraint push_abonnements_pkey PRIMARY KEY (endpoint);
alter table public.taches_suivi add constraint taches_suivi_pkey PRIMARY KEY (id);
alter table public.reponse_jetons add constraint reponse_jetons_pkey PRIMARY KEY (semaine_id, agent_id);
alter table public.reponse_jetons add constraint reponse_jetons_jeton_key UNIQUE (jeton);

-- [cles etrangeres]
alter table public.disponibilites add constraint disponibilites_agent_id_fkey FOREIGN KEY (agent_id) REFERENCES agents(id) ON DELETE CASCADE;
alter table public.disponibilites add constraint disponibilites_semaine_id_fkey FOREIGN KEY (semaine_id) REFERENCES semaines(id) ON DELETE CASCADE;
alter table public.planning add constraint planning_agent_id_fkey FOREIGN KEY (agent_id) REFERENCES agents(id);
alter table public.planning add constraint planning_semaine_id_fkey FOREIGN KEY (semaine_id) REFERENCES semaines(id) ON DELETE CASCADE;
alter table public.echanges add constraint echanges_agent_cible_id_fkey FOREIGN KEY (agent_cible_id) REFERENCES agents(id);
alter table public.echanges add constraint echanges_agent_demandeur_id_fkey FOREIGN KEY (agent_demandeur_id) REFERENCES agents(id);
alter table public.echanges add constraint echanges_semaine_id_fkey FOREIGN KEY (semaine_id) REFERENCES semaines(id) ON DELETE CASCADE;
alter table public.indisponibilites_periodes add constraint indisponibilites_periodes_agent_id_fkey FOREIGN KEY (agent_id) REFERENCES agents(id) ON DELETE CASCADE;
alter table public.remplacements_jour add constraint remplacements_jour_agent_demandeur_id_fkey FOREIGN KEY (agent_demandeur_id) REFERENCES agents(id);
alter table public.remplacements_jour add constraint remplacements_jour_agent_remplacant_id_fkey FOREIGN KEY (agent_remplacant_id) REFERENCES agents(id);
alter table public.remplacements_jour add constraint remplacements_jour_semaine_id_fkey FOREIGN KEY (semaine_id) REFERENCES semaines(id) ON DELETE CASCADE;
alter table public.evenements add constraint evenements_created_by_fkey FOREIGN KEY (created_by) REFERENCES agents(id);
alter table public.evenements_agents add constraint evenements_agents_agent_id_fkey FOREIGN KEY (agent_id) REFERENCES agents(id);
alter table public.evenements_agents add constraint evenements_agents_evenement_id_fkey FOREIGN KEY (evenement_id) REFERENCES evenements(id) ON DELETE CASCADE;
alter table public.notifications add constraint notifications_agent_id_fkey FOREIGN KEY (agent_id) REFERENCES agents(id) ON DELETE CASCADE;
alter table public.evenements_reponses add constraint evenements_reponses_agent_id_fkey FOREIGN KEY (agent_id) REFERENCES agents(id) ON DELETE CASCADE;
alter table public.evenements_reponses add constraint evenements_reponses_evenement_id_fkey FOREIGN KEY (evenement_id) REFERENCES evenements(id) ON DELETE CASCADE;
alter table public.planning_agents add constraint planning_agents_agent_id_fkey FOREIGN KEY (agent_id) REFERENCES agents(id) ON DELETE CASCADE;
alter table public.planning_agents add constraint planning_agents_created_by_fkey FOREIGN KEY (created_by) REFERENCES agents(id);
alter table public.planning_agents add constraint planning_agents_remplacant_id_fkey FOREIGN KEY (remplacant_id) REFERENCES agents(id) ON DELETE SET NULL;
alter table public.planning_agents add constraint planning_agents_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES agents(id);
alter table public.horaires_recurrents add constraint horaires_recurrents_agent_id_fkey FOREIGN KEY (agent_id) REFERENCES agents(id) ON DELETE CASCADE;
alter table public.planning_agents_historique add constraint planning_agents_historique_agent_id_fkey FOREIGN KEY (agent_id) REFERENCES agents(id);
alter table public.planning_agents_historique add constraint planning_agents_historique_auteur_id_fkey FOREIGN KEY (auteur_id) REFERENCES agents(id);
alter table public.planning_agents_historique add constraint planning_agents_historique_planning_agent_id_fkey FOREIGN KEY (planning_agent_id) REFERENCES planning_agents(id) ON DELETE SET NULL;
alter table public.agenda_jetons add constraint agenda_jetons_agent_id_fkey FOREIGN KEY (agent_id) REFERENCES agents(id) ON DELETE CASCADE;
alter table public.push_abonnements add constraint push_abonnements_agent_id_fkey FOREIGN KEY (agent_id) REFERENCES agents(id) ON DELETE CASCADE;
alter table public.reponse_jetons add constraint reponse_jetons_agent_id_fkey FOREIGN KEY (agent_id) REFERENCES agents(id) ON DELETE CASCADE;
alter table public.reponse_jetons add constraint reponse_jetons_semaine_id_fkey FOREIGN KEY (semaine_id) REFERENCES semaines(id) ON DELETE CASCADE;

-- [index]
CREATE INDEX idx_remplacements_semaine_date ON public.remplacements_jour USING btree (semaine_id, date);
CREATE INDEX idx_notifications_agent ON public.notifications USING btree (agent_id, lue, created_at DESC);
CREATE INDEX push_abonnements_agent_idx ON public.push_abonnements USING btree (agent_id);
CREATE INDEX reponse_jetons_agent_id_idx ON public.reponse_jetons USING btree (agent_id);

-- [fonctions]
CREATE OR REPLACE FUNCTION public.accepter_echange(p_echange_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_agent uuid := current_agent_id();
  v_accepteur_nom text;
  v_echange record;
  v_semaine record;
  v_titulaire uuid;
  v_moi record;
  v_nb_annules int;
  v_retour record;
  v_titulaire_retour uuid;
  v_aujourdhui date := (now() at time zone 'Europe/Paris')::date;
begin
  if v_agent is null then
    raise exception 'Agent non identifié ou inactif.';
  end if;

  select * into v_echange from echanges where id = p_echange_id for update;
  if not found then
    raise exception 'Demande introuvable.';
  end if;
  if v_echange.statut <> 'attente' then
    raise exception 'Cette demande n''est plus en attente.';
  end if;

  if v_echange.agent_cible_id is not null then
    if v_echange.agent_cible_id <> v_agent then
      raise exception 'Cette demande ne vous concerne pas.';
    end if;
  else
    if v_echange.agent_demandeur_id = v_agent then
      raise exception 'Vous ne pouvez pas accepter votre propre demande.';
    end if;
    select * into v_moi from agents where id = v_agent;
    if v_moi.role = 'lecteur' then
      raise exception 'Un compte lecteur ne peut pas prendre une astreinte.';
    end if;
    if coalesce(v_moi.eligible_astreinte, true) = false then
      raise exception 'Vous êtes exempté des astreintes.';
    end if;
  end if;

  select agent_id into v_titulaire from planning where semaine_id = v_echange.semaine_id;
  if v_titulaire is distinct from v_echange.agent_demandeur_id then
    update echanges set statut = 'refusee', date_traitement = now() where id = p_echange_id;
    raise exception 'Le planning a changé entre-temps : demande annulée automatiquement.';
  end if;

  select * into v_semaine from semaines where id = v_echange.semaine_id;

  -- Échange contre une semaine : tout est revérifié, puis les deux titulaires
  -- changent dans la même transaction (les deux, ou aucun).
  if v_echange.semaine_retour_id is not null then
    perform 1 from planning where semaine_id in (v_echange.semaine_id, v_echange.semaine_retour_id) order by semaine_id for update;
    select agent_id into v_titulaire from planning where semaine_id = v_echange.semaine_id;
    select agent_id into v_titulaire_retour from planning where semaine_id = v_echange.semaine_retour_id;
    select * into v_retour from semaines where id = v_echange.semaine_retour_id;
    if v_titulaire is distinct from v_echange.agent_demandeur_id or v_titulaire_retour is distinct from v_agent then
      raise exception 'Le planning a changé entre-temps : cet échange n''est plus possible.';
    end if;
    if v_semaine.statut <> 'publiee' or v_retour.statut <> 'publiee'
       or v_semaine.date_debut <= v_aujourdhui or v_retour.date_debut <= v_aujourdhui then
      raise exception 'Une des deux semaines a déjà commencé : cet échange n''est plus possible.';
    end if;
    if exists (select 1 from remplacements_jour where semaine_id in (v_echange.semaine_id, v_echange.semaine_retour_id) and statut = 'acceptee' and partage) then
      raise exception 'Une des deux semaines est partagée entre plusieurs élus : cet échange n''est plus possible.';
    end if;
  end if;

  select count(*) into v_nb_annules from remplacements_jour
    where semaine_id in (v_echange.semaine_id, v_echange.semaine_retour_id) and statut in ('attente', 'acceptee');

  update planning set agent_id = v_agent, updated_at = now() where semaine_id = v_echange.semaine_id;
  if v_echange.semaine_retour_id is not null then
    update planning set agent_id = v_echange.agent_demandeur_id, updated_at = now() where semaine_id = v_echange.semaine_retour_id;
  end if;
  update echanges set statut = 'acceptee', agent_cible_id = v_agent, date_traitement = now() where id = p_echange_id;

  select nom into v_accepteur_nom from agents where id = v_agent;
  insert into notifications (agent_id, type, message, contexte) values (
    v_echange.agent_demandeur_id, 'echange_accepte',
    case when v_echange.semaine_retour_id is null
      then '✅ ' || coalesce(v_accepteur_nom,'Un agent') || ' reprend votre semaine d''astreinte du ' || to_char(v_semaine.date_debut,'DD/MM') || ' au ' || to_char(v_semaine.date_fin,'DD/MM') || '.'
      else '✅ Échange accepté par ' || coalesce(v_accepteur_nom,'un agent') || ' : vous êtes d''astreinte du ' || to_char(v_retour.date_debut,'DD/MM') || ' au ' || to_char(v_retour.date_fin,'DD/MM') ||
        ', et plus du ' || to_char(v_semaine.date_debut,'DD/MM') || ' au ' || to_char(v_semaine.date_fin,'DD/MM') || '.' end,
    jsonb_build_object('semaine_id', v_echange.semaine_id, 'tab', 'planning')
  );

  return json_build_object('ok', true, 'remplacements_annules', v_nb_annules);
end;
$function$;

CREATE OR REPLACE FUNCTION public.accepter_remplacement_jour(p_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_agent uuid := current_agent_id();
  v_accepteur_nom text;
  v_r record;
  v_titulaire uuid;
  v_moi record;
  v_existe int;
begin
  if v_agent is null then
    raise exception 'Agent non identifié ou inactif.';
  end if;

  select * into v_r from remplacements_jour where id = p_id for update;
  if not found then
    raise exception 'Demande introuvable.';
  end if;
  if v_r.statut <> 'attente' then
    raise exception 'Cette demande n''est plus en attente.';
  end if;

  if v_r.agent_remplacant_id is not null then
    if v_r.agent_remplacant_id <> v_agent then
      raise exception 'Cette demande ne vous concerne pas.';
    end if;
  else
    if v_r.agent_demandeur_id = v_agent then
      raise exception 'Vous ne pouvez pas accepter votre propre demande.';
    end if;
    select * into v_moi from agents where id = v_agent;
    if v_moi.role = 'lecteur' then
      raise exception 'Un compte lecteur ne peut pas prendre une astreinte.';
    end if;
    if coalesce(v_moi.eligible_astreinte, true) = false then
      raise exception 'Vous êtes exempté des astreintes.';
    end if;
  end if;

  select agent_id into v_titulaire from planning where semaine_id = v_r.semaine_id;
  if v_titulaire is distinct from v_r.agent_demandeur_id then
    update remplacements_jour set statut = 'refusee', date_traitement = now() where id = p_id;
    raise exception 'Le planning a changé entre-temps : demande annulée automatiquement.';
  end if;

  select count(*) into v_existe from remplacements_jour
    where semaine_id = v_r.semaine_id and date = v_r.date and statut = 'acceptee';
  if v_existe > 0 then
    update remplacements_jour set statut = 'refusee', date_traitement = now() where id = p_id;
    raise exception 'Un remplacement est déjà en place pour ce jour.';
  end if;

  update remplacements_jour set statut = 'acceptee', agent_remplacant_id = v_agent, date_traitement = now() where id = p_id;

  select nom into v_accepteur_nom from agents where id = v_agent;
  insert into notifications (agent_id, type, message, contexte) values (
    v_r.agent_demandeur_id, 'remplacement_accepte',
    '✅ Votre demande de remplacement du ' || to_char(v_r.date,'DD/MM') || ' a été acceptée par ' || coalesce(v_accepteur_nom,'un agent') || '.',
    jsonb_build_object('semaine_id', v_r.semaine_id, 'tab', 'planning')
  );

  return json_build_object('ok', true);
end;
$function$;

CREATE OR REPLACE FUNCTION public.agents_alertes_push()
 RETURNS TABLE(agent_id uuid, nb_appareils integer)
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not is_admin() then raise exception 'Réservé aux administrateurs.'; end if;
  return query select a.agent_id, count(*)::int from push_abonnements a group by a.agent_id;
end $function$;

CREATE OR REPLACE FUNCTION public.agents_dernieres_connexions()
 RETURNS TABLE(agent_id uuid, premiere_connexion timestamp with time zone, derniere_connexion timestamp with time zone)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not is_admin() then
    raise exception 'Réservé à l''administrateur.';
  end if;

  return query
    select a.id, u.created_at, u.last_sign_in_at
    from agents a
    left join auth.users u on lower(u.email) = lower(a.email);
end;
$function$;

CREATE OR REPLACE FUNCTION public.annuler_echange(p_echange_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_agent uuid := current_agent_id();
  v_demandeur_nom text;
  v_echange record;
  v_semaine record;
begin
  if v_agent is null then
    raise exception 'Agent non identifié ou inactif.';
  end if;

  select * into v_echange from echanges where id = p_echange_id for update;
  if not found then
    raise exception 'Demande introuvable.';
  end if;
  if v_echange.agent_demandeur_id <> v_agent then
    raise exception 'Cette demande n''est pas la vôtre.';
  end if;
  if v_echange.statut <> 'attente' then
    raise exception 'Cette demande n''est plus en attente.';
  end if;

  update echanges set statut = 'refusee', date_traitement = now() where id = p_echange_id;

  if v_echange.agent_cible_id is not null then
    select * into v_semaine from semaines where id = v_echange.semaine_id;
    select nom into v_demandeur_nom from agents where id = v_agent;
    insert into notifications (agent_id, type, message, contexte) values (
      v_echange.agent_cible_id, 'demande_annulee',
      '🚫 ' || coalesce(v_demandeur_nom,'Un agent') || ' a annulé sa demande pour la semaine du ' ||
        to_char(v_semaine.date_debut,'DD/MM') || ' au ' || to_char(v_semaine.date_fin,'DD/MM') || '.',
      jsonb_build_object('semaine_id', v_echange.semaine_id, 'tab', 'echanges')
    );
  end if;

  return json_build_object('ok', true);
end;
$function$;

CREATE OR REPLACE FUNCTION public.annuler_remplacement_jour(p_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_agent uuid := current_agent_id();
  v_demandeur_nom text;
  v_r record;
begin
  if v_agent is null then
    raise exception 'Agent non identifié ou inactif.';
  end if;

  select * into v_r from remplacements_jour where id = p_id for update;
  if not found then
    raise exception 'Demande introuvable.';
  end if;
  if v_r.agent_demandeur_id <> v_agent then
    raise exception 'Cette demande n''est pas la vôtre.';
  end if;
  if v_r.statut <> 'attente' then
    raise exception 'Cette demande n''est plus en attente.';
  end if;

  update remplacements_jour set statut = 'refusee', date_traitement = now() where id = p_id;

  if v_r.agent_remplacant_id is not null then
    select nom into v_demandeur_nom from agents where id = v_agent;
    insert into notifications (agent_id, type, message, contexte) values (
      v_r.agent_remplacant_id, 'demande_annulee',
      '🚫 ' || coalesce(v_demandeur_nom,'Un agent') || ' a annulé sa demande de remplacement du ' || to_char(v_r.date,'DD/MM') || '.',
      jsonb_build_object('semaine_id', v_r.semaine_id, 'tab', 'echanges')
    );
  end if;

  return json_build_object('ok', true);
end;
$function$;

CREATE OR REPLACE FUNCTION public.appeler_envoyer_push(p_corps jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_cle text;
begin
  select decrypted_secret into v_cle from vault.decrypted_secrets where name = 'cle_service_fonctions';
  if v_cle is null then return; end if;
  perform net.http_post(
    url := 'https://ayfwjgzdspjkmmurefge.supabase.co/functions/v1/envoyer-push',
    headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v_cle),
    body := p_corps,
    timeout_milliseconds := 30000
  );
exception when others then
  raise warning 'envoyer-push non appelé : %', sqlerrm;
end $function$;

CREATE OR REPLACE FUNCTION public.appeler_notifier_email(p_corps jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_cle text;
begin
  select decrypted_secret into v_cle from vault.decrypted_secrets where name = 'cle_service_fonctions';
  if v_cle is null then return; end if;
  perform net.http_post(
    url := 'https://ayfwjgzdspjkmmurefge.supabase.co/functions/v1/notifier-email',
    headers := jsonb_build_object('Content-Type', 'application/json', 'Authorization', 'Bearer ' || v_cle),
    body := p_corps,
    timeout_milliseconds := 30000
  );
exception when others then
  -- Un souci d'email ne doit jamais bloquer l'échange lui-même.
  raise warning 'notifier-email non appelé : %', sqlerrm;
end $function$;

CREATE OR REPLACE FUNCTION public.appliquer_periodes_nouvelle_semaine()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  insert into disponibilites (semaine_id, agent_id, niveau, jours, priorite)
  select new.id, p.agent_id, case when p.disponible_astreinte then 'oui' else 'non' end, '{}'::text[], 2
  from (
    select distinct on (ip.agent_id) ip.agent_id, ip.disponible_astreinte
    from indisponibilites_periodes ip
    join agents a on a.id = ip.agent_id and a.actif
    where ip.date_debut <= new.date_fin and ip.date_fin >= new.date_debut
    order by ip.agent_id, ip.created_at desc
  ) p
  on conflict (semaine_id, agent_id) do nothing;
  return new;
end
$function$;

CREATE OR REPLACE FUNCTION public.cascade_annulation_remplacements()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_aujourdhui date := (now() at time zone 'Europe/Paris')::date;
  v_nouveau_nom text;
begin
  if TG_OP = 'UPDATE' and OLD.agent_id is distinct from NEW.agent_id then
    select nom into v_nouveau_nom from agents where id = NEW.agent_id;
    -- Remplaçants dont un jour accepté (aujourd'hui ou à venir) est annulé.
    -- Un souci de notification ne doit jamais bloquer le changement lui-même.
    begin
      insert into notifications (agent_id, type, message, contexte)
        select r.agent_remplacant_id, 'remplacement_annule',
               '🚫 Votre remplacement d''astreinte du ' || to_char(r.date,'DD/MM') ||
                 ' est annulé : le titulaire de la semaine a changé (' || coalesce(v_nouveau_nom, 'un autre agent') ||
                 ' assure désormais l''astreinte).',
               jsonb_build_object('semaine_id', NEW.semaine_id, 'tab', 'planning')
        from remplacements_jour r
        join agents a on a.id = r.agent_remplacant_id and a.actif
        where r.semaine_id = NEW.semaine_id and r.statut = 'acceptee' and r.date >= v_aujourdhui
          and r.agent_remplacant_id <> NEW.agent_id;
    exception when others then
      raise warning 'Remplaçants non prévenus : %', sqlerrm;
    end;

    update remplacements_jour
      set statut = 'refusee', date_traitement = now()
      where semaine_id = NEW.semaine_id and statut in ('attente', 'acceptee');
    -- L'échange en cours d'acceptation repasse à « acceptée » juste après,
    -- dans accepter_echange ; les autres demandes de la semaine sont closes.
    update echanges
      set statut = 'refusee', date_traitement = now()
      where (semaine_id = NEW.semaine_id or semaine_retour_id = NEW.semaine_id) and statut = 'attente';
  end if;
  return NEW;
end;
$function$;

CREATE OR REPLACE FUNCTION public.cle_publique_push()
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if current_agent_id() is null then raise exception 'Agent non identifié ou inactif.'; end if;
  return (select cle_publique from push_config where id = 1);
end $function$;

CREATE OR REPLACE FUNCTION public.clore_echanges_semaine_supprimee()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  update echanges set statut = 'refusee', date_traitement = now()
    where semaine_retour_id = old.id and statut = 'attente';
  return null;
end $function$;

CREATE OR REPLACE FUNCTION public.cloturer_remplacements_concurrents()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.statut = 'acceptee' and old.statut is distinct from 'acceptee' then
    begin
      update remplacements_jour
        set statut = 'refusee', date_traitement = now()
        where semaine_id = new.semaine_id and date = new.date
          and statut = 'attente' and id <> new.id;
    exception when others then
      raise warning 'Demandes concurrentes non closes : %', sqlerrm;
    end;
  end if;
  return null;
end;
$function$;

CREATE OR REPLACE FUNCTION public.current_agent_id()
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select id from agents where email = auth.jwt() ->> 'email' and actif = true;
$function$;

CREATE OR REPLACE FUNCTION public.demander_echange(p_semaine_id uuid, p_agent_cible_id uuid DEFAULT NULL::uuid, p_semaine_retour_id uuid DEFAULT NULL::uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_demandeur uuid := current_agent_id();
  v_demandeur_nom text;
  v_semaine record;
  v_titulaire uuid;
  v_cible record;
  v_existe int;
  v_retour record;
  v_aujourdhui date := (now() at time zone 'Europe/Paris')::date;
begin
  if v_demandeur is null then
    raise exception 'Agent non identifié ou inactif.';
  end if;

  select * into v_semaine from semaines where id = p_semaine_id;
  if not found then
    raise exception 'Semaine introuvable.';
  end if;
  if v_semaine.statut <> 'publiee' then
    raise exception 'Cette semaine n''est pas publiée.';
  end if;

  select agent_id into v_titulaire from planning where semaine_id = p_semaine_id;
  if v_titulaire is null or v_titulaire <> v_demandeur then
    raise exception 'Vous n''êtes pas titulaire de cette astreinte.';
  end if;

  select nom into v_demandeur_nom from agents where id = v_demandeur;

  -- Échange contre une semaine précise (sinon : cession, rien n'est rendu).
  if p_semaine_retour_id is not null then
    if p_agent_cible_id is null then
      raise exception 'Pour un échange, choisissez une semaine d''un autre élu.';
    end if;
    select * into v_retour from semaines where id = p_semaine_retour_id;
    if not found or v_retour.statut <> 'publiee' or p_semaine_retour_id = p_semaine_id then
      raise exception 'La semaine demandée en retour n''est pas disponible.';
    end if;
    if v_semaine.date_debut <= v_aujourdhui or v_retour.date_debut <= v_aujourdhui then
      raise exception 'Un échange ne porte que sur des semaines qui n''ont pas commencé.';
    end if;
    if not exists (select 1 from planning where semaine_id = p_semaine_retour_id and agent_id = p_agent_cible_id) then
      raise exception 'Cet élu n''est plus titulaire de la semaine demandée en retour.';
    end if;
  end if;

  if p_agent_cible_id is not null then
    if p_agent_cible_id = v_demandeur then
      raise exception 'Vous ne pouvez pas vous désigner vous-même.';
    end if;

    select * into v_cible from agents where id = p_agent_cible_id and actif = true;
    if not found then
      raise exception 'Agent cible introuvable ou inactif.';
    end if;
    if v_cible.role = 'lecteur' then
      raise exception 'Un compte lecteur ne peut pas prendre une astreinte.';
    end if;
    if coalesce(v_cible.eligible_astreinte, true) = false then
      raise exception 'Cet agent est exempté des astreintes.';
    end if;

    select count(*) into v_existe from echanges
      where semaine_id = p_semaine_id
        and agent_demandeur_id = v_demandeur
        and agent_cible_id = p_agent_cible_id
        and statut = 'attente';
    if v_existe > 0 then
      raise exception 'Une demande est déjà en attente auprès de cet élu pour cette semaine.';
    end if;
  else
    -- Demande ouverte : une seule à la fois par semaine et par demandeur.
    select count(*) into v_existe from echanges
      where semaine_id = p_semaine_id
        and agent_demandeur_id = v_demandeur
        and agent_cible_id is null
        and statut = 'attente';
    if v_existe > 0 then
      raise exception 'Vous avez déjà une demande ouverte en attente pour cette semaine.';
    end if;
  end if;

  insert into echanges (semaine_id, agent_demandeur_id, agent_cible_id, semaine_retour_id)
    values (p_semaine_id, v_demandeur, p_agent_cible_id, p_semaine_retour_id);

  if p_agent_cible_id is not null then
    insert into notifications (agent_id, type, message, contexte) values (
      p_agent_cible_id, 'echange_recu',
      '🔄 ' || coalesce(v_demandeur_nom,'Un agent') || case when p_semaine_retour_id is null
        then ' vous propose de reprendre sa semaine d''astreinte du ' || to_char(v_semaine.date_debut,'DD/MM') || ' au ' || to_char(v_semaine.date_fin,'DD/MM') || '.'
        else ' vous propose un échange : vous prenez sa semaine du ' || to_char(v_semaine.date_debut,'DD/MM') || ' au ' || to_char(v_semaine.date_fin,'DD/MM') ||
          ' et lui donnez la vôtre du ' || to_char(v_retour.date_debut,'DD/MM') || ' au ' || to_char(v_retour.date_fin,'DD/MM') || '.' end,
      jsonb_build_object('semaine_id', p_semaine_id, 'tab', 'echanges')
    );
  end if;
  perform notifier_admins('admin_echange',
    case when p_semaine_retour_id is null then '🔄 Nouvelle demande de cession de ' else '🔄 Nouvelle demande d''échange de ' end || coalesce(v_demandeur_nom,'un agent') || ' pour la semaine du ' ||
      to_char(v_semaine.date_debut,'DD/MM') || ' au ' || to_char(v_semaine.date_fin,'DD/MM') || '.',
    jsonb_build_object('semaine_id', p_semaine_id, 'tab', 'admin-echanges'));

  return json_build_object('ok', true);
end;
$function$;

CREATE OR REPLACE FUNCTION public.demander_remplacement_jour(p_semaine_id uuid, p_date date, p_agent_remplacant_id uuid DEFAULT NULL::uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_demandeur uuid := current_agent_id();
  v_demandeur_nom text;
  v_semaine record;
  v_titulaire uuid;
  v_cible record;
  v_existe int;
begin
  if v_demandeur is null then
    raise exception 'Agent non identifié ou inactif.';
  end if;

  select * into v_semaine from semaines where id = p_semaine_id;
  if not found then
    raise exception 'Semaine introuvable.';
  end if;
  if v_semaine.statut <> 'publiee' then
    raise exception 'Cette semaine n''est pas publiée.';
  end if;
  if p_date < v_semaine.date_debut or p_date > v_semaine.date_fin then
    raise exception 'Cette date n''appartient pas à la semaine choisie.';
  end if;

  select agent_id into v_titulaire from planning where semaine_id = p_semaine_id;
  if v_titulaire is null or v_titulaire <> v_demandeur then
    raise exception 'Vous n''êtes pas titulaire de cette astreinte.';
  end if;

  select count(*) into v_existe from remplacements_jour
    where semaine_id = p_semaine_id and date = p_date and statut = 'acceptee';
  if v_existe > 0 then
    raise exception 'Un remplacement est déjà en place pour ce jour.';
  end if;

  select nom into v_demandeur_nom from agents where id = v_demandeur;

  if p_agent_remplacant_id is not null then
    if p_agent_remplacant_id = v_demandeur then
      raise exception 'Vous ne pouvez pas vous désigner vous-même.';
    end if;
    select * into v_cible from agents where id = p_agent_remplacant_id and actif = true;
    if not found then
      raise exception 'Agent introuvable ou inactif.';
    end if;
    if v_cible.role = 'lecteur' then
      raise exception 'Un compte lecteur ne peut pas prendre une astreinte.';
    end if;
    if coalesce(v_cible.eligible_astreinte, true) = false then
      raise exception 'Cet agent est exempté des astreintes.';
    end if;

    select count(*) into v_existe from remplacements_jour
      where semaine_id = p_semaine_id and date = p_date and agent_demandeur_id = v_demandeur
        and agent_remplacant_id = p_agent_remplacant_id and statut = 'attente';
    if v_existe > 0 then
      raise exception 'Une demande identique est déjà en attente.';
    end if;
  else
    select count(*) into v_existe from remplacements_jour
      where semaine_id = p_semaine_id and date = p_date and agent_demandeur_id = v_demandeur
        and agent_remplacant_id is null and statut = 'attente';
    if v_existe > 0 then
      raise exception 'Vous avez déjà une demande ouverte en attente pour ce jour.';
    end if;
  end if;

  insert into remplacements_jour (semaine_id, date, agent_demandeur_id, agent_remplacant_id)
    values (p_semaine_id, p_date, v_demandeur, p_agent_remplacant_id);

  if p_agent_remplacant_id is not null then
    insert into notifications (agent_id, type, message, contexte) values (
      p_agent_remplacant_id, 'remplacement_recu',
      '🔁 ' || coalesce(v_demandeur_nom,'Un agent') || ' vous demande un remplacement le ' || to_char(p_date,'DD/MM') || '.',
      jsonb_build_object('semaine_id', p_semaine_id, 'tab', 'echanges')
    );
  end if;
  perform notifier_admins('admin_remplacement',
    '🔁 Nouvelle demande de remplacement de ' || coalesce(v_demandeur_nom,'un agent') || ' le ' || to_char(p_date,'DD/MM') || '.',
    jsonb_build_object('semaine_id', p_semaine_id, 'tab', 'admin-echanges'));

  return json_build_object('ok', true);
end;
$function$;

CREATE OR REPLACE FUNCTION public.droit_planning_agents_actuel()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select case
    when (select role from agents where id = current_agent_id()) = 'admin'
      then 'gestion'
    else coalesce(
      (select droit_planning_agents
       from agents
       where id = current_agent_id()),
      'aucun'
    )
  end;
$function$;

CREATE OR REPLACE FUNCTION public.enregistrer_abonnement_push(p_endpoint text, p_p256dh text, p_auth text, p_appareil text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_agent uuid := current_agent_id();
begin
  if v_agent is null then raise exception 'Agent non identifié ou inactif.'; end if;
  if p_endpoint !~ '^https://(fcm\.googleapis\.com|android\.googleapis\.com|updates\.push\.services\.mozilla\.com|[a-z0-9.-]+\.push\.apple\.com|[a-z0-9.-]+\.notify\.windows\.com)/' then
    raise exception 'Service d''alerte non reconnu.';
  end if;
  if length(p_endpoint) > 1000 or length(p_p256dh) > 200 or length(p_auth) > 100 then
    raise exception 'Abonnement invalide.';
  end if;
  insert into push_abonnements (endpoint, agent_id, p256dh, auth, appareil)
    values (p_endpoint, v_agent, p_p256dh, p_auth, left(p_appareil, 200))
  on conflict (endpoint) do update
    set agent_id = excluded.agent_id, p256dh = excluded.p256dh, auth = excluded.auth,
        appareil = excluded.appareil, created_at = now();
end $function$;

CREATE OR REPLACE FUNCTION public.est_jour_ferie(p_date date)
 RETURNS boolean
 LANGUAGE plpgsql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
declare
  y int := extract(year from p_date);
  a int; b int; c int; d int; e int; f int; g int; h int; i int; k int; l int; m int;
  mois int; jour int; paques date;
begin
  if to_char(p_date, 'MM-DD') in ('01-01','05-01','05-08','07-14','08-15','11-01','11-11','12-25') then
    return true;
  end if;
  a := y % 19; b := y / 100; c := y % 100; d := b / 4; e := b % 4;
  f := (b + 8) / 25; g := (b - f + 1) / 3;
  h := (19 * a + b - d - g + 15) % 30;
  i := c / 4; k := c % 4;
  l := (32 + 2 * e + 2 * i - h - k) % 7;
  m := (a + 11 * h + 22 * l) / 451;
  mois := (h + l - 7 * m + 114) / 31;
  jour := ((h + l - 7 * m + 114) % 31) + 1;
  paques := make_date(y, mois, jour);
  return p_date in (paques + 1, paques + 39, paques + 50);
end;
$function$;

CREATE OR REPLACE FUNCTION public.exporter_structure()
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v text;
  r record;
  nl constant text := E'\n';
begin
  v := '-- Structure de la base « Astreinte - Pasly » (schéma public), générée le '
    || to_char(now() at time zone 'Europe/Paris', 'DD/MM/YYYY à HH24:MI') || '.' || nl
    || '-- À exécuter sur un projet Supabase vide, AVANT de recharger les données du fichier JSON.' || nl
    || '-- Prérequis : extensions pg_cron, pg_net, pgcrypto et supabase_vault activées ; secret' || nl
    || '-- « cle_service_fonctions » (clé service_role) créé dans le coffre-fort (Vault) ; fonctions' || nl
    || '-- serveur du dépôt GitHub déployées, avec leurs secrets BREVO_API_KEY et BREVO_SENDER_EMAIL.' || nl
    || '-- Les tables techniques (liens d''agenda, accès externes, clés des alertes, abonnements des' || nl
    || '-- téléphones) sont recréées vides : elles ne font pas partie de la sauvegarde des données.' || nl
    || '-- Les comptes de connexion sont à recréer depuis l''onglet Agents.' || nl || nl
    || 'set check_function_bodies = off;' || nl;

  v := v || nl || '-- [tables]' || nl;
  for r in
    select c.oid, c.relname from pg_class c
    where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' order by c.oid
  loop
    v := v || 'create table public.' || quote_ident(r.relname) || ' (' || nl
      || (select string_agg(
            '  ' || quote_ident(a.attname) || ' ' || format_type(a.atttypid, a.atttypmod)
            || case a.attidentity when 'a' then ' generated always as identity'
                                  when 'd' then ' generated by default as identity' else '' end
            || case when d.adbin is not null and a.attidentity = '' then ' default ' || pg_get_expr(d.adbin, d.adrelid) else '' end
            || case when a.attnotnull then ' not null' else '' end,
            ',' || nl order by a.attnum)
          from pg_attribute a
          left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
          where a.attrelid = r.oid and a.attnum > 0 and not a.attisdropped)
      || nl || ');' || nl;
  end loop;

  v := v || nl || '-- [cles primaires, unicite, controles]' || nl;
  for r in
    select c.relname, k.conname, pg_get_constraintdef(k.oid) as def
    from pg_constraint k join pg_class c on c.oid = k.conrelid
    where k.connamespace = 'public'::regnamespace and k.contype in ('p', 'u', 'c')
    order by c.oid, case k.contype when 'p' then 1 when 'u' then 2 else 3 end, k.conname
  loop
    v := v || 'alter table public.' || quote_ident(r.relname) || ' add constraint ' || quote_ident(r.conname) || ' ' || r.def || ';' || nl;
  end loop;

  v := v || nl || '-- [cles etrangeres]' || nl;
  for r in
    select c.relname, k.conname, pg_get_constraintdef(k.oid) as def
    from pg_constraint k join pg_class c on c.oid = k.conrelid
    where k.connamespace = 'public'::regnamespace and k.contype = 'f'
    order by c.oid, k.conname
  loop
    v := v || 'alter table public.' || quote_ident(r.relname) || ' add constraint ' || quote_ident(r.conname) || ' ' || r.def || ';' || nl;
  end loop;

  v := v || nl || '-- [index]' || nl;
  for r in
    select pg_get_indexdef(i.indexrelid) as def
    from pg_index i join pg_class c on c.oid = i.indrelid
    where c.relnamespace = 'public'::regnamespace
      and not exists (select 1 from pg_constraint k where k.conindid = i.indexrelid)
    order by c.oid, i.indexrelid
  loop
    v := v || r.def || ';' || nl;
  end loop;

  v := v || nl || '-- [fonctions]' || nl;
  for r in
    select pg_get_functiondef(p.oid) as def from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' order by p.proname, p.oid
  loop
    v := v || rtrim(replace(r.def, E'\r', ''), E'\n ') || ';' || nl || nl;
  end loop;

  v := v || '-- [vues]' || nl;
  for r in
    select c.relname, c.reloptions, pg_get_viewdef(c.oid, true) as def from pg_class c
    where c.relnamespace = 'public'::regnamespace and c.relkind = 'v' order by c.oid
  loop
    v := v || 'create view public.' || quote_ident(r.relname)
      || coalesce(' with (' || array_to_string(r.reloptions, ', ') || ')', '')
      || ' as' || nl || r.def || nl;
  end loop;

  v := v || nl || '-- [securite par ligne]' || nl;
  for r in
    select c.relname from pg_class c
    where c.relnamespace = 'public'::regnamespace and c.relkind = 'r' and c.relrowsecurity order by c.oid
  loop
    v := v || 'alter table public.' || quote_ident(r.relname) || ' enable row level security;' || nl;
  end loop;
  for r in
    select * from pg_policies where schemaname = 'public' order by tablename, policyname
  loop
    v := v || 'create policy ' || quote_ident(r.policyname) || ' on public.' || quote_ident(r.tablename)
      || ' as ' || lower(r.permissive) || ' for ' || lower(r.cmd) || ' to ' || array_to_string(r.roles, ', ')
      || coalesce(nl || '  using (' || r.qual || ')', '')
      || coalesce(nl || '  with check (' || r.with_check || ')', '') || ';' || nl;
  end loop;

  v := v || nl || '-- [declencheurs]' || nl;
  for r in
    select pg_get_triggerdef(t.oid) as def
    from pg_trigger t join pg_class c on c.oid = t.tgrelid
    where c.relnamespace = 'public'::regnamespace and not t.tgisinternal
    order by c.oid, t.tgname
  loop
    v := v || r.def || ';' || nl;
  end loop;

  v := v || nl || '-- [droits]' || nl;
  for r in
    select c.relname,
      (select string_agg(lower(g.privilege_type), ', ' order by g.privilege_type)
         from information_schema.role_table_grants g
         where g.table_schema = 'public' and g.table_name = c.relname and g.grantee = 'anon') as anon,
      (select string_agg(lower(g.privilege_type), ', ' order by g.privilege_type)
         from information_schema.role_table_grants g
         where g.table_schema = 'public' and g.table_name = c.relname and g.grantee = 'authenticated') as auth
    from pg_class c
    where c.relnamespace = 'public'::regnamespace and c.relkind in ('r', 'v') order by c.oid
  loop
    v := v || 'revoke all on table public.' || quote_ident(r.relname) || ' from anon, authenticated;' || nl
      || coalesce('grant ' || r.anon || ' on table public.' || quote_ident(r.relname) || ' to anon;' || nl, '')
      || coalesce('grant ' || r.auth || ' on table public.' || quote_ident(r.relname) || ' to authenticated;' || nl, '');
  end loop;
  for r in
    select 'public.' || quote_ident(p.proname) || '(' || pg_get_function_identity_arguments(p.oid) || ')' as sig,
           has_function_privilege('anon', p.oid, 'execute') as anon,
           has_function_privilege('authenticated', p.oid, 'execute') as auth,
           has_function_privilege('service_role', p.oid, 'execute') as service
    from pg_proc p
    where p.pronamespace = 'public'::regnamespace and p.prokind = 'f' order by p.proname, p.oid
  loop
    v := v || 'revoke execute on function ' || r.sig || ' from public, anon, authenticated, service_role;' || nl;
    if r.anon or r.auth or r.service then
      v := v || 'grant execute on function ' || r.sig || ' to '
        || concat_ws(', ', case when r.anon then 'anon' end, case when r.auth then 'authenticated' end, case when r.service then 'service_role' end)
        || ';' || nl;
    end if;
  end loop;

  v := v || nl || '-- [taches programmees]' || nl;
  for r in select jobname, schedule, command from cron.job order by jobname loop
    v := v || 'select cron.schedule(' || quote_literal(r.jobname) || ', ' || quote_literal(r.schedule) || ', ' || quote_literal(r.command) || ');' || nl;
  end loop;

  return v;
end;
$function$;

CREATE OR REPLACE FUNCTION public.generer_proposition_planning()
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_semaine record;
  v_choisi uuid;
  v_agent_prec uuid;
  v_agent_suiv uuid;
  v_crees int := 0;
  v_sans_candidat int := 0;
  v_gardees int := 0;
  v_debut_fenetre date := current_date - 365;
begin
  if not is_admin() then
    raise exception 'Réservé à l''administrateur.';
  end if;

  create temporary table if not exists tmp_plan (semaine_id uuid primary key, agent_id uuid) on commit drop;
  truncate tmp_plan;
  insert into tmp_plan
    select p.semaine_id, p.agent_id
    from planning p
    join semaines s on s.id = p.semaine_id
    where p.agent_id is not null
      and (s.statut = 'publiee' or p.verrouille);

  create temporary table if not exists tmp_counts (agent_id uuid primary key, n int) on commit drop;
  truncate tmp_counts;
  insert into tmp_counts (agent_id, n)
    select a.id, 0 from agents a;

  update tmp_counts tc set n = tc.n + x.jours
    from (
      select tp.agent_id,
             sum((s.date_fin - greatest(s.date_debut, v_debut_fenetre)) + 1
                 + nb_jours_feries(greatest(s.date_debut, v_debut_fenetre), s.date_fin)) as jours
      from tmp_plan tp
      join semaines s on s.id = tp.semaine_id
      where s.date_fin >= v_debut_fenetre
      group by tp.agent_id
    ) x
    where x.agent_id = tc.agent_id;

  update tmp_counts tc set n = tc.n - x.nb
    from (
      select r.agent_demandeur_id as agent_id,
             sum(case when est_jour_ferie(r.date) then 2 else 1 end) as nb
      from remplacements_jour r join semaines s on s.id = r.semaine_id
      where r.statut = 'acceptee' and s.statut = 'publiee' and r.date >= v_debut_fenetre
      group by 1
    ) x
    where x.agent_id = tc.agent_id;

  update tmp_counts tc set n = tc.n + x.nb
    from (
      select r.agent_remplacant_id as agent_id,
             sum(case when est_jour_ferie(r.date) then 2 else 1 end) as nb
      from remplacements_jour r join semaines s on s.id = r.semaine_id
      where r.statut = 'acceptee' and s.statut = 'publiee' and r.date >= v_debut_fenetre
      group by 1
    ) x
    where x.agent_id = tc.agent_id;

  select count(*) into v_gardees
    from planning p join semaines s on s.id = p.semaine_id
    where p.verrouille and s.statut <> 'publiee' and s.date_fin >= current_date;

  for v_semaine in
    select s.*,
      (select count(*) from disponibilites d
         join agents a on a.id = d.agent_id
         where d.semaine_id = s.id and d.niveau = 'oui'
           and a.actif and a.role <> 'lecteur' and coalesce(a.eligible_astreinte, true)
      ) as nb_candidats,
      nb_jours_feries(s.date_debut, s.date_fin) as nb_feries
    from semaines s
    where s.statut <> 'publiee'
      and s.date_fin >= current_date
      and not exists (select 1 from planning p where p.semaine_id = s.id and p.verrouille)
    order by nb_candidats asc, nb_feries desc, s.date_debut asc
  loop
    if v_semaine.nb_candidats = 0 then
      v_sans_candidat := v_sans_candidat + 1;
      continue;
    end if;

    v_agent_prec := null;
    v_agent_suiv := null;
    v_choisi := null;

    select tp.agent_id into v_agent_prec
      from semaines sp join tmp_plan tp on tp.semaine_id = sp.id
      where sp.date_debut = v_semaine.date_debut - 7;

    select tp.agent_id into v_agent_suiv
      from semaines sn join tmp_plan tp on tp.semaine_id = sn.id
      where sn.date_debut = v_semaine.date_debut + 7;

    select d.agent_id into v_choisi
      from disponibilites d
      join agents a on a.id = d.agent_id
      join tmp_counts tc on tc.agent_id = d.agent_id
      where d.semaine_id = v_semaine.id and d.niveau = 'oui'
        and a.actif and a.role <> 'lecteur' and coalesce(a.eligible_astreinte, true)
        and d.agent_id is distinct from v_agent_prec
        and d.agent_id is distinct from v_agent_suiv
      order by tc.n + (coalesce(d.priorite, 2) - 2) * 7 asc,
               coalesce(d.priorite, 2) asc,
               tc.n asc,
               a.nom asc
      limit 1;

    if v_choisi is null then
      select d.agent_id into v_choisi
        from disponibilites d
        join agents a on a.id = d.agent_id
        join tmp_counts tc on tc.agent_id = d.agent_id
        where d.semaine_id = v_semaine.id and d.niveau = 'oui'
          and a.actif and a.role <> 'lecteur' and coalesce(a.eligible_astreinte, true)
        order by tc.n + (coalesce(d.priorite, 2) - 2) * 7 asc,
                 coalesce(d.priorite, 2) asc,
                 tc.n asc,
                 a.nom asc
        limit 1;
    end if;

    insert into planning (semaine_id, agent_id, verrouille, updated_at)
      values (v_semaine.id, v_choisi, false, now())
    on conflict (semaine_id) do update
      set agent_id = excluded.agent_id, verrouille = false, updated_at = now();

    insert into tmp_plan (semaine_id, agent_id) values (v_semaine.id, v_choisi)
      on conflict (semaine_id) do update set agent_id = excluded.agent_id;

    update tmp_counts
      set n = n + (v_semaine.date_fin - greatest(v_semaine.date_debut, v_debut_fenetre)) + 1
              + nb_jours_feries(greatest(v_semaine.date_debut, v_debut_fenetre), v_semaine.date_fin)
      where agent_id = v_choisi;

    v_crees := v_crees + 1;
  end loop;

  return json_build_object('ok', true, 'crees', v_crees, 'sans_candidat', v_sans_candidat, 'gardees', v_gardees);
end;
$function$;

CREATE OR REPLACE FUNCTION public.is_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (
    select 1 from agents
    where email = auth.jwt() ->> 'email' and role = 'admin' and actif = true
  );
$function$;

CREATE OR REPLACE FUNCTION public.libelle_evenement(e evenements)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select e.intitule || ', le ' || to_char(e.date, 'DD/MM')
    || coalesce(' à ' || nullif(e.heure, ''), '')
    || coalesce(' (' || nullif(e.lieu, '') || ')', '');
$function$;

CREATE OR REPLACE FUNCTION public.nb_jours_feries(p_debut date, p_fin date)
 RETURNS integer
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select count(*)::int
  from generate_series(p_debut, p_fin, interval '1 day') g(j)
  where est_jour_ferie(g.j::date);
$function$;

CREATE OR REPLACE FUNCTION public.nettoyer_mes_notifications()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_agent uuid := current_agent_id();
begin
  if v_agent is null then return; end if;
  delete from notifications
    where agent_id = v_agent
      and lue = true
      and (
        (type = 'admin_disponibilite' and created_at < now() - interval '7 days')
        or
        (type <> 'admin_disponibilite' and created_at < now() - interval '30 days')
      );
end;
$function$;

CREATE OR REPLACE FUNCTION public.normaliser_email_agent()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  if new.email is not null then
    new.email := lower(btrim(new.email));
  end if;
  return new;
end
$function$;

CREATE OR REPLACE FUNCTION public.notifier_admins(p_type text, p_message text, p_contexte jsonb DEFAULT NULL::jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  insert into notifications (agent_id, type, message, contexte)
    select id, p_type, p_message, p_contexte from agents where role = 'admin' and actif = true;
end;
$function$;

CREATE OR REPLACE FUNCTION public.notifier_disponibilite_oui()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_nom text; v_semaine record; v_periode text;
begin
  if (new.niveau = 'oui' and (tg_op = 'INSERT' or old.niveau is distinct from new.niveau))
     or (new.niveau = 'partiel' and (tg_op = 'INSERT' or old.niveau is distinct from new.niveau or old.jours is distinct from new.jours)) then
    select nom into v_nom from agents where id = new.agent_id;
    select * into v_semaine from semaines where id = new.semaine_id;
    if v_semaine.id is not null then
      v_periode := 'la semaine du ' || to_char(v_semaine.date_debut,'DD/MM') || ' au ' || to_char(v_semaine.date_fin,'DD/MM') || '.';
      perform notifier_admins('admin_disponibilite',
        case when new.niveau = 'oui' then '🟢 ' || coalesce(v_nom, 'Un agent') || ' s''est déclaré(e) disponible pour ' || v_periode
          else '🟡 ' || coalesce(v_nom, 'Un agent') || ' est disponible certains jours (' ||
            (select string_agg(to_char(j::date,'DD/MM'), ', ' order by j) from unnest(new.jours) j) || ') pour ' || v_periode end,
        jsonb_build_object('semaine_id', new.semaine_id, 'tab', 'admin-planning'));
    end if;
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.obtenir_jeton_agenda()
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare v_agent uuid := current_agent_id(); v_jeton text;
begin
  if v_agent is null then raise exception 'Agent non identifié ou inactif.'; end if;
  select jeton into v_jeton from agenda_jetons where agent_id = v_agent;
  if v_jeton is null then
    v_jeton := encode(gen_random_bytes(24), 'hex');
    insert into agenda_jetons (agent_id, jeton) values (v_agent, v_jeton);
  end if;
  return v_jeton;
end $function$;

CREATE OR REPLACE FUNCTION public.partager_semaine(p_semaine_id uuid, p_jours jsonb)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_jour date := (now() at time zone 'Europe/Paris')::date;
  v_s record; v_ancien uuid; v_titulaire uuid; v_nb int; v_periode text; v_noms text; r record;
begin
  if not is_admin() then raise exception 'Réservé à l''administrateur.'; end if;
  select * into v_s from semaines where id = p_semaine_id for update;
  if not found then raise exception 'Semaine introuvable.'; end if;
  if v_s.date_fin < v_jour then raise exception 'Cette semaine d''astreinte est déjà terminée.'; end if;
  if p_jours is null or jsonb_typeof(p_jours) <> 'object' then raise exception 'Répartition invalide.'; end if;
  if v_s.statut = 'publiee' then
    select agent_id into v_ancien from planning where semaine_id = p_semaine_id for update;
  end if;

  drop table if exists tmp_partage;
  create temporary table tmp_partage on commit drop as
    select d::date as jour, (p_jours ->> to_char(d, 'YYYY-MM-DD'))::uuid as agent_id,
      coalesce((select x.agent_remplacant_id from remplacements_jour x
                where x.semaine_id = p_semaine_id and x.date = d::date and x.statut = 'acceptee' and v_ancien is not null limit 1), v_ancien) as avant
    from generate_series(v_s.date_debut::timestamp, v_s.date_fin::timestamp, interval '1 day') d;

  if exists (select 1 from tmp_partage where agent_id is null) then raise exception 'Choisissez un élu pour chaque jour.'; end if;
  if exists (select 1 from tmp_partage where jour < v_jour and avant is not null and agent_id <> avant) then
    raise exception 'Un jour déjà passé ne peut plus être modifié.';
  end if;
  if exists (select 1 from tmp_partage t left join agents a on a.id = t.agent_id
             where (t.jour >= v_jour or t.avant is null)
               and (a.id is null or not a.actif or a.role = 'lecteur' or coalesce(a.eligible_astreinte, true) = false)) then
    raise exception 'Un des élus choisis ne peut pas prendre d''astreinte.';
  end if;

  -- Titulaire : inchangé s'il garde au moins un jour ou si la semaine a commencé ;
  -- sinon, l'élu qui a le plus de jours (à égalité, celui qui commence).
  if v_ancien is not null and (v_s.date_debut < v_jour or exists (select 1 from tmp_partage where agent_id = v_ancien)) then
    v_titulaire := v_ancien;
  else
    select agent_id into v_titulaire from tmp_partage group by agent_id order by count(*) desc, min(jour) limit 1;
  end if;

  -- Demandes en cours : sans objet, la répartition vient d'être décidée.
  update echanges set statut = 'refusee', date_traitement = now() where semaine_id = p_semaine_id and statut = 'attente';
  update remplacements_jour x set statut = 'refusee', date_traitement = now()
    where x.semaine_id = p_semaine_id and (x.statut = 'attente'
      or (x.statut = 'acceptee' and (v_ancien is distinct from v_titulaire
          or exists (select 1 from tmp_partage t where t.jour = x.date and t.agent_id <> x.agent_remplacant_id))));

  insert into planning (semaine_id, agent_id, notifie, verrouille, updated_at)
    values (p_semaine_id, v_titulaire, true, true, now())
  on conflict (semaine_id) do update set agent_id = excluded.agent_id, notifie = true, verrouille = true, updated_at = now();
  update semaines set statut = 'publiee' where id = p_semaine_id;

  insert into remplacements_jour (semaine_id, date, agent_demandeur_id, agent_remplacant_id, statut, date_traitement, partage)
    select p_semaine_id, t.jour, v_titulaire, t.agent_id, 'acceptee', now(), true
    from tmp_partage t
    where t.agent_id <> v_titulaire
      and not exists (select 1 from remplacements_jour x where x.semaine_id = p_semaine_id and x.date = t.jour and x.statut = 'acceptee');

  v_periode := 'semaine du ' || to_char(v_s.date_debut,'DD/MM') || ' au ' || to_char(v_s.date_fin,'DD/MM');
  -- Prévenir ceux dont les jours changent…
  for r in
    select agent_id, count(*) as nb, string_agg(to_char(jour,'DD/MM'), ', ' order by jour) as jours
    from tmp_partage where jour >= v_jour group by agent_id
    having bool_or(avant is distinct from agent_id)
        or count(*) <> (select count(*) from tmp_partage t2 where t2.jour >= v_jour and t2.avant = tmp_partage.agent_id)
  loop
    insert into notifications (agent_id, type, message, contexte) values (r.agent_id, 'astreinte_publiee',
      '📅 Vous êtes d''astreinte ' || case when r.nb = 1 then 'le ' else 'les ' end || r.jours || ' (' || v_periode || ').',
      jsonb_build_object('semaine_id', p_semaine_id, 'tab', 'planning'));
  end loop;
  -- … et ceux qui n'en ont plus aucun (email envoyé par le déclencheur existant).
  insert into notifications (agent_id, type, message, contexte)
    select distinct t.avant, 'astreinte_retiree',
      '↩️ Vous n''êtes plus d''astreinte pour la ' || v_periode || ' (changement décidé par l''administrateur).',
      jsonb_build_object('semaine_id', p_semaine_id, 'tab', 'planning')
    from tmp_partage t join agents a on a.id = t.avant and a.actif
    where t.jour >= v_jour and not exists (select 1 from tmp_partage t2 where t2.jour >= v_jour and t2.agent_id = t.avant);

  select count(distinct agent_id) into v_nb from tmp_partage;
  select string_agg(nom, ', ' order by nom) into v_noms from agents where id in (select agent_id from tmp_partage);
  return json_build_object('ok', true, 'nb_elus', v_nb, 'noms', v_noms);
end $function$;

CREATE OR REPLACE FUNCTION public.peut_gerer_evenements()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (
    select 1 from agents
    where email = auth.jwt() ->> 'email' and actif = true
      and (role = 'admin' or peut_gerer_evenements = true)
  );
$function$;

CREATE OR REPLACE FUNCTION public.publier_planning(p_semaine_id uuid, p_agent_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_semaine record;
  v_agent record;
begin
  if not is_admin() then
    raise exception 'Réservé à l''administrateur.';
  end if;

  select * into v_semaine from semaines where id = p_semaine_id for update;
  if not found then
    raise exception 'Semaine introuvable.';
  end if;

  select * into v_agent from agents where id = p_agent_id;
  if not found then
    raise exception 'Agent introuvable.';
  end if;

  -- Le déclencheur trg_verifier_agent_eligible s'applique ici aussi :
  -- si l'agent n'est pas éligible, l'insertion échoue et TOUTE la
  -- transaction est annulée (y compris si le statut de la semaine
  -- avait déjà été modifié plus haut).
  insert into planning (semaine_id, agent_id, notifie, updated_at)
    values (p_semaine_id, p_agent_id, true, now())
  on conflict (semaine_id) do update
    set agent_id = excluded.agent_id, notifie = true, updated_at = now();

  update semaines set statut = 'publiee' where id = p_semaine_id;

  insert into notifications (agent_id, type, message, contexte) values (
    p_agent_id, 'astreinte_publiee',
    '📅 Une nouvelle astreinte a été publiée pour vous : semaine du ' ||
      to_char(v_semaine.date_debut,'DD/MM') || ' au ' || to_char(v_semaine.date_fin,'DD/MM') || '.',
    jsonb_build_object('semaine_id', p_semaine_id, 'tab', 'planning')
  );

  return json_build_object(
    'ok', true,
    'agent_nom', v_agent.nom,
    'agent_email', v_agent.email,
    'semaine_debut', v_semaine.date_debut,
    'semaine_fin', v_semaine.date_fin
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.reaffecter_astreinte(p_semaine_id uuid, p_agent_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_moi uuid := current_agent_id();
  v_aujourdhui date := (now() at time zone 'Europe/Paris')::date;
  v_semaine record;
  v_ancien uuid;
  v_ancien_nom text;
  v_ancien_actif boolean;
  v_nouveau record;
  v_periode text;
  v_nb_remplacants int := 0;
begin
  if not is_admin() then
    raise exception 'Réservé à l''administrateur.';
  end if;

  select * into v_semaine from semaines where id = p_semaine_id for update;
  if not found then
    raise exception 'Semaine introuvable.';
  end if;
  if v_semaine.statut <> 'publiee' then
    raise exception 'Cette semaine n''est pas publiée : choisissez l''agent dans la liste puis publiez-la.';
  end if;
  if v_semaine.date_fin < v_aujourdhui then
    raise exception 'Cette semaine d''astreinte est déjà terminée.';
  end if;

  select agent_id into v_ancien from planning where semaine_id = p_semaine_id for update;
  if not found then
    raise exception 'Cette semaine n''a pas de titulaire.';
  end if;
  if v_ancien = p_agent_id then
    raise exception 'Cet agent est déjà le titulaire de cette semaine.';
  end if;

  select * into v_nouveau from agents where id = p_agent_id;
  if not found then
    raise exception 'Agent introuvable.';
  end if;
  select nom, actif into v_ancien_nom, v_ancien_actif from agents where id = v_ancien;

  v_periode := 'semaine du ' || to_char(v_semaine.date_debut,'DD/MM') || ' au ' || to_char(v_semaine.date_fin,'DD/MM');

  -- Remplaçants d'un jour déjà acceptés (aujourd'hui ou à venir) : comptés ici,
  -- prévenus par le déclencheur cascade_annulation_remplacements.
  select count(*) into v_nb_remplacants
    from remplacements_jour r
    join agents a on a.id = r.agent_remplacant_id and a.actif
    where r.semaine_id = p_semaine_id and r.statut = 'acceptee' and r.date >= v_aujourdhui
      and r.agent_remplacant_id <> p_agent_id;

  update planning set agent_id = p_agent_id, notifie = true, updated_at = now()
    where semaine_id = p_semaine_id;

  if p_agent_id is distinct from v_moi then
    insert into notifications (agent_id, type, message, contexte) values (
      p_agent_id, 'astreinte_publiee',
      '📅 Vous êtes désormais d''astreinte pour la ' || v_periode || ' (changement décidé par l''administrateur).',
      jsonb_build_object('semaine_id', p_semaine_id, 'tab', 'planning')
    );
  end if;

  if coalesce(v_ancien_actif, false) and v_ancien is distinct from v_moi then
    insert into notifications (agent_id, type, message, contexte) values (
      v_ancien, 'astreinte_retiree',
      '↩️ Vous n''êtes plus d''astreinte pour la ' || v_periode || ' : ' || v_nouveau.nom ||
        ' l''assure à votre place (changement décidé par l''administrateur).',
      jsonb_build_object('semaine_id', p_semaine_id, 'tab', 'planning')
    );
  end if;

  return json_build_object(
    'ok', true,
    'ancien_nom', v_ancien_nom,
    'nouveau_nom', v_nouveau.nom,
    'remplacants_prevenus', v_nb_remplacants
  );
end;
$function$;

CREATE OR REPLACE FUNCTION public.refuser_echange(p_echange_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_agent uuid := current_agent_id();
  v_echange record;
  v_semaine record;
begin
  if v_agent is null then
    raise exception 'Agent non identifié ou inactif.';
  end if;

  select * into v_echange from echanges where id = p_echange_id for update;
  if not found then
    raise exception 'Demande introuvable.';
  end if;
  if v_echange.statut <> 'attente' then
    raise exception 'Cette demande n''est plus en attente.';
  end if;
  if v_echange.agent_cible_id <> v_agent then
    raise exception 'Cette demande ne vous concerne pas.';
  end if;

  update echanges set statut = 'refusee', date_traitement = now() where id = p_echange_id;

  select * into v_semaine from semaines where id = v_echange.semaine_id;
  insert into notifications (agent_id, type, message, contexte) values (
    v_echange.agent_demandeur_id, 'echange_refuse',
    '❌ Votre demande pour la semaine du ' || to_char(v_semaine.date_debut,'DD/MM') || ' au ' ||
      to_char(v_semaine.date_fin,'DD/MM') || ' a été refusée.',
    jsonb_build_object('semaine_id', v_echange.semaine_id, 'tab', 'echanges')
  );

  return json_build_object('ok', true);
end;
$function$;

CREATE OR REPLACE FUNCTION public.refuser_echange_semaine_partagee()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.statut = 'attente' and exists (select 1 from remplacements_jour where semaine_id in (new.semaine_id, new.semaine_retour_id) and statut = 'acceptee' and partage) then
    raise exception 'Cette semaine est partagée entre plusieurs élus : demandez un remplacement jour par jour, ou contactez l''administrateur.';
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.refuser_remplacement_jour(p_id uuid)
 RETURNS json
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_agent uuid := current_agent_id();
  v_r record;
begin
  if v_agent is null then
    raise exception 'Agent non identifié ou inactif.';
  end if;

  select * into v_r from remplacements_jour where id = p_id for update;
  if not found then
    raise exception 'Demande introuvable.';
  end if;
  if v_r.statut <> 'attente' then
    raise exception 'Cette demande n''est plus en attente.';
  end if;
  if v_r.agent_remplacant_id <> v_agent then
    raise exception 'Cette demande ne vous concerne pas.';
  end if;

  update remplacements_jour set statut = 'refusee', date_traitement = now() where id = p_id;

  insert into notifications (agent_id, type, message, contexte) values (
    v_r.agent_demandeur_id, 'remplacement_refuse',
    '❌ Votre demande de remplacement du ' || to_char(v_r.date,'DD/MM') || ' a été refusée.',
    jsonb_build_object('semaine_id', v_r.semaine_id, 'tab', 'echanges')
  );

  return json_build_object('ok', true);
end;
$function$;

CREATE OR REPLACE FUNCTION public.refuser_reponse_semaine_close()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_ligne disponibilites; v_s record;
begin
  if tg_op = 'DELETE' then v_ligne := old; else v_ligne := new; end if;
  if current_agent_id() is null or is_admin() then return v_ligne; end if;
  -- Changer la semaine d'une réponse existante contournerait le contrôle.
  if tg_op = 'UPDATE' and new.semaine_id <> old.semaine_id then
    raise exception 'La semaine d''une réponse ne peut pas être changée.';
  end if;
  select statut, date_fin into v_s from semaines where id = v_ligne.semaine_id;
  if found and v_s.statut <> 'ouverte' then
    raise exception 'Cette semaine est déjà publiée : pour un changement, demandez un échange ou contactez la mairie.';
  elsif found and v_s.date_fin < (now() at time zone 'Europe/Paris')::date then
    raise exception 'Cette semaine est passée.';
  end if;
  return v_ligne;
end $function$;

CREATE OR REPLACE FUNCTION public.regenerer_jeton_agenda()
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
declare v_agent uuid := current_agent_id(); v_jeton text := encode(gen_random_bytes(24), 'hex');
begin
  if v_agent is null then raise exception 'Agent non identifié ou inactif.'; end if;
  insert into agenda_jetons (agent_id, jeton) values (v_agent, v_jeton)
    on conflict (agent_id) do update set jeton = excluded.jeton, created_at = now();
  return v_jeton;
end $function$;

CREATE OR REPLACE FUNCTION public.reinitialiser_rappel_astreinte()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.agent_id is distinct from old.agent_id then
    update semaines set rappel_48h_envoye = false where id = new.semaine_id;
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.reinitialiser_rappel_evenement()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  if new.date is distinct from old.date then
    new.rappel_24h_envoye := false;
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.supprimer_abonnement_push(p_endpoint text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  delete from push_abonnements where endpoint = p_endpoint and agent_id = current_agent_id();
end $function$;

CREATE OR REPLACE FUNCTION public.tester_alerte_push()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_agent uuid := current_agent_id();
begin
  if v_agent is null then raise exception 'Agent non identifié ou inactif.'; end if;
  if exists (select 1 from notifications
             where agent_id = v_agent and type = 'test_push' and created_at > now() - interval '1 minute') then
    raise exception 'Un test vient d''être envoyé : patientez une minute avant de recommencer.';
  end if;
  insert into notifications (agent_id, type, message)
    values (v_agent, 'test_push', '🔔 Test réussi : les alertes fonctionnent sur ce téléphone.');
end $function$;

CREATE OR REPLACE FUNCTION public.trg_email_demande_ouverte()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_nom text; v_message text; v_type text;
begin
  select nom into v_nom from agents where id = new.agent_demandeur_id;
  if tg_table_name = 'echanges' then
    perform appeler_notifier_email(jsonb_build_object('echange_ouvert_id', new.id));
    v_type := 'echange_ouvert';
    select '🔄 ' || coalesce(v_nom, 'Un agent') || ' cherche quelqu''un pour reprendre sa semaine d''astreinte du '
           || to_char(s.date_debut, 'DD/MM') || ' au ' || to_char(s.date_fin, 'DD/MM') || '.'
      into v_message from semaines s where s.id = new.semaine_id;
  else
    perform appeler_notifier_email(jsonb_build_object('remplacement_ouvert_id', new.id));
    v_type := 'remplacement_ouvert';
    v_message := '🔁 ' || coalesce(v_nom, 'Un agent') || ' cherche un remplaçant pour l''astreinte du '
                 || to_char(new.date, 'DD/MM') || '.';
  end if;

  insert into notifications (agent_id, type, message, contexte)
  select a.id, v_type, v_message, jsonb_build_object('tab', 'echanges', 'semaine_id', new.semaine_id)
  from agents a
  where a.actif and a.id <> new.agent_demandeur_id
    and a.role <> 'lecteur' and a.eligible_astreinte is not false
    and coalesce(a.categorie, 'elu') <> 'communal';
  return null;
end $function$;

CREATE OR REPLACE FUNCTION public.trg_email_disponible_semaine_proche()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_jour date := (now() at time zone 'Europe/Paris')::date;
begin
  if exists (
    select 1 from semaines s
    where s.id = (new.contexte->>'semaine_id')::uuid
      and s.statut <> 'publiee' and s.date_fin >= v_jour and s.date_debut <= v_jour + 15
  ) then
    perform appeler_notifier_email(jsonb_build_object('notification_id', new.id));
  end if;
  return null;
exception when others then
  -- Un problème d'envoi ne doit jamais empêcher l'enregistrement de la réponse.
  raise warning 'Email de disponibilité non demandé : %', sqlerrm;
  return null;
end $function$;

CREATE OR REPLACE FUNCTION public.trg_email_notification()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform appeler_notifier_email(jsonb_build_object('notification_id', new.id));
  return null;
end $function$;

CREATE OR REPLACE FUNCTION public.trg_notifier_annulation_evenement()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_moi uuid := current_agent_id();
begin
  if old.date >= current_date then
    insert into notifications (agent_id, type, message, contexte)
    select l.agent_id, 'evenement_annule', '❌ Annulé : ' || libelle_evenement(old) || '.',
           jsonb_build_object('tab', 'planning')
    from evenements_agents l join agents a on a.id = l.agent_id and a.actif
    where l.evenement_id = old.id and l.agent_id is distinct from v_moi;
  end if;
  return old;
end $function$;

CREATE OR REPLACE FUNCTION public.trg_notifier_changement_evenement()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_moi uuid := current_agent_id();
begin
  if new.date is not distinct from old.date and new.heure is not distinct from old.heure then return null; end if;
  if new.date < current_date then return null; end if;
  insert into notifications (agent_id, type, message, contexte)
  select l.agent_id, 'evenement_modifie',
         '🕒 Changement : ' || libelle_evenement(new) || ' — au lieu du ' || to_char(old.date, 'DD/MM')
           || coalesce(' à ' || nullif(old.heure, ''), '') || '.',
         jsonb_build_object('tab', 'planning', 'evenement_id', new.id)
  from evenements_agents l join agents a on a.id = l.agent_id and a.actif
  where l.evenement_id = new.id and l.agent_id is distinct from v_moi;
  return null;
end $function$;

CREATE OR REPLACE FUNCTION public.trg_notifier_designation_evenement()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_ev evenements; v_moi uuid := current_agent_id();
begin
  select * into v_ev from evenements where id = new.evenement_id;
  if v_ev.id is null or v_ev.date < current_date then return null; end if;
  if new.agent_id = v_moi then return null; end if;                       -- pas de notification à soi-même
  if not exists (select 1 from agents where id = new.agent_id and actif) then return null; end if;
  if exists (select 1 from notifications where agent_id = new.agent_id and type = 'evenement_designe'
             and contexte->>'evenement_id' = new.evenement_id::text) then return null; end if;  -- déjà prévenu
  insert into notifications (agent_id, type, message, contexte) values (
    new.agent_id, 'evenement_designe',
    '📅 Vous êtes désigné(e) : ' || libelle_evenement(v_ev) || '.',
    jsonb_build_object('tab', case when v_ev.publie_reponses then 'dispos' else 'planning' end,
                       'evenement_id', v_ev.id)
  );
  return null;
end $function$;

CREATE OR REPLACE FUNCTION public.trg_push_notification()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.type = 'admin_disponibilite' then return null; end if;
  if exists (select 1 from push_abonnements where agent_id = new.agent_id) then
    perform appeler_envoyer_push(jsonb_build_object('notification_id', new.id));
  end if;
  return null;
end $function$;

CREATE OR REPLACE FUNCTION public.verifier_agent_eligible_planning()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_role text;
  v_eligible boolean;
  v_actif boolean;
begin
  select role, eligible_astreinte, actif into v_role, v_eligible, v_actif
  from agents where id = new.agent_id;

  if v_role is null then
    raise exception 'Agent introuvable.';
  end if;
  if not v_actif then
    raise exception 'Cet agent est désactivé et ne peut pas être assigné à une astreinte.';
  end if;
  if v_role = 'lecteur' then
    raise exception 'Un compte lecteur ne peut pas être assigné à une astreinte.';
  end if;
  if coalesce(v_eligible, true) = false then
    raise exception 'Cet agent est exempté des astreintes.';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.verifier_agent_eligible_remplacement()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_role text;
  v_eligible boolean;
  v_actif boolean;
begin
  -- Un remplaçant non encore désigné (demande ouverte en attente) est
  -- autorisé : rien à vérifier tant que agent_remplacant_id est NULL.
  if new.agent_remplacant_id is null then
    return new;
  end if;

  select role, eligible_astreinte, actif into v_role, v_eligible, v_actif
  from agents where id = new.agent_remplacant_id;

  if v_role is null then
    raise exception 'Agent introuvable.';
  end if;
  if not v_actif then
    raise exception 'Cet agent est désactivé et ne peut pas être remplaçant.';
  end if;
  if v_role = 'lecteur' then
    raise exception 'Un compte lecteur ne peut pas être remplaçant.';
  end if;
  if coalesce(v_eligible, true) = false then
    raise exception 'Cet agent est exempté des astreintes.';
  end if;
  return new;
end;
$function$;

CREATE OR REPLACE FUNCTION public.verifier_demande_non_perimee()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_aujourdhui date := (now() at time zone 'Europe/Paris')::date;
  v_fin date;
begin
  if tg_op = 'INSERT' then
    if new.statut <> 'attente' then return new; end if;
  elsif not (new.statut = 'acceptee' and old.statut is distinct from 'acceptee') then
    return new;
  end if;

  if tg_table_name = 'remplacements_jour' then
    if new.date < v_aujourdhui then
      raise exception 'Ce jour est déjà passé : le remplacement n''est plus possible.';
    end if;
  else
    select date_fin into v_fin from semaines where id = new.semaine_id;
    if v_fin is not null and v_fin < v_aujourdhui then
      raise exception 'Cette semaine d''astreinte est déjà terminée : l''échange n''est plus possible.';
    end if;
  end if;
  return new;
end
$function$;

CREATE OR REPLACE FUNCTION public.verifier_disponibilite_jours()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_s record; v_nb int;
begin
  if new.niveau <> 'partiel' then new.jours := '{}'; return new; end if;
  -- Réponse partielle déjà enregistrée et inchangée (priorité modifiée, par exemple).
  if tg_op = 'UPDATE' and old.niveau = 'partiel' and old.jours = new.jours then return new; end if;
  select * into v_s from semaines where id = new.semaine_id;
  if not found or not v_s.partage_possible then
    raise exception 'Cette semaine n''est pas ouverte au partage : répondez pour la semaine entière.';
  end if;
  if exists (select 1 from unnest(new.jours) j where j is null or j !~ '^\d{4}-\d{2}-\d{2}$')
     or exists (select 1 from unnest(new.jours) j where j::date < v_s.date_debut or j::date > v_s.date_fin) then
    raise exception 'Un des jours choisis n''appartient pas à cette semaine.';
  end if;
  select array_agg(distinct j order by j), count(distinct j) into new.jours, v_nb from unnest(new.jours) j;
  if coalesce(v_nb, 0) = 0 then raise exception 'Choisissez au moins un jour.'; end if;
  -- Tous les jours cochés : disponible pour la semaine entière.
  if v_nb = v_s.date_fin - v_s.date_debut + 1 then new.niveau := 'oui'; new.jours := '{}'; end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.verifier_taches_programmees()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_t record;
  v_r record;
  v_resultat text;
  v_jour text;
  v_detail text;
  v_url text;
begin
  for v_t in
    select * from taches_suivi
    where verifie_le is null and lance_le < now() - interval '3 minutes'
    order by lance_le
  loop
    v_detail := null;
    select status_code, timed_out, error_msg, content into v_r from net._http_response where id = v_t.request_id;
    if not found then
      v_resultat := 'aucune réponse du serveur';
    elsif coalesce(v_r.timed_out, false) then
      v_resultat := 'délai dépassé';
    elsif v_r.status_code between 200 and 299 then
      v_resultat := 'ok';
    else
      v_resultat := coalesce('erreur ' || v_r.status_code, left(v_r.error_msg, 100), 'erreur inconnue');
      -- Motif renvoyé par la fonction ({"erreur": "..."}), sinon début de la réponse.
      begin
        v_detail := (v_r.content::jsonb) ->> 'erreur';
      exception when others then
        v_detail := null;
      end;
      v_detail := left(coalesce(v_detail, v_r.content, v_r.error_msg), 300);
    end if;

    update taches_suivi set verifie_le = now(), resultat = v_resultat, detail = v_detail where id = v_t.id;

    -- Premier échec, tout récent : second essai immédiat, sans alerter. Il est
    -- contrôlé au passage suivant (20 minutes plus tard).
    v_url := case v_t.tache when 'rappels-quotidiens' then 'rappels-quotidiens'
                            when 'sauvegarde-hebdomadaire' then 'sauvegarde' end;
    if v_resultat <> 'ok' and v_t.essai = 1 and v_url is not null and v_t.lance_le > now() - interval '1 hour' then
      begin
        insert into taches_suivi (tache, essai, request_id)
        select v_t.tache, 2, net.http_post(
          url := 'https://ayfwjgzdspjkmmurefge.supabase.co/functions/v1/' || v_url,
          headers := jsonb_build_object('Content-Type','application/json','Authorization','Bearer '||(select decrypted_secret from vault.decrypted_secrets where name='cle_service_fonctions')),
          body := '{}'::jsonb, timeout_milliseconds := 60000);
        continue;
      exception when others then
        v_detail := left(coalesce(v_detail || ' ; ', '') || 'second essai impossible : ' || sqlerrm, 300);
      end;
    end if;

    if v_resultat <> 'ok' then
      v_jour := to_char(v_t.lance_le at time zone 'Europe/Paris', 'DD/MM');
      perform notifier_admins(
        'admin_alerte',
        case v_t.tache
          when 'rappels-quotidiens' then
            '⚠️ Les rappels automatiques du ' || v_jour || ' ne sont pas tous partis, malgré un second essai (' || v_resultat ||
            ')' || coalesce(' — motif : ' || left(v_detail, 160), '') || '. Vérifiez vous-même les astreintes et événements des deux prochains jours ; un nouvel essai aura lieu demain matin.'
          when 'sauvegarde-hebdomadaire' then
            '⚠️ La sauvegarde hebdomadaire du ' || v_jour || ' n''a pas été envoyée, malgré un second essai (' || v_resultat ||
            ')' || coalesce(' — motif : ' || left(v_detail, 160), '') || '. Téléchargez-la depuis l''onglet Agents.'
          else
            '⚠️ Tâche automatique « ' || v_t.tache || ' » du ' || v_jour || ' en échec (' || v_resultat || ').'
        end,
        jsonb_build_object('tab', 'admin-planning')
      );
    end if;
  end loop;

  delete from taches_suivi where lance_le < now() - interval '90 days';
end;
$function$;

-- [vues]
create view public.agents_annuaire as
 SELECT id,
    nom,
    telephone,
    role,
    eligible_astreinte,
    actif
   FROM agents
  WHERE current_agent_id() IS NOT NULL;
create view public.planning_agents_consultation with (security_barrier=true) as
 SELECT id,
    agent_id,
    date,
    type,
    heure_debut,
    heure_fin,
    pause,
    lieu,
    remplacant_id,
    created_at,
    updated_at,
    matin_debut,
    matin_fin,
    apresmidi_debut,
    apresmidi_fin
   FROM planning_agents
  WHERE droit_planning_agents_actuel() = ANY (ARRAY['consultation'::text, 'gestion'::text]);

-- [securite par ligne]
alter table public.agents enable row level security;
alter table public.semaines enable row level security;
alter table public.disponibilites enable row level security;
alter table public.planning enable row level security;
alter table public.echanges enable row level security;
alter table public.indisponibilites_periodes enable row level security;
alter table public.remplacements_jour enable row level security;
alter table public.evenements enable row level security;
alter table public.evenements_agents enable row level security;
alter table public.notifications enable row level security;
alter table public.evenements_reponses enable row level security;
alter table public.planning_agents enable row level security;
alter table public.horaires_recurrents enable row level security;
alter table public.planning_agents_historique enable row level security;
alter table public.agenda_jetons enable row level security;
alter table public.rappels_envoyes enable row level security;
alter table public.acces_externes enable row level security;
alter table public.push_config enable row level security;
alter table public.push_abonnements enable row level security;
alter table public.taches_suivi enable row level security;
alter table public.reponse_jetons enable row level security;
create policy agents_admin_write on public.agents as permissive for all to public
  using (is_admin())
  with check (is_admin());
create policy agents_select on public.agents as permissive for select to public
  using (((email = (auth.jwt() ->> 'email'::text)) OR is_admin()));
create policy agents_select_communaux on public.agents as permissive for select to authenticated
  using (((categorie = 'communal'::text) AND (droit_planning_agents_actuel() = ANY (ARRAY['consultation'::text, 'gestion'::text]))));
create policy dispo_select on public.disponibilites as permissive for select to public
  using (((agent_id = current_agent_id()) OR is_admin()));
create policy dispo_self_write on public.disponibilites as permissive for all to public
  using (((agent_id = current_agent_id()) OR is_admin()))
  with check (((agent_id = current_agent_id()) OR is_admin()));
create policy echanges_admin_delete on public.echanges as permissive for delete to public
  using (is_admin());
create policy echanges_insert_admin on public.echanges as permissive for insert to public
  with check (is_admin());
create policy echanges_select on public.echanges as permissive for select to public
  using (((agent_demandeur_id = current_agent_id()) OR (agent_cible_id = current_agent_id()) OR ((agent_cible_id IS NULL) AND (statut = 'attente'::text) AND (current_agent_id() IS NOT NULL)) OR is_admin()));
create policy echanges_update_admin on public.echanges as permissive for update to public
  using (is_admin())
  with check (is_admin());
create policy evenements_select on public.evenements as permissive for select to public
  using ((current_agent_id() IS NOT NULL));
create policy evenements_write on public.evenements as permissive for all to public
  using (peut_gerer_evenements())
  with check (peut_gerer_evenements());
create policy evenements_agents_select on public.evenements_agents as permissive for select to public
  using ((current_agent_id() IS NOT NULL));
create policy evenements_agents_write on public.evenements_agents as permissive for all to public
  using (peut_gerer_evenements())
  with check (peut_gerer_evenements());
create policy "lecture réponses (soi-même, admin, ou co-participant)" on public.evenements_reponses as permissive for select to public
  using (((agent_id = current_agent_id()) OR (EXISTS ( SELECT 1
   FROM agents a
  WHERE ((a.id = current_agent_id()) AND (a.role = 'admin'::text)))) OR (EXISTS ( SELECT 1
   FROM evenements_agents ea
  WHERE ((ea.evenement_id = evenements_reponses.evenement_id) AND (ea.agent_id = current_agent_id()))))));
create policy "écriture de sa propre réponse (création)" on public.evenements_reponses as permissive for insert to public
  with check (((agent_id = current_agent_id()) AND (EXISTS ( SELECT 1
   FROM evenements_agents ea
  WHERE ((ea.evenement_id = evenements_reponses.evenement_id) AND (ea.agent_id = current_agent_id()))))));
create policy "écriture de sa propre réponse (modification)" on public.evenements_reponses as permissive for update to public
  using ((agent_id = current_agent_id()))
  with check (((agent_id = current_agent_id()) AND (EXISTS ( SELECT 1
   FROM evenements_agents ea
  WHERE ((ea.evenement_id = evenements_reponses.evenement_id) AND (ea.agent_id = current_agent_id()))))));
create policy horaires_recurrents_delete on public.horaires_recurrents as permissive for delete to public
  using ((droit_planning_agents_actuel() = 'gestion'::text));
create policy horaires_recurrents_insert on public.horaires_recurrents as permissive for insert to public
  with check ((droit_planning_agents_actuel() = 'gestion'::text));
create policy horaires_recurrents_select on public.horaires_recurrents as permissive for select to public
  using ((droit_planning_agents_actuel() = ANY (ARRAY['consultation'::text, 'gestion'::text])));
create policy horaires_recurrents_update on public.horaires_recurrents as permissive for update to public
  using ((droit_planning_agents_actuel() = 'gestion'::text));
create policy periodes_select on public.indisponibilites_periodes as permissive for select to public
  using (((agent_id = current_agent_id()) OR is_admin()));
create policy periodes_write on public.indisponibilites_periodes as permissive for all to public
  using (((agent_id = current_agent_id()) OR is_admin()))
  with check (((agent_id = current_agent_id()) OR is_admin()));
create policy notifications_select on public.notifications as permissive for select to public
  using ((agent_id = current_agent_id()));
create policy notifications_update_own on public.notifications as permissive for update to public
  using ((agent_id = current_agent_id()))
  with check ((agent_id = current_agent_id()));
create policy planning_admin_write on public.planning as permissive for all to public
  using (is_admin())
  with check (is_admin());
create policy planning_select on public.planning as permissive for select to public
  using ((is_admin() OR ((current_agent_id() IS NOT NULL) AND (EXISTS ( SELECT 1
   FROM semaines s
  WHERE ((s.id = planning.semaine_id) AND (s.statut = 'publiee'::text)))))));
create policy planning_agents_delete on public.planning_agents as permissive for delete to public
  using ((droit_planning_agents_actuel() = 'gestion'::text));
create policy planning_agents_insert on public.planning_agents as permissive for insert to public
  with check ((droit_planning_agents_actuel() = 'gestion'::text));
create policy planning_agents_select on public.planning_agents as permissive for select to public
  using ((droit_planning_agents_actuel() = 'gestion'::text));
create policy planning_agents_update on public.planning_agents as permissive for update to public
  using ((droit_planning_agents_actuel() = 'gestion'::text));
create policy planning_agents_historique_insert on public.planning_agents_historique as permissive for insert to public
  with check (((droit_planning_agents_actuel() = 'gestion'::text) AND (auteur_id = current_agent_id())));
create policy planning_agents_historique_select on public.planning_agents_historique as permissive for select to public
  using ((droit_planning_agents_actuel() = ANY (ARRAY['consultation'::text, 'gestion'::text])));
create policy remplacements_admin_write on public.remplacements_jour as permissive for all to public
  using (is_admin())
  with check (is_admin());
create policy remplacements_select on public.remplacements_jour as permissive for select to public
  using (((agent_demandeur_id = current_agent_id()) OR (agent_remplacant_id = current_agent_id()) OR ((agent_remplacant_id IS NULL) AND (statut = 'attente'::text) AND (current_agent_id() IS NOT NULL)) OR is_admin()));
create policy remplacements_select_publies on public.remplacements_jour as permissive for select to authenticated
  using (((statut = 'acceptee'::text) AND (current_agent_id() IS NOT NULL) AND (EXISTS ( SELECT 1
   FROM semaines s
  WHERE ((s.id = remplacements_jour.semaine_id) AND (s.statut = 'publiee'::text))))));
create policy semaines_admin_write on public.semaines as permissive for all to public
  using (is_admin())
  with check (is_admin());
create policy semaines_select on public.semaines as permissive for select to public
  using ((current_agent_id() IS NOT NULL));

-- [declencheurs]
CREATE TRIGGER trg_normaliser_email_agent BEFORE INSERT OR UPDATE OF email ON public.agents FOR EACH ROW EXECUTE FUNCTION normaliser_email_agent();
CREATE TRIGGER trg_clore_echanges_semaine_supprimee AFTER DELETE ON public.semaines FOR EACH ROW EXECUTE FUNCTION clore_echanges_semaine_supprimee();
CREATE TRIGGER trg_appliquer_periodes_nouvelle_semaine AFTER INSERT ON public.semaines FOR EACH ROW EXECUTE FUNCTION appliquer_periodes_nouvelle_semaine();
CREATE TRIGGER trg_notifier_disponibilite_oui AFTER INSERT OR UPDATE ON public.disponibilites FOR EACH ROW EXECUTE FUNCTION notifier_disponibilite_oui();
CREATE TRIGGER trg_refuser_reponse_semaine_close BEFORE INSERT OR DELETE OR UPDATE ON public.disponibilites FOR EACH ROW EXECUTE FUNCTION refuser_reponse_semaine_close();
CREATE TRIGGER trg_verifier_disponibilite_jours BEFORE INSERT OR UPDATE ON public.disponibilites FOR EACH ROW EXECUTE FUNCTION verifier_disponibilite_jours();
CREATE TRIGGER trg_cascade_annulation_remplacements AFTER UPDATE ON public.planning FOR EACH ROW EXECUTE FUNCTION cascade_annulation_remplacements();
CREATE TRIGGER trg_reinitialiser_rappel_astreinte AFTER UPDATE OF agent_id ON public.planning FOR EACH ROW EXECUTE FUNCTION reinitialiser_rappel_astreinte();
CREATE TRIGGER trg_verifier_agent_eligible BEFORE INSERT OR UPDATE ON public.planning FOR EACH ROW EXECUTE FUNCTION verifier_agent_eligible_planning();
CREATE TRIGGER trg_email_echange_ouvert AFTER INSERT ON public.echanges FOR EACH ROW WHEN ((new.agent_cible_id IS NULL)) EXECUTE FUNCTION trg_email_demande_ouverte();
CREATE TRIGGER trg_refuser_echange_semaine_partagee BEFORE INSERT ON public.echanges FOR EACH ROW EXECUTE FUNCTION refuser_echange_semaine_partagee();
CREATE TRIGGER trg_verifier_demande_non_perimee BEFORE INSERT OR UPDATE ON public.echanges FOR EACH ROW EXECUTE FUNCTION verifier_demande_non_perimee();
CREATE TRIGGER trg_cloturer_remplacements_concurrents AFTER UPDATE ON public.remplacements_jour FOR EACH ROW EXECUTE FUNCTION cloturer_remplacements_concurrents();
CREATE TRIGGER trg_email_remplacement_ouvert AFTER INSERT ON public.remplacements_jour FOR EACH ROW WHEN ((new.agent_remplacant_id IS NULL)) EXECUTE FUNCTION trg_email_demande_ouverte();
CREATE TRIGGER trg_verifier_agent_eligible_remplacement BEFORE INSERT OR UPDATE ON public.remplacements_jour FOR EACH ROW EXECUTE FUNCTION verifier_agent_eligible_remplacement();
CREATE TRIGGER trg_verifier_demande_non_perimee BEFORE INSERT OR UPDATE ON public.remplacements_jour FOR EACH ROW EXECUTE FUNCTION verifier_demande_non_perimee();
CREATE TRIGGER trg_notifier_annulation_evenement BEFORE DELETE ON public.evenements FOR EACH ROW EXECUTE FUNCTION trg_notifier_annulation_evenement();
CREATE TRIGGER trg_notifier_changement_evenement AFTER UPDATE OF date, heure ON public.evenements FOR EACH ROW EXECUTE FUNCTION trg_notifier_changement_evenement();
CREATE TRIGGER trg_reinitialiser_rappel_evenement BEFORE UPDATE OF date ON public.evenements FOR EACH ROW EXECUTE FUNCTION reinitialiser_rappel_evenement();
CREATE TRIGGER trg_notifier_designation_evenement AFTER INSERT ON public.evenements_agents FOR EACH ROW EXECUTE FUNCTION trg_notifier_designation_evenement();
CREATE TRIGGER trg_email_disponible_semaine_proche AFTER INSERT ON public.notifications FOR EACH ROW WHEN ((new.type = 'admin_disponibilite'::text)) EXECUTE FUNCTION trg_email_disponible_semaine_proche();
CREATE TRIGGER trg_email_notification AFTER INSERT ON public.notifications FOR EACH ROW WHEN ((new.type = ANY (ARRAY['echange_recu'::text, 'echange_accepte'::text, 'echange_refuse'::text, 'remplacement_recu'::text, 'remplacement_accepte'::text, 'remplacement_refuse'::text, 'astreinte_retiree'::text, 'remplacement_annule'::text]))) EXECUTE FUNCTION trg_email_notification();
CREATE TRIGGER trg_push_notification AFTER INSERT ON public.notifications FOR EACH ROW EXECUTE FUNCTION trg_push_notification();

-- [droits]
revoke all on table public.agents from anon, authenticated;
grant delete, insert, references, select, trigger, truncate, update on table public.agents to anon;
grant delete, insert, references, select, trigger, truncate, update on table public.agents to authenticated;
revoke all on table public.semaines from anon, authenticated;
grant delete, insert, references, select, trigger, truncate, update on table public.semaines to anon;
grant delete, insert, references, select, trigger, truncate, update on table public.semaines to authenticated;
revoke all on table public.disponibilites from anon, authenticated;
grant delete, insert, references, select, trigger, truncate, update on table public.disponibilites to anon;
grant delete, insert, references, select, trigger, truncate, update on table public.disponibilites to authenticated;
revoke all on table public.planning from anon, authenticated;
grant delete, insert, references, select, trigger, truncate, update on table public.planning to anon;
grant delete, insert, references, select, trigger, truncate, update on table public.planning to authenticated;
revoke all on table public.echanges from anon, authenticated;
grant delete, insert, references, select, trigger, truncate, update on table public.echanges to anon;
grant delete, insert, references, select, trigger, truncate, update on table public.echanges to authenticated;
revoke all on table public.indisponibilites_periodes from anon, authenticated;
grant delete, insert, references, select, trigger, truncate, update on table public.indisponibilites_periodes to anon;
grant delete, insert, references, select, trigger, truncate, update on table public.indisponibilites_periodes to authenticated;
revoke all on table public.agents_annuaire from anon, authenticated;
grant select on table public.agents_annuaire to authenticated;
revoke all on table public.remplacements_jour from anon, authenticated;
grant delete, insert, references, select, trigger, truncate, update on table public.remplacements_jour to anon;
grant delete, insert, references, select, trigger, truncate, update on table public.remplacements_jour to authenticated;
revoke all on table public.evenements from anon, authenticated;
grant delete, insert, references, select, trigger, truncate, update on table public.evenements to anon;
grant delete, insert, references, select, trigger, truncate, update on table public.evenements to authenticated;
revoke all on table public.evenements_agents from anon, authenticated;
grant delete, insert, references, select, trigger, truncate, update on table public.evenements_agents to anon;
grant delete, insert, references, select, trigger, truncate, update on table public.evenements_agents to authenticated;
revoke all on table public.notifications from anon, authenticated;
grant delete, insert, references, select, trigger, truncate, update on table public.notifications to anon;
grant delete, insert, references, select, trigger, truncate, update on table public.notifications to authenticated;
revoke all on table public.evenements_reponses from anon, authenticated;
grant delete, insert, references, select, trigger, truncate, update on table public.evenements_reponses to anon;
grant delete, insert, references, select, trigger, truncate, update on table public.evenements_reponses to authenticated;
revoke all on table public.planning_agents from anon, authenticated;
grant delete, insert, references, select, trigger, update on table public.planning_agents to authenticated;
revoke all on table public.horaires_recurrents from anon, authenticated;
grant delete, insert, references, select, trigger, update on table public.horaires_recurrents to authenticated;
revoke all on table public.planning_agents_historique from anon, authenticated;
grant insert, references, select, trigger on table public.planning_agents_historique to authenticated;
revoke all on table public.planning_agents_consultation from anon, authenticated;
grant references, select, trigger on table public.planning_agents_consultation to authenticated;
revoke all on table public.agenda_jetons from anon, authenticated;
revoke all on table public.rappels_envoyes from anon, authenticated;
revoke all on table public.acces_externes from anon, authenticated;
revoke all on table public.push_config from anon, authenticated;
revoke all on table public.push_abonnements from anon, authenticated;
revoke all on table public.taches_suivi from anon, authenticated;
revoke all on table public.reponse_jetons from anon, authenticated;
revoke execute on function public.accepter_echange(p_echange_id uuid) from public, anon, authenticated, service_role;
grant execute on function public.accepter_echange(p_echange_id uuid) to authenticated, service_role;
revoke execute on function public.accepter_remplacement_jour(p_id uuid) from public, anon, authenticated, service_role;
grant execute on function public.accepter_remplacement_jour(p_id uuid) to authenticated, service_role;
revoke execute on function public.agents_alertes_push() from public, anon, authenticated, service_role;
grant execute on function public.agents_alertes_push() to authenticated, service_role;
revoke execute on function public.agents_dernieres_connexions() from public, anon, authenticated, service_role;
grant execute on function public.agents_dernieres_connexions() to authenticated, service_role;
revoke execute on function public.annuler_echange(p_echange_id uuid) from public, anon, authenticated, service_role;
grant execute on function public.annuler_echange(p_echange_id uuid) to authenticated, service_role;
revoke execute on function public.annuler_remplacement_jour(p_id uuid) from public, anon, authenticated, service_role;
grant execute on function public.annuler_remplacement_jour(p_id uuid) to authenticated, service_role;
revoke execute on function public.appeler_envoyer_push(p_corps jsonb) from public, anon, authenticated, service_role;
grant execute on function public.appeler_envoyer_push(p_corps jsonb) to service_role;
revoke execute on function public.appeler_notifier_email(p_corps jsonb) from public, anon, authenticated, service_role;
grant execute on function public.appeler_notifier_email(p_corps jsonb) to service_role;
revoke execute on function public.appliquer_periodes_nouvelle_semaine() from public, anon, authenticated, service_role;
grant execute on function public.appliquer_periodes_nouvelle_semaine() to service_role;
revoke execute on function public.cascade_annulation_remplacements() from public, anon, authenticated, service_role;
grant execute on function public.cascade_annulation_remplacements() to service_role;
revoke execute on function public.cle_publique_push() from public, anon, authenticated, service_role;
grant execute on function public.cle_publique_push() to authenticated, service_role;
revoke execute on function public.clore_echanges_semaine_supprimee() from public, anon, authenticated, service_role;
grant execute on function public.clore_echanges_semaine_supprimee() to service_role;
revoke execute on function public.cloturer_remplacements_concurrents() from public, anon, authenticated, service_role;
grant execute on function public.cloturer_remplacements_concurrents() to service_role;
revoke execute on function public.current_agent_id() from public, anon, authenticated, service_role;
grant execute on function public.current_agent_id() to authenticated, service_role;
revoke execute on function public.demander_echange(p_semaine_id uuid, p_agent_cible_id uuid, p_semaine_retour_id uuid) from public, anon, authenticated, service_role;
grant execute on function public.demander_echange(p_semaine_id uuid, p_agent_cible_id uuid, p_semaine_retour_id uuid) to authenticated, service_role;
revoke execute on function public.demander_remplacement_jour(p_semaine_id uuid, p_date date, p_agent_remplacant_id uuid) from public, anon, authenticated, service_role;
grant execute on function public.demander_remplacement_jour(p_semaine_id uuid, p_date date, p_agent_remplacant_id uuid) to authenticated, service_role;
revoke execute on function public.droit_planning_agents_actuel() from public, anon, authenticated, service_role;
grant execute on function public.droit_planning_agents_actuel() to authenticated, service_role;
revoke execute on function public.enregistrer_abonnement_push(p_endpoint text, p_p256dh text, p_auth text, p_appareil text) from public, anon, authenticated, service_role;
grant execute on function public.enregistrer_abonnement_push(p_endpoint text, p_p256dh text, p_auth text, p_appareil text) to authenticated, service_role;
revoke execute on function public.est_jour_ferie(p_date date) from public, anon, authenticated, service_role;
grant execute on function public.est_jour_ferie(p_date date) to anon, authenticated, service_role;
revoke execute on function public.exporter_structure() from public, anon, authenticated, service_role;
grant execute on function public.exporter_structure() to service_role;
revoke execute on function public.generer_proposition_planning() from public, anon, authenticated, service_role;
grant execute on function public.generer_proposition_planning() to authenticated, service_role;
revoke execute on function public.is_admin() from public, anon, authenticated, service_role;
grant execute on function public.is_admin() to authenticated, service_role;
revoke execute on function public.libelle_evenement(e evenements) from public, anon, authenticated, service_role;
grant execute on function public.libelle_evenement(e evenements) to anon, authenticated, service_role;
revoke execute on function public.nb_jours_feries(p_debut date, p_fin date) from public, anon, authenticated, service_role;
grant execute on function public.nb_jours_feries(p_debut date, p_fin date) to anon, authenticated, service_role;
revoke execute on function public.nettoyer_mes_notifications() from public, anon, authenticated, service_role;
grant execute on function public.nettoyer_mes_notifications() to authenticated, service_role;
revoke execute on function public.normaliser_email_agent() from public, anon, authenticated, service_role;
grant execute on function public.normaliser_email_agent() to service_role;
revoke execute on function public.notifier_admins(p_type text, p_message text, p_contexte jsonb) from public, anon, authenticated, service_role;
grant execute on function public.notifier_admins(p_type text, p_message text, p_contexte jsonb) to service_role;
revoke execute on function public.notifier_disponibilite_oui() from public, anon, authenticated, service_role;
grant execute on function public.notifier_disponibilite_oui() to service_role;
revoke execute on function public.obtenir_jeton_agenda() from public, anon, authenticated, service_role;
grant execute on function public.obtenir_jeton_agenda() to authenticated, service_role;
revoke execute on function public.partager_semaine(p_semaine_id uuid, p_jours jsonb) from public, anon, authenticated, service_role;
grant execute on function public.partager_semaine(p_semaine_id uuid, p_jours jsonb) to authenticated, service_role;
revoke execute on function public.peut_gerer_evenements() from public, anon, authenticated, service_role;
grant execute on function public.peut_gerer_evenements() to authenticated, service_role;
revoke execute on function public.publier_planning(p_semaine_id uuid, p_agent_id uuid) from public, anon, authenticated, service_role;
grant execute on function public.publier_planning(p_semaine_id uuid, p_agent_id uuid) to authenticated, service_role;
revoke execute on function public.reaffecter_astreinte(p_semaine_id uuid, p_agent_id uuid) from public, anon, authenticated, service_role;
grant execute on function public.reaffecter_astreinte(p_semaine_id uuid, p_agent_id uuid) to authenticated, service_role;
revoke execute on function public.refuser_echange(p_echange_id uuid) from public, anon, authenticated, service_role;
grant execute on function public.refuser_echange(p_echange_id uuid) to authenticated, service_role;
revoke execute on function public.refuser_echange_semaine_partagee() from public, anon, authenticated, service_role;
grant execute on function public.refuser_echange_semaine_partagee() to service_role;
revoke execute on function public.refuser_remplacement_jour(p_id uuid) from public, anon, authenticated, service_role;
grant execute on function public.refuser_remplacement_jour(p_id uuid) to authenticated, service_role;
revoke execute on function public.refuser_reponse_semaine_close() from public, anon, authenticated, service_role;
grant execute on function public.refuser_reponse_semaine_close() to service_role;
revoke execute on function public.regenerer_jeton_agenda() from public, anon, authenticated, service_role;
grant execute on function public.regenerer_jeton_agenda() to authenticated, service_role;
revoke execute on function public.reinitialiser_rappel_astreinte() from public, anon, authenticated, service_role;
grant execute on function public.reinitialiser_rappel_astreinte() to service_role;
revoke execute on function public.reinitialiser_rappel_evenement() from public, anon, authenticated, service_role;
grant execute on function public.reinitialiser_rappel_evenement() to service_role;
revoke execute on function public.supprimer_abonnement_push(p_endpoint text) from public, anon, authenticated, service_role;
grant execute on function public.supprimer_abonnement_push(p_endpoint text) to authenticated, service_role;
revoke execute on function public.tester_alerte_push() from public, anon, authenticated, service_role;
grant execute on function public.tester_alerte_push() to authenticated, service_role;
revoke execute on function public.trg_email_demande_ouverte() from public, anon, authenticated, service_role;
grant execute on function public.trg_email_demande_ouverte() to service_role;
revoke execute on function public.trg_email_disponible_semaine_proche() from public, anon, authenticated, service_role;
grant execute on function public.trg_email_disponible_semaine_proche() to service_role;
revoke execute on function public.trg_email_notification() from public, anon, authenticated, service_role;
grant execute on function public.trg_email_notification() to service_role;
revoke execute on function public.trg_notifier_annulation_evenement() from public, anon, authenticated, service_role;
grant execute on function public.trg_notifier_annulation_evenement() to service_role;
revoke execute on function public.trg_notifier_changement_evenement() from public, anon, authenticated, service_role;
grant execute on function public.trg_notifier_changement_evenement() to service_role;
revoke execute on function public.trg_notifier_designation_evenement() from public, anon, authenticated, service_role;
grant execute on function public.trg_notifier_designation_evenement() to service_role;
revoke execute on function public.trg_push_notification() from public, anon, authenticated, service_role;
grant execute on function public.trg_push_notification() to service_role;
revoke execute on function public.verifier_agent_eligible_planning() from public, anon, authenticated, service_role;
grant execute on function public.verifier_agent_eligible_planning() to service_role;
revoke execute on function public.verifier_agent_eligible_remplacement() from public, anon, authenticated, service_role;
grant execute on function public.verifier_agent_eligible_remplacement() to service_role;
revoke execute on function public.verifier_demande_non_perimee() from public, anon, authenticated, service_role;
grant execute on function public.verifier_demande_non_perimee() to service_role;
revoke execute on function public.verifier_disponibilite_jours() from public, anon, authenticated, service_role;
grant execute on function public.verifier_disponibilite_jours() to service_role;
revoke execute on function public.verifier_taches_programmees() from public, anon, authenticated, service_role;
grant execute on function public.verifier_taches_programmees() to service_role;

-- [taches programmees]
select cron.schedule('rappels-quotidiens', '0 6 * * *', '
  insert into public.taches_suivi (tache, request_id)
  select ''rappels-quotidiens'', net.http_post(
    url := ''https://ayfwjgzdspjkmmurefge.supabase.co/functions/v1/rappels-quotidiens'',
    headers := jsonb_build_object(''Content-Type'',''application/json'',''Authorization'',''Bearer ''||(select decrypted_secret from vault.decrypted_secrets where name=''cle_service_fonctions'')),
    body := ''{}''::jsonb, timeout_milliseconds := 60000);
');
select cron.schedule('sauvegarde-hebdomadaire', '5 6 * * 1', '
  insert into public.taches_suivi (tache, request_id)
  select ''sauvegarde-hebdomadaire'', net.http_post(
    url := ''https://ayfwjgzdspjkmmurefge.supabase.co/functions/v1/sauvegarde'',
    headers := jsonb_build_object(''Content-Type'',''application/json'',''Authorization'',''Bearer ''||(select decrypted_secret from vault.decrypted_secrets where name=''cle_service_fonctions'')),
    body := ''{}''::jsonb, timeout_milliseconds := 60000);
');
select cron.schedule('surveillance-taches', '20,40 6 * * *', ' select public.verifier_taches_programmees(); ');


-- [mise à jour en direct]
alter publication supabase_realtime add table public.semaines, public.disponibilites, public.planning, public.echanges, public.indisponibilites_periodes, public.remplacements_jour, public.evenements, public.evenements_agents, public.notifications, public.evenements_reponses, public.planning_agents, public.horaires_recurrents;

-- [messages de l'administrateur — migration 20261224b]
-- Messages de l'administrateur : un bandeau en haut de l'appli, que chacun
-- ferme avec « J'ai lu ». La lecture est mémorisée par personne (donc valable
-- sur tous ses appareils) et visible de l'administrateur.

create table public.annonces (
  id uuid primary key default gen_random_uuid(),
  titre text not null check (char_length(btrim(titre)) between 1 and 80),
  message text not null check (char_length(btrim(message)) between 1 and 600),
  style text not null default 'info' check (style in ('info', 'important', 'fetes')),
  date_fin date not null,
  created_by uuid references public.agents(id),
  created_at timestamptz not null default now()
);
create table public.annonces_lues (
  annonce_id uuid not null references public.annonces(id) on delete cascade,
  agent_id uuid not null references public.agents(id),
  lu_le timestamptz not null default now(),
  primary key (annonce_id, agent_id)
);
alter table public.annonces enable row level security;
alter table public.annonces_lues enable row level security;

revoke all on table public.annonces, public.annonces_lues from anon, authenticated;
grant select, delete on table public.annonces to authenticated;
grant select, insert on table public.annonces_lues to authenticated;

create policy annonces_select on public.annonces for select to authenticated
  using ((select is_admin()) or ((select current_agent_id()) is not null and date_fin >= (now() at time zone 'Europe/Paris')::date));
create policy annonces_delete on public.annonces for delete to authenticated using ((select is_admin()));
create policy annonces_lues_select on public.annonces_lues for select to authenticated
  using (agent_id = (select current_agent_id()) or (select is_admin()));
create policy annonces_lues_insert on public.annonces_lues for insert to authenticated
  with check (agent_id = (select current_agent_id()) and exists (select 1 from public.annonces a where a.id = annonce_id));

-- Publication, avec en option une notification (cloche + alerte téléphone, sans email).
create function public.publier_annonce(p_titre text, p_message text, p_style text, p_date_fin date, p_alerter boolean default false)
 returns json
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare v_id uuid; v_nb int := 0;
begin
  if not is_admin() then raise exception 'Réservé à l''administrateur.'; end if;
  if btrim(coalesce(p_titre, '')) = '' or btrim(coalesce(p_message, '')) = '' then
    raise exception 'Le titre et le message sont obligatoires.';
  end if;
  if char_length(btrim(p_titre)) > 80 or char_length(btrim(p_message)) > 600 then
    raise exception 'Le titre (80 caractères) ou le message (600 caractères) est trop long.';
  end if;
  if p_date_fin is null or p_date_fin < (now() at time zone 'Europe/Paris')::date then
    raise exception 'La date de fin est déjà passée.';
  end if;
  insert into annonces (titre, message, style, date_fin, created_by)
    values (btrim(p_titre), btrim(p_message), coalesce(p_style, 'info'), p_date_fin, current_agent_id())
    returning id into v_id;
  if p_alerter then
    insert into notifications (agent_id, type, message, contexte)
      select a.id, 'annonce', '📢 ' || btrim(p_titre) || ' — ' || btrim(p_message), jsonb_build_object('tab', 'planning')
      from agents a where a.actif and a.email is not null and a.id is distinct from current_agent_id();
    get diagnostics v_nb = row_count;
  end if;
  return json_build_object('ok', true, 'id', v_id, 'alertes', v_nb);
end $function$;
revoke execute on function public.publier_annonce(text, text, text, date, boolean) from public, anon, authenticated;
grant execute on function public.publier_annonce(text, text, text, date, boolean) to authenticated, service_role;

alter publication supabase_realtime add table public.annonces;

-- [alertes de disponibilité différées — migration 20261224c]
-- Alertes de disponibilité : envoyées quand la personne a fini de répondre
-- (5 minutes sans changement), et non à chaque appui. Une seule alerte par
-- personne pour toutes ses semaines, d'après sa réponse FINALE :
--   - réponse revenue à son point de départ : aucune alerte ;
--   - disponible déjà signalé, puis retiré : l'administrateur est prévenu ;
--   - semaine débutant dans 15 jours ou moins : alerte à part (elle déclenche
--     aussi l'email, voir trg_email_disponible_semaine_proche).
-- L'administrateur n'est plus prévenu de ses propres réponses.

-- Changements en attente. avant_* : réponse connue avant le premier changement.
-- Sans clé étrangère : une semaine supprimée est simplement ignorée à l'envoi.
create table if not exists public.dispo_a_signaler (
  semaine_id uuid not null,
  agent_id uuid not null,
  avant_niveau text,
  avant_jours text[],
  modifie_le timestamptz not null default now(),
  primary key (semaine_id, agent_id)
);
alter table public.dispo_a_signaler enable row level security;
revoke all on table public.dispo_a_signaler from anon, authenticated;

create or replace function public.notifier_disponibilite_oui()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_semaine uuid; v_agent uuid;
  v_an text; v_aj text[]; v_nn text; v_nj text[];
begin
  if tg_op <> 'INSERT' then v_semaine := old.semaine_id; v_agent := old.agent_id; v_an := old.niveau; v_aj := old.jours; end if;
  if tg_op <> 'DELETE' then v_semaine := new.semaine_id; v_agent := new.agent_id; v_nn := new.niveau; v_nj := new.jours; end if;
  -- Seule la priorité change, ou rien qui concerne une disponibilité.
  if (v_an is not distinct from v_nn and v_aj is not distinct from v_nj)
     or (coalesce(v_an, 'non') = 'non' and coalesce(v_nn, 'non') = 'non') then
    return null;
  end if;
  insert into dispo_a_signaler (semaine_id, agent_id, avant_niveau, avant_jours)
    values (v_semaine, v_agent, v_an, v_aj)
  on conflict (semaine_id, agent_id) do update set modifie_le = now();
  return null;
exception when others then
  -- Un problème d'alerte ne doit jamais empêcher l'enregistrement de la réponse.
  raise warning 'Alerte de disponibilité non préparée : %', sqlerrm;
  return null;
end $function$;

create or replace trigger trg_notifier_disponibilite_oui
  after insert or update or delete on public.disponibilites
  for each row execute function public.notifier_disponibilite_oui();

create or replace function public.signaler_disponibilites()
 returns integer
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_jour date := (now() at time zone 'Europe/Paris')::date;
  a record; r record;
  v_nom text; v_periode text; v_texte text; v_nb int := 0;
  v_oui text[]; v_oui_id uuid; v_retrait text[]; v_retrait_id uuid;
begin
  for a in select agent_id from dispo_a_signaler group by agent_id having max(modifie_le) <= now() - interval '5 minutes' loop
    select nom into v_nom from agents where id = a.agent_id;
    v_nom := coalesce(v_nom, 'Un agent');
    v_oui := '{}'; v_oui_id := null; v_retrait := '{}'; v_retrait_id := null;
    for r in
      with pris as (delete from dispo_a_signaler where agent_id = a.agent_id returning *)
      select p.avant_niveau, p.avant_jours, d.niveau, d.jours, s.id, s.date_debut, s.date_fin
      from pris p
      join semaines s on s.id = p.semaine_id and s.statut <> 'publiee' and s.date_fin >= v_jour
      left join disponibilites d on d.semaine_id = p.semaine_id and d.agent_id = p.agent_id
      order by s.date_debut
    loop
      if r.avant_niveau is not distinct from r.niveau and r.avant_jours is not distinct from r.jours then continue; end if;
      v_periode := to_char(r.date_debut, 'DD/MM') || ' au ' || to_char(r.date_fin, 'DD/MM');
      if r.niveau = 'partiel' then
        v_texte := '🟡 ' || v_nom || ' est disponible certains jours (' ||
          (select string_agg(to_char(j::date, 'DD/MM'), ', ' order by j) from unnest(r.jours) j) || ') pour la semaine du ' || v_periode || '.';
      elsif r.niveau = 'oui' and r.date_debut <= v_jour + 15 then
        v_texte := '🟢 ' || v_nom || ' s''est déclaré(e) disponible pour la semaine du ' || v_periode || '.';
      elsif r.niveau = 'oui' then
        v_oui := v_oui || v_periode; v_oui_id := coalesce(v_oui_id, r.id); continue;
      elsif coalesce(r.avant_niveau, 'non') <> 'non' then
        v_retrait := v_retrait || v_periode; v_retrait_id := coalesce(v_retrait_id, r.id); continue;
      else continue;
      end if;
      insert into notifications (agent_id, type, message, contexte)
        select id, 'admin_disponibilite', v_texte, jsonb_build_object('semaine_id', r.id, 'tab', 'admin-planning')
        from agents where role = 'admin' and actif and id <> a.agent_id;
      v_nb := v_nb + 1;
    end loop;
    if cardinality(v_oui) > 0 then
      insert into notifications (agent_id, type, message, contexte)
        select id, 'admin_disponibilite', '🟢 ' || v_nom || ' s''est déclaré(e) disponible pour ' ||
            case when cardinality(v_oui) = 1 then 'la semaine du ' || v_oui[1]
              else cardinality(v_oui) || ' semaines : ' || array_to_string(v_oui, ', ') end || '.',
          jsonb_build_object('semaine_id', v_oui_id, 'tab', 'admin-planning')
        from agents where role = 'admin' and actif and id <> a.agent_id;
      v_nb := v_nb + 1;
    end if;
    if cardinality(v_retrait) > 0 then
      insert into notifications (agent_id, type, message, contexte)
        select id, 'admin_retrait_disponibilite', '↩️ ' || v_nom || ' n''est plus disponible pour ' ||
            case when cardinality(v_retrait) = 1 then 'la semaine du ' || v_retrait[1]
              else cardinality(v_retrait) || ' semaines : ' || array_to_string(v_retrait, ', ') end || '.',
          jsonb_build_object('semaine_id', v_retrait_id, 'tab', 'admin-planning')
        from agents where role = 'admin' and actif and id <> a.agent_id;
      v_nb := v_nb + 1;
    end if;
  end loop;
  return v_nb;
end $function$;
revoke execute on function public.signaler_disponibilites() from public, anon, authenticated;

select cron.schedule('signaler-disponibilites', '*/5 * * * *', 'select public.signaler_disponibilites()');

-- [envoi mensuel du planning à la mairie — migration 20261224d]
-- Envoi automatique du planning du mois suivant à la mairie, le 25 au matin.
-- Du 26 au 28 : rattrapage seulement (la fonction n'envoie qu'une fois par mois).
select cron.schedule('planning-mensuel', '10 6 25-28 * *', $tache$
  insert into public.taches_suivi (tache, request_id)
  select 'planning-mensuel', net.http_post(
    url := 'https://ayfwjgzdspjkmmurefge.supabase.co/functions/v1/planning-mensuel',
    headers := jsonb_build_object('Content-Type','application/json','Authorization','Bearer '||(select decrypted_secret from vault.decrypted_secrets where name='cle_service_fonctions')),
    body := '{}'::jsonb, timeout_milliseconds := 60000);
$tache$);

-- [28/12/2026] motif des périodes d'absence jamais conservé
create or replace function public.effacer_motif_periode()
 returns trigger language plpgsql set search_path to 'public'
as $function$
begin
  new.motif := null;
  return new;
end $function$;
revoke execute on function public.effacer_motif_periode() from public, anon, authenticated;

drop trigger if exists trg_effacer_motif_periode on public.indisponibilites_periodes;
create trigger trg_effacer_motif_periode before insert or update on public.indisponibilites_periodes
  for each row execute function public.effacer_motif_periode();

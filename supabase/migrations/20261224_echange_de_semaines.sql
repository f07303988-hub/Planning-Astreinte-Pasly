-- Vrai échange de semaines : l'élu peut céder sa semaine (comme avant) ou
-- proposer de prendre en retour une semaine précise de l'autre élu. À
-- l'acceptation, les deux titulaires changent dans la même transaction.
-- Compatible avec l'ancienne version de l'appli (3e paramètre facultatif).

alter table public.echanges add column if not exists semaine_retour_id uuid;
comment on column public.echanges.semaine_retour_id is 'Semaine de l''autre élu prise en échange ; vide : cession. Volontairement sans clé étrangère : deux liens vers « semaines » rendraient ambiguës les lectures « echanges → semaines » de l''appli.';

-- Nouvelle signature : l'ancienne est retirée, sinon les deux seraient ambiguës.
drop function if exists public.demander_echange(uuid, uuid);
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

revoke execute on function public.demander_echange(p_semaine_id uuid, p_agent_cible_id uuid, p_semaine_retour_id uuid) from public, anon, authenticated, service_role;
grant execute on function public.demander_echange(p_semaine_id uuid, p_agent_cible_id uuid, p_semaine_retour_id uuid) to authenticated, service_role;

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

-- Une demande devient sans objet si le titulaire de l'une OU l'autre semaine change.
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

-- Semaine de retour supprimée : la demande en attente est close.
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

revoke execute on function public.clore_echanges_semaine_supprimee() from public, anon, authenticated, service_role;
grant execute on function public.clore_echanges_semaine_supprimee() to service_role;
drop trigger if exists trg_clore_echanges_semaine_supprimee on public.semaines;
CREATE TRIGGER trg_clore_echanges_semaine_supprimee AFTER DELETE ON public.semaines FOR EACH ROW EXECUTE FUNCTION clore_echanges_semaine_supprimee();

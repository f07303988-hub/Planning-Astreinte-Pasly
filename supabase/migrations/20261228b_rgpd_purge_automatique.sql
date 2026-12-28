-- RGPD : suppression automatique des données arrivées en fin de durée.
-- À N'APPLIQUER QU'APRÈS VALIDATION DES DURÉES (maire, DPO) ET DES RÈGLES D'ARCHIVAGE.
--   - semaines (planning, disponibilités, échanges, remplacements), événements,
--     mémoire des rappels, planning des agents communaux et son historique :
--     année en cours + 1 an ;
--   - bandeaux d'information et trace de lecture : 3 mois après leur date de fin ;
--   - périodes d'absence : 3 mois après leur fin ;
--   - notifications, lues ou non : 6 mois ;
--   - compte désactivé depuis 3 mois : accès, email, téléphone effacés. Le nom
--     reste tant qu'il figure dans un planning conservé, puis la fiche part.
--     Les horaires habituels d'un agent communal partent avec ses coordonnées.

alter table public.agents add column if not exists desactive_le timestamptz;
update public.agents set desactive_le = now() where not actif and desactive_le is null;

create or replace function public.dater_desactivation_agent()
 returns trigger language plpgsql set search_path to 'public'
as $function$
begin
  if new.actif then
    new.desactive_le := null;
  elsif tg_op = 'INSERT' then
    new.desactive_le := now();
  elsif old.actif then
    new.desactive_le := now();
  else
    new.desactive_le := coalesce(old.desactive_le, now());
  end if;
  return new;
end $function$;
revoke execute on function public.dater_desactivation_agent() from public, anon, authenticated;

drop trigger if exists trg_dater_desactivation_agent on public.agents;
create trigger trg_dater_desactivation_agent before insert or update on public.agents
  for each row execute function public.dater_desactivation_agent();

create or replace function public.purger_donnees_anciennes()
 returns jsonb language plpgsql security definer set search_path to 'public'
as $function$
declare
  v_jour date := (now() at time zone 'Europe/Paris')::date;
  v_seuil date := (date_trunc('year', v_jour) - interval '1 year')::date;  -- 1er janvier de l'an dernier
  v_semaines int; v_evenements int; v_periodes int; v_notifs int; v_agents int; v_annonces int; v_comptes int := 0; v_fiches int := 0;
  v_a record;
begin
  delete from semaines where date_fin < v_seuil;
  get diagnostics v_semaines = row_count;
  -- La suppression des disponibilités prépare des alertes sans objet.
  delete from dispo_a_signaler d where not exists (select 1 from semaines s where s.id = d.semaine_id);
  delete from evenements where date < v_seuil;
  get diagnostics v_evenements = row_count;
  delete from rappels_envoyes where envoye_le < v_seuil;
  delete from planning_agents_historique where created_at < v_seuil;
  delete from planning_agents where date < v_seuil;
  get diagnostics v_agents = row_count;
  delete from annonces where date_fin < v_jour - interval '3 months';
  get diagnostics v_annonces = row_count;
  delete from indisponibilites_periodes where date_fin < v_jour - interval '3 months';
  get diagnostics v_periodes = row_count;
  delete from notifications where created_at < now() - interval '6 months';
  get diagnostics v_notifs = row_count;

  for v_a in select id, email, telephone from agents
             where not actif and desactive_le < now() - interval '3 months' loop
    delete from horaires_recurrents where agent_id = v_a.id;
    if v_a.email is not null or v_a.telephone is not null then
      delete from auth.users where lower(email) = lower(v_a.email);
      delete from push_abonnements where agent_id = v_a.id;
      delete from agenda_jetons where agent_id = v_a.id;
      delete from reponse_jetons where agent_id = v_a.id;
      update agents set email = null, telephone = null where id = v_a.id;
      v_comptes := v_comptes + 1;
    end if;
    -- Fiche supprimée seulement si elle ne figure plus nulle part.
    if not exists (select 1 from planning where agent_id = v_a.id)
       and not exists (select 1 from disponibilites where agent_id = v_a.id)
       and not exists (select 1 from evenements_reponses where agent_id = v_a.id)
       and not exists (select 1 from planning_agents where agent_id = v_a.id or remplacant_id = v_a.id) then
      begin
        delete from agents where id = v_a.id;
        v_fiches := v_fiches + 1;
      exception when foreign_key_violation then
        null;  -- encore citée ailleurs : on réessaiera au prochain passage
      end;
    end if;
  end loop;

  return jsonb_build_object('semaines', v_semaines, 'evenements', v_evenements, 'periodes', v_periodes,
    'planning_agents', v_agents, 'annonces', v_annonces,
    'notifications', v_notifs, 'comptes_effaces', v_comptes, 'fiches_supprimees', v_fiches);
end $function$;
revoke execute on function public.purger_donnees_anciennes() from public, anon, authenticated;

-- Le 1er de chaque mois ne suffirait pas pour « 3 mois au plus » : chaque nuit.
select cron.schedule('purge-rgpd', '30 2 * * *', 'select public.purger_donnees_anciennes()');

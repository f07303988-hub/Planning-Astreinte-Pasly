-- Partage d'une semaine d'astreinte entre plusieurs élus, jour par jour.
-- S'appuie sur les remplacements d'un jour : la semaine garde un titulaire (celui
-- qui a le plus de jours), les jours des autres sont des remplacements acceptés,
-- marqués « partage ». Calendrier, décompte d'équité et carnet en tiennent déjà compte.
alter table public.remplacements_jour add column if not exists partage boolean not null default false;

-- Jusqu'ici, un remplacement accepté n'était visible que des deux élus concernés :
-- les autres voyaient le titulaire ce jour-là. Pour une semaine publiée, tout élu
-- connecté doit voir qui est réellement d'astreinte.
drop policy if exists remplacements_select_publies on public.remplacements_jour;
create policy remplacements_select_publies on public.remplacements_jour for select to authenticated
  using (statut = 'acceptee' and current_agent_id() is not null
         and exists (select 1 from public.semaines s where s.id = semaine_id and s.statut = 'publiee'));

create or replace function public.partager_semaine(p_semaine_id uuid, p_jours jsonb)
returns json language plpgsql security definer set search_path = public as $$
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
end $$;
revoke execute on function public.partager_semaine(uuid, jsonb) from public, anon;
grant execute on function public.partager_semaine(uuid, jsonb) to authenticated;

-- Un échange porte sur la semaine entière : il effacerait le partage.
create or replace function public.refuser_echange_semaine_partagee()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.statut = 'attente' and exists (select 1 from remplacements_jour where semaine_id = new.semaine_id and statut = 'acceptee' and partage) then
    raise exception 'Cette semaine est partagée entre plusieurs élus : demandez un remplacement jour par jour, ou contactez l''administrateur.';
  end if;
  return new;
end $$;
revoke execute on function public.refuser_echange_semaine_partagee() from public, anon, authenticated;
drop trigger if exists trg_refuser_echange_semaine_partagee on public.echanges;
create trigger trg_refuser_echange_semaine_partagee before insert on public.echanges
  for each row execute function public.refuser_echange_semaine_partagee();

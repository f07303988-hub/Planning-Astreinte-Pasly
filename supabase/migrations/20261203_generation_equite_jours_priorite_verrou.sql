-- Génération du planning — trois améliorations :
--
-- 1. Équité comptée comme dans le tableau d'équité : en JOURS, remplacements
--    d'un jour acceptés inclus (retirés au titulaire, crédités au remplaçant),
--    sur les 12 derniers mois glissants (et les semaines publiées à venir).
--    Auparavant : nombre de semaines publiées depuis toujours, sans les
--    remplacements — un agent récent était placé semaine après semaine.
--
-- 2. La priorité déclarée pèse vraiment : « haute » compte comme 7 jours
--    d'astreinte en moins, « basse » comme 7 jours en plus. Auparavant elle ne
--    servait qu'à départager deux agents à égalité parfaite.
--
-- 3. Choix manuels protégés : une semaine dont l'administrateur a choisi
--    l'agent à la main est « verrouillée » et la génération la laisse telle
--    quelle (son agent compte dans l'équité et la règle des semaines
--    consécutives). Les semaines déjà terminées ne sont plus générées.

alter table public.planning
  add column if not exists verrouille boolean not null default false;

comment on column public.planning.verrouille is
  'Choix fait à la main par l''administrateur : la génération automatique ne le remplace pas.';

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

  -- Semaines « figées » : publiées, ou proposées et verrouillées à la main.
  create temporary table if not exists tmp_plan (semaine_id uuid primary key, agent_id uuid) on commit drop;
  truncate tmp_plan;
  insert into tmp_plan
    select p.semaine_id, p.agent_id
    from planning p
    join semaines s on s.id = p.semaine_id
    where p.agent_id is not null
      and (s.statut = 'publiee' or p.verrouille);

  -- Compteur d'équité en jours sur la fenêtre glissante.
  create temporary table if not exists tmp_counts (agent_id uuid primary key, n int) on commit drop;
  truncate tmp_counts;
  insert into tmp_counts (agent_id, n)
    select a.id, 0 from agents a;

  -- Jours des semaines figées (partie comprise dans la fenêtre)
  update tmp_counts tc set n = tc.n + x.jours
    from (
      select tp.agent_id,
             sum((s.date_fin - greatest(s.date_debut, v_debut_fenetre)) + 1) as jours
      from tmp_plan tp
      join semaines s on s.id = tp.semaine_id
      where s.date_fin >= v_debut_fenetre
      group by tp.agent_id
    ) x
    where x.agent_id = tc.agent_id;

  -- Remplacements d'un jour acceptés sur des semaines publiées
  update tmp_counts tc set n = tc.n - x.nb
    from (
      select r.agent_demandeur_id as agent_id, count(*) as nb
      from remplacements_jour r join semaines s on s.id = r.semaine_id
      where r.statut = 'acceptee' and s.statut = 'publiee' and r.date >= v_debut_fenetre
      group by 1
    ) x
    where x.agent_id = tc.agent_id;

  update tmp_counts tc set n = tc.n + x.nb
    from (
      select r.agent_remplacant_id as agent_id, count(*) as nb
      from remplacements_jour r join semaines s on s.id = r.semaine_id
      where r.statut = 'acceptee' and s.statut = 'publiee' and r.date >= v_debut_fenetre
      group by 1
    ) x
    where x.agent_id = tc.agent_id;

  select count(*) into v_gardees
    from planning p join semaines s on s.id = p.semaine_id
    where p.verrouille and s.statut <> 'publiee' and s.date_fin >= current_date;

  -- Semaines à générer : non publiées, non terminées, non verrouillées.
  -- Les plus difficiles (moins de candidats) d'abord.
  for v_semaine in
    select s.*,
      (select count(*) from disponibilites d
         join agents a on a.id = d.agent_id
         where d.semaine_id = s.id and d.niveau <> 'non'
           and a.actif and a.role <> 'lecteur' and coalesce(a.eligible_astreinte, true)
      ) as nb_candidats
    from semaines s
    where s.statut <> 'publiee'
      and s.date_fin >= current_date
      and not exists (select 1 from planning p where p.semaine_id = s.id and p.verrouille)
    order by nb_candidats asc, s.date_debut asc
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

    -- Meilleur candidat : jours d'astreinte corrigés par la priorité
    -- (haute = −7 jours, basse = +7 jours), hors agents des semaines voisines.
    select d.agent_id into v_choisi
      from disponibilites d
      join agents a on a.id = d.agent_id
      join tmp_counts tc on tc.agent_id = d.agent_id
      where d.semaine_id = v_semaine.id and d.niveau <> 'non'
        and a.actif and a.role <> 'lecteur' and coalesce(a.eligible_astreinte, true)
        and d.agent_id is distinct from v_agent_prec
        and d.agent_id is distinct from v_agent_suiv
      order by tc.n + (coalesce(d.priorite, 2) - 2) * 7 asc,
               coalesce(d.priorite, 2) asc,
               tc.n asc,
               a.nom asc
      limit 1;

    -- Repli : si personne d'autre n'est disponible, on accepte un agent voisin
    if v_choisi is null then
      select d.agent_id into v_choisi
        from disponibilites d
        join agents a on a.id = d.agent_id
        join tmp_counts tc on tc.agent_id = d.agent_id
        where d.semaine_id = v_semaine.id and d.niveau <> 'non'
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
      where agent_id = v_choisi;

    v_crees := v_crees + 1;
  end loop;

  return json_build_object('ok', true, 'crees', v_crees, 'sans_candidat', v_sans_candidat, 'gardees', v_gardees);
end;
$function$;

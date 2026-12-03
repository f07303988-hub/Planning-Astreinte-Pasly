-- Équité : un jour férié d'astreinte compte double (1 jour + 1 jour de bonus).
-- Fériés retenus : les 11 jours fériés légaux en métropole
-- (1er janvier, lundi de Pâques, 1er mai, 8 mai, Ascension, lundi de Pentecôte,
-- 14 juillet, 15 août, 1er novembre, 11 novembre, 25 décembre).
-- Le tableau d'équité de l'appli applique la même règle.

create or replace function public.est_jour_ferie(p_date date)
 returns boolean
 language plpgsql
 immutable
 set search_path to 'public'
as $function$
declare
  y int := extract(year from p_date);
  a int; b int; c int; d int; e int; f int; g int; h int; i int; k int; l int; m int;
  mois int; jour int; paques date;
begin
  if to_char(p_date, 'MM-DD') in ('01-01','05-01','05-08','07-14','08-15','11-01','11-11','12-25') then
    return true;
  end if;
  -- Date de Pâques (algorithme de Meeus / Butcher)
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

-- Nombre de jours fériés entre deux dates (bornes incluses)
create or replace function public.nb_jours_feries(p_debut date, p_fin date)
 returns int
 language sql
 immutable
 set search_path to 'public'
as $function$
  select count(*)::int
  from generate_series(p_debut, p_fin, interval '1 day') g(j)
  where est_jour_ferie(g.j::date);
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

  -- Semaines « figées » : publiées, ou proposées et verrouillées à la main.
  create temporary table if not exists tmp_plan (semaine_id uuid primary key, agent_id uuid) on commit drop;
  truncate tmp_plan;
  insert into tmp_plan
    select p.semaine_id, p.agent_id
    from planning p
    join semaines s on s.id = p.semaine_id
    where p.agent_id is not null
      and (s.statut = 'publiee' or p.verrouille);

  -- Compteur d'équité en jours (fériés comptés double) sur 12 mois glissants.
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

  -- Remplacements d'un jour acceptés (2 jours s'il s'agit d'un férié)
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

  -- Semaines à générer : non publiées, non terminées, non verrouillées.
  -- Les plus difficiles (moins de candidats) d'abord, puis celles avec des
  -- fériés (pour les attribuer pendant que l'équilibre est le plus libre).
  for v_semaine in
    select s.*,
      (select count(*) from disponibilites d
         join agents a on a.id = d.agent_id
         where d.semaine_id = s.id and d.niveau <> 'non'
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
              + nb_jours_feries(greatest(v_semaine.date_debut, v_debut_fenetre), v_semaine.date_fin)
      where agent_id = v_choisi;

    v_crees := v_crees + 1;
  end loop;

  return json_build_object('ok', true, 'crees', v_crees, 'sans_candidat', v_sans_candidat, 'gardees', v_gardees);
end;
$function$;

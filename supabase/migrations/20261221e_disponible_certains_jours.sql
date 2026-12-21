-- « Partage possible » sur une semaine : les élus peuvent alors répondre
-- « Certains jours » et cocher ceux qui leur conviennent (niveau « partiel »,
-- colonne jours : dates AAAA-MM-JJ). Cocher un jour ne l'attribue pas :
-- l'administrateur répartit avec partager_semaine.
alter table public.semaines add column if not exists partage_possible boolean not null default false;
alter table public.disponibilites drop constraint if exists disponibilites_niveau_check;
alter table public.disponibilites add constraint disponibilites_niveau_check check (niveau in ('non', 'oui', 'partiel'));

create or replace function public.verifier_disponibilite_jours()
returns trigger language plpgsql security definer set search_path = public as $$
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
end $$;
revoke execute on function public.verifier_disponibilite_jours() from public, anon, authenticated;
drop trigger if exists trg_verifier_disponibilite_jours on public.disponibilites;
create trigger trg_verifier_disponibilite_jours before insert or update on public.disponibilites
  for each row execute function public.verifier_disponibilite_jours();

create or replace function public.notifier_disponibilite_oui()
returns trigger language plpgsql security definer set search_path = public as $$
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
end $$;

-- La génération automatique attribue des semaines entières : elle ne retient que
-- les élus disponibles toute la semaine.
do $$
declare v_def text := pg_get_functiondef('public.generer_proposition_planning()'::regprocedure);
        v_nb int := (length(v_def) - length(replace(v_def, 'd.niveau <> ''non''', ''))) / length('d.niveau <> ''non''');
begin
  if v_nb = 3 then execute replace(v_def, 'd.niveau <> ''non''', 'd.niveau = ''oui''');
  elsif v_def not like '%d.niveau = ''oui''%' then raise exception 'generer_proposition_planning : version inattendue.'; end if;
end $$;

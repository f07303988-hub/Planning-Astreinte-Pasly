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

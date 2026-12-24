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

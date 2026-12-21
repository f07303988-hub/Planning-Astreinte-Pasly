-- Email immédiat à l'administrateur quand un élu se déclare disponible pour une
-- semaine non publiée qui débute dans 15 jours ou moins (ou déjà commencée).
-- Pour les semaines plus lointaines : notification dans l'appli seulement.
create or replace function public.trg_email_disponible_semaine_proche()
returns trigger language plpgsql security definer set search_path = public as $$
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
end $$;
revoke execute on function public.trg_email_disponible_semaine_proche() from public, anon, authenticated;
drop trigger if exists trg_email_disponible_semaine_proche on public.notifications;
create trigger trg_email_disponible_semaine_proche after insert on public.notifications
  for each row when (new.type = 'admin_disponibilite')
  execute function public.trg_email_disponible_semaine_proche();

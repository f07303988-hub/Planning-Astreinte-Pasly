-- Une semaine publiée ou passée n'accepte plus de réponse d'un élu. L'écran le
-- respectait déjà ; la base le garantit désormais. L'administrateur et le serveur
-- (réponse par email, qui fait son propre contrôle) ne sont pas concernés.
create or replace function public.refuser_reponse_semaine_close()
returns trigger language plpgsql security definer set search_path = public as $$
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
end $$;
revoke execute on function public.refuser_reponse_semaine_close() from public, anon, authenticated;
drop trigger if exists trg_refuser_reponse_semaine_close on public.disponibilites;
create trigger trg_refuser_reponse_semaine_close before insert or update or delete on public.disponibilites
  for each row execute function public.refuser_reponse_semaine_close();

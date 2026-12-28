-- RGPD : le motif d'une période d'absence n'est plus demandé (il pouvait
-- révéler une donnée de santé). Les motifs déjà saisis sont effacés.
-- La colonne reste : une appli pas encore mise à jour l'envoie toujours,
-- le déclencheur vide alors sa valeur.
create or replace function public.effacer_motif_periode()
 returns trigger language plpgsql set search_path to 'public'
as $function$
begin
  new.motif := null;
  return new;
end $function$;
revoke execute on function public.effacer_motif_periode() from public, anon, authenticated;

drop trigger if exists trg_effacer_motif_periode on public.indisponibilites_periodes;
create trigger trg_effacer_motif_periode before insert or update on public.indisponibilites_periodes
  for each row execute function public.effacer_motif_periode();

update public.indisponibilites_periodes set motif = null where motif is not null;

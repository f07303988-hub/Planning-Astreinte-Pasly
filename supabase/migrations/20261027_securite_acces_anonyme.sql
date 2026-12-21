-- 1. Annuaire des agents : plus aucun accès sans connexion,
--    et lecture seule pour les utilisateurs connectés.
revoke all on public.agents_annuaire from anon;
revoke insert, update, delete, truncate, references, trigger on public.agents_annuaire from authenticated;
grant select on public.agents_annuaire to authenticated;

-- 2. Vue de consultation du planning agents : rien pour les anonymes.
revoke all on public.planning_agents_consultation from anon;

-- 3. Fonctions SECURITY DEFINER : plus appelables sans connexion.
do $$
declare f text;
begin
  foreach f in array array[
    'public.cascade_annulation_remplacements()',
    'public.current_agent_id()',
    'public.droit_planning_agents_actuel()',
    'public.is_admin()',
    'public.notifier_admins(text,text,jsonb)',
    'public.notifier_disponibilite_oui()',
    'public.peut_gerer_evenements()',
    'public.verifier_agent_eligible_planning()',
    'public.verifier_agent_eligible_remplacement()'
  ] loop
    execute format('revoke execute on function %s from public, anon', f);
    execute format('grant execute on function %s to authenticated, service_role', f);
  end loop;
end $$;

-- 4. Chemin de recherche figé (avertissement de sécurité Supabase).
alter function public.nettoyer_mes_notifications() set search_path = public;

-- Notifications aux administrateurs : uniquement par les déclencheurs de la base, plus depuis l'API
revoke execute on function public.notifier_admins(text, text, jsonb) from public, anon, authenticated;

-- Annuaire, semaines, événements, planning publié et demandes ouvertes : réservés aux agents actifs
create or replace view public.agents_annuaire as
  select id, nom, telephone, role, eligible_astreinte, actif from public.agents
  where public.current_agent_id() is not null;
revoke all on public.agents_annuaire from anon;

alter policy semaines_select on public.semaines using (public.current_agent_id() is not null);
alter policy evenements_select on public.evenements using (public.current_agent_id() is not null);
alter policy evenements_agents_select on public.evenements_agents using (public.current_agent_id() is not null);
alter policy planning_select on public.planning using (public.is_admin() or (public.current_agent_id() is not null and exists (
  select 1 from public.semaines s where s.id = planning.semaine_id and s.statut = 'publiee')));
alter policy echanges_select on public.echanges using (agent_demandeur_id = public.current_agent_id() or agent_cible_id = public.current_agent_id()
  or (agent_cible_id is null and statut = 'attente' and public.current_agent_id() is not null) or public.is_admin());
alter policy remplacements_select on public.remplacements_jour using (agent_demandeur_id = public.current_agent_id() or agent_remplacant_id = public.current_agent_id()
  or (agent_remplacant_id is null and statut = 'attente' and public.current_agent_id() is not null) or public.is_admin());

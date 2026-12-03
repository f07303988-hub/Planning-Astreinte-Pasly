-- Mise à jour en direct : l'appli est prévenue des changements sur ces tables
-- (Supabase Realtime) et rafraîchit l'écran. Les droits de lecture (RLS)
-- s'appliquent : chacun n'est prévenu que des lignes qu'il peut déjà lire.
-- La table agents (emails, téléphones) n'est volontairement pas diffusée.
alter publication supabase_realtime add table
  public.semaines,
  public.planning,
  public.disponibilites,
  public.echanges,
  public.remplacements_jour,
  public.evenements,
  public.evenements_agents,
  public.evenements_reponses,
  public.indisponibilites_periodes,
  public.planning_agents,
  public.horaires_recurrents,
  public.notifications;

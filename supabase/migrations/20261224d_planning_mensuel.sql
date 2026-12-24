-- Envoi automatique du planning du mois suivant à la mairie, le 25 au matin.
-- Du 26 au 28 : rattrapage seulement (la fonction n'envoie qu'une fois par mois).
select cron.schedule('planning-mensuel', '10 6 25-28 * *', $tache$
  insert into public.taches_suivi (tache, request_id)
  select 'planning-mensuel', net.http_post(
    url := 'https://ayfwjgzdspjkmmurefge.supabase.co/functions/v1/planning-mensuel',
    headers := jsonb_build_object('Content-Type','application/json','Authorization','Bearer '||(select decrypted_secret from vault.decrypted_secrets where name='cle_service_fonctions')),
    body := '{}'::jsonb, timeout_milliseconds := 60000);
$tache$);

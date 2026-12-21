-- Sauvegarde envoyée chaque lundi matin, au lieu du 1er du mois : au pire, une
-- semaine de données perdue. Contrôle et second essai : surveillance-taches.
select cron.unschedule('sauvegarde-mensuelle') where exists (select 1 from cron.job where jobname = 'sauvegarde-mensuelle');
select cron.schedule('sauvegarde-hebdomadaire', '5 6 * * 1', $cron$
  insert into public.taches_suivi (tache, request_id)
  select 'sauvegarde-hebdomadaire', net.http_post(
    url := 'https://ayfwjgzdspjkmmurefge.supabase.co/functions/v1/sauvegarde',
    headers := jsonb_build_object('Content-Type','application/json','Authorization','Bearer '||(select decrypted_secret from vault.decrypted_secrets where name='cle_service_fonctions')),
    body := '{}'::jsonb, timeout_milliseconds := 60000);
$cron$);

CREATE OR REPLACE FUNCTION public.verifier_taches_programmees()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_t record;
  v_r record;
  v_resultat text;
  v_jour text;
  v_detail text;
  v_url text;
begin
  for v_t in
    select * from taches_suivi
    where verifie_le is null and lance_le < now() - interval '3 minutes'
    order by lance_le
  loop
    v_detail := null;
    select status_code, timed_out, error_msg, content into v_r from net._http_response where id = v_t.request_id;
    if not found then
      v_resultat := 'aucune réponse du serveur';
    elsif coalesce(v_r.timed_out, false) then
      v_resultat := 'délai dépassé';
    elsif v_r.status_code between 200 and 299 then
      v_resultat := 'ok';
    else
      v_resultat := coalesce('erreur ' || v_r.status_code, left(v_r.error_msg, 100), 'erreur inconnue');
      -- Motif renvoyé par la fonction ({"erreur": "..."}), sinon début de la réponse.
      begin
        v_detail := (v_r.content::jsonb) ->> 'erreur';
      exception when others then
        v_detail := null;
      end;
      v_detail := left(coalesce(v_detail, v_r.content, v_r.error_msg), 300);
    end if;

    update taches_suivi set verifie_le = now(), resultat = v_resultat, detail = v_detail where id = v_t.id;

    -- Premier échec, tout récent : second essai immédiat, sans alerter. Il est
    -- contrôlé au passage suivant (20 minutes plus tard).
    v_url := case v_t.tache when 'rappels-quotidiens' then 'rappels-quotidiens'
                            when 'sauvegarde-hebdomadaire' then 'sauvegarde' end;
    if v_resultat <> 'ok' and v_t.essai = 1 and v_url is not null and v_t.lance_le > now() - interval '1 hour' then
      begin
        insert into taches_suivi (tache, essai, request_id)
        select v_t.tache, 2, net.http_post(
          url := 'https://ayfwjgzdspjkmmurefge.supabase.co/functions/v1/' || v_url,
          headers := jsonb_build_object('Content-Type','application/json','Authorization','Bearer '||(select decrypted_secret from vault.decrypted_secrets where name='cle_service_fonctions')),
          body := '{}'::jsonb, timeout_milliseconds := 60000);
        continue;
      exception when others then
        v_detail := left(coalesce(v_detail || ' ; ', '') || 'second essai impossible : ' || sqlerrm, 300);
      end;
    end if;

    if v_resultat <> 'ok' then
      v_jour := to_char(v_t.lance_le at time zone 'Europe/Paris', 'DD/MM');
      perform notifier_admins(
        'admin_alerte',
        case v_t.tache
          when 'rappels-quotidiens' then
            '⚠️ Les rappels automatiques du ' || v_jour || ' ne sont pas tous partis, malgré un second essai (' || v_resultat ||
            ')' || coalesce(' — motif : ' || left(v_detail, 160), '') || '. Vérifiez vous-même les astreintes et événements des deux prochains jours ; un nouvel essai aura lieu demain matin.'
          when 'sauvegarde-hebdomadaire' then
            '⚠️ La sauvegarde hebdomadaire du ' || v_jour || ' n''a pas été envoyée, malgré un second essai (' || v_resultat ||
            ')' || coalesce(' — motif : ' || left(v_detail, 160), '') || '. Téléchargez-la depuis l''onglet Agents.'
          else
            '⚠️ Tâche automatique « ' || v_t.tache || ' » du ' || v_jour || ' en échec (' || v_resultat || ').'
        end,
        jsonb_build_object('tab', 'admin-planning')
      );
    end if;
  end loop;

  delete from taches_suivi where lance_le < now() - interval '90 days';
end;
$function$;

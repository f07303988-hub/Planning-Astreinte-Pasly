-- Surveillance des tâches automatiques : le MOTIF de l'échec est désormais
-- conservé (colonne detail) et repris dans l'alerte aux administrateurs.
-- Auparavant seul le code (« erreur 500 ») était gardé, et la réponse du
-- serveur est effacée au bout de quelques heures : la cause était perdue.
alter table public.taches_suivi add column if not exists detail text;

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

    if v_resultat <> 'ok' then
      v_jour := to_char(v_t.lance_le at time zone 'Europe/Paris', 'DD/MM');
      perform notifier_admins(
        'admin_alerte',
        case v_t.tache
          when 'rappels-quotidiens' then
            '⚠️ Les rappels automatiques du ' || v_jour || ' ne sont pas tous partis (' || v_resultat ||
            ')' || coalesce(' — motif : ' || left(v_detail, 160), '') || '. Vérifiez vous-même les astreintes et événements des deux prochains jours ; un nouvel essai aura lieu demain matin.'
          when 'sauvegarde-mensuelle' then
            '⚠️ La sauvegarde mensuelle du ' || v_jour || ' n''a pas été envoyée (' || v_resultat ||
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
revoke execute on function public.verifier_taches_programmees() from public, anon, authenticated;

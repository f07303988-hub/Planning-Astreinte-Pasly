// Edge Function « repondre-disponibilite » — Planning Astreinte Pasly
//
// Réponse à une demande de disponibilité depuis l'email, sans connexion.
// Appelée par la page reponse.html de l'appli :
//   POST { j: <code secret> }                      → semaine concernée et réponse actuelle
//   POST { j: <code secret>, reponse: 'oui'|'non' } → enregistre la réponse
//
// Rien n'est enregistré à la simple ouverture du lien : certaines messageries
// ouvrent d'elles-mêmes les liens reçus pour les contrôler.
// Déployée sans vérification JWT : c'est le code secret (48 caractères
// aléatoires, propre à une personne et à une semaine) qui protège l'accès.
// Mêmes règles que l'onglet « Mes disponibilités » : réponse possible tant que
// la semaine n'est ni publiée ni passée (la date limite n'est qu'indicative),
// agent actif et concerné par les astreintes.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const sb = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!);

const CORS = {
  'Access-Control-Allow-Origin': 'https://f07303988-hub.github.io',
  'Access-Control-Allow-Headers': 'content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Vary': 'Origin'
};
function reponse(corps: unknown, status = 200) {
  return new Response(JSON.stringify(corps), {
    status, headers: { ...CORS, 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' }
  });
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return reponse({ erreur: 'Méthode non autorisée.' }, 405);

  let corps: { j?: unknown; reponse?: unknown };
  try { corps = await req.json(); } catch { return reponse({ erreur: 'Requête invalide.' }, 400); }
  const jeton = typeof corps?.j === 'string' ? corps.j : '';
  if (!/^[0-9a-f]{48}$/.test(jeton)) return reponse({ erreur: 'Ce lien n\'est pas valide.' }, 404);
  if (corps.reponse !== undefined && corps.reponse !== 'oui' && corps.reponse !== 'non') {
    return reponse({ erreur: 'Requête invalide.' }, 400);
  }

  const { data: lien, error: errL } = await sb.from('reponse_jetons').select('semaine_id, agent_id').eq('jeton', jeton).maybeSingle();
  if (errL) return reponse({ erreur: 'Service momentanément indisponible.' }, 500);
  if (!lien) return reponse({ erreur: 'Ce lien n\'est pas valide.' }, 404);

  const [{ data: agent, error: errA }, { data: semaine, error: errS }, { data: dispo, error: errD }] = await Promise.all([
    sb.from('agents').select('nom, actif, role, eligible_astreinte').eq('id', lien.agent_id).maybeSingle(),
    sb.from('semaines').select('date_debut, date_fin, date_limite_dispo, statut').eq('id', lien.semaine_id).maybeSingle(),
    sb.from('disponibilites').select('niveau').eq('semaine_id', lien.semaine_id).eq('agent_id', lien.agent_id).maybeSingle()
  ]);
  if (errA || errS || errD) return reponse({ erreur: 'Service momentanément indisponible.' }, 500);
  if (!agent || !semaine || !agent.actif || agent.role === 'lecteur' || agent.eligible_astreinte === false) {
    return reponse({ erreur: 'Ce lien n\'est plus valide.' }, 404);
  }

  const aujourdhui = new Date().toLocaleDateString('sv-SE', { timeZone: 'Europe/Paris' });
  const ouverte = semaine.statut === 'ouverte' && semaine.date_fin >= aujourdhui;
  const infos = {
    nom: agent.nom, debut: semaine.date_debut, fin: semaine.date_fin, limite: semaine.date_limite_dispo,
    ouverte, reponse: dispo?.niveau ?? null
  };
  if (corps.reponse === undefined) return reponse(infos);
  if (!ouverte) return reponse({ ...infos, erreur: 'Les réponses sont closes pour cette semaine.' }, 409);

  // La priorité éventuellement choisie dans l'appli est conservée (non transmise ici).
  const { error } = await sb.from('disponibilites').upsert({
    semaine_id: lien.semaine_id, agent_id: lien.agent_id, niveau: corps.reponse, jours: [], updated_at: new Date().toISOString()
  }, { onConflict: 'semaine_id,agent_id' });
  if (error) { console.error(error); return reponse({ erreur: 'La réponse n\'a pas pu être enregistrée.' }, 500); }
  return reponse({ ...infos, reponse: corps.reponse, enregistre: true });
});

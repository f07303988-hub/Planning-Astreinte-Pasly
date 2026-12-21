// Edge Function « repondre-disponibilite » — Planning Astreinte Pasly
//
// Réponse aux demandes de disponibilité depuis l'email, sans connexion.
// Appelée par la page reponse.html de l'appli :
//   POST { j: <code secret> }                 → semaines encore ouvertes de cette
//                                               personne, avec ses réponses actuelles
//   POST { j, reponses: { <semaine>: 'oui'|'non', … } } → enregistre en une fois
//
// Rien n'est enregistré à la simple ouverture du lien : certaines messageries
// ouvrent d'elles-mêmes les liens reçus pour les contrôler.
// Déployée sans vérification JWT : c'est le code secret (48 caractères
// aléatoires, créé pour une personne et une semaine) qui protège l'accès. Il
// ouvre les réponses de cette personne à toutes ses semaines ouvertes, et cesse
// de fonctionner quand la semaine pour laquelle il a été envoyé est terminée.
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

  let corps: { j?: unknown; reponses?: unknown; reponse?: unknown };
  try { corps = await req.json(); } catch { return reponse({ erreur: 'Requête invalide.' }, 400); }
  const jeton = typeof corps?.j === 'string' ? corps.j : '';
  if (!/^[0-9a-f]{48}$/.test(jeton)) return reponse({ erreur: 'Ce lien n\'est pas valide.' }, 404);

  if (corps.reponse !== undefined && corps.reponse !== 'oui' && corps.reponse !== 'non') return reponse({ erreur: 'Requête invalide.' }, 400);
  let choix: [string, string][] | null = null;
  if (corps.reponses !== undefined) {
    if (!corps.reponses || typeof corps.reponses !== 'object' || Array.isArray(corps.reponses)) return reponse({ erreur: 'Requête invalide.' }, 400);
    choix = Object.entries(corps.reponses as Record<string, string>);
    if (!choix.length || choix.length > 60 || choix.some(([, v]) => v !== 'oui' && v !== 'non')) return reponse({ erreur: 'Requête invalide.' }, 400);
  }

  const { data: lien, error: errL } = await sb.from('reponse_jetons').select('semaine_id, agent_id').eq('jeton', jeton).maybeSingle();
  if (errL) return reponse({ erreur: 'Service momentanément indisponible.' }, 500);
  if (!lien) return reponse({ erreur: 'Ce lien n\'est pas valide.' }, 404);

  // Ancienne version de la page, encore en mémoire dans certains navigateurs :
  // une seule réponse, pour la semaine du lien.
  const ancienne = corps.reponse === 'oui' || corps.reponse === 'non';
  if (ancienne && !choix) choix = [[lien.semaine_id, corps.reponse as string]];

  const aujourdhui = new Date().toLocaleDateString('sv-SE', { timeZone: 'Europe/Paris' });
  const [{ data: agent, error: errA }, { data: origine, error: errO }, { data: ouvertes, error: errS }, { data: dispos, error: errD }] = await Promise.all([
    sb.from('agents').select('nom, actif, role, eligible_astreinte').eq('id', lien.agent_id).maybeSingle(),
    sb.from('semaines').select('date_debut, date_fin, date_limite_dispo').eq('id', lien.semaine_id).maybeSingle(),
    sb.from('semaines').select('id, date_debut, date_fin, date_limite_dispo').eq('statut', 'ouverte').gte('date_fin', aujourdhui).order('date_debut'),
    sb.from('disponibilites').select('semaine_id, niveau').eq('agent_id', lien.agent_id)
  ]);
  if (errA || errO || errS || errD) return reponse({ erreur: 'Service momentanément indisponible.' }, 500);
  if (!agent || !origine || !agent.actif || agent.role === 'lecteur' || agent.eligible_astreinte === false || origine.date_fin < aujourdhui) {
    return reponse({ erreur: 'Ce lien n\'est plus valide.' }, 404);
  }

  const niveau = new Map((dispos ?? []).map(d => [d.semaine_id, d.niveau]));
  let refusees = 0;
  if (choix) {
    // Une semaine publiée entre-temps n'est pas modifiée ; les autres le sont.
    const ids = new Set((ouvertes ?? []).map(s => s.id));
    const valables = choix.filter(([id]) => ids.has(id));
    refusees = choix.length - valables.length;
    if (valables.length) {
      // La priorité éventuellement choisie dans l'appli est conservée (non transmise ici).
      const { error } = await sb.from('disponibilites').upsert(valables.map(([semaine_id, v]) => ({
        semaine_id, agent_id: lien.agent_id, niveau: v, jours: [], updated_at: new Date().toISOString()
      })), { onConflict: 'semaine_id,agent_id' });
      if (error) { console.error(error); return reponse({ erreur: 'Les réponses n\'ont pas pu être enregistrées.' }, 500); }
      valables.forEach(([id, v]) => niveau.set(id, v));
    }
  }
  const semaineLien = {           // champs lus par l'ancienne version de la page
    debut: origine.date_debut, fin: origine.date_fin, limite: origine.date_limite_dispo,
    ouverte: (ouvertes ?? []).some(s => s.id === lien.semaine_id), reponse: niveau.get(lien.semaine_id) ?? null
  };
  return reponse({
    ...semaineLien, nom: agent.nom, origine: lien.semaine_id, refusees,
    semaines: (ouvertes ?? []).map(s => ({
      id: s.id, debut: s.date_debut, fin: s.date_fin, limite: s.date_limite_dispo, reponse: niveau.get(s.id) ?? null
    }))
  }, ancienne && refusees ? 409 : 200);
});

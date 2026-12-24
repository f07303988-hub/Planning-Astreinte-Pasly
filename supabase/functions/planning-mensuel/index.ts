// Edge Function « planning-mensuel » — Planning Astreinte Pasly
//
// Envoie à la mairie le planning d'astreinte d'un mois (tableau dans l'email),
// avec les administrateurs en copie :
//   - tâche programmée : du 25 au 28, pour le mois suivant. Un seul envoi par
//     mois : les jours suivants ne servent qu'à rattraper un échec ;
//   - bouton « Envoyer à la mairie » de l'appli : { mois: 'AAAA-MM' } (admin).
// Le destinataire est fixé ICI : l'appli ne peut pas en choisir un autre.
// Option { mois, test: true } (serveur uniquement) : renvoie l'email sans l'envoyer.
//
// Secrets : BREVO_API_KEY, BREVO_SENDER_EMAIL.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const DESTINATAIRE = { email: 'mairie@pasly.fr', name: 'Mairie de Pasly' };
const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!;
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const BREVO_API_KEY = Deno.env.get('BREVO_API_KEY') ?? '';
const SENDER_EMAIL = Deno.env.get('BREVO_SENDER_EMAIL') ?? '';
const SENDER_NAME = 'Commune de Pasly — Astreintes';
const CORS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS'
};
const reponse = (corps: unknown, status = 200) =>
  new Response(JSON.stringify(corps), { status, headers: { ...CORS, 'Content-Type': 'application/json; charset=utf-8' } });

const aujourdhuiParis = () => new Date().toLocaleDateString('sv-SE', { timeZone: 'Europe/Paris' });
function ajouterJours(iso: string, n: number): string {
  const d = new Date(iso + 'T12:00:00Z'); d.setUTCDate(d.getUTCDate() + n); return d.toISOString().slice(0, 10);
}
const enFr = (iso: string, o: Intl.DateTimeFormatOptions) => new Date(iso + 'T12:00:00Z').toLocaleDateString('fr-FR', { ...o, timeZone: 'UTC' });
const jourFr = (iso: string) => enFr(iso, { weekday: 'long', day: 'numeric', month: 'long' });
const periode = (a: string, b: string) => a === b ? `Le ${jourFr(a)}` : `Du ${jourFr(a)} au ${jourFr(b)}`;
const echapper = (s: string) => String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]!));

// Appel serveur : clé de service exacte, ou ancienne clé validée par Supabase.
async function estCleServeur(jwt: string): Promise<boolean> {
  if (!jwt) return false;
  if (jwt === SERVICE_KEY) return true;
  try { if (JSON.parse(atob(jwt.split('.')[1].replace(/-/g, '+').replace(/_/g, '/'))).role !== 'service_role') return false; }
  catch { return false; }
  const r = await fetch(`${SUPABASE_URL}/auth/v1/admin/users?page=1&per_page=1`, { headers: { apikey: jwt, Authorization: `Bearer ${jwt}` } }).catch(() => null);
  await r?.body?.cancel();
  return !!r?.ok;
}

type Ligne = { quand: string; nom: string | null; tel: string };

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: CORS });
  if (req.method !== 'POST') return reponse({ erreur: 'Méthode non autorisée.' }, 405);
  const sb = createClient(SUPABASE_URL, SERVICE_KEY);
  const jwt = (req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, '');
  const serveur = await estCleServeur(jwt);
  if (!serveur) {
    const { data: u, error } = await sb.auth.getUser(jwt);
    if (error || !u?.user?.email) return reponse({ erreur: 'Connexion requise.' }, 401);
    const { data: a } = await sb.from('agents').select('role, actif').eq('email', u.user.email.toLowerCase()).maybeSingle();
    if (!a?.actif || a.role !== 'admin') return reponse({ erreur: 'Réservé aux administrateurs.' }, 403);
  }
  const corps = await req.json().catch(() => ({})) ?? {};
  const test = serveur && corps.test === true;
  const auto = serveur && !corps.mois;
  const premierSuivant = ajouterJours(aujourdhuiParis().slice(0, 8) + '28', 4).slice(0, 7);
  const mois: string = auto ? premierSuivant : corps.mois;
  if (typeof mois !== 'string' || !/^20\d\d-(0[1-9]|1[0-2])$/.test(mois)) return reponse({ erreur: 'Mois invalide.' }, 400);
  if (!test && (!BREVO_API_KEY || !SENDER_EMAIL)) return reponse({ erreur: 'Envoi d\'emails non configuré sur le serveur.' }, 500);

  // Déjà envoyé ce mois-ci ? (l'envoi automatique ne se répète pas)
  const marque = `planning_mensuel|${mois}`;
  const { data: deja, error: errD } = await sb.from('rappels_envoyes').select('cle').like('cle', marque + '%');
  if (errD) return reponse({ erreur: errD.message }, 500);
  if (auto && (deja ?? []).some(d => d.cle === marque)) return reponse({ envoye: false, deja: true, mois });

  const debut = mois + '-01';
  const fin = ajouterJours(ajouterJours(mois + '-28', 4).slice(0, 8) + '01', -1);
  const [{ data: semaines, error: e1 }, { data: agents, error: e2 }] = await Promise.all([
    sb.from('semaines').select('id, date_debut, date_fin, statut').gte('date_fin', debut).lte('date_debut', fin).order('date_debut'),
    sb.from('agents').select('id, nom, telephone, email, role, actif')
  ]);
  const ids = (semaines ?? []).filter(s => s.statut === 'publiee').map(s => s.id);
  const [{ data: titulaires, error: e3 }, { data: rempl, error: e4 }] = ids.length ? await Promise.all([
    sb.from('planning').select('semaine_id, agent_id').in('semaine_id', ids),
    sb.from('remplacements_jour').select('semaine_id, date, agent_remplacant_id').in('semaine_id', ids).eq('statut', 'acceptee')
  ]) : [{ data: [], error: null }, { data: [], error: null }];
  const erreur = e1 ?? e2 ?? e3 ?? e4;
  if (erreur) return reponse({ erreur: erreur.message }, 500);

  const agentPar = new Map((agents ?? []).map(a => [a.id, a]));
  const lignes: Ligne[] = [];
  let aPourvoir = 0;
  // Tous les lundis touchant le mois, même si la semaine n'est pas encore créée.
  const jourSem = new Date(debut + 'T12:00:00Z').getUTCDay() || 7;
  for (let lundi = ajouterJours(debut, 1 - jourSem); lundi <= fin; lundi = ajouterJours(lundi, 7)) {
    const s = (semaines ?? []).find(x => x.date_debut === lundi);
    const t = s && (titulaires ?? []).find(p => p.semaine_id === s.id);
    if (!s || !t) { aPourvoir++; lignes.push({ quand: periode(lundi, ajouterJours(lundi, 6)), nom: null, tel: '' }); continue; }
    // Jours consécutifs assurés par la même personne : une seule ligne.
    let depuis = lundi, qui = '';
    for (let i = 0; i <= 7; i++) {
      const j = ajouterJours(lundi, i);
      const id = i === 7 ? '' : (rempl ?? []).find(r => r.semaine_id === s.id && r.date === j)?.agent_remplacant_id ?? t.agent_id;
      if (i > 0 && id !== qui) {
        const a = agentPar.get(qui);
        lignes.push({ quand: periode(depuis, ajouterJours(j, -1)), nom: a?.nom ?? 'Élu inconnu', tel: a?.telephone ?? '' });
        depuis = j;
      }
      qui = id;
    }
  }

  const moisFr = enFr(debut, { month: 'long', year: 'numeric' });
  const de = /^[aeiouyéèêàâîôûh]/i.test(moisFr) ? 'd\'' : 'de ';
  const maj = !auto && (deja ?? []).length > 0;
  const sujet = `Planning des astreintes — ${moisFr}${maj ? ' (mise à jour)' : ''}`;
  const intro = `Voici le planning des astreintes ${de}${moisFr}.` + (maj ? ' Il remplace le précédent envoi.' : '');
  const alerte = aPourvoir ? `${aPourvoir === 1 ? 'Une semaine reste' : aPourvoir + ' semaines restent'} à pourvoir à ce jour.` : '';
  const c = 'padding:10px 12px;border:1px solid #C9BFA8;text-align:left;vertical-align:top;';
  const html = `<div style="font-family:Arial,Helvetica,sans-serif;font-size:15px;color:#242019;max-width:680px">
<p>Bonjour,</p><p>${echapper(intro)}</p>
<table style="border-collapse:collapse;width:100%;font-size:15px"><thead><tr>${['Période', 'Élu d\'astreinte', 'Téléphone'].map(t => `<th style="${c}background:#1B2A41;color:#FFFFFF">${t}</th>`).join('')}</tr></thead>
<tbody>${lignes.map(l => `<tr><td style="${c}">${echapper(l.quand)}</td>${l.nom === null
    ? `<td colspan="2" style="${c}background:#FDF4F1;color:#9C3A1B;font-weight:bold">À pourvoir</td>`
    : `<td style="${c}font-weight:bold">${echapper(l.nom)}</td><td style="${c}white-space:nowrap">${echapper(l.tel || 'non renseigné')}</td>`}</tr>`).join('')}</tbody></table>
${alerte ? `<p style="color:#9C3A1B">${echapper(alerte)}</p>` : ''}
<p style="color:#665E50;font-size:13px">Planning établi le ${echapper(jourFr(aujourdhuiParis()))}. Il contient des numéros personnels : merci de ne pas le diffuser au public.<br>Message envoyé par l'application Planning des astreintes — Commune de Pasly.</p></div>`;
  const texte = `Bonjour,\n\n${intro}\n\n${lignes.map(l => `- ${l.quand} : ${l.nom === null ? 'À POURVOIR' : l.nom + ' — ' + (l.tel || 'téléphone non renseigné')}`).join('\n')}\n${alerte ? '\n' + alerte + '\n' : ''}\nMerci de ne pas diffuser ces numéros au public.`;
  const copie = (agents ?? []).filter(a => a.role === 'admin' && a.actif && a.email && a.email !== DESTINATAIRE.email).map(a => ({ email: a.email, name: a.nom }));
  if (test) return reponse({ test: true, mois, sujet, a: DESTINATAIRE.email, copie: copie.length, aPourvoir, lignes, html });

  // Au plus 5 envois par heure pour un même mois.
  const { data: recents } = await sb.from('rappels_envoyes').select('cle').like('cle', marque + '|%').gte('envoye_le', new Date(Date.now() - 3600000).toISOString());
  if ((recents ?? []).length >= 5) return reponse({ erreur: 'Trop d\'envois en une heure pour ce mois : réessayez plus tard.' }, 429);

  const res = await fetch('https://api.brevo.com/v3/smtp/email', {
    method: 'POST',
    headers: { 'api-key': BREVO_API_KEY, 'Content-Type': 'application/json', 'Accept': 'application/json' },
    body: JSON.stringify({
      sender: { name: SENDER_NAME, email: SENDER_EMAIL }, replyTo: { name: SENDER_NAME, email: SENDER_EMAIL },
      to: [DESTINATAIRE], ...(copie.length ? { cc: copie } : {}), subject: sujet, htmlContent: html, textContent: texte
    })
  });
  if (!res.ok) { console.error(await res.text()); return reponse({ erreur: `L'envoi a échoué (Brevo ${res.status}).` }, 502); }
  // Marque « envoyé » : automatique, ou manuel complet. Un envoi manuel avec des
  // semaines à pourvoir laisse donc partir l'envoi automatique du 25.
  const marques = [{ cle: `${marque}|${Date.now()}` }, ...(auto || !aPourvoir ? [{ cle: marque }] : [])];
  const { error: errM } = await sb.from('rappels_envoyes').upsert(marques, { onConflict: 'cle', ignoreDuplicates: true });
  if (errM) console.error('Envoi non mémorisé', errM);
  return reponse({ envoye: true, mois, aPourvoir, copie: copie.length });
});

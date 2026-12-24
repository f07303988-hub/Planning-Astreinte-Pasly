// Edge Function « rappels-quotidiens » — Planning Astreinte Pasly
//
// Appelée chaque matin par une tâche programmée (pg_cron). Envoie via Brevo :
//   1. aux élus désignés, un rappel la veille (ou le jour même) d'un événement,
//      sauf à ceux qui ont répondu « absent » ;
//   2. à l'agent désigné, un rappel 48 h avant le début de son astreinte,
//      et au remplaçant (ou à l'élu d'une semaine partagée), la veille de ses
//      jours — un seul rappel pour des jours qui se suivent ;
//   3. aux admins, une alerte quand une semaine approche sans être publiée :
//      15 jours avant, puis 7 jours, 3 jours et la veille tant que rien n'est
//      publié, avec la liste des élus disponibles et de ceux sans réponse
//      (copie au maire à 3 jours et la veille) ;
//   4. aux agents éligibles qui n'ont pas encore déclaré leur disponibilité,
//      un rappel 7 jours puis 2 jours avant la date limite d'une semaine
//      ouverte — un seul email par personne, même pour plusieurs semaines,
//      avec un lien pour répondre sans se connecter, en une fois ;
//   5. aux admins, une alerte quand le planning arrive à sa fin et que les
//      semaines suivantes ne sont pas créées (60, 40 puis 20 jours avant).
// Chaque rappel crée aussi une notification dans la cloche de l'appli, ce
// qui déclenche l'alerte sur le téléphone (une seule fois par personne).
// Chaque rappel n'est marqué « envoyé » que si l'envoi a réussi : en cas
// d'échec (quota, panne), il est retenté le lendemain — uniquement pour les
// destinataires qui ne l'ont pas encore reçu (table rappels_envoyes).
//
// Mode test : ?test=1 renvoie la liste de ce qui SERAIT envoyé, sans rien
// envoyer ni modifier.
//
// Secrets requis : BREVO_API_KEY, BREVO_SENDER_EMAIL (adresse validée dans Brevo).

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const SUPABASE_URL = Deno.env.get('SUPABASE_URL')!;
const SERVICE_KEY = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;
const BREVO_API_KEY = Deno.env.get('BREVO_API_KEY') ?? '';
const SENDER_EMAIL = Deno.env.get('BREVO_SENDER_EMAIL') ?? '';
const SENDER_NAME = 'Commune de Pasly — Astreintes';
const APP_URL = 'https://f07303988-hub.github.io/Planning-Astreinte-Pasly/';

// Copie des alertes « semaine non publiée » à J-3 et J-1 : fiche du maire dans
// la table agents (à remplacer si le maire change ; vide = pas de copie).
const COPIE_MAIRE_ID = '7854a97d-b010-4fab-b227-0429580d4b86';

// ---------- Dates, toujours à l'heure de Paris ----------
function aujourdhuiParis(): string {
  // 'sv-SE' formate en AAAA-MM-JJ
  return new Date().toLocaleDateString('sv-SE', { timeZone: 'Europe/Paris' });
}
function ajouterJours(iso: string, n: number): string {
  const d = new Date(iso + 'T12:00:00Z');
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
}
function dateLongue(iso: string): string {
  return new Date(iso + 'T12:00:00Z').toLocaleDateString('fr-FR', {
    weekday: 'long', day: 'numeric', month: 'long', timeZone: 'UTC'
  });
}
// Suites de jours en toutes lettres : « du lundi 28 décembre au jeudi 31 décembre, le samedi 2 janvier ».
function joursEnClair(jours: string[]): string {
  const suites: string[][] = [];
  for (const j of [...jours].sort()) {
    const s = suites[suites.length - 1];
    if (s && (Date.parse(j) - Date.parse(s[s.length - 1])) === 86400000) s.push(j); else suites.push([j]);
  }
  return suites.map(s => s.length === 1 ? `le ${dateLongue(s[0])}` : `du ${dateLongue(s[0])} au ${dateLongue(s[s.length - 1])}`).join(', ');
}
function joursEntre(debut: string, fin: string): string[] {
  const l: string[] = [];
  for (let t = Date.parse(debut); t <= Date.parse(fin); t += 86400000) l.push(new Date(t).toISOString().slice(0, 10));
  return l;
}
function echapper(s: string): string {
  return String(s ?? '').replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]!));
}

// ---------- Réponse directe depuis l'email ----------
// Une semaine à déclarer : « Disponible », « Indisponible » et, si la semaine
// est ouverte au partage, « Certains jours ».
// Plusieurs semaines : un seul bouton, vers la page reponse.html qui les
// affiche toutes et les enregistre en une fois, sans se connecter.
type SemaineAFaire = { libelle: string; jeton: string; partage?: boolean };
const lienReponse = (jeton: string, r = '') => `${APP_URL}reponse.html#j=${jeton}${r ? '&r=' + r : ''}`;

// Codes secrets, un par personne et par semaine (créés s'ils n'existent pas).
// En cas d'erreur, renvoie une liste vide : l'email part alors avec le seul lien vers l'appli.
async function codesReponse(sb: any, paires: { semaine_id: string; agent_id: string }[]): Promise<Map<string, string>> {
  const codes = new Map<string, string>();
  if (!paires.length) return codes;
  const { error } = await sb.from('reponse_jetons').upsert(paires, { onConflict: 'semaine_id,agent_id', ignoreDuplicates: true });
  if (error) { console.error('Codes de réponse non créés', error); return codes; }
  const { data, error: errL } = await sb.from('reponse_jetons').select('semaine_id, agent_id, jeton')
    .in('semaine_id', [...new Set(paires.map(p => p.semaine_id))]);
  if (errL) console.error('Codes de réponse non lus', errL);
  for (const j of data ?? []) codes.set(j.semaine_id + '|' + j.agent_id, j.jeton);
  return codes;
}
function blocReponseHtml(semaines: SemaineAFaire[]): string {
  const b = (url: string, texte: string, fond: string, encre: string) =>
    `<a href="${echapper(url)}" style="display:inline-block;margin:6px 8px 6px 0;padding:12px 18px;border:2px solid #1B2A41;border-radius:3px;background:${fond};color:${encre};text-decoration:none;font-weight:bold">${texte}</a>`;
  if (!semaines.length) return '';
  const j = semaines[semaines.length - 1].jeton;       // le lien reste valable jusqu'à la dernière semaine
  if (semaines.length === 1) {
    return '<p>' + b(lienReponse(j, 'oui'), semaines[0].partage ? 'Toute la semaine' : 'Disponible', '#1B2A41', '#FFFFFF') +
      (semaines[0].partage ? b(lienReponse(j, 'jours'), 'Certains jours', '#1B2A41', '#FFFFFF') : '') + b(lienReponse(j, 'non'), 'Indisponible', '#FFFFFF', '#1B2A41') + '</p>';
  }
  return `<ul>${semaines.map(s => `<li>${echapper(s.libelle)}</li>`).join('')}</ul>` +
    '<p>' + b(lienReponse(j), `Répondre pour les ${semaines.length} semaines`, '#1B2A41', '#FFFFFF') + '</p>';
}
const blocReponseTexte = (semaines: SemaineAFaire[]) => !semaines.length ? '' : semaines.length === 1
  ? `\nDisponible : ${lienReponse(semaines[0].jeton, 'oui')}${semaines[0].partage ? '\nCertains jours : ' + lienReponse(semaines[0].jeton, 'jours') : ''}\nIndisponible : ${lienReponse(semaines[0].jeton, 'non')}\n`
  : semaines.map(s => `- ${s.libelle}\n`).join('') + `\nRépondre pour toutes ces semaines : ${lienReponse(semaines[semaines.length - 1].jeton)}\n`;

// ---------- Envoi Brevo ----------
// `liste` : lignes affichées en liste à puces sous le texte.
// `lien` : adresse ouverte par le lien du message (par défaut, l'accueil de l'appli).
// `aFaire` : semaines à déclarer, avec leurs boutons de réponse (remplacent la liste).
async function envoyer(to: { email: string; nom: string }, sujet: string, texte: string,
                       liste: string[] = [], lien: string = APP_URL, aFaire: SemaineAFaire[] = [], libelleLien = ''): Promise<void> {
  if (aFaire.length) liste = [];
  const html = `<p>Bonjour ${echapper(to.nom)},</p><p>${echapper(texte)}</p>` +
    (liste.length ? `<ul>${liste.map(l => `<li>${echapper(l)}</li>`).join('')}</ul>` : '') +
    blocReponseHtml(aFaire) +
    `<p><a href="${echapper(lien)}">${libelleLien ? echapper(libelleLien) : lien === APP_URL ? 'Ouvrir le planning des astreintes' : aFaire.length ? 'Répondre plutôt dans l\'application' : 'Déclarer ma disponibilité'}</a></p>` +
    `<p style="color:#777;font-size:12px">Message automatique — Commune de Pasly.</p>`;
  const res = await fetch('https://api.brevo.com/v3/smtp/email', {
    method: 'POST',
    headers: { 'api-key': BREVO_API_KEY, 'Content-Type': 'application/json', 'Accept': 'application/json' },
    body: JSON.stringify({
      sender: { name: SENDER_NAME, email: SENDER_EMAIL },
      replyTo: { name: SENDER_NAME, email: SENDER_EMAIL },   // sinon « Répondre » écrit à l'adresse technique de Brevo
      to: [{ email: to.email, name: to.nom }],
      subject: sujet,
      htmlContent: html,
      textContent: `Bonjour ${to.nom},\n\n${texte}\n${liste.map(l => `- ${l}\n`).join('')}${blocReponseTexte(aFaire)}\n${lien}`
    })
  });
  if (!res.ok) throw new Error(`Brevo ${res.status} : ${await res.text()}`);
}

// Seule la tâche programmée (clé service_role) peut déclencher la fonction.
// Appel « serveur » (tâche programmée, déclencheur de la base) : le jeton
// présenté doit être une vraie clé de service. Lire le rôle inscrit dans le
// jeton ne prouve rien à lui seul (n'importe qui peut écrire « service_role »
// dans un faux jeton) : la clé est donc comparée à celle du serveur et, si
// elle diffère (ancienne clé encore valide…), validée auprès de Supabase.
// La fonction reste ainsi protégée même si la vérification des jetons en
// amont (« verify_jwt ») était un jour désactivée lors d'un déploiement.
function roleDuJeton(jwt: string): string | null {
  try { return JSON.parse(atob(jwt.split('.')[1].replace(/-/g, '+').replace(/_/g, '/'))).role ?? null; }
  catch { return null; }
}
function egal(a: string, b: string): boolean {               // comparaison à durée constante
  if (a.length !== b.length) return false;
  let r = 0; for (let i = 0; i < a.length; i++) r |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return r === 0;
}
async function estCleServeur(jwt: string): Promise<boolean> {
  const url = Deno.env.get('SUPABASE_URL') ?? '';
  const cle = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
  if (!jwt) return false;
  if (cle && egal(jwt, cle)) return true;
  if (roleDuJeton(jwt) !== 'service_role') return false;
  try {
    const r = await fetch(`${url}/auth/v1/admin/users?page=1&per_page=1`, { headers: { apikey: jwt, Authorization: `Bearer ${jwt}` } });
    await r.body?.cancel();
    return r.ok;
  } catch { return false; }
}
function estAppelServeur(req: Request): Promise<boolean> {
  return estCleServeur((req.headers.get('Authorization') ?? '').replace(/^Bearer\s+/i, ''));
}

// `cle` identifie un rappel pour un destinataire précis : une fois envoyé,
// il n'est plus jamais renvoyé à cette personne. `agentId` + `contexte` :
// notification (cloche + alerte téléphone) créée en même temps que l'email.
// `liste` / `lien` : voir envoyer(). `notif` : texte de la notification s'il
// diffère de celui de l'email. `clesSupp` : autres rappels couverts par le même
// email (rappel groupé), mémorisés eux aussi une fois l'email parti.
type Envoi = { type: string; email: string; nom: string; sujet: string; texte: string; cle?: string;
               agentId?: string; contexte?: Record<string, unknown>;
               liste?: string[]; lien?: string; libelleLien?: string; notif?: string; clesSupp?: string[]; aFaire?: SemaineAFaire[] };

Deno.serve(async (req) => {
  if (!(await estAppelServeur(req))) return new Response('Accès refusé.', { status: 403 });
  const test = new URL(req.url).searchParams.get('test') === '1';
  if (!test && (!BREVO_API_KEY || !SENDER_EMAIL)) {
    return new Response('Secrets BREVO_API_KEY / BREVO_SENDER_EMAIL manquants.', { status: 500 });
  }

  const sb = createClient(SUPABASE_URL, SERVICE_KEY);
  const today = aujourdhuiParis();
  const demain = ajouterJours(today, 1);
  const dans2j = ajouterJours(today, 2);
  const dans7j = ajouterJours(today, 7);
  const dans15j = ajouterJours(today, 15);

  const { data: agents, error: errA } = await sb.from('agents').select('id, nom, email, role, actif');
  if (errA) return new Response(errA.message, { status: 500 });
  const agentById = Object.fromEntries((agents ?? []).map(a => [a.id, a]));
  const admins = (agents ?? []).filter(a => a.role === 'admin' && a.actif && a.email);

  const rapport: Envoi[] = [];
  const echecs: string[] = [];

  // Rappels déjà reçus, destinataire par destinataire (voir migration 20261029).
  // Seuls les 30 derniers jours comptent : un rappel plus ancien ne peut plus être en attente.
  const il30j = new Date(Date.now() - 30 * 86400000).toISOString();
  const { data: dejaEnvoyes, error: errR } = await sb.from('rappels_envoyes').select('cle').gte('envoye_le', il30j);
  if (errR) return new Response(errR.message, { status: 500 });
  const dejaRecu = new Set((dejaEnvoyes ?? []).map(r => r.cle));

  // Envoie une série de messages ; renvoie true si TOUS sont partis
  // (ou avaient déjà été reçus lors d'une tentative précédente).
  async function traiter(lot: Envoi[]): Promise<boolean> {
    let ok = true;
    for (const e of lot) {
      if (e.cle && dejaRecu.has(e.cle)) continue;
      rapport.push(e);
      if (test) continue;
      // Notification + alerte téléphone : indépendante de l'email (elle part
      // même si Brevo échoue), et jamais deux fois pour le même rappel.
      if (e.agentId && e.cle && !dejaRecu.has(e.cle + '|alerte')) {
        const { error: errN } = await sb.from('notifications').insert({
          agent_id: e.agentId, type: 'rappel', message: '⏰ ' + (e.notif ?? e.texte), contexte: e.contexte ?? null
        });
        if (errN) echecs.push(`notification ${e.cle} : ${errN.message}`);
        else {
          dejaRecu.add(e.cle + '|alerte');
          await sb.from('rappels_envoyes').upsert({ cle: e.cle + '|alerte' }, { onConflict: 'cle', ignoreDuplicates: true });
        }
      }
      try { await envoyer({ email: e.email, nom: e.nom }, e.sujet, e.texte, e.liste, e.lien, e.aFaire, e.libelleLien); }
      catch (err) { ok = false; echecs.push(`${e.type} → ${e.email} : ${err}`); continue; }
      if (e.cle) {
        const cles = [e.cle, ...(e.clesSupp ?? [])];
        cles.forEach(c => dejaRecu.add(c));
        const { error } = await sb.from('rappels_envoyes').upsert(cles.map(c => ({ cle: c })), { onConflict: 'cle', ignoreDuplicates: true });
        if (error) echecs.push(`mémorisation ${e.cle} : ${error.message}`);
      }
    }
    return ok;
  }

  // 1. Événements d'aujourd'hui ou de demain
  const { data: evenements } = await sb.from('evenements').select('*')
    .gte('date', today).lte('date', demain).eq('rappel_24h_envoye', false);
  if (evenements?.length) {
    const idsEv = evenements.map(e => e.id);
    const [{ data: liens }, { data: absents }] = await Promise.all([
      sb.from('evenements_agents').select('evenement_id, agent_id').in('evenement_id', idsEv),
      sb.from('evenements_reponses').select('evenement_id, agent_id').in('evenement_id', idsEv).eq('reponse', 'absent')
    ]);
    // Ceux qui ont déjà répondu « absent » ne sont pas relancés.
    const estAbsent = new Set((absents ?? []).map(r => r.evenement_id + '|' + r.agent_id));
    for (const ev of evenements) {
      const quand = ev.date === today ? "aujourd'hui" : 'demain';
      const lot = (liens ?? []).filter(l => l.evenement_id === ev.id && !estAbsent.has(ev.id + '|' + l.agent_id))
        .map(l => agentById[l.agent_id]).filter(a => a && a.actif && a.email)
        .map(a => ({
          type: 'evenement', email: a.email, nom: a.nom,
          cle: `evenement|${ev.id}|${ev.date}|${a.id}`, agentId: a.id,
          contexte: { tab: ev.publie_reponses ? 'dispos' : 'planning', evenement_id: ev.id },
          sujet: `Rappel — ${ev.intitule} ${quand}`,
          texte: `Vous êtes désigné(e) pour : ${ev.intitule}, ${quand} ${dateLongue(ev.date)}` +
            `${ev.heure ? ' à ' + ev.heure : ''}${ev.lieu ? ' (' + ev.lieu + ')' : ''}.`
        }));
      if (await traiter(lot) && !test) await sb.from('evenements').update({ rappel_24h_envoye: true }).eq('id', ev.id);
    }
  }

  // 2. Astreintes publiées débutant dans 48 h ou moins
  const { data: semainesProches } = await sb.from('semaines').select('*')
    .eq('statut', 'publiee').gte('date_debut', today).lte('date_debut', dans2j).eq('rappel_48h_envoye', false);
  if (semainesProches?.length) {
    const { data: plannings } = await sb.from('planning').select('semaine_id, agent_id')
      .in('semaine_id', semainesProches.map(s => s.id));
    const { data: joursPris } = await sb.from('remplacements_jour').select('semaine_id, date')
      .in('semaine_id', semainesProches.map(s => s.id)).eq('statut', 'acceptee');
    for (const s of semainesProches) {
      const pris = new Set((joursPris ?? []).filter(r => r.semaine_id === s.id).map(r => r.date));
      const siens = joursEntre(s.date_debut, s.date_fin).filter(j => !pris.has(j));
      const p = (plannings ?? []).find(p => p.semaine_id === s.id);
      const a = p && agentById[p.agent_id];
      const lot = (a && a.actif && a.email && siens.length) ? [{
        type: 'astreinte', email: a.email, nom: a.nom,
        cle: `astreinte|${s.id}|${s.date_debut}|${a.id}`, agentId: a.id,
        contexte: { tab: 'planning', semaine_id: s.id },
        sujet: 'Rappel — Votre astreinte débute bientôt',
        texte: pris.size ? `Vous êtes d'astreinte ${joursEnClair(siens)}. Les autres jours de la semaine sont assurés par un autre élu.`
          : `Votre astreinte débute le ${dateLongue(s.date_debut)} et se termine le ${dateLongue(s.date_fin)}.`
      }] : [];
      if (await traiter(lot) && !test) await sb.from('semaines').update({ rappel_48h_envoye: true }).eq('id', s.id);
    }
  }

  // 2 bis. Remplacements d'un jour acceptés, pour aujourd'hui ou demain → le remplaçant
  const { data: remplacements } = await sb.from('remplacements_jour').select('*')
    .eq('statut', 'acceptee').gte('date', today).lte('date', demain).eq('rappel_envoye', false).order('date');
  // Jours voisins du même élu dans la même semaine : un seul rappel pour la suite.
  const { data: voisins } = remplacements?.length ? await sb.from('remplacements_jour').select('semaine_id, date, agent_remplacant_id')
    .eq('statut', 'acceptee').in('semaine_id', remplacements.map(r => r.semaine_id)) : { data: [] };
  for (const r of remplacements ?? []) {
    const siens = new Set((voisins ?? []).filter(v => v.semaine_id === r.semaine_id && v.agent_remplacant_id === r.agent_remplacant_id).map(v => v.date));
    if (siens.has(ajouterJours(r.date, -1))) {          // déjà annoncé avec le premier jour de la suite
      if (!test) await sb.from('remplacements_jour').update({ rappel_envoye: true }).eq('id', r.id);
      continue;
    }
    const suite = [r.date];
    while (siens.has(ajouterJours(suite[suite.length - 1], 1))) suite.push(ajouterJours(suite[suite.length - 1], 1));
    const a = agentById[r.agent_remplacant_id];
    const titulaire = agentById[r.agent_demandeur_id];
    const quand = r.date === today ? "aujourd'hui" : 'demain';
    const lot = (a && a.actif && a.email) ? [{
      type: 'remplacement', email: a.email, nom: a.nom,
      cle: `remplacement|${r.id}|${r.date}|${a.id}`, agentId: a.id,
      contexte: { tab: 'planning', semaine_id: r.semaine_id },
      sujet: `Rappel — Vous êtes d'astreinte ${quand}`,
      texte: r.partage ? `Vous êtes d'astreinte ${joursEnClair(suite)} (semaine partagée).`
        : suite.length > 1 ? `Vous remplacez ${titulaire ? titulaire.nom : "l'agent titulaire"} pour l'astreinte ${joursEnClair(suite)}.`
        : `Vous remplacez ${titulaire ? titulaire.nom : "l'agent titulaire"} pour l'astreinte de ${quand}, ${dateLongue(r.date)}.`
    }] : [];
    if (await traiter(lot) && !test) await sb.from('remplacements_jour').update({ rappel_envoye: true }).eq('id', r.id);
  }

  // 3. Semaines non publiées dans 15 jours ou moins → alerte aux admins.
  // Quatre paliers (J-15, J-7, J-3, J-1), chacun une seule fois par personne ;
  // un matin manqué est rattrapé le lendemain, au palier en cours.
  const { data: nonPubliees } = await sb.from('semaines').select('*')
    .neq('statut', 'publiee').gte('date_debut', today).lte('date_debut', dans15j).order('date_debut');
  if (nonPubliees?.length) {
    const idsS = nonPubliees.map(s => s.id);
    const [{ data: concernes }, { data: declarees }, { data: proposes }] = await Promise.all([
      sb.from('agents').select('id, nom, role, actif, eligible_astreinte, categorie').order('nom'),
      sb.from('disponibilites').select('semaine_id, agent_id, niveau').in('semaine_id', idsS),
      sb.from('planning').select('semaine_id, agent_id').in('semaine_id', idsS)
    ]);
    const elus = (concernes ?? []).filter(a => a.actif && a.role !== 'lecteur' && a.eligible_astreinte !== false && a.categorie !== 'communal');
    for (const s of nonPubliees) {
      const jours = Math.round((Date.parse(s.date_debut) - Date.parse(today)) / 86400000);
      const palier = jours <= 1 ? 'J-1' : jours <= 3 ? 'J-3' : jours <= 7 ? 'J-7' : 'J-15';
      const niveau = new Map((declarees ?? []).filter(d => d.semaine_id === s.id).map(d => [d.agent_id, d.niveau]));
      const dispo = elus.filter(a => niveau.get(a.id) === 'oui').map(a => a.nom);
      const enPartie = elus.filter(a => niveau.get(a.id) === 'partiel').map(a => a.nom);
      const muets = elus.filter(a => !niveau.has(a.id)).map(a => a.nom);
      const propose = agentById[(proposes ?? []).find(p => p.semaine_id === s.id)?.agent_id ?? ''];
      const quand = jours <= 0 ? "commence aujourd'hui" : jours === 1 ? 'commence demain' : `commence dans ${jours} jours`;
      const base = `La semaine du ${dateLongue(s.date_debut)} au ${dateLongue(s.date_fin)} ${quand} et n'est pas publiée`;
      const maire = agentById[COPIE_MAIRE_ID];
      const copie = (palier === 'J-3' || palier === 'J-1') && maire && maire.actif && maire.email && maire.role !== 'admin' ? [maire] : [];
      const lot: Envoi[] = [...admins, ...copie].map(a => ({
        type: 'non_publiee', email: a.email, nom: a.nom,
        // Clé historique conservée pour J-15 : les alertes déjà parties ne sont pas renvoyées.
        cle: `non_publiee|${s.id}|${s.date_debut}|${a.id}${palier === 'J-15' ? '' : '|' + palier}`, agentId: a.id,
        contexte: { tab: a.role === 'admin' ? 'admin-planning' : 'planning', semaine_id: s.id },
        sujet: (a.role === 'admin' ? '' : 'Copie — ') + (palier === 'J-1' ? 'URGENT — ' : '') + `Astreinte non publiée : semaine du ${dateLongue(s.date_debut)}`,
        texte: base + ' :',
        notif: base + '.',
        liste: [
          propose ? `Titulaire proposé, à publier : ${propose.nom}` : 'Aucun titulaire proposé',
          `Disponibles : ${dispo.join(', ') || 'personne'}`,
          ...(enPartie.length ? [`Disponibles certains jours : ${enPartie.join(', ')}`] : []),
          `Sans réponse : ${muets.join(', ') || 'personne'}`,
          ...(a.role === 'admin' ? [] : ['Message envoyé en copie, pour information'])
        ]
      }));
      if (await traiter(lot) && !test && !s.rappel_non_prise_envoye) {
        await sb.from('semaines').update({ rappel_non_prise_envoye: true }).eq('id', s.id);
      }
    }
  }

  // 4. Disponibilités non déclarées à l'approche de la date limite.
  // Deux rappels par semaine ouverte : « J-7 » (de 7 à 3 jours avant la date
  // limite) et « J-2 » (de 2 jours avant jusqu'au jour même). Chacun ne part
  // qu'une fois par personne et par semaine ; les plages (plutôt qu'un jour
  // précis) rattrapent un matin où l'envoi aurait échoué. Une semaine créée
  // la veille ou le jour même est ignorée : ses agents viennent d'être prévenus.
  const { data: ouvertes } = await sb.from('semaines').select('*')
    .eq('statut', 'ouverte').gte('date_limite_dispo', today).lte('date_limite_dispo', dans7j).order('date_debut');
  const hier = ajouterJours(today, -1);
  const aRappeler = (ouvertes ?? []).filter(s =>
    new Date(s.created_at).toLocaleDateString('sv-SE', { timeZone: 'Europe/Paris' }) < hier);
  if (aRappeler.length) {
    const [{ data: eligibles }, { data: dispos }] = await Promise.all([
      sb.from('agents').select('id, nom, email, role, actif, eligible_astreinte, categorie'),
      sb.from('disponibilites').select('semaine_id, agent_id').in('semaine_id', aRappeler.map(s => s.id))
    ]);
    const aRepondu = new Set((dispos ?? []).map(d => d.semaine_id + '|' + d.agent_id));
    const lot: Envoi[] = [];
    const duesPar = new Map<Envoi, any[]>();       // semaines à déclarer, pour les boutons de réponse
    for (const a of eligibles ?? []) {
      if (!a.actif || !a.email || a.role === 'lecteur' || a.eligible_astreinte === false || a.categorie === 'communal') continue;
      const dus = aRappeler.map(s => ({
        s, cle: `dispo|${s.id}|${s.date_limite_dispo <= dans2j ? 'J-2' : 'J-7'}|${a.id}`
      })).filter(x => !aRepondu.has(x.s.id + '|' + a.id) && !dejaRecu.has(x.cle));
      if (!dus.length) continue;
      const s = dus[0].s;
      const un = dus.length === 1;
      lot.push({
        type: 'disponibilite', email: a.email, nom: a.nom,
        cle: dus[0].cle, clesSupp: dus.slice(1).map(x => x.cle), agentId: a.id,
        contexte: { tab: 'dispos', semaine_id: s.id },
        lien: `${APP_URL}?onglet=dispos&semaine=${s.id}`,
        sujet: un ? 'Rappel — Disponibilité à déclarer' : 'Rappel — Disponibilités à déclarer',
        texte: un
          ? `Vous n'avez pas encore déclaré votre disponibilité pour la semaine du ${dateLongue(s.date_debut)} au ${dateLongue(s.date_fin)}. Date limite : ${dateLongue(s.date_limite_dispo)}.`
          : `Vous n'avez pas encore déclaré votre disponibilité pour les ${dus.length} semaines suivantes :`,
        liste: un ? undefined : dus.map(x => `du ${dateLongue(x.s.date_debut)} au ${dateLongue(x.s.date_fin)} — date limite : ${dateLongue(x.s.date_limite_dispo)}`),
        notif: un ? undefined : `Disponibilités à déclarer pour ${dus.length} semaines. Première date limite : ${dateLongue(dus.map(x => x.s.date_limite_dispo).sort()[0])}.`
      });
      duesPar.set(lot[lot.length - 1], dus.map(x => x.s));
    }
    if (!test) {
      const codes = await codesReponse(sb, [...duesPar].flatMap(([e, sem]) => sem.map(s => ({ semaine_id: s.id, agent_id: e.agentId! }))));
      for (const [e, sem] of duesPar) {
        const liens = sem.map(s => ({ s, j: codes.get(s.id + '|' + e.agentId) }));
        if (liens.every(x => x.j)) e.aFaire = liens.map(({ s, j }) => ({
          libelle: `Du ${dateLongue(s.date_debut)} au ${dateLongue(s.date_fin)}, avant le ${dateLongue(s.date_limite_dispo)}`, jeton: j!, partage: s.partage_possible === true
        }));
      }
    }
    await traiter(lot);
  }

  // 5. Fin du planning : aucune semaine créée après la dernière. Les réponses
  // étant attendues 30 jours avant, on prévient 60, 40 puis 20 jours avant.
  // Même calcul que suiteDuPlanning() dans index.html (qui l'affiche dès 75 jours).
  const { data: derniere, error: errF } = await sb.from('semaines').select('date_debut, date_fin')
    .gte('date_fin', today).order('date_debut', { ascending: false }).limit(1).maybeSingle();
  if (errF) echecs.push(`fin du planning : ${errF.message}`);
  else {
    const jourSem = new Date(today + 'T12:00:00Z').getUTCDay() || 7;
    const manquante = derniere ? ajouterJours(derniere.date_debut, 7) : ajouterJours(today, 8 - jourSem);
    const reste = Math.round((Date.parse(manquante) - Date.parse(today)) / 86400000);
    if (reste <= 60) {
      const palier = reste <= 20 ? 'J-20' : reste <= 40 ? 'J-40' : 'J-60';
      const limite = ajouterJours(manquante, -30);
      const constat = derniere ? `Le planning des astreintes s'arrête le ${dateLongue(derniere.date_fin)}` : `Aucune semaine d'astreinte n'est créée`;
      await traiter(admins.map(a => ({
        type: 'fin_planning', email: a.email, nom: a.nom,
        cle: `fin_planning|${manquante}|${palier}|${a.id}`, agentId: a.id,
        contexte: { tab: 'dashboard' }, lien: `${APP_URL}?onglet=dashboard`, libelleLien: 'Créer les semaines suivantes',
        sujet: 'Astreintes — semaines suivantes à créer',
        texte: `${constat}. ` + (limite >= today
          ? `Pour la semaine du ${dateLongue(manquante)}, les réponses des élus sont attendues avant le ${dateLongue(limite)}.`
          : `La semaine du ${dateLongue(manquante)} approche : le délai de réponse de 30 jours est déjà entamé.`)
      })));
    }
  }

  const resume = { mode: test ? 'test (rien envoyé)' : 'réel', date: today, envois: rapport.length, echecs, detail: rapport.map(r => ({ type: r.type, a: r.nom, sujet: r.sujet })) };
  return new Response(JSON.stringify(resume, null, 2), { status: echecs.length ? 500 : 200, headers: { 'Content-Type': 'application/json; charset=utf-8' } });
});

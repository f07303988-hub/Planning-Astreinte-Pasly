// Service worker — Pasly RH & Planning
// Permet d'ouvrir l'appli sans réseau et d'y consulter les dernières données
// affichées (planning, astreinte de la semaine, téléphones…).
//
// Stratégie :
//   - page, manifeste, icônes : réseau d'abord, copie locale si hors ligne ;
//   - bibliothèque Supabase (CDN) et polices : copie locale, mise à jour en arrière-plan ;
//   - lectures de données Supabase (GET /rest/v1/) : réseau d'abord, dernière
//     réponse gardée pour le mode hors ligne ;
//   - toute écriture (POST, PATCH, DELETE, fonctions, connexion) : jamais
//     interceptée, elle exige le réseau.
// Les données gardées sont effacées à la déconnexion (message « vider-donnees »).

const VERSION = '2026-12-28b';
const CACHE_APPLI = 'appli-' + VERSION;
const CACHE_DONNEES = 'donnees';
// Même adresse que dans index.html (à changer aux deux endroits).
const BIBLIOTHEQUE = 'https://cdn.jsdelivr.net/npm/@supabase/supabase-js@2.119.0/dist/umd/supabase.js';
const FICHIERS_APPLI = ['./', 'index.html', 'manifest.webmanifest', 'icon-192.png', 'icon-512.png',
  'polices/fraunces-latin-opsz-normal.woff2', 'polices/ibm-plex-sans-latin-400-normal.woff2',
  'polices/ibm-plex-sans-latin-500-normal.woff2', 'polices/ibm-plex-sans-latin-600-normal.woff2'];

self.addEventListener('install', (e) => {
  e.waitUntil((async () => {
    const c = await caches.open(CACHE_APPLI);
    // « reload » : sans passer par la copie que le téléphone garde jusqu'à 10 minutes.
    await c.addAll(FICHIERS_APPLI.map(f => new Request(f, { cache: 'reload' })));
    // La bibliothèque est mise de côté dès l'installation : sans elle, l'appli ne
    // s'ouvrait plus hors ligne juste après une mise à jour. CDN injoignable :
    // on reprend la copie de la version précédente.
    const lib = new Request(BIBLIOTHEQUE, { mode: 'cors', credentials: 'omit' });
    try { await c.add(lib); }
    catch (err) { const copie = await caches.match(lib, { ignoreVary: true }); if (copie) await c.put(lib, copie); }
    await self.skipWaiting();
  })());
});

self.addEventListener('activate', (e) => {
  e.waitUntil(
    caches.keys()
      .then(noms => Promise.all(noms.filter(n => n.startsWith('appli-') && n !== CACHE_APPLI).map(n => caches.delete(n))))
      .then(() => self.clients.claim())
  );
});

self.addEventListener('message', (e) => {
  if (e.data === 'vider-donnees') e.waitUntil(caches.delete(CACHE_DONNEES));
});

// ---------- Alertes sur le téléphone (notifications push) ----------
// Une alerte est TOUJOURS affichée à la réception (exigé par iPhone, qui
// coupe sinon les alertes de l'appli).
self.addEventListener('push', (e) => {
  let d = {};
  try { d = e.data ? e.data.json() : {}; } catch (err) { d = { body: e.data ? e.data.text() : '' }; }
  e.waitUntil(self.registration.showNotification(d.title || 'Pasly RH & Planning', {
    body: d.body || 'Nouvelle notification.',
    icon: 'icon-192.png',
    badge: 'icon-192.png',
    tag: d.tag || undefined,
    data: { tab: d.tab || null, semaine_id: d.semaine_id || null, evenement_id: d.evenement_id || null, type: d.type || null }
  }));
});

// Toucher l'alerte : ouvre l'appli (ou la ramène au premier plan) au bon onglet.
self.addEventListener('notificationclick', (e) => {
  e.notification.close();
  const ctx = e.notification.data || {};
  const url = new URL('./', self.registration.scope);
  if (ctx.tab) url.searchParams.set('onglet', ctx.tab);
  if (ctx.semaine_id) url.searchParams.set('semaine', ctx.semaine_id);
  if (ctx.evenement_id) url.searchParams.set('evenement', ctx.evenement_id);
  if (ctx.type) url.searchParams.set('type', ctx.type);
  e.waitUntil((async () => {
    const fenetres = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const f of fenetres) {
      if (f.url.startsWith(self.registration.scope) && 'focus' in f) {
        f.postMessage({ type: 'ouvrir-contexte', tab: ctx.tab, semaine_id: ctx.semaine_id, evenement_id: ctx.evenement_id, notif: ctx.type });
        return f.focus();
      }
    }
    return self.clients.openWindow(url.href);
  })());
});

// `options` : { cache: 'no-cache' } pour les fichiers de l'appli, afin qu'une
// mise à jour soit visible dès l'ouverture suivante (sinon jusqu'à 10 minutes d'attente).
async function reseauDabord(requete, nomCache, cleCache, options) {
  try {
    const reponse = await fetch(requete, options);
    if (reponse && (reponse.ok || reponse.type === 'opaque')) {
      const cache = await caches.open(nomCache);
      cache.put(cleCache || requete, reponse.clone());
    }
    return reponse;
  } catch (err) {
    const copie = await caches.match(cleCache || requete, { ignoreVary: true, ignoreSearch: false });
    if (copie) return copie;
    throw err;
  }
}

async function copieLocaleDabord(requete) {
  const cache = await caches.open(CACHE_APPLI);
  const copie = await cache.match(requete, { ignoreVary: true });
  const miseAJour = fetch(requete).then(r => {
    if (r && (r.ok || r.type === 'opaque')) cache.put(requete, r.clone());
    return r;
  }).catch(() => null);
  return copie || (await miseAJour) || Response.error();
}

self.addEventListener('fetch', (e) => {
  const req = e.request;
  if (req.method !== 'GET') return;            // écritures : toujours en direct
  const url = new URL(req.url);

  // Lectures de données Supabase
  if (url.pathname.includes('/rest/v1/')) {
    e.respondWith(reseauDabord(req, CACHE_DONNEES));
    return;
  }
  // Connexion, fonctions, stockage Supabase : jamais mis en cache
  if (url.hostname.endsWith('.supabase.co')) return;

  // Bibliothèque externe (les polices sont désormais servies par l'appli elle-même)
  if (url.hostname === 'cdn.jsdelivr.net') {
    e.respondWith(copieLocaleDabord(req));
    return;
  }

  // Fichiers de l'appli (même origine)
  if (url.origin === self.location.origin) {
    // Page de réponse depuis un email : toujours en direct. La garder en copie
    // la ferait passer pour l'accueil de l'appli en mode hors ligne.
    // Même règle pour la notice sur les données personnelles.
    if (/\/(reponse|confidentialite)\.html$/.test(url.pathname)) return;
    // Toute ouverture de page (y compris avec le lien de connexion dans l'adresse)
    // retombe sur index.html si le réseau manque.
    const cle = req.mode === 'navigate' ? new Request(new URL('index.html', self.registration.scope)) : req;
    e.respondWith(reseauDabord(req, CACHE_APPLI, cle, { cache: 'no-cache' }));
  }
});

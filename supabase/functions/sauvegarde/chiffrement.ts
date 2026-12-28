// Chiffrement des sauvegardes envoyées par email.
// Fichier IDENTIQUE dans « sauvegarde » et « relais-sauvegarde » : modifier les deux.
//
// Clé tirée du mot de passe (PBKDF2, SHA-256, 600 000 tours), puis AES-256-GCM :
// sans le mot de passe, le fichier est illisible ; modifié, il est refusé.
// Le résultat est un texte JSON, à ouvrir avec la page « ouvrir-sauvegarde.html ».
// Le mot de passe est le secret SAUVEGARDE_MOT_DE_PASSE (jamais dans le code, qui est public).

export const FORMAT = 'sauvegarde-pasly-chiffree-1';
const TOURS = 600_000;

function versBase64(octets: Uint8Array): string {
  let s = '';
  for (let i = 0; i < octets.length; i += 0x8000) s += String.fromCharCode(...octets.subarray(i, i + 0x8000));
  return btoa(s);
}
export function depuisBase64(texte: string): Uint8Array {
  const s = atob(texte);
  const o = new Uint8Array(s.length);
  for (let i = 0; i < s.length; i++) o[i] = s.charCodeAt(i);
  return o;
}

// Prépare la clé une seule fois, puis chiffre autant de fichiers que voulu.
// Renvoie le contenu de la pièce jointe, déjà en base64 (attendu par Brevo).
export async function preparerChiffrement(motDePasse: string) {
  const enc = new TextEncoder();
  const sel = crypto.getRandomValues(new Uint8Array(16));
  const base = await crypto.subtle.importKey('raw', enc.encode(motDePasse.trim().normalize('NFC')), 'PBKDF2', false, ['deriveKey']);
  const cle = await crypto.subtle.deriveKey({ name: 'PBKDF2', hash: 'SHA-256', salt: sel, iterations: TOURS }, base,
    { name: 'AES-GCM', length: 256 }, false, ['encrypt']);
  return async (nom: string, contenu: Uint8Array): Promise<string> => {
    const iv = crypto.getRandomValues(new Uint8Array(12));
    // Le nom et le format sont protégés eux aussi : les changer fait échouer l'ouverture.
    const donnees = new Uint8Array(await crypto.subtle.encrypt(
      { name: 'AES-GCM', iv, additionalData: enc.encode(`${FORMAT}|${nom}|${TOURS}`) }, cle, contenu));
    return versBase64(enc.encode(JSON.stringify({
      format: FORMAT,
      aide: 'Fichier chiffré. A ouvrir avec la page « ouvrir-sauvegarde.html » de l\'application et le mot de passe des sauvegardes.',
      nom, tours: TOURS, sel: versBase64(sel), iv: versBase64(iv), donnees: versBase64(donnees)
    })));
  };
}

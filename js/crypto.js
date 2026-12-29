// Шифрование. Всё делает встроенный в браузер WebCrypto, своих алгоритмов здесь нет.
// Документы зашифрованы главным ключом (AES-256-GCM). Главный ключ лежит на диске
// только в завёрнутом виде: под паролем и, если включено, под ключом Face ID.
const S = crypto.subtle, te = new TextEncoder(), td = new TextDecoder();
export const ITER = 600000;
export const rnd = n => crypto.getRandomValues(new Uint8Array(n));
export const uid = () => [...rnd(12)].map(b => b.toString(16).padStart(2, '0')).join('');

export async function passwordKey(password, salt, iterations = ITER) {
  const raw = await S.importKey('raw', te.encode(password.normalize('NFKC')), 'PBKDF2', false, ['deriveKey']);
  return S.deriveKey({ name: 'PBKDF2', hash: 'SHA-256', salt, iterations }, raw, { name: 'AES-GCM', length: 256 }, false, ['wrapKey', 'unwrapKey']);
}
async function faceKey(secret, salt) {
  const raw = await S.importKey('raw', secret, 'HKDF', false, ['deriveKey']);
  return S.deriveKey({ name: 'HKDF', hash: 'SHA-256', salt, info: te.encode('safe face id') }, raw, { name: 'AES-GCM', length: 256 }, false, ['wrapKey', 'unwrapKey']);
}
export const newMaster = () => S.generateKey({ name: 'AES-GCM', length: 256 }, true, ['encrypt', 'decrypt']);
export async function wrap(master, kek) { const iv = rnd(12); return { iv, ct: new Uint8Array(await S.wrapKey('raw', master, kek, { name: 'AES-GCM', iv })) }; }
export const unwrap = (w, kek, extractable = false) => S.unwrapKey('raw', w.ct, kek, { name: 'AES-GCM', iv: w.iv }, 'AES-GCM', extractable, ['encrypt', 'decrypt']);

// aad привязывает шифротекст к своему месту: записи нельзя незаметно поменять местами
export async function seal(key, bytes, aad) { const iv = rnd(12); return { iv, ct: new Uint8Array(await S.encrypt({ name: 'AES-GCM', iv, additionalData: te.encode(aad) }, key, bytes)) }; }
export const open = async (key, box, aad) => new Uint8Array(await S.decrypt({ name: 'AES-GCM', iv: box.iv, additionalData: te.encode(aad) }, key, box.ct));
export const sealJson = (key, v, aad) => seal(key, te.encode(JSON.stringify(v)), aad);
export const openJson = async (key, box, aad) => JSON.parse(td.decode(await open(key, box, aad)));

export const b64 = u => { let s = ''; for (let i = 0; i < u.length; i += 32768) s += String.fromCharCode(...u.subarray(i, i + 32768)); return btoa(s); };
export const unb64 = s => Uint8Array.from(atob(s), c => c.charCodeAt(0));

/* Face ID / Touch ID: ключ доступа с расширением PRF. Телефон после проверки лица
   выдаёт секрет, которым открывается главный ключ. Лицо приложение не видит. */
export const faceAvailable = async () => { try { return !!window.PublicKeyCredential && await PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable(); } catch { return false; } };
async function askFace(id, salt) {
  const c = await navigator.credentials.get({ publicKey: { challenge: rnd(32), userVerification: 'required', timeout: 60000, allowCredentials: [{ type: 'public-key', id, transports: ['internal'] }], extensions: { prf: { eval: { first: salt } } } } });
  return c?.getClientExtensionResults().prf?.results?.first;
}
export async function enrollFace(master) {
  const prfSalt = rnd(32), salt = rnd(16);
  const c = await navigator.credentials.create({ publicKey: {
    challenge: rnd(32), rp: { name: 'Личный сейф' }, user: { id: rnd(16), name: 'Личный сейф', displayName: 'Личный сейф' },
    pubKeyCredParams: [{ type: 'public-key', alg: -7 }, { type: 'public-key', alg: -257 }], timeout: 60000,
    authenticatorSelection: { authenticatorAttachment: 'platform', residentKey: 'preferred', userVerification: 'required' }, extensions: { prf: { eval: { first: prfSalt } } } } });
  const id = new Uint8Array(c.rawId), prf = c.getClientExtensionResults().prf;
  if (!prf?.enabled && !prf?.results) throw new Error('no-prf');
  const secret = prf.results?.first || await askFace(id, prfSalt);
  if (!secret) throw new Error('no-prf');
  return { id, prfSalt, salt, ...await wrap(master, await faceKey(secret, salt)) };
}
export async function openFace(face) {
  const secret = await askFace(face.id, face.prfSalt); if (!secret) throw new Error('no-prf');
  return unwrap(face, await faceKey(secret, face.salt));
}

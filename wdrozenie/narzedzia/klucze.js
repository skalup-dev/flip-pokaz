// Robi hasła i klucze Flipa przy pierwszym starcie (tylko w ${DANE}/klucze, nigdy w repo).
// Przy kolejnych startach niczego nie zmienia, tylko odświeża config.js i postgrest.conf.
// Nic nie kasuje. Uruchamiany w obrazie storage-api (jest tam node).
const fs = require('fs');
const crypto = require('crypto');
const KAT = '/dane/klucze';
const ADRES = process.env.ADRES || 'localhost';

const b64 = (b) => Buffer.from(b).toString('base64url');
function jwt(rola, sekret) {
  const teraz = Math.floor(Date.now() / 1000);
  const h = b64(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
  const p = b64(JSON.stringify({ role: rola, iss: 'supabase', iat: teraz, exp: teraz + 10 * 365 * 24 * 3600 }));
  const s = crypto.createHmac('sha256', sekret).update(`${h}.${p}`).digest('base64url');
  return `${h}.${p}.${s}`;
}
function zapisz(plik, tekst) {
  fs.writeFileSync(plik + '.tmp', tekst, { mode: 0o644 });
  fs.renameSync(plik + '.tmp', plik);
}

for (const f of ['klucze', 'baza', 'pliki']) fs.mkdirSync(`/dane/${f}`, { recursive: true });

const env = `${KAT}/wspolne.env`;
if (!fs.existsSync(env)) {
  const sekret = crypto.randomBytes(48).toString('base64url');
  const w = {
    POSTGRES_PASSWORD: crypto.randomBytes(24).toString('hex'),
    JWT_SECRET: sekret,
    ANON_KEY: jwt('anon', sekret),
    SERVICE_ROLE_KEY: jwt('service_role', sekret),
  };
  zapisz(env, Object.entries(w).map(([k, v]) => `${k}=${v}\n`).join(''));
  console.log('Nowe klucze zrobione.');
} else {
  console.log('Klucze już są, zostają bez zmian.');
}
const w = Object.fromEntries(fs.readFileSync(env, 'utf8').split('\n').filter((l) => l.includes('='))
  .map((l) => [l.slice(0, l.indexOf('=')), l.slice(l.indexOf('=') + 1)]));

// PostgREST (obraz bez powłoki) czyta ustawienia z pliku
zapisz(`${KAT}/postgrest.conf`, [
  `db-uri = "postgres://authenticator:${w.POSTGRES_PASSWORD}@baza:5432/postgres"`,
  'db-schemas = "public,storage,graphql_public"',
  'db-extra-search-path = "public"',
  'db-anon-role = "anon"',
  'db-max-rows = 1000',
  `jwt-secret = "${w.JWT_SECRET}"`,
  'jwt-secret-is-base64 = false',
  'app.settings.jwt_exp = "3600"', ''].join('\n'));

// config.js dla strony: adres serwera i klucz publiczny (anon – jawny z założenia)
zapisz(`${KAT}/config.js`, `window.FLIP_CFG = {\n  url: "https://${ADRES}",\n  key: "${w.ANON_KEY}"\n};\n`);
console.log(`config.js dla https://${ADRES} gotowy.`);

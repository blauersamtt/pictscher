// Nur für die Entwicklung: legt das Konto "apptest" an, um die App gegen den lokalen Server zu testen.
// Passwort kommt aus PZ_DEV_APPTEST_PASSWORT (.env.dev, nicht im Repo).
import { db } from '../src/db/db.js';
import { benutzerAnlegen } from '../src/library/bibliotheken.js';

const passwort = process.env.PZ_DEV_APPTEST_PASSWORT;
if (!passwort) throw new Error('PZ_DEV_APPTEST_PASSWORT fehlt in .env.dev');
const da = await db.selectFrom('benutzer').select('id').where('benutzername', '=', 'apptest').executeTakeFirst();
if (!da) await benutzerAnlegen({ benutzername: 'apptest', anzeigename: 'App Test', passwort, istAdmin: false }, null);
console.log(da ? 'apptest gibt es schon' : 'apptest angelegt');
await db.destroy();
process.exit(0);

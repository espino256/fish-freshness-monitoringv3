// Trusted workstation/server only. ADC credentials never go in Flutter or firmware.
import { initializeApp, applicationDefault } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';
const [uid, role] = process.argv.slice(2);
if (!uid || !['inspector', 'vendor', 'consumer', 'ph_device', 'camera_device', 'admin', 'super_admin'].includes(role)) {
  throw new Error('Usage: npm run role -- UID_OR_EMAIL inspector|vendor|consumer|ph_device|camera_device|admin|super_admin');
}
if (!process.env.GOOGLE_CLOUD_PROJECT) throw new Error('Set GOOGLE_CLOUD_PROJECT first.');
initializeApp({ credential: applicationDefault(), projectId: process.env.GOOGLE_CLOUD_PROJECT });
const auth = getAuth();
const user = uid.includes('@') ? await auth.getUserByEmail(uid) : await auth.getUser(uid);
if (['inspector', 'admin', 'super_admin'].includes(role) && !user.emailVerified) {
  throw new Error('Inspector access requires a verified email address.');
}
const device = role === 'ph_device' || role === 'camera_device';
// super_admin is the admin role plus a flag, so every admin rule still applies.
const { super_admin: _drop, ...rest } = user.customClaims ?? {};
await auth.setCustomUserClaims(user.uid, {
  ...rest,
  role: device ? role : 'authenticated',
  app_role: role === 'super_admin' ? 'admin' : role,
  ...(role === 'super_admin' ? { super_admin: true } : {}),
});
console.log('Claims assigned. Refresh the Firebase ID token to activate them.');

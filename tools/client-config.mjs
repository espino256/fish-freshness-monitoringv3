import { pathToFileURL } from 'node:url';

export function validClientConfig(url, key) {
  try {
    const parsed = new URL(url);
    if (parsed.origin !== 'https://lctbjufgqmuvkzshhsdl.supabase.co' ||
        !['', '/'].includes(parsed.pathname) || parsed.search || parsed.hash ||
        parsed.username || parsed.password) return false;
    if (/^sb_publishable_[A-Za-z0-9_-]+$/.test(key)) return true;
    if (!/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/.test(key)) return false;
    const parts = key.split('.');
    if (parts.length !== 3) return false;
    const payload = JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8'));
    return payload.role === 'anon' && payload.ref === 'lctbjufgqmuvkzshhsdl';
  } catch { return false; }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  if (!validClientConfig(process.argv[2] ?? '', process.argv[3] ?? '')) {
    console.error('Invalid client configuration. Use the AquaSense Supabase HTTPS URL and a publishable key (or legacy anon key).');
    process.exitCode = 1;
  }
}

"""Create an auditable client-only build snapshot; never deletes or changes source."""
import fnmatch
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parent.parent
target = Path(tempfile.mkdtemp(prefix='aquasense-build-')).resolve()
ignored = {'.git', '.dart_tool', '.gradle', '.cxx', 'build', 'node_modules',
           '.idea', 'oracleJdk-27', 'key.properties', 'local.properties', 'secrets.h'}

def ignore(directory, names):
    return [name for name in names if name in ignored or
            any(fnmatch.fnmatch(name, pattern) for pattern in
                ['*.jks', '*.keystore', '.env*', '*.hprof', '*.log', 'hs_err_pid*'])]

for name in ['lib', 'assets', 'android', 'web', 'native', 'scripts']:
    shutil.copytree(root / name, target / name, ignore=ignore)
for name in ['pubspec.yaml', 'pubspec.lock', 'analysis_options.yaml', '.metadata']:
    if (root / name).is_file(): shutil.copy2(root / name, target / name)
(target / 'tools').mkdir()
shutil.copy2(root / 'tools/client-config.mjs', target / 'tools/client-config.mjs')

# Whitelist public client values; never copy an entire environment/secrets file.
values = {}
for line in (root / 'supabase/.env').read_text(encoding='utf-8-sig').splitlines():
    match = re.match(r'\s*(?:export\s+)?(SUPABASE_URL|SUPABASE_PUBLISHABLE_KEY)\s*=\s*(.*?)\s*$', line)
    if match: values[match[1]] = match[2].strip('"\'')
validation = subprocess.run(['node', str(root / 'tools/client-config.mjs'),
    values.get('SUPABASE_URL', ''), values.get('SUPABASE_PUBLISHABLE_KEY', '')],
    capture_output=True)
if validation.returncode:
    raise RuntimeError('Invalid public client configuration; snapshot not configured.')
(target / 'supabase').mkdir()
(target / 'supabase/.env').write_text('\n'.join(f'{key}={values[key]}'
    for key in ['SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY']) + '\n')

files = []
for path in target.rglob('*'):
    if not path.is_file() or path == target / 'supabase/.env': continue
    relative = path.relative_to(target)
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    if digest != hashlib.sha256((root / relative).read_bytes()).hexdigest():
        raise RuntimeError('Source changed during snapshot. Retry before building.')
    files.append({'path': relative.as_posix(), 'sha256': digest})
manifest = {'source': str(root), 'snapshot': str(target),
            'client_files_match': True, 'files': files}
(root / 'docs/cloud-integration/ANDROID_SNAPSHOT.json').write_text(json.dumps(manifest, indent=2)+'\n')
(target / 'SOURCE_MANIFEST.json').write_text(json.dumps(manifest, indent=2)+'\n')
print(str(target))
print(f'Verified {len(files)} source files; public configuration whitelisted; no source files changed.')

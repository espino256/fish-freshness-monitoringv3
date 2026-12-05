"""Scan source/build bytes without printing matching credentials. APKs are unzipped in memory."""
import base64
import json
import os
from pathlib import Path
import re
import sys
import zipfile

PATTERNS = [re.compile(rb"sb_secret_[A-Za-z0-9_-]{16,}"),
            re.compile(rb"-----BEGIN (?:RSA |EC |ENCRYPTED )?PRIVATE KEY-----(?:[A-Za-z0-9+/=\r\n]|\\n){32,}-----END (?:RSA |EC |ENCRYPTED )?PRIVATE KEY-----"),
            re.compile(rb"postgres(?:ql)?://[^\s:/]+:[^\s@]+@")]
JWT = re.compile(rb"eyJ[A-Za-z0-9_-]+\.([A-Za-z0-9_-]+)\.[A-Za-z0-9_-]+")

def unsafe(data):
    if any(pattern.search(data) for pattern in PATTERNS):
        return True
    for match in JWT.finditer(data):
        try:
            value = match.group(1)
            payload = json.loads(base64.urlsafe_b64decode(value + b'=' * (-len(value) % 4)))
            if payload.get('role') == 'service_role':
                return True
        except (ValueError, UnicodeError):
            pass
    return False

checked = 0
failures = []
missing = []
for argument in sys.argv[1:]:
    root = Path(argument)
    if not root.exists():
        missing.append(str(root))
        print(f'MISSING artifact: {root}')
        continue
    def source_files(directory):
        for current, folders, names in os.walk(directory):
            folders[:] = [name for name in folders if name not in {'.gradle', '.cxx', 'build', 'oracleJdk-27', 'node_modules'}]
            for name in names:
                yield Path(current) / name
    files = [root] if root.is_file() else source_files(root)
    for path in files:
        if not path.is_file():
            continue
        checked += 1
        if path.suffix.lower() == '.apk':
            with zipfile.ZipFile(path) as archive:
                for name in archive.namelist():
                    if unsafe(archive.read(name)):
                        failures.append(f'{path}!{name}')
        elif unsafe(path.read_bytes()):
            failures.append(str(path))
print(f'Scanned {checked} files; privileged credential pattern findings: {len(failures)}')
for path in failures:
    print(f'REVIEW: {path}')
sys.exit(2 if missing else bool(failures))

#!/usr/bin/env bash
# Public client configuration only; Node provides strict shared validation.
# scripts/run-aquasense.sh -d chrome
# scripts/run-aquasense.sh --build apk --debug
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
env_file="$root/supabase/.env"
[[ -f "$env_file" ]] || { echo 'Missing supabase/.env. Copy supabase/.env.example first.' >&2; exit 1; }
url='' key=''
while IFS= read -r line || [[ -n "$line" ]]; do
  line="${line%$'\r'}"
  if [[ "$line" =~ ^[[:space:]]*(export[[:space:]]+)?(SUPABASE_URL|SUPABASE_PUBLISHABLE_KEY)[[:space:]]*=[[:space:]]*(.*)$ ]]; then
    name="${BASH_REMATCH[2]}" value="${BASH_REMATCH[3]}"
    value="${value%"${value##*[![:space:]]}"}"
    if [[ "$value" == \"*\" || "$value" == \'*\' ]]; then value="${value:1:${#value}-2}"; fi
    if [[ "$name" == SUPABASE_URL ]]; then url="$value"; else key="$value"; fi
  fi
done < "$env_file"
node "$root/tools/client-config.mjs" "$url" "$key"
cd "$root"
export AQUASENSE_NATIVE_STAGE="${AQUASENSE_NATIVE_STAGE:-cli}"
defines=("--dart-define=SUPABASE_URL=$url" "--dart-define=SUPABASE_PUBLISHABLE_KEY=$key")
if [[ "${1:-}" == '--build' ]]; then
  shift
  [[ $# -ge 1 && "$1" =~ ^(web|apk|appbundle)$ ]] || { echo 'Choose web, apk or appbundle.' >&2; exit 1; }
  target="$1"; shift
  exec flutter build "$target" "${defines[@]}" "$@"
fi
exec flutter run "${defines[@]}" "$@"

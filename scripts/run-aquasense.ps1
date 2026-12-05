param(
  [Alias('d')]
  [string] $DeviceId,
  [ValidateSet('web', 'apk', 'appbundle')]
  [string] $Build,
  [switch] $DebugBuild,
  [Parameter(ValueFromRemainingArguments = $true)]
  [string[]] $FlutterArgs
)

$ErrorActionPreference = 'Stop'
$launchArgs = @()
if ($DebugBuild) { $launchArgs += '--debug' }
if (-not [string]::IsNullOrWhiteSpace($DeviceId)) {
  $launchArgs += @('-d', $DeviceId)
}
if ($FlutterArgs) {
  $launchArgs += $FlutterArgs
}
$repoRoot = Split-Path -Parent $PSScriptRoot
$envFile = Join-Path $repoRoot 'supabase/.env'

if (-not (Test-Path -LiteralPath $envFile -PathType Leaf)) {
  throw 'Missing supabase/.env. Add SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY, then rerun this script.'
}

$values = @{}
foreach ($line in Get-Content -LiteralPath $envFile) {
  if ($line -match '^\s*(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$') {
    $value = $matches[2].Trim()
    if ($value.Length -ge 2 -and
        (($value.StartsWith('"') -and $value.EndsWith('"')) -or
         ($value.StartsWith("'") -and $value.EndsWith("'")))) {
      $value = $value.Substring(1, $value.Length - 2)
    }
    $values[$matches[1]] = $value
  }
}

$supabaseUrl = $values['SUPABASE_URL']
$publishableKey = $values['SUPABASE_PUBLISHABLE_KEY']
if ([string]::IsNullOrWhiteSpace($supabaseUrl) -or
    [string]::IsNullOrWhiteSpace($publishableKey)) {
  throw 'supabase/.env must define SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY.'
}
& node (Join-Path $repoRoot 'tools/client-config.mjs') $supabaseUrl $publishableKey
if ($LASTEXITCODE -ne 0) { throw 'Client configuration validation failed. No build was started.' }
if ($Build -and $DeviceId) { throw 'Use -Build or -DeviceId, not both.' }

$previousNativeStage = $env:AQUASENSE_NATIVE_STAGE
if ([string]::IsNullOrWhiteSpace($previousNativeStage)) {
  $env:AQUASENSE_NATIVE_STAGE = 'cli'
}
Push-Location $repoRoot
try {
  $operation = if ($Build) { @('build', $Build) } else { @('run') }
  & flutter @operation @launchArgs `
    "--dart-define=SUPABASE_URL=$supabaseUrl" `
    "--dart-define=SUPABASE_PUBLISHABLE_KEY=$publishableKey"
  $flutterExitCode = $LASTEXITCODE
  if ($null -eq $flutterExitCode) { $flutterExitCode = 0 }
  exit $flutterExitCode
}
finally {
  Pop-Location
  $env:AQUASENSE_NATIVE_STAGE = $previousNativeStage
}

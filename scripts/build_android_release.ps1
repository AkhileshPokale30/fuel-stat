[CmdletBinding()]
param(
    [string]$ConfigFile = 'config/supabase.local.json'
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$configPath = if ([IO.Path]::IsPathRooted($ConfigFile)) {
    $ConfigFile
} else {
    Join-Path $projectRoot $ConfigFile
}
if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
    throw 'Supabase client configuration is missing. Create config/supabase.local.json from the example.'
}
$clientConfig = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
$allowedFields = @('BACKEND_MODE', 'SUPABASE_URL', 'SUPABASE_PUBLISHABLE_KEY')
foreach ($field in $clientConfig.PSObject.Properties.Name) {
    if ($field -notin $allowedFields) {
        throw 'The release config may contain only BACKEND_MODE, SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY.'
    }
}
$clientUrl = $null
$validUrl = [Uri]::TryCreate([string]$clientConfig.SUPABASE_URL, [UriKind]::Absolute, [ref]$clientUrl)
if (-not $validUrl -or $clientUrl.Scheme -ne 'https' -or
    [string]::IsNullOrWhiteSpace($clientUrl.Host) -or $clientUrl.UserInfo) {
    throw 'A valid HTTPS Supabase project URL is required.'
}
$clientKey = [string]$clientConfig.SUPABASE_PUBLISHABLE_KEY
if (-not $clientKey.StartsWith('sb_publishable_') -or $clientKey.Length -le 'sb_publishable_'.Length) {
    throw 'A client-safe Supabase publishable key is required; secret and service-role keys are not allowed.'
}
if ($clientConfig.BACKEND_MODE -and $clientConfig.BACKEND_MODE -notin @('supabase', 'demo')) {
    throw 'Unsupported backend mode.'
}

$flutterCommand = Get-Command flutter.bat -ErrorAction SilentlyContinue
if ($flutterCommand) {
    $flutterPath = $flutterCommand.Source
} else {
    $sdkLine = Get-Content -LiteralPath (Join-Path $projectRoot 'android/local.properties') |
        Where-Object { $_.StartsWith('flutter.sdk=') } | Select-Object -First 1
    if (-not $sdkLine) { throw 'Flutter is not on PATH and flutter.sdk is missing from android/local.properties.' }
    $flutterSdkPath = $sdkLine.Substring('flutter.sdk='.Length).Replace('\\', '\').Replace('\:', ':')
    $flutterPath = Join-Path $flutterSdkPath 'bin/flutter.bat'
}
Push-Location -LiteralPath $projectRoot
try {
    Write-Host 'Building Fuel Stat with validated Supabase client configuration.'
    & $flutterPath build apk --release "--dart-define-from-file=$configPath"
    if ($LASTEXITCODE -ne 0) { throw "Flutter release build failed (exit $LASTEXITCODE)." }
} finally {
    Pop-Location
}

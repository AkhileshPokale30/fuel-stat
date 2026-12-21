[CmdletBinding()]
param([ValidateSet('debug','release')][string]$Mode = 'debug')
$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$receiverEnvPath = Join-Path $projectRoot 'supabase/functions/.env.youpi.local'
$clientConfigPath = Join-Path $projectRoot 'config/supabase.local.json'
if (-not (Test-Path -LiteralPath $receiverEnvPath) -or -not (Test-Path -LiteralPath $clientConfigPath)) {
    throw 'The private UPI receiver settings and Supabase client configuration are required.'
}
# Build defines contain only the receiving UPI ID/name. No gateway/webhook,
# bank-account, Gmail or service-role credentials enter the APK.
$receiverSettings = @{}
Get-Content -LiteralPath $receiverEnvPath | ForEach-Object {
    if ($_ -match '^(YOUPI_EXPECTED_UPI_ID|YOUPI_PAYEE_NAME)=(.*)$') {
        $receiverSettings[$matches[1]] = $matches[2].Trim().Trim([char]34)
    }
}
if (-not $receiverSettings['YOUPI_EXPECTED_UPI_ID'] -or -not $receiverSettings['YOUPI_PAYEE_NAME']) {
    throw 'Fill the UPI receiving ID and payee name before building.'
}
$flutterCommand = Get-Command flutter.bat -ErrorAction SilentlyContinue
if ($flutterCommand) { $flutterPath = $flutterCommand.Source }
else {
    $sdkLine = Get-Content -LiteralPath (Join-Path $projectRoot 'android/local.properties') |
        Where-Object { $_.StartsWith('flutter.sdk=') } | Select-Object -First 1
    if (-not $sdkLine) { throw 'Flutter SDK location is missing.' }
    $flutterSdkPath = $sdkLine.Substring('flutter.sdk='.Length).Replace('\\', '\').Replace('\:', ':')
    $flutterPath = Join-Path $flutterSdkPath 'bin/flutter.bat'
}
Push-Location -LiteralPath $projectRoot
try {
    & $flutterPath build apk "--$Mode" "--dart-define-from-file=$clientConfigPath" `
        "--dart-define=UPI_TEST_RECEIVER_ID=$($receiverSettings['YOUPI_EXPECTED_UPI_ID'])" `
        "--dart-define=UPI_TEST_RECEIVER_NAME=$($receiverSettings['YOUPI_PAYEE_NAME'])"
    if ($LASTEXITCODE -ne 0) { throw 'UPI test APK build failed.' }
    $sourceApk = Join-Path $projectRoot "build/app/outputs/flutter-apk/app-$Mode.apk"
    $testApk = Join-Path $projectRoot "build/app/outputs/flutter-apk/fuel-stat-phone-upi-$Mode.apk"
    Copy-Item -LiteralPath $sourceApk -Destination $testApk -Force
    Write-Output "Phone UPI test APK: $testApk"
} finally { Pop-Location }

# Builds Tiny Courier's signed release: export/TinyCourier.aab for Google Play (preset "Android (Play)").
# Pass -ApkOnly for the signed APK (export/TinyCourier.apk, preset "Android") instead.
# Signed with the upload key %USERPROFILE%\keys\tinycourier.jks (alias tinycourier). The password comes from
# keystore.properties in the project folder (git ignores it), or a pop-up asks for it (-Console: the
# terminal). It reaches Godot only through the environment of this one run.

$godot = 'C:\Users\Manpreet\Downloads\Godot_v4.7.1-stable_win64.exe\Godot_v4.7.1-stable_win64_console.exe'
$project = Split-Path -Parent $PSScriptRoot
$keystore = Join-Path $env:USERPROFILE 'keys\tinycourier.jks'
$build = @{ Preset = 'Android (Play)'; File = 'export/TinyCourier.aab' }
if ($args -contains '-ApkOnly') { $build = @{ Preset = 'Android'; File = 'export/TinyCourier.apk' } }

if (-not (Test-Path $keystore)) {
    Write-Host "Upload keystore not found: $keystore" -ForegroundColor Red
    exit 1
}

# The export uses Godot's Gradle build template in android/build.
& (Join-Path $PSScriptRoot 'prepare_android_build.ps1')
if ($LASTEXITCODE) { exit 1 }

$secure = $null
# keystore.properties in the project folder (git ignores it): the password after
# "password=" is used. Left empty: as below.
$fromFile = $false
$signing = Join-Path $project 'keystore.properties'
if (Test-Path $signing) {
    $line = Get-Content $signing -Encoding UTF8 | Where-Object { $_ -match '^\s*password\s*=' } | Select-Object -First 1
    $typed = "$line" -replace '^\s*password\s*=', ''
    if ($typed.Trim()) {
        $secure = ConvertTo-SecureString $typed.Trim() -AsPlainText -Force
        $fromFile = $true
        Write-Host 'Using the password in keystore.properties.'
    }
    $typed = $null; $line = $null
}
if ($secure) {
} elseif ($args -contains '-Console') {
    $secure = Read-Host -AsSecureString 'Keystore password'
} else {
    # The user name is only shown in the pop-up; it is not used for signing.
    $cred = Get-Credential -UserName 'tinycourier' -Message 'Tiny Courier: upload keystore password'
    $secure = if ($cred) { $cred.Password } else { New-Object System.Security.SecureString }
}
if ($secure.Length -eq 0) {
    Write-Host 'No password typed - nothing was built. Run the script again.' -ForegroundColor Red
    exit 1
}

# Remove previous builds so an old file is never mistaken for a new one.
New-Item -ItemType Directory -Force (Join-Path $project 'export') | Out-Null
$out = Join-Path $project $build.File
Remove-Item $out, "$out.idsig" -ErrorAction SilentlyContinue

$keyVars = 'GODOT_ANDROID_KEYSTORE_RELEASE_PATH', 'GODOT_ANDROID_KEYSTORE_RELEASE_USER', 'GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD'
$gradleOpts = $env:GRADLE_OPTS
$bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
try {
    $env:GODOT_ANDROID_KEYSTORE_RELEASE_PATH = $keystore
    $env:GODOT_ANDROID_KEYSTORE_RELEASE_USER = 'tinycourier'
    $env:GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr)
    # Gradle's background daemon can keep Godot from exiting once the export is done.
    $env:GRADLE_OPTS = '-Dorg.gradle.daemon=false'
    Write-Host "Building $($build.File)..." -ForegroundColor Cyan
    & $godot --headless --path $project --rendering-method mobile --export-release $build.Preset $build.File
}
finally {
    [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr)
    $keyVars | ForEach-Object { Remove-Item "Env:$_" -ErrorAction SilentlyContinue }
    $env:GRADLE_OPTS = $gradleOpts
}

if (Test-Path $out) {
    Write-Host "Ready: $($build.File)" -ForegroundColor Green
} else {
    Write-Host "Failed: $($build.File) - see the messages above." -ForegroundColor Red
    exit 1
}

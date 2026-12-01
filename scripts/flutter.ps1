[CmdletBinding()]
param(
    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]] $FlutterArguments = @()
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path $PSScriptRoot -Parent
$savedEnvironment = @{}
foreach ($name in @('FLUTTER_ROOT', 'JAVA_HOME', 'ANDROID_HOME', 'ANDROID_SDK_ROOT', 'JAVA_TOOL_OPTIONS', 'PATH', 'GIT_CONFIG_COUNT')) {
    $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
}
$locationPushed = $false
$flutterExitCode = 1

try {
    # Flutter invokes Git while inspecting its SDK checkout. Use Windows'
    # trusted certificate store for those child processes only, appending to
    # any existing command-scoped Git configuration.
    $gitConfigCount = 0
    if ($env:GIT_CONFIG_COUNT -and (-not [int]::TryParse($env:GIT_CONFIG_COUNT, [ref]$gitConfigCount) -or $gitConfigCount -lt 0)) {
        throw 'GIT_CONFIG_COUNT muss eine nichtnegative ganze Zahl enthalten.'
    }
    $gitConfigKeyName = 'GIT_CONFIG_KEY_' + $gitConfigCount
    $gitConfigValueName = 'GIT_CONFIG_VALUE_' + $gitConfigCount
    foreach ($name in @($gitConfigKeyName, $gitConfigValueName)) {
        $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
    }
    [Environment]::SetEnvironmentVariable($gitConfigKeyName, 'http.sslBackend', 'Process')
    [Environment]::SetEnvironmentVariable($gitConfigValueName, 'schannel', 'Process')
    $env:GIT_CONFIG_COUNT = [string]($gitConfigCount + 1)

    $flutterExecutable = $null
    $sdkCandidates = @()
    if ($env:FLUTTER_ROOT) { $sdkCandidates += $env:FLUTTER_ROOT }
    $sdkCandidates += (Join-Path $projectRoot '.tools\flutter')
    foreach ($sdkCandidate in $sdkCandidates) {
        $candidateExecutable = Join-Path $sdkCandidate 'bin\flutter.bat'
        if (Test-Path -LiteralPath $candidateExecutable) {
            $flutterExecutable = [IO.Path]::GetFullPath($candidateExecutable)
            break
        }
    }
    if (-not $flutterExecutable) {
        $pathCommand = Get-Command flutter.bat -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($pathCommand) { $flutterExecutable = $pathCommand.Source }
    }
    if (-not $flutterExecutable) {
        throw 'Flutter SDK nicht gefunden. FLUTTER_ROOT setzen, Flutter im PATH bereitstellen oder nach .tools\flutter entpacken.'
    }
    $flutterBin = Split-Path $flutterExecutable -Parent
    $env:FLUTTER_ROOT = Split-Path $flutterBin -Parent

    if (-not $env:JAVA_HOME) {
        $androidStudioJava = Join-Path $env:ProgramFiles 'Android\Android Studio\jbr'
        if (Test-Path -LiteralPath (Join-Path $androidStudioJava 'bin\java.exe')) {
            $env:JAVA_HOME = $androidStudioJava
        }
    }
    if (-not $env:JAVA_HOME -or -not (Test-Path -LiteralPath (Join-Path $env:JAVA_HOME 'bin\java.exe'))) {
        throw 'Java nicht gefunden. JAVA_HOME auf ein JDK 21 oder neuer setzen oder Android Studio installieren.'
    }

    $androidSdk = $env:ANDROID_SDK_ROOT
    if (-not $androidSdk) { $androidSdk = $env:ANDROID_HOME }
    if (-not $androidSdk) { $androidSdk = Join-Path $env:LOCALAPPDATA 'Android\Sdk' }
    if (Test-Path -LiteralPath $androidSdk) {
        $env:ANDROID_HOME = [IO.Path]::GetFullPath($androidSdk).Replace([char]92, [char]47)
        $env:ANDROID_SDK_ROOT = $env:ANDROID_HOME
    }
    $env:PATH = $flutterBin + ';' + (Join-Path $env:JAVA_HOME 'bin') + ';' + $env:PATH

    # JBR lacks Windows-ROOT keystore support. Copy public trust anchors into a
    # local store without changing the Windows or Java installation.
    $toolsRoot = Join-Path $projectRoot '.tools'
    New-Item -ItemType Directory -Path $toolsRoot -Force | Out-Null
    $pem = [Text.StringBuilder]::new()
    $seenCertificates = @{}
    foreach ($storeLocation in @('CurrentUser', 'LocalMachine')) {
        $store = [Security.Cryptography.X509Certificates.X509Store]::new('Root', $storeLocation)
        try {
            $store.Open([Security.Cryptography.X509Certificates.OpenFlags]::ReadOnly)
            foreach ($certificate in $store.Certificates) {
                if (-not $seenCertificates.ContainsKey($certificate.Thumbprint)) {
                    $seenCertificates[$certificate.Thumbprint] = $true
                    [void]$pem.AppendLine('-----BEGIN CERTIFICATE-----')
                    [void]$pem.AppendLine([Convert]::ToBase64String($certificate.RawData, [Base64FormattingOptions]::InsertLineBreaks))
                    [void]$pem.AppendLine('-----END CERTIFICATE-----')
                }
            }
        } finally { $store.Close() }
    }
    $pemPath = Join-Path $toolsRoot 'windows-trusted-roots.pem'
    $trustStorePath = Join-Path $toolsRoot 'android-truststore.p12'
    [IO.File]::WriteAllText($pemPath, $pem.ToString(), [Text.Encoding]::ASCII)
    & (Join-Path $env:JAVA_HOME 'bin\java.exe') (Join-Path $PSScriptRoot 'PrepareTrustStore.java') $pemPath $trustStorePath
    if ($LASTEXITCODE -ne 0) { throw 'Der lokale Java-Zertifikatsspeicher konnte nicht erstellt werden.' }

    $trustStoreArgument = '"-Djavax.net.ssl.trustStore=' + $trustStorePath.Replace([char]92, [char]47) + '"'
    $sslOptions = $trustStoreArgument + ' -Djavax.net.ssl.trustStoreType=PKCS12 -Djavax.net.ssl.trustStorePassword=changeit'
    $env:JAVA_TOOL_OPTIONS = (@($savedEnvironment['JAVA_TOOL_OPTIONS'], $sslOptions) | Where-Object { $_ }) -join ' '

    Push-Location $projectRoot
    $locationPushed = $true
    & $flutterExecutable @FlutterArguments
    $flutterExitCode = $LASTEXITCODE
} finally {
    if ($locationPushed) { Pop-Location }
    foreach ($name in $savedEnvironment.Keys) {
        [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name], 'Process')
    }
}

exit $flutterExitCode

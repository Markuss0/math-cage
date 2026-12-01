[CmdletBinding()]
param(
    [ValidateSet('android', 'windows')]
    [string[]] $Targets = @('android', 'windows'),
    [switch] $SkipFlutterTests
)

$ErrorActionPreference = 'Stop'
$flutterWrapper = Join-Path $PSScriptRoot 'flutter.ps1'
$projectRoot = Split-Path $PSScriptRoot -Parent
$junctionHelper = Join-Path $PSScriptRoot 'prepare-plugin-junctions.ps1'

function Invoke-ProjectFlutter {
    param([string[]] $FlutterArguments)
    & $flutterWrapper -FlutterArguments $FlutterArguments
    if ($LASTEXITCODE -ne 0) {
        throw ('Flutter fehlgeschlagen (Exit ' + $LASTEXITCODE + '): ' + ($FlutterArguments -join ' '))
    }
}

function Find-ProjectDart {
    $sdkCandidates = @()
    if ($env:FLUTTER_ROOT) { $sdkCandidates += $env:FLUTTER_ROOT }
    $sdkCandidates += (Join-Path $projectRoot '.tools\flutter')
    foreach ($sdkCandidate in $sdkCandidates) {
        $candidateExecutable = Join-Path $sdkCandidate 'bin\cache\dart-sdk\bin\dart.exe'
        if (Test-Path -LiteralPath $candidateExecutable) { return [IO.Path]::GetFullPath($candidateExecutable) }
    }
    foreach ($commandName in @('dart.exe', 'dart.bat')) {
        $dartCommand = Get-Command $commandName -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($dartCommand) { return $dartCommand.Source }
    }
    $flutterCommand = Get-Command flutter.bat -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($flutterCommand) {
        $flutterBin = Split-Path $flutterCommand.Source -Parent
        $candidateExecutable = Join-Path $flutterBin 'cache\dart-sdk\bin\dart.exe'
        if (Test-Path -LiteralPath $candidateExecutable) { return $candidateExecutable }
    }
    throw 'Dart SDK nicht gefunden. FLUTTER_ROOT setzen, Flutter unter .tools\flutter bereitstellen oder Dart/Flutter zum PATH hinzufuegen.'
}

Push-Location $projectRoot
try {
    try {
        Invoke-ProjectFlutter -FlutterArguments @('pub', 'get')
    } catch {
        # A first plugin refresh writes metadata before attempting Windows
        # symlinks. Local junctions let the unchanged second refresh reuse them.
        $firstPubFailure = $_
        if (-not (Test-Path -LiteralPath (Join-Path $projectRoot '.flutter-plugins-dependencies'))) {
            throw $firstPubFailure
        }
        $junctionResult = & $junctionHelper -PassThru
        if ($junctionResult.Created -lt 1) { throw $firstPubFailure }
        Write-Warning 'Lokale Plugin-Junctions vorbereitet. Flutter pub get wird einmal erneut ausgefuehrt.'
        Invoke-ProjectFlutter -FlutterArguments @('pub', 'get')
    }
    & $junctionHelper

    Invoke-ProjectFlutter -FlutterArguments @('analyze', '--no-pub')

    $dartExecutable = Find-ProjectDart
    & $dartExecutable run test test/game
    if ($LASTEXITCODE -ne 0) { throw 'Die reinen Dart-Spiellogiktests sind fehlgeschlagen.' }

    if ($SkipFlutterTests) {
        Write-Warning 'Flutter widget/controller tests explicitly skipped'
    } else {
        Invoke-ProjectFlutter -FlutterArguments @('test', '--no-pub')
    }

    foreach ($target in ($Targets | Select-Object -Unique)) {
        switch ($target) {
            'android' {
                Invoke-ProjectFlutter -FlutterArguments @('build', 'apk', '--debug', '--no-pub')
                Write-Output ('Android APK: ' + (Join-Path $projectRoot 'build\app\outputs\flutter-apk\app-debug.apk'))
            }
            'windows' {
                Invoke-ProjectFlutter -FlutterArguments @('build', 'windows', '--release', '--no-pub')
                Write-Output ('Windows-App: ' + (Join-Path $projectRoot 'build\windows\x64\runner\Release'))
            }
        }
    }
} finally { Pop-Location }

[CmdletBinding()]
param([switch] $PassThru)

$ErrorActionPreference = 'Stop'
$projectRoot = [IO.Path]::GetFullPath((Split-Path $PSScriptRoot -Parent))
$metadataPath = Join-Path $projectRoot '.flutter-plugins-dependencies'
$created = 0
$unchanged = 0

function Normalize-PluginPath([string] $Path) {
    if ($Path.StartsWith('\\?\')) { $Path = $Path.Substring(4) }
    return [IO.Path]::GetFullPath($Path).TrimEnd([char[]]@([char]92, [char]47))
}

if (Test-Path -LiteralPath $metadataPath) {
    $metadata = Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json
    foreach ($platform in @('windows', 'linux')) {
        $platformRoot = Join-Path $projectRoot $platform
        if (-not (Test-Path -LiteralPath (Join-Path $platformRoot 'CMakeLists.txt'))) { continue }
        $platformProperty = $metadata.plugins.PSObject.Properties[$platform]
        if (-not $platformProperty) { continue }
        $pluginLinkRoot = [IO.Path]::GetFullPath((Join-Path $platformRoot 'flutter\ephemeral\.plugin_symlinks'))
        if (-not $pluginLinkRoot.StartsWith($projectRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
            throw 'Plugin-Linkordner liegt ausserhalb des Projekts.'
        }
        $existingRoot = Get-Item -LiteralPath $pluginLinkRoot -Force -ErrorAction SilentlyContinue
        if ($existingRoot -and ($existingRoot.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'Der Plugin-Linkordner selbst darf kein Link sein.'
        }
        New-Item -ItemType Directory -Path $pluginLinkRoot -Force | Out-Null

        foreach ($plugin in @($platformProperty.Value)) {
            $name = [string]$plugin.name
            if ($name -notmatch '^[A-Za-z0-9_]+$') { throw ('Ungueltiger Plugin-Name: ' + $name) }
            $targetPath = Normalize-PluginPath ([string]$plugin.path)
            if (-not (Test-Path -LiteralPath $targetPath -PathType Container)) {
                throw ('Plugin-Verzeichnis fehlt: ' + $name + '. Zuerst Flutter pub get ausfuehren.')
            }
            $junctionPath = [IO.Path]::GetFullPath((Join-Path $pluginLinkRoot $name))
            if (-not $junctionPath.StartsWith($pluginLinkRoot + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
                throw 'Ungueltiger Plugin-Linkpfad.'
            }
            $existing = Get-Item -LiteralPath $junctionPath -Force -ErrorAction SilentlyContinue
            if ($existing) {
                if (-not ($existing.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                    throw ('Echtes Verzeichnis/Datei am Plugin-Linkpfad wird nicht ersetzt: ' + $junctionPath)
                }
                $existingTarget = @($existing.Target) | Select-Object -First 1
                if ($existingTarget -and (Normalize-PluginPath ([string]$existingTarget)).Equals($targetPath, [StringComparison]::OrdinalIgnoreCase)) {
                    $unchanged++
                    continue
                }
                # Delete only this local directory link, never its target or contents.
                [IO.Directory]::Delete($junctionPath)
            }
            New-Item -ItemType Junction -Path $junctionPath -Target $targetPath | Out-Null
            $created++
        }
    }
}

$result = [pscustomobject]@{ Created = $created; Unchanged = $unchanged }
if ($PassThru) { $result } else { Write-Output ('Lokale Plugin-Junctions: ' + $created + ' erstellt, ' + $unchanged + ' bereits passend.') }

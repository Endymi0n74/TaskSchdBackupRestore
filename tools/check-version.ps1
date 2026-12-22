# ============================================================
#  check-version.ps1 - coherence du numero de version
#
#  La version de reference est lue dans src-tauri/tauri.conf.json
#  (source unique de tools\make-release.ps1). Le script verifie
#  qu'elle concorde avec :
#    - engine/Cargo.toml et src-tauri/Cargo.toml ([package] version) ;
#    - engine/Cargo.lock et src-tauri/Cargo.lock (paquets du projet) ;
#    - CHANGELOG.md (premiere section versionnee : une section
#      "Non publie" eventuelle au-dessus est ignoree) ;
#    - dist/guide/guide.html et dist/guide/memo-motifs.html
#      (chip de version, sous-titre du memo, pieds de page) ;
#    - README.md et README.en.md (version du guide).
#
#  Sortie : rapport lisible, une ligne par emplacement controle.
#  Code de sortie : 0 si tout concorde ; 4 si au moins un ecart ;
#  1 en cas d'erreur de lecture ou de structure inattendue.
#
#  Usage :  powershell -NoProfile -ExecutionPolicy Bypass `
#                         -File tools\check-version.ps1
# ============================================================
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path

function Read-Texte([string]$Relatif) {
    $chemin = Join-Path $root $Relatif
    if (-not (Test-Path -LiteralPath $chemin)) { throw ("Fichier introuvable : {0}." -f $Relatif) }
    return [System.IO.File]::ReadAllText($chemin)
}

# Version du produit dans tauri.conf.json (lecture JSON, pas une regex :
# un futur champ version imbrique ne doit pas etre pris pour le produit).
function Get-VersionTauri([string]$Relatif) {
    $chemin = Join-Path $root $Relatif
    if (-not (Test-Path -LiteralPath $chemin)) { throw ("Fichier introuvable : {0}." -f $Relatif) }
    try { $conf = Get-Content -LiteralPath $chemin -Raw -Encoding UTF8 | ConvertFrom-Json }
    catch { throw ("JSON invalide dans {0} : {1}" -f $Relatif, $_.Exception.Message) }
    $version = $conf.version
    if ($version -isnot [string] -or [string]::IsNullOrWhiteSpace($version)) {
        throw ("Champ version introuvable dans {0}." -f $Relatif)
    }
    return $version
}

# Version du bloc [package] d'un Cargo.toml (ignore les [dependencies]).
function Get-VersionCargoToml([string]$Relatif) {
    $texte = (Read-Texte $Relatif).Replace("`r`n", "`n")
    $m = [regex]::Match($texte, '(?ms)^\[package\]\s*\n(?:(?!^\[).)*?^version\s*=\s*"([^"]+)"')
    if (-not $m.Success) { throw ("Version [package] introuvable dans {0}." -f $Relatif) }
    return $m.Groups[1].Value
}

# Version d'un paquet dans un Cargo.lock (bloc [[package]] name = ...).
function Get-VersionCargoLock([string]$Relatif, [string]$Paquet) {
    $texte = (Read-Texte $Relatif).Replace("`r`n", "`n")
    $motif = '(?ms)^\[\[package\]\]\s*\nname = "' + [regex]::Escape($Paquet) + '"\s*\nversion = "([^"]+)"'
    $trouves = [regex]::Matches($texte, $motif)
    if ($trouves.Count -ne 1) {
        throw ("Paquet {0} introuvable ou ambigu dans {1} (trouve : {2})." -f $Paquet, $Relatif, $trouves.Count)
    }
    return $trouves[0].Groups[1].Value
}

# Premiere section versionnee du CHANGELOG (## X.Y.Z ...).
function Get-VersionChangelog([string]$Relatif) {
    $texte = (Read-Texte $Relatif).Replace("`r`n", "`n")
    $m = [regex]::Match($texte, '(?m)^##\s+(\d+\.\d+\.\d+)\b')
    if (-not $m.Success) { throw ("Aucune section de version dans {0}." -f $Relatif) }
    return $m.Groups[1].Value
}

# Mention unique dans un fichier : le motif capture le numero dans
# son groupe 1 et doit apparaitre exactement une fois.
function Get-VersionUnique([string]$Relatif, [string]$Motif, [string]$Description) {
    $texte = Read-Texte $Relatif
    $trouves = [regex]::Matches($texte, $Motif)
    if ($trouves.Count -ne 1) {
        throw ("{0} : {1} introuvable ou ambigu (trouve : {2})." -f $Relatif, $Description, $trouves.Count)
    }
    return $trouves[0].Groups[1].Value
}

# --- 0. Version de reference ------------------------------------------------
$ref = Get-VersionTauri 'src-tauri/tauri.conf.json'
if ($ref -notmatch '^\d+\.\d+\.\d+$') {
    throw ("Version invalide dans src-tauri/tauri.conf.json : '{0}' (format attendu X.Y.Z)." -f $ref)
}

# --- 1. Emplacements controles ----------------------------------------------
$controles = @(
    [pscustomobject]@{ Fichier = 'engine/Cargo.toml'; Emplacement = '[package] version'; Version = (Get-VersionCargoToml 'engine/Cargo.toml') },
    [pscustomobject]@{ Fichier = 'src-tauri/Cargo.toml'; Emplacement = '[package] version'; Version = (Get-VersionCargoToml 'src-tauri/Cargo.toml') },
    [pscustomobject]@{ Fichier = 'engine/Cargo.lock'; Emplacement = 'paquet taskschdbackuprestore'; Version = (Get-VersionCargoLock 'engine/Cargo.lock' 'taskschdbackuprestore') },
    [pscustomobject]@{ Fichier = 'src-tauri/Cargo.lock'; Emplacement = 'paquet taskschdbackuprestore'; Version = (Get-VersionCargoLock 'src-tauri/Cargo.lock' 'taskschdbackuprestore') },
    [pscustomobject]@{ Fichier = 'src-tauri/Cargo.lock'; Emplacement = 'paquet taskschdbackuprestore-gui'; Version = (Get-VersionCargoLock 'src-tauri/Cargo.lock' 'taskschdbackuprestore-gui') },
    [pscustomobject]@{ Fichier = 'CHANGELOG.md'; Emplacement = 'premiere section versionnee'; Version = (Get-VersionChangelog 'CHANGELOG.md') },
    [pscustomobject]@{ Fichier = 'dist/guide/guide.html'; Emplacement = 'chip de version'; Version = (Get-VersionUnique 'dist/guide/guide.html' 'Version\s+(\d+\.\d+\.\d+)' 'Version X.Y.Z') },
    [pscustomobject]@{ Fichier = 'dist/guide/guide.html'; Emplacement = 'pied de page'; Version = (Get-VersionUnique 'dist/guide/guide.html' 'TaskSchdBackupRestore v(\d+\.\d+\.\d+)' 'TaskSchdBackupRestore vX.Y.Z') },
    [pscustomobject]@{ Fichier = 'dist/guide/memo-motifs.html'; Emplacement = 'sous-titre'; Version = (Get-VersionUnique 'dist/guide/memo-motifs.html' 'version (\d+\.\d+\.\d+)' 'version X.Y.Z') },
    [pscustomobject]@{ Fichier = 'dist/guide/memo-motifs.html'; Emplacement = 'pied de page'; Version = (Get-VersionUnique 'dist/guide/memo-motifs.html' 'TaskSchdBackupRestore v(\d+\.\d+\.\d+)' 'TaskSchdBackupRestore vX.Y.Z') },
    [pscustomobject]@{ Fichier = 'README.md'; Emplacement = 'version du guide'; Version = (Get-VersionUnique 'README.md' '\*\*v(\d+\.\d+\.\d+)\*\*' '**vX.Y.Z**') },
    [pscustomobject]@{ Fichier = 'README.en.md'; Emplacement = 'version du guide'; Version = (Get-VersionUnique 'README.en.md' '\*\*v(\d+\.\d+\.\d+)\*\*' '**vX.Y.Z**') }
)

# --- 2. Rapport --------------------------------------------------------------
Write-Host ("Version de reference (src-tauri/tauri.conf.json) : {0}" -f $ref)
Write-Host ''

$ecarts = @()
foreach ($c in $controles) {
    if ($c.Version -eq $ref) {
        Write-Host ("OK   {0} ({1}) : {2}" -f $c.Fichier, $c.Emplacement, $c.Version)
    }
    else {
        Write-Host ("KO   {0} ({1}) : {2} (attendu {3})" -f $c.Fichier, $c.Emplacement, $c.Version, $ref)
        $ecarts += $c
    }
}

Write-Host ''
if ($ecarts.Count -eq 0) {
    Write-Host ("Version {0} coherente dans les {1} emplacements controles." -f $ref, $controles.Count)
    exit 0
}

Write-Host ("{0} ecart(s) de version : aligner les fichiers ci-dessus sur {1} (ou corriger src-tauri/tauri.conf.json)." -f $ecarts.Count, $ref)
exit 4

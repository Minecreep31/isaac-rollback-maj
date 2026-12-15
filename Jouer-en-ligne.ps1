# Lance The Binding of Isaac: Repentance+ avec le mod rollback, pour une partie en ligne par Steam.
# - Ne modifie PAS le dossier Steam du jeu : le jeu est copié une fois dans un dossier à part.
# - Les sauvegardes Steam sont copiées avant chaque partie, et le mod bloque toute écriture Steam Cloud.
# - À la fin, le journal du mod est rangé dans le dossier "journaux" à côté de ce script.
param([string] $Dossier = (Join-Path $env:USERPROFILE 'IsaacRollback\jeu'), [switch] $SansLancer, [ValidateRange(-1,6)][int] $Delai = -1)
$ErrorActionPreference = 'Stop'
$ici = Split-Path -Parent $MyInvocation.MyCommand.Path
$modeBase = "arena netrb qdir=16 qmouse=16"
$hashAttendu = 'C8337B957B7805AEE1EAC0C49CC7A8EA7BA2E195C7F84A0AB41051406DF9426A'
function Fin([string] $msg) { Write-Host ''; Write-Host $msg -ForegroundColor Red; Read-Host 'Entrée pour fermer'; exit 1 }

# 0. Mise à jour automatique (manifeste signé par Antoine ; chaque fichier vérifié par SHA-256)
$cleSignature = '<RSAKeyValue><Modulus>vRwIaY/IQfEMYEDZKtj05KZ/3GWpJ+JmKwVSK7svB+ca7Oh0gjUd0FlNaYzuxNom8BN/CgBc2tDDFMHTV7wJJvO61glC6bEZOfPDewu6Gq2V2usgRTKXu92tV5HFD7fFqdELz5IpnAnUwbpUjH3xvRp1lI42xt2RBJq9palffC4DuIMrTLHoAcxUQlOpIke9ezDfI74S4bemAYHj7/Tdl2OUWXdFBcWyliFbz6EYFMlabLJMjSV7BXTAyrQt+T4IfGWwXYI8IrfDXdOJ8gRiU3Jy7Rn/jBoIYUS+iEEhaKXlHK+jtTDNUZRm0Pdep2soaCXGO7X+3Ut1PvcNhzI0wVm52o1/F6J63/+Omn75HW1sVZOJKlsoakzoS54K/seFgerk33GSmChGTvDGs32AeMeLw707j6ElzA/EmntUb70sH/dueYguJ+8WIB6ZA8dUG5VZlmvTkuUw72LtQLQOToYMeLDVutFz6vOygbX6IvHZBZO6zeHsFEsrCrNa21LF</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>'
$config = @{}
$cfgFile = Join-Path $ici 'config.txt'
if (Test-Path $cfgFile) { foreach ($l in Get-Content $cfgFile) { if ($l -match '^\s*(\w+)\s*=\s*(.+?)\s*$') { $config[$Matches[1]] = $Matches[2] } } }
$versionLocale = 0
$verFile = Join-Path $ici 'version.txt'
if (Test-Path $verFile) { $versionLocale = [int](Get-Content $verFile -TotalCount 1) }
if ($config.maj) {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $wc = New-Object Net.WebClient
        $wc.Headers['Cache-Control'] = 'no-cache'
        $base = $config.maj.TrimEnd('/')
        $manBytes = $wc.DownloadData("$base/manifeste.txt?t=$([DateTime]::UtcNow.Ticks)")
        $sig = [Convert]::FromBase64String($wc.DownloadString("$base/manifeste.sig?t=$([DateTime]::UtcNow.Ticks)").Trim())
        $rsa = New-Object Security.Cryptography.RSACryptoServiceProvider
        $rsa.FromXmlString($cleSignature)
        if (-not $rsa.VerifyData($manBytes, 'SHA256', $sig)) { throw 'signature du manifeste INVALIDE' }
        $man = @{}; $fichiers = @{}
        foreach ($l in ([Text.Encoding]::UTF8.GetString($manBytes) -split "`r?`n")) {
            if ($l -match '^fichier\s+(\S+)\s+([0-9A-Fa-f]{64})$') { $fichiers[$Matches[1]] = $Matches[2].ToUpper() }
            elseif ($l -match '^(\w+)\s*=\s*(.*)$') { $man[$Matches[1]] = $Matches[2] }
        }
        $vDistante = [int]$man.version
        if ($vDistante -gt $versionLocale) {
            Write-Host "Mise à jour du mod : version $versionLocale -> $vDistante..."
            $tmp = Join-Path $ici 'maj-tmp'
            Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
            New-Item -ItemType Directory -Force $tmp | Out-Null
            foreach ($n in $fichiers.Keys) {
                if ($n -notmatch '^[\w.-]+$') { throw "nom de fichier refusé : $n" }
                $dest = Join-Path $tmp $n
                $wc.DownloadFile("$base/${n}?t=$([DateTime]::UtcNow.Ticks)", $dest)
                if ((Get-FileHash $dest -Algorithm SHA256).Hash -ne $fichiers[$n]) { throw "fichier $n altéré (empreinte différente)" }
            }
            foreach ($n in $fichiers.Keys) { Copy-Item (Join-Path $tmp $n) (Join-Path $ici $n) -Force }
            Remove-Item $tmp -Recurse -Force
            Set-Content $verFile $vDistante -Encoding ascii
            Write-Host "Mod à jour (version $vDistante)." -ForegroundColor Green
            if ($fichiers.ContainsKey('Jouer-en-ligne.ps1')) {
                # le script lui-même a changé : relance avec la nouvelle version
                & (Join-Path $ici 'Jouer-en-ligne.ps1') @PSBoundParameters
                exit 0
            }
        } else { Write-Host "Mod à jour (version $versionLocale)." }
        if ($man.mode) { $modeDistant = $man.mode }
    } catch { Write-Host "Mise à jour impossible ($($_.Exception.Message)) : on garde la version $versionLocale." -ForegroundColor Yellow }
}

if ($modeDistant) { $modeBase = $modeDistant }
# Délai d'input : par défaut, le réglage du jeu (barres des options, celui de l'hôte en ligne) ; -Delai N le force.
if ($Delai -ge 0) { $mode = "$modeBase delay=$Delai" } else { $mode = $modeBase }

# 1. Steam et le jeu
$steam = (Get-ItemProperty 'HKCU:\Software\Valve\Steam' -ErrorAction SilentlyContinue).SteamPath
if (-not $steam) { Fin 'Steam introuvable sur ce PC.' }
$steam = $steam -replace '/', '\'
if (-not (Get-Process steam -ErrorAction SilentlyContinue)) { Fin 'Lance Steam (et connecte-toi) avant ce script.' }
if (Get-Process isaac-ng -ErrorAction SilentlyContinue) { Fin 'Isaac est déjà ouvert : ferme-le puis relance ce script.' }
$libs = @($steam)
$vdf = Join-Path $steam 'steamapps\libraryfolders.vdf'
if (Test-Path $vdf) { $libs += Select-String -Path $vdf -Pattern '"path"\s+"([^"]+)"' | ForEach-Object { $_.Matches[0].Groups[1].Value -replace '\\\\', '\' } }
$source = $libs | ForEach-Object { $_.TrimEnd('\') + '\steamapps\common\The Binding of Isaac Rebirth' } | Where-Object { Test-Path -LiteralPath ($_ + '\isaac-ng.exe') -ErrorAction SilentlyContinue } | Select-Object -First 1
if (-not $source) { Fin "Isaac introuvable dans les bibliothèques Steam ($($libs -join ', '))." }
if ((Get-FileHash (Join-Path $source 'isaac-ng.exe')).Hash -ne $hashAttendu) { Fin "La version d'Isaac installée n'est pas celle prévue pour le mod (1.9.7.20). Mets le jeu à jour dans Steam, ou préviens Antoine si le jeu vient d'être mis à jour." }
Write-Host "Jeu trouvé : $source"

# 2. Copie du jeu (une seule fois, ~2 Go)
$exe = Join-Path $Dossier 'isaac-ng.exe'
if (-not (Test-Path $exe) -or (Get-FileHash $exe).Hash -ne $hashAttendu) {
    Write-Host "Copie du jeu vers $Dossier (une seule fois, quelques minutes)..."
    New-Item -ItemType Directory -Force $Dossier | Out-Null
    robocopy $source $Dossier /E /NFL /NDL /NJH /NJS /NP /R:1 /W:1 | Out-Null
    if ($LASTEXITCODE -ge 8) { Fin "La copie du jeu a échoué (robocopy $LASTEXITCODE)." }
}
Copy-Item (Join-Path $ici 'zhlRollback.dll') $Dossier -Force
Set-Content (Join-Path $Dossier 'steam_appid.txt') '250900' -Encoding ascii
Set-Content (Join-Path $Dossier 'rollback_mode.txt') $mode -Encoding ascii
Remove-Item (Join-Path $Dossier 'rollback*.log*') -ErrorAction SilentlyContinue

# 3. Copie de sécurité des sauvegardes et des options
$date = Get-Date -Format 'yyyy-MM-dd_HH-mm-ss'
$secu = Join-Path $ici "sauvegardes\$date"
$remotes = @(Get-ChildItem (Join-Path $steam 'userdata\*\250900\remote') -Directory -ErrorAction SilentlyContinue)
foreach ($r in $remotes) {
    $dest = Join-Path $secu ($r.Parent.Parent.Name)
    New-Item -ItemType Directory -Force $dest | Out-Null
    Copy-Item (Join-Path $r.FullName '*') $dest -Recurse -Force
}
$opts = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'My Games\Binding of Isaac Repentance+\options.ini'
if (Test-Path $opts) { New-Item -ItemType Directory -Force $secu | Out-Null; Copy-Item $opts $secu -Force }
Write-Host "Sauvegardes copiées dans $secu"

# 4. Lancement
if ($SansLancer) { Write-Host 'Vérification terminée, tout est prêt (jeu non lancé).' -ForegroundColor Green; exit 0 }
if ($Delai -ge 0) { Write-Host "Lancement du jeu avec le mod (délai d'input forcé : $Delai)..." } else { Write-Host "Lancement du jeu avec le mod (délai d'input : réglage du jeu, 1 barre = 0 frame)..." }
# Quand on rejoint un salon dont l'hôte a d'autres mods, le mod adapte les mods, quitte le jeu et laisse
# « relance.txt » (numéro du salon) : on relance alors le jeu directement dans ce salon.
$relance = Join-Path $Dossier 'relance.txt'
Remove-Item $relance, (Join-Path $Dossier 'relance_faite.txt') -ErrorAction SilentlyContinue
$journal = Join-Path $Dossier 'rollback.log'
$debutJeu = Get-Date
$argsJeu = @()
$n = 0
do {
    & (Join-Path $ici 'rgonlaunch.exe') $Dossier --direct @argsJeu
    if ($LASTEXITCODE -ne 0) { Fin "Le lanceur a échoué (code $LASTEXITCODE). Ton antivirus l'a peut-être bloqué." }
    Start-Sleep 3
    if (Test-Path $journal) {
        $debut = Get-Content $journal -Encoding utf8 -TotalCount 3
        if ($debut -match 'désactivé') { Write-Host ($debut -join "`n") -ForegroundColor Yellow }
    }
    Write-Host 'Partie en cours. Ne ferme pas cette fenêtre : elle range le journal quand tu quittes le jeu.' -ForegroundColor Green
    while (Get-Process isaac-ng -ErrorAction SilentlyContinue) { Start-Sleep 2 }
    $encore = $false
    if ((Test-Path $relance) -and $n -lt 2) {
        $salon = (Get-Content $relance -TotalCount 1).Trim()
        Remove-Item $relance -ErrorAction SilentlyContinue
        if ($salon -eq '0') {
            # v22 : mods activés après le lancement, le mod demande une relance simple (sans salon)
            $n++
            if (Test-Path $journal) { Copy-Item $journal (Join-Path $Dossier "rollback_avant_relance_$n.log") -Force }
            Write-Host "Mods activés pendant la partie : relance du jeu pour qu'ils soient pris en compte..." -ForegroundColor Cyan
            Start-Sleep 3
            $argsJeu = @()
            $encore = $true
        }
        elseif ($salon -match '^[0-9]+$') {
            $n++
            Set-Content (Join-Path $Dossier 'relance_faite.txt') $salon -Encoding ascii
            if (Test-Path $journal) { Copy-Item $journal (Join-Path $Dossier "rollback_avant_relance_$n.log") -Force }
            Write-Host "Mods adaptés à ceux de l'hôte : relance du jeu et retour dans le salon..." -ForegroundColor Cyan
            Start-Sleep 3
            $argsJeu = @('+connect_lobby', $salon)
            $encore = $true
        }
    }
} while ($encore)
Remove-Item (Join-Path $Dossier 'relance_faite.txt') -ErrorAction SilentlyContinue

# 5. Après la partie : vérification des sauvegardes et journal
$modifs = foreach ($r in $remotes) {
    $dest = Join-Path $secu ($r.Parent.Parent.Name)
    foreach ($f in Get-ChildItem $dest -File) {
        $cur = Join-Path $r.FullName $f.Name
        if (-not (Test-Path $cur) -or (Get-FileHash $cur).Hash -ne (Get-FileHash $f.FullName).Hash) { $f.Name }
    }
}
if ($modifs) { Write-Host "Attention, sauvegardes modifiées : $($modifs -join ', '). Copie d'origine dans $secu" -ForegroundColor Yellow }
else { Write-Host 'Sauvegardes intactes.' -ForegroundColor Green }
$jdir = Join-Path $ici "journaux\$date"
New-Item -ItemType Directory -Force $jdir | Out-Null
Get-ChildItem (Join-Path $Dossier 'rollback*.log*') -ErrorAction SilentlyContinue | Copy-Item -Destination $jdir
# v36 : rapports de désynchro écrits par le jeu pendant cette session (positions des entités, pas de noms)
$desyncs = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'My Games\Binding of Isaac Repentance+\online_logs\desyncs'
if (Test-Path $desyncs) {
    $k = 0
    Get-ChildItem $desyncs -Directory -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -ge $debutJeu } | Select-Object -Last 5 | ForEach-Object {
        $k++
        foreach ($n in 'desync_framestate.txt', 'desync_rng_history.txt') {
            $src = Join-Path $_.FullName $n
            if (Test-Path $src) { Copy-Item $src (Join-Path $jdir ("jeu_$k" + '_' + $n)) -ErrorAction SilentlyContinue }
        }
    }
}
$zip = Join-Path $ici "journal_$($env:COMPUTERNAME)_$date.zip"
Compress-Archive -Path (Join-Path $jdir '*') -DestinationPath $zip -Force -ErrorAction SilentlyContinue
if (Test-Path $journal) {
    Write-Host ''
    Get-Content $journal -Encoding utf8 | Where-Object { $_ -match '^\[netrb\] frame|ÉCARTS|DÉSYNCHRO|exception\]|watchdog\]' } | Select-Object -Last 6 | ForEach-Object { Write-Host $_ }
}
# 6. Envoi automatique du journal (seulement si le joueur l'a accepté une fois)
$envoye = $false
if ($config.journaux -and (Test-Path $zip)) {
    $accordFile = Join-Path $ici 'accord-envoi.txt'
    if (-not (Test-Path $accordFile)) {
        Write-Host ''
        Write-Host "Envoyer automatiquement le journal du mod à Antoine après chaque partie ?" -ForegroundColor Cyan
        Write-Host "(il contient seulement les statistiques du mod : frames, corrections, erreurs, et les rapports de désynchro du jeu ; pas tes sauvegardes)"
        $r = Read-Host 'o = oui, n = non'
        Set-Content $accordFile ($(if ($r -match '^[oOyY]') { 'oui' } else { 'non' })) -Encoding ascii
    }
    if ((Get-Content $accordFile -TotalCount 1) -eq 'oui') {
        try {
            Add-Type -AssemblyName System.Net.Http
            $hc = New-Object Net.Http.HttpClient
            $form = New-Object Net.Http.MultipartFormDataContent
            $form.Add((New-Object Net.Http.StringContent("Journal de $($env:COMPUTERNAME) ($date)")), 'content')
            $fc = New-Object Net.Http.ByteArrayContent(,[IO.File]::ReadAllBytes($zip))
            $form.Add($fc, 'file', (Split-Path $zip -Leaf))
            $res = $hc.PostAsync($config.journaux, $form).Result
            if ($res.IsSuccessStatusCode) { $envoye = $true; Write-Host 'Journal envoyé à Antoine.' -ForegroundColor Green }
            else { Write-Host "Envoi du journal refusé ($([int]$res.StatusCode))." -ForegroundColor Yellow }
        } catch { Write-Host "Envoi du journal impossible ($($_.Exception.Message))." -ForegroundColor Yellow }
    }
}
Write-Host ''
if (-not $envoye) { Write-Host "Journal à envoyer à Antoine : $zip" -ForegroundColor Cyan }
if (-not $envoye) { Start-Process explorer.exe "/select,`"$zip`"" }
Read-Host 'Entrée pour fermer'

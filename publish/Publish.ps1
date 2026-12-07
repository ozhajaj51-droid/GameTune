# GameTune - publish source + release to GitHub (works without git installed)
param(
    [ValidateSet('patch', 'minor', 'major', 'none')]
    [string]$Bump = 'patch',
    [string]$Notes = '',
    [string]$Version = '',
    [switch]$SourceOnly,
    [switch]$ReleaseOnly
)

$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$root = Split-Path -Parent $PSScriptRoot
$publishDir = Join-Path $root 'publish'
$configPath = Join-Path $publishDir 'config.json'
$tokenPath = Join-Path $publishDir 'token.txt'
$api = 'https://api.github.com'

# ---------- config ----------
if (-not (Test-Path -LiteralPath $configPath)) {
    throw "Missing $configPath (expected { ""repo"": ""owner/name"" })"
}
$cfg = [IO.File]::ReadAllText($configPath, [Text.Encoding]::UTF8) | ConvertFrom-Json
$repo = [string]$cfg.repo
if ($repo -notmatch '^[^/]+/[^/]+$') { throw "Invalid repo in config.json: $repo" }

$token = $env:GITHUB_TOKEN
if (-not $token -and (Test-Path -LiteralPath $tokenPath)) {
    $token = ([IO.File]::ReadAllText($tokenPath, [Text.Encoding]::UTF8)).Trim()
}
if (-not $token) { throw "Missing token: put a GitHub token in $tokenPath or set `$env:GITHUB_TOKEN" }

$headers = @{
    Authorization          = "token $token"
    'User-Agent'           = 'GameTune-Publisher'
    Accept                 = 'application/vnd.github+json'
}

function Invoke-Api {
    param([string]$Method = 'GET', [string]$Path, $Body, [string]$Base = $api, [switch]$Allow404)
    $url = "$Base$Path"
    $params = @{ Method = $Method; Uri = $url; Headers = $headers; UseBasicParsing = $true }
    if ($null -ne $Body) {
        $params.Body = ($Body | ConvertTo-Json -Depth 12 -Compress)
        $params.ContentType = 'application/json; charset=utf-8'
    }
    try {
        $resp = Invoke-RestMethod @params
        return $resp
    } catch [System.Net.WebException] {
        $status = 0
        try { $status = [int]$_.Exception.Response.StatusCode } catch { }
        if ($status -eq 404 -and $Allow404) { return $null }
        $detail = ''
        try {
            $sr = New-Object IO.StreamReader($_.Exception.Response.GetResponseStream())
            $detail = $sr.ReadToEnd()
        } catch { }
        throw ("GitHub API $Method $Path failed ($status): $detail")
    }
}

# ---------- identity ----------
$me = Invoke-Api -Path '/user'
Write-Host ("מחובר כ-{0} ({1})" -f $me.login, $me.name)

$existing = Invoke-Api -Path "/repos/$repo" -Allow404
if (-not $existing) {
    Write-Host "המאגר $repo לא קיים - יוצר מאגר ציבורי חדש..."
    $name = ($repo -split '/')[1]
    [void](Invoke-Api -Method Post -Path '/user/repos' -Body @{
            name        = $name
            description = 'GameTune - Windows game performance profiles (auto-updating)'
            private     = $false
            has_issues  = $true
            auto_init   = $false
        })
    $existing = Invoke-Api -Path "/repos/$repo"
}
if ($existing.private) {
    throw 'המאגר פרטי. עדכון אוטומטי דורש מאגר ציבורי (או טוקן מוטמע באפליקציה).'
}
$repo = $existing.full_name

# ---------- version ----------
$mainPath = Join-Path $root 'GameTune.ps1'
$mainText = [IO.File]::ReadAllText($mainPath, [Text.Encoding]::UTF8)
$m = [regex]::Match($mainText, "Version\s*=\s*'([0-9]+\.[0-9]+\.[0-9]+)'")
if (-not $m.Success) { throw 'version not found in GameTune.ps1' }
$current = [version]$m.Groups[1].Value

if ($Version) {
    $newVersion = [version]$Version
} elseif ($Bump -eq 'none') {
    $newVersion = $current
} elseif ($Bump -eq 'major') {
    $newVersion = New-Object System.Version -ArgumentList @(($current.Major + 1), 0, 0)
} elseif ($Bump -eq 'minor') {
    $newVersion = New-Object System.Version -ArgumentList @($current.Major, ($current.Minor + 1), 0)
} else {
    $newVersion = New-Object System.Version -ArgumentList @($current.Major, $current.Minor, ($current.Build + 1))
}
$newVersionText = $newVersion.ToString(3)

if ($newVersionText -ne $current.ToString(3)) {
    $mainText = [regex]::Replace($mainText, "Version(\s*=\s*')$([regex]::Escape($current.ToString(3)))(')", "Version`${1}$newVersionText`$2")
    [IO.File]::WriteAllText($mainPath, $mainText, (New-Object System.Text.UTF8Encoding($true)))
    Write-Host "גרסה: $current -> $newVersionText"
} else {
    Write-Host "גרסה: $newVersionText"
}

if (-not $Notes) { $Notes = "GameTune v$newVersionText" }

# ---------- build ----------
if (-not $SourceOnly) {
    & powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $root 'build\Build.ps1') -Repo $repo -Version $newVersionText -Notes $Notes
    if ($LASTEXITCODE -ne 0) { throw 'build failed' }
}

# ---------- source push ----------
$excludeDirs = @('dist', 'Backups', '.git', 'build\payload')
$excludeFiles = @('state.json', 'paths.json', 'publish\token.txt', 'publish\config.json', 'build\Launcher.gen.cs', 'build\app.manifest', 'build\GameTune.ico')

if (-not $ReleaseOnly) {
    Write-Host 'מעלה קוד מקור...'
    $files = Get-ChildItem -LiteralPath $root -Recurse -File | Where-Object {
        $rel = $_.FullName.Substring($root.Length + 1)
        $skip = $false
        foreach ($d in $excludeDirs) { if ($rel -like "$d\*") { $skip = $true } }
        foreach ($f in $excludeFiles) { if ($rel -ieq $f) { $skip = $true } }
        if ($rel -like '*.log') { $skip = $true }
        -not $skip
    }

    $tree = @()
    $i = 0
    foreach ($file in $files) {
        $rel = $file.FullName.Substring($root.Length + 1) -replace '\\', '/'
        $b64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes($file.FullName))
        $blob = Invoke-Api -Method Post -Path "/repos/$repo/git/blobs" -Body @{ content = $b64; encoding = 'base64' }
        $tree += @{ path = $rel; mode = '100644'; type = 'blob'; sha = $blob.sha }
        $i++
        if ($i % 10 -eq 0) { Write-Host ("  {0}/{1}" -f $i, $files.Count) }
    }

    $newTree = Invoke-Api -Method Post -Path "/repos/$repo/git/trees" -Body @{ tree = $tree }
    $parentSha = $null
    $ref = Invoke-Api -Path "/repos/$repo/git/ref/heads/main" -Allow404
    if ($ref) { $parentSha = $ref.object.sha }

    $commitBody = @{ message = "GameTune v$newVersionText"; tree = $newTree.sha }
    if ($parentSha) { $commitBody.parents = @($parentSha) }
    $commit = Invoke-Api -Method Post -Path "/repos/$repo/git/commits" -Body $commitBody

    if ($parentSha) {
        [void](Invoke-Api -Method Patch -Path "/repos/$repo/git/refs/heads/main" -Body @{ sha = $commit.sha; force = $false })
    } else {
        [void](Invoke-Api -Method Post -Path "/repos/$repo/git/refs" -Body @{ ref = 'refs/heads/main'; sha = $commit.sha })
    }
    Write-Host ("  {0} קבצים נדחפו (commit {1})" -f $files.Count, $commit.sha.Substring(0, 7))
}

# ---------- release + assets ----------
$tag = "v$newVersionText"
if (-not $SourceOnly) {
    $release = Invoke-Api -Path "/repos/$repo/releases/tags/$tag" -Allow404
    if (-not $release) {
        Write-Host "יוצר Release $tag..."
        $release = Invoke-Api -Method Post -Path "/repos/$repo/releases" -Body @{
            tag_name         = $tag
            target_commitish = 'main'
            name             = "GameTune $newVersionText"
            body             = $Notes
            draft            = $false
            prerelease       = $false
        }
    }

    $assets = @(
        @{ Path = (Join-Path $root 'dist\GameTune-payload.zip'); Name = 'GameTune-payload.zip'; Type = 'application/zip' }
        @{ Path = (Join-Path $root 'dist\GameTune.exe'); Name = 'GameTune.exe'; Type = 'application/octet-stream' }
    )
    $currentAssets = @()
    try { $currentAssets = @(Invoke-Api -Path "/repos/$repo/releases/$($release.id)/assets") } catch { }

    foreach ($asset in $assets) {
        if (-not (Test-Path -LiteralPath $asset.Path)) { throw "missing build output: $($asset.Path)" }
        foreach ($old in ($currentAssets | Where-Object { $_.name -eq $asset.Name })) {
            [void](Invoke-Api -Method Delete -Path "/repos/$repo/releases/assets/$($old.id)")
        }
        Write-Host ("מעלה {0} ({1:N0} KB)..." -f $asset.Name, ((Get-Item $asset.Path).Length / 1KB))
        $uploadUrl = "https://uploads.github.com/repos/$repo/releases/$($release.id)/assets?name=$($asset.Name)"
        try {
            Invoke-RestMethod -Method Post -Uri $uploadUrl -Headers $headers -InFile $asset.Path -ContentType $asset.Type -UseBasicParsing | Out-Null
        } catch [System.Net.WebException] {
            $detail = ''
            try { $detail = (New-Object IO.StreamReader($_.Exception.Response.GetResponseStream())).ReadToEnd() } catch { }
            throw "upload failed for $($asset.Name): $detail"
        }
    }
}


Write-Host ''
Write-Host 'PUBLISH OK'
Write-Host ("  מאגר:    https://github.com/{0}" -f $repo)
Write-Host ("  גרסה:   {0}" -f $newVersionText)
Write-Host ("  הורדה:  https://github.com/{0}/releases/latest" -f $repo)

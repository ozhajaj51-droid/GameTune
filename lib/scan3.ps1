# GameTune - סורק חומרה (חלק 3: זיהוי משחקים והמלצה)
$ScanPart3 = {
    $steamRoots = @()
    $epicApps   = @()
    $foundCount = 0

    if (-not $Quick) {
        Step 'מאתר ספריות Steam ו-Epic...' 44
        $steamRoots = @(Get-SteamRoots)

        $epicDir = 'C:\ProgramData\Epic\EpicGamesLauncher\Data\Manifests'
        if (Test-Path -LiteralPath $epicDir) {
            Get-ChildItem -LiteralPath $epicDir -Filter '*.item' -ErrorAction SilentlyContinue | ForEach-Object {
                try {
                    $j = Get-Content -Raw -LiteralPath $_.FullName | ConvertFrom-Json
                    if ($j.InstallLocation) {
                        $epicApps += [pscustomobject]@{ Name = [string]$j.DisplayName; Location = [string]$j.InstallLocation }
                    }
                } catch { }
            }
        }

        $i = 0
        $total = [math]::Max(1, $Games.Count)
        foreach ($g in $Games) {
            $i++
            $pct = 46 + [int](($i / $total) * 40)
            Step ('מאתר משחקים... ' + $g.Name) $pct

            $found = $null
            foreach ($p in @($g.Paths)) {
                if ($p) {
                    $found = Resolve-GamePath $p
                    if ($found) { break }
                }
            }
            if (-not $found -and $g.SteamFolder) {
                foreach ($lib in $steamRoots) {
                    $dir = Join-Path $lib ('steamapps\common\' + $g.SteamFolder)
                    if (Test-Path -LiteralPath $dir) {
                        $found = Find-ExePath -Root $dir -Exe $g.Exe
                        if ($found) { break }
                    }
                }
            }
            if (-not $found -and $epicApps.Count -gt 0) {
                $needle = ([string]$g.Name -split ':')[0].ToLower()
                $hit = $epicApps | Where-Object { $_.Name -and $_.Name.ToLower().Contains($needle) } | Select-Object -First 1
                if (-not $hit) {
                    $first = ($g.Name -split ' ')[0].ToLower()
                    $hit = $epicApps | Where-Object { $_.Name -and $_.Name.ToLower().Contains($first) } | Select-Object -First 1
                }
                if ($hit) { $found = Find-ExePath -Root $hit.Location -Exe $g.Exe }
            }

            if ($found) {
                $foundCount++
                $Queue.Enqueue([pscustomobject]@{ Kind = 'gamefound'; Id = $g.Id; Path = $found })
            }
        }
    }

    Step 'מחשב ציון והמלצות...' 92

    $gpuScore  = Get-GpuScore -Name $gpuName -VramGB $vramGB
    $cpuScore  = Get-CpuScore -Cores $cores -Mhz $mhz
    $ramScore  = Get-RamScore -Gb $ramGB
    $diskScore = 45
    if ($diskLabel -eq 'SSD') { $diskScore = 100 }
    elseif ($diskLabel -eq 'לא ידוע') { $diskScore = 70 }

    $score = [int][math]::Round(($gpuScore * 0.5) + ($cpuScore * 0.2) + ($ramScore * 0.2) + ($diskScore * 0.1))
    $tier = 'mid'
    if ($score -lt 48) { $tier = 'low' } elseif ($score -ge 76) { $tier = 'high' }

    $reco = switch ($tier) {
        'low'  { @('gpu','fullscreen','priority','gamemode','dvr','gamebar','nagle','mouse','power') }
        'high' { @('gpu','fullscreen','priority','gamemode','dvr','hags','power') }
        default { @('gpu','fullscreen','priority','gamemode','dvr','nagle','power') }
    }

    $tierText = switch ($tier) { 'low' { 'בסיסי' } 'high' { 'חזק' } default { 'מאוזן' } }
    $recoText = switch ($tier) {
        'low'  { 'החומרה בסיסית. מומלץ להתמקד במשחקי eSports וקזואל עם פרופיל ביצועים אגרסיבי.' }
        'high' { 'מערכת חזקה. אפשר להריץ משחקי AAA - הפרופיל ממקד את השיפור בהשהיה ובקצב פריימים.' }
        default { 'חומרה מאוזנת. רוב המשחקים ירוצו יפה ב-1080p עם הפרופיל המאוזן.' }
    }

    $maxDemand = 3
    if ($tier -eq 'low') { $maxDemand = 1 } elseif ($tier -eq 'mid') { $maxDemand = 2 }
    $recoGames = @($Games | Where-Object { $_.Demand -le $maxDemand } |
                   Sort-Object -Property @{ Expression = { $_.Demand }; Descending = $true }, Name |
                   Select-Object -First 6 | ForEach-Object { $_.Id })

    $Queue.Enqueue([pscustomobject]@{
        Kind = 'scanresult'
        Data = [pscustomobject]@{
            Cpu = $cpuName; Cores = $cores; Mhz = $mhz
            Gpu = $gpuName; VramGB = $vramGB; Refresh = $refresh
            RamGB = $ramGB; Disk = $diskLabel; Os = ($osName -replace '^Microsoft\s+', '')
            GpuScore = $gpuScore; CpuScore = $cpuScore; RamScore = $ramScore; DiskScore = $diskScore
            Score = $score; Tier = $tier; TierText = $tierText; RecoText = $recoText
            RecoActions = @($reco); RecoGames = @($recoGames); GamesFound = $foundCount
        }
    })
    $Queue.Enqueue([pscustomobject]@{ Kind = 'scandone' })
}

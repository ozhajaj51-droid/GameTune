# GameTune - סורק חומרה (חלק 1: פונקציות)
$ScanPart1 = {
    param($Queue, $Games, $Quick)

    $ErrorActionPreference = 'Stop'
    $ProgressPreference    = 'SilentlyContinue'

    function Get-SteamRoots {
        $roots = @()
        foreach ($c in @("$env:ProgramFiles(x86)\Steam", "$env:ProgramFiles\Steam")) {
            if ($c -and (Test-Path -LiteralPath $c)) { $roots += $c }
        }
        foreach ($k in @('HKCU:\Software\Valve\Steam', 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'HKLM:\SOFTWARE\Valve\Steam')) {
            try {
                $v = Get-ItemProperty -Path $k -ErrorAction Stop
                if ($v.SteamPath)   { $roots += [string]$v.SteamPath }
                if ($v.InstallPath) { $roots += [string]$v.InstallPath }
            } catch { }
        }
        foreach ($letter in @('C', 'D', 'E', 'F', 'G', 'H')) {
            foreach ($name in @('Steam', 'SteamLibrary', 'Games\Steam', 'Games\SteamLibrary', 'Program Files\Steam')) {
                $p = "${letter}:\$name"
                if (Test-Path -LiteralPath $p) { $roots += $p }
            }
        }
        $roots = @($roots | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -Unique)
        foreach ($r in @($roots)) {
            $vdf = Join-Path $r 'steamapps\libraryfolders.vdf'
            if (Test-Path -LiteralPath $vdf) {
                $txt = Get-Content -Raw -LiteralPath $vdf
                foreach ($m in [regex]::Matches($txt, '"path"\s+"([^"]+)"')) {
                    $p = $m.Groups[1].Value -replace '\\\\', '\'
                    if (Test-Path -LiteralPath $p) { $roots += $p }
                }
            }
        }
        return @($roots | Select-Object -Unique)
    }

    function Find-ExePath {
        param([string]$Root, [string]$Exe)
        if (-not $Root -or -not (Test-Path -LiteralPath $Root)) { return $null }
        $f = Get-ChildItem -LiteralPath $Root -Filter $Exe -File -Recurse -Depth 5 -ErrorAction SilentlyContinue |
             Select-Object -First 1
        if ($f) { return $f.FullName }
        return $null
    }

    function Resolve-GamePath {
        param([string]$Path)
        if ([string]::IsNullOrWhiteSpace($Path)) { return $null }
        if ($Path -match '[\*\?]') {
            $r = Resolve-Path -Path $Path -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($r) { return $r.ProviderPath }
            return $null
        }
        if (Test-Path -LiteralPath $Path -PathType Leaf) { return $Path }
        return $null
    }

    function Get-GpuScore {
        param([string]$Name, [double]$VramGB)
        $n = ($Name + '').ToLower()
        $map = @(
            @('rtx 5090|rtx 5080|rtx 4090|rtx 3090|rx 7900 xtx', 100),
            @('rtx 4080|rtx 3080|rx 7900 xt|rx 6950|rtx 5070', 94),
            @('rtx 4070|rtx 3070|rx 7800|rx 6800|rtx 4060 ti', 87),
            @('rtx 4060|rtx 3060|rx 7600|rx 6700|rx 6600', 79),
            @('rtx 2080|rtx 2070|gtx 1080|rx 5700|arc a750', 70),
            @('rtx 2060|gtx 1660|gtx 1070|rx 580|rx 5500|arc a380', 60),
            @('gtx 1650|gtx 1060|rx 570|gtx 980', 50),
            @('gtx 1050|gtx 970|iris xe|radeon 780m', 36),
            @('intel uhd|radeon graphics|vega 8|microsoft basic|radeon 680m', 20)
        )
        foreach ($row in $map) { if ($n -match $row[0]) { return [int]$row[1] } }
        if ($VramGB -ge 8) { return 70 } elseif ($VramGB -ge 6) { return 58 }
        elseif ($VramGB -ge 4) { return 46 } elseif ($VramGB -ge 2) { return 30 }
        return 18
    }

    function Get-CpuScore {
        param([int]$Cores, [int]$Mhz)
        $s = ($Cores * 6) + [math]::Min(24, [math]::Round($Mhz / 150))
        return [int][math]::Min(100, $s)
    }

    function Get-RamScore {
        param([double]$Gb)
        if ($Gb -ge 64) { return 100 }
        if ($Gb -ge 32) { return 90 }
        if ($Gb -ge 24) { return 80 }
        if ($Gb -ge 16) { return 72 }
        if ($Gb -ge 12) { return 56 }
        if ($Gb -ge 8)  { return 40 }
        return 22
    }
}

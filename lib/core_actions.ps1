# GameTune - ליבת טוויקים ופרופילים

$GameProfiles = @{
    competitive = @('gpu','fullscreen','priority','gamemode','dvr','gamebar','nagle','mouse','power','hags')
    br          = @('gpu','fullscreen','priority','gamemode','dvr','nagle','power')
    moba        = @('gpu','fullscreen','priority','gamemode','dvr','nagle','power')
    aaa         = @('gpu','fullscreen','priority','gamemode','dvr','hags','power')
    casual      = @('gpu','priority','gamemode','dvr')
    racing      = @('gpu','fullscreen','priority','gamemode','dvr','power')
    mmo         = @('gpu','priority','gamemode','dvr','nagle','power')
    survival    = @('gpu','fullscreen','priority','gamemode','dvr','nagle','power')
}

$CardPalette = @(
    @('#2B1B4D','#6D28D9'), @('#1E1B4B','#4338CA'), @('#3B0764','#9333EA'),
    @('#1E1033','#7C3AED'), @('#2E1065','#8B5CF6'), @('#1A1333','#5B21B6'),
    @('#241145','#A855F7'), @('#2A0E3F','#C026D3'), @('#1B1035','#4F46E5'),
    @('#312E81','#7C3AED')
)

$GameActionMeta = [ordered]@{
    gpu        = @{ Name='העדפת GPU חזקה'; Desc='מכוון את המשחק לכרטיס הגרפי הראשי.'; NeedsPath=$true
                    BackupKeys=@('HKCU:\Software\Microsoft\DirectX\UserGpuPreferences') }
    fullscreen = @{ Name='ביטול אופטימיזציות מסך מלא'; Desc='מאפשר מסך מלא אמיתי ללא Fullscreen Optimizations.'; NeedsPath=$true
                    BackupKeys=@('HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers') }
    priority   = @{ Name='עדיפות CPU גבוהה'; Desc='קובע עדיפות גבוהה לתהליך המשחק דרך IFEO.'; NeedsPath=$false
                    BackupKeys=@() }
    gamemode   = @{ Name='מצב משחק'; Desc='מפעיל את Game Mode של Windows.'; NeedsPath=$false
                    BackupKeys=@('HKCU:\Software\Microsoft\GameBar') }
    dvr        = @{ Name='כיבוי הקלטת Xbox'; Desc='מכבה Game DVR והקלטת רקע.'; NeedsPath=$false
                    BackupKeys=@('HKCU:\System\GameConfigStore','HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR','HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR') }
    gamebar    = @{ Name='כיבוי סרגל המשחקים'; Desc='מכבה את Game Bar והצעות קופצות.'; NeedsPath=$false
                    BackupKeys=@('HKCU:\Software\Microsoft\GameBar') }
    nagle      = @{ Name='הפחתת פינג (Nagle)'; Desc='מבטל את אלגוריתם Nagle בכל ממשק רשת פעיל.'; NeedsPath=$false
                    BackupKeys=@() }
    mouse      = @{ Name='ביטול האצת עכבר'; Desc='תחושת כיוון עכבר עקבית במשחקי יריות.'; NeedsPath=$false
                    BackupKeys=@('HKCU:\Control Panel\Mouse') }
    power      = @{ Name='תוכנית חשמל לביצועים'; Desc='עובר ל-High Performance בזמן משחק.'; NeedsPath=$false
                    BackupKeys=@() }
    hags       = @{ Name='תזמון GPU חומרה'; Desc='מפעיל HAGS. דורש הפעלה מחדש.'; NeedsPath=$false
                    BackupKeys=@('HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers') }
}

function ConvertTo-PSStr {
    param([string]$Text)
    return "'" + ($Text -replace "'", "''") + "'"
}

function New-GameAction {
    param($Game, [string]$ActionId, [string]$Path)

    $meta = $GameActionMeta[$ActionId]
    if (-not $meta) { return $null }

    $available = $true
    if ($meta.NeedsPath -and [string]::IsNullOrWhiteSpace($Path)) { $available = $false }

    $apply = ''
    $undo  = ''

    switch ($ActionId) {
        'gpu' {
            if ($available) {
                $q = ConvertTo-PSStr $Path
                $tpl = @'
$key = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
if (-not (Test-Path -LiteralPath $key)) { New-Item -Path $key -Force | Out-Null }
New-ItemProperty -LiteralPath $key -Name @@PATH@@ -Value 'GpuPreference=2;' -PropertyType String -Force | Out-Null
Write-Log '  העדפת GPU הוגדרה לביצועים גבוהים'
'@
                $apply = $tpl.Replace('@@PATH@@', $q)
                $tpl2 = @'
$key = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
if (Test-Path -LiteralPath $key) { Remove-ItemProperty -LiteralPath $key -Name @@PATH@@ -Force -ErrorAction SilentlyContinue }
Write-Log '  העדפת GPU הוסרה'
'@
                $undo = $tpl2.Replace('@@PATH@@', $q)
            }
        }
        'fullscreen' {
            if ($available) {
                $q = ConvertTo-PSStr $Path
                $tpl = @'
$key = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'
if (-not (Test-Path -LiteralPath $key)) { New-Item -Path $key -Force | Out-Null }
New-ItemProperty -LiteralPath $key -Name @@PATH@@ -Value '~ DISABLEDXMAXIMIZEDWINDOWEDMODE' -PropertyType String -Force | Out-Null
Write-Log '  אופטימיזציות מסך מלא בוטלו'
'@
                $apply = $tpl.Replace('@@PATH@@', $q)
                $tpl2 = @'
$key = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'
if (Test-Path -LiteralPath $key) { Remove-ItemProperty -LiteralPath $key -Name @@PATH@@ -Force -ErrorAction SilentlyContinue }
Write-Log '  אופטימיזציות מסך מלא הוחזרו'
'@
                $undo = $tpl2.Replace('@@PATH@@', $q)
            }
        }
        'priority' {
            $qexe = ConvertTo-PSStr $Game.Exe
            $tpl = @'
$base = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options'
$k = Join-Path $base @@EXE@@
$k = Join-Path $k 'PerfOptions'
Set-Reg $k 'CpuPriorityClass' 3
Set-Reg $k 'IoPriority' 3
Set-Reg $k 'PagePriority' 5
'@
            $apply = $tpl.Replace('@@EXE@@', $qexe)
            $tpl2 = @'
$base = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options'
$k = Join-Path $base @@EXE@@
$k = Join-Path $k 'PerfOptions'
Remove-RegValue $k 'CpuPriorityClass'
Remove-RegValue $k 'IoPriority'
Remove-RegValue $k 'PagePriority'
'@
            $undo = $tpl2.Replace('@@EXE@@', $qexe)
        }
        'gamemode' {
            $apply = @'
Set-Reg 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 1
Set-Reg 'HKCU:\Software\Microsoft\GameBar' 'AllowAutoGameMode' 1
'@
            $undo = @'
Set-Reg 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 0
Set-Reg 'HKCU:\Software\Microsoft\GameBar' 'AllowAutoGameMode' 0
'@
        }
        'dvr' {
            $apply = @'
Set-Reg 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0
Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR' 0
'@
            $undo = @'
Set-Reg 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 1
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 1
Remove-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\GameDVR' 'AllowGameDVR'
'@
        }
        'gamebar' {
            $apply = @'
Set-Reg 'HKCU:\Software\Microsoft\GameBar' 'ShowStartupPanel' 0
Set-Reg 'HKCU:\Software\Microsoft\GameBar' 'UseNexusForGameBarEnabled' 0
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'HistoricalCaptureEnabled' 0
'@
            $undo = @'
Set-Reg 'HKCU:\Software\Microsoft\GameBar' 'ShowStartupPanel' 1
Set-Reg 'HKCU:\Software\Microsoft\GameBar' 'UseNexusForGameBarEnabled' 1
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'HistoricalCaptureEnabled' 1
'@
        }
        'nagle' {
            $apply = @'
$base  = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces'
$count = 0
Get-ChildItem -Path $base -ErrorAction SilentlyContinue | ForEach-Object {
    $p  = $_.PSPath
    $ip = (Get-ItemProperty -Path $p -Name 'DhcpIPAddress' -ErrorAction SilentlyContinue).DhcpIPAddress
    if (-not $ip) { $ip = (Get-ItemProperty -Path $p -Name 'IPAddress' -ErrorAction SilentlyContinue).IPAddress }
    if ($ip -and ($ip -notcontains '0.0.0.0')) {
        Set-Reg $p 'TcpAckFrequency' 1
        Set-Reg $p 'TCPNoDelay' 1
        $count++
    }
}
if ($count -eq 0) { Write-Log '  לא נמצאו ממשקי רשת פעילים' 'warn' }
'@
            $undo = @'
$base = 'HKLM:\SYSTEM\CurrentControlSet\Services\Tcpip\Parameters\Interfaces'
Get-ChildItem -Path $base -ErrorAction SilentlyContinue | ForEach-Object {
    Remove-RegValue $_.PSPath 'TcpAckFrequency'
    Remove-RegValue $_.PSPath 'TCPNoDelay'
}
'@
        }
        'mouse' {
            $apply = @'
Set-Reg 'HKCU:\Control Panel\Mouse' 'MouseSpeed' '0' 'String'
Set-Reg 'HKCU:\Control Panel\Mouse' 'MouseThreshold1' '0' 'String'
Set-Reg 'HKCU:\Control Panel\Mouse' 'MouseThreshold2' '0' 'String'
'@
            $undo = @'
Set-Reg 'HKCU:\Control Panel\Mouse' 'MouseSpeed' '1' 'String'
Set-Reg 'HKCU:\Control Panel\Mouse' 'MouseThreshold1' '6' 'String'
Set-Reg 'HKCU:\Control Panel\Mouse' 'MouseThreshold2' '10' 'String'
'@
        }
        'power' {
            $apply = @'
$hp = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
& powercfg /setactive $hp 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) {
    $raw = (& powercfg /duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 2>&1) -join ' '
    $m = [regex]::Match($raw, '[0-9a-fA-F-]{36}')
    if (-not $m.Success) { throw 'יצירת תוכנית החשמל נכשלה' }
    & powercfg /setactive $m.Value 2>&1 | Out-Null
}
Write-Log '  תוכנית חשמל לביצועים הופעלה'
'@
            $undo = @'
& powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e 2>&1 | Out-Null
Write-Log '  חזרה לתוכנית מאוזנת'
'@
        }
        'hags' {
            $apply = @'
Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' 2
'@
            $undo = @'
Remove-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode'
'@
        }
    }
    if (-not $apply) { $available = $false }

    [pscustomobject]@{
        Id = $ActionId
        Name = $meta.Name
        Desc = $meta.Desc
        Available = $available
        ApplyCode = $apply
        UndoCode = $undo
        HasUndo = [bool]$undo
        BackupKeys = @($meta.BackupKeys)
        Restart = ($ActionId -eq 'hags')
    }
}

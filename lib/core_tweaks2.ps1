# GameTune - טוויקים מערכתיים (חלק 2)

$SystemDefs += @(

@{ Id='telemetry-tasks'; Name='השבתת משימות איסוף נתונים'; Category='מערכת'; Checked=$true
   Desc='משבית את Microsoft Compatibility Appraiser ואת ProgramDataUpdater.'
   ApplyCode=@'
$path = '\Microsoft\Windows\Application Experience\'
foreach ($n in @('Microsoft Compatibility Appraiser', 'ProgramDataUpdater')) {
    $t = Get-ScheduledTask -TaskPath $path -TaskName $n -ErrorAction SilentlyContinue
    if ($t) { Disable-ScheduledTask -InputObject $t -ErrorAction SilentlyContinue | Out-Null }
}
Write-Log '  משימות איסוף הנתונים הושבתו'
'@
   UndoCode=@'
$path = '\Microsoft\Windows\Application Experience\'
foreach ($n in @('Microsoft Compatibility Appraiser', 'ProgramDataUpdater')) {
    $t = Get-ScheduledTask -TaskPath $path -TaskName $n -ErrorAction SilentlyContinue
    if ($t) { Enable-ScheduledTask -InputObject $t -ErrorAction SilentlyContinue | Out-Null }
}
'@ }

@{ Id='delivery-opt'; Name='ביטול הורדות P2P של Windows Update'; Category='מערכת'; Checked=$true
   Desc='מונע שיתוף עדכונים עם מחשבים אחרים ברשת.'
   ApplyCode=@'
Set-Reg 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DeliveryOptimization\Config' 'DODownloadMode' 0
'@
   UndoCode=@'
Set-Reg 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DeliveryOptimization\Config' 'DODownloadMode' 1
'@
   BackupKeys=@('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DeliveryOptimization\Config') }

@{ Id='visual-fx'; Name='אפקטים חזותיים למצב ביצועים'; Category='ממשק'
   Desc='מכבה אנימציות חלונות והשהיית תפריטים.'
   ApplyCode=@'
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 2
Set-Reg 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' '0' 'String'
Set-Reg 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' '0' 'String'
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarAnimations' 0
'@
   UndoCode=@'
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects' 'VisualFXSetting' 0
Set-Reg 'HKCU:\Control Panel\Desktop\WindowMetrics' 'MinAnimate' '1' 'String'
Set-Reg 'HKCU:\Control Panel\Desktop' 'MenuShowDelay' '400' 'String'
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced' 'TaskbarAnimations' 1
'@
   BackupKeys=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\VisualEffects') }

@{ Id='transparency'; Name='ביטול שקיפות הממשק'; Category='ממשק'
   Desc='מבטל את אפקט השקיפות של תפריט ההתחלה.'
   ApplyCode=@'
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 0
'@
   UndoCode=@'
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' 'EnableTransparency' 1
'@
   BackupKeys=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize') }

@{ Id='background-apps'; Name='השבתת אפליקציות רקע'; Category='ממשק'; Risk='בינוני'
   Desc='מונע מאפליקציות חנות לרוץ ברקע. עלול לעצור התראות.'
   ApplyCode=@'
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 1
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BackgroundAppGlobalToggle' 0
'@
   UndoCode=@'
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications' 'GlobalUserDisabled' 0
Set-Reg 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BackgroundAppGlobalToggle' 1
'@
   BackupKeys=@('HKCU:\Software\Microsoft\Windows\CurrentVersion\BackgroundAccessApplications') }

@{ Id='widgets'; Name='השבתת Widgets ותוכן חדשות'; Category='ממשק'
   Desc='מסיר את לוח ה-Widgets מסרגל המשימות.'
   ApplyCode=@'
Set-Reg 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 0
'@
   UndoCode=@'
Remove-RegValue 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests'
'@
   BackupKeys=@('HKLM:\SOFTWARE\Policies\Microsoft\Dsh') }

@{ Id='temp-clean'; Name='ניקוי קבצים זמניים'; Category='ניקוי'
   Desc='מוחק קבצים זמניים של המשתמש והמערכת. פעולה חד-פעמית.'
   ApplyCode=@'
$paths = @($env:TEMP, (Join-Path $env:SystemRoot 'Temp'))
$freed = [int64]0
foreach ($p in $paths) {
    if (-not (Test-Path -LiteralPath $p)) { continue }
    Get-ChildItem -LiteralPath $p -Force -ErrorAction SilentlyContinue | ForEach-Object {
        try {
            $sz = [int64]0
            if ($_.PSIsContainer) {
                $sz = (Get-ChildItem -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue | Measure-Object -Property Length -Sum).Sum
            } else { $sz = $_.Length }
            Remove-Item -LiteralPath $_.FullName -Recurse -Force -ErrorAction SilentlyContinue
            $freed += $sz
        } catch { }
    }
}
Write-Log ("  פונה מקום: {0:N1} MB" -f ($freed / 1MB))
'@ }

)

$SystemTweaks = foreach ($d in $SystemDefs) {
    if (-not $d.ContainsKey('Risk')) { $d['Risk'] = 'בטוח' }
    if (-not $d.ContainsKey('Restart')) { $d['Restart'] = $false }
    if (-not $d.ContainsKey('Checked')) { $d['Checked'] = $false }
    if (-not $d.ContainsKey('BackupKeys')) { $d['BackupKeys'] = @() }
    [pscustomobject]$d
}

# GameTune - טוויקים מערכתיים (חלק 1)

$SystemDefs = @(

@{ Id='power-plan'; Name='תוכנית חשמל לביצועים מרביים'; Category='מערכת'; Checked=$true
   Desc='מעביר מתוכנית מאוזנת ל-High/Ultimate Performance.'
   ApplyCode=@'
$hp = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
& powercfg /setactive $hp 2>$null | Out-Null
if ($LASTEXITCODE -ne 0) {
    $raw = (& powercfg /duplicatescheme e9a42b02-d5df-448d-aa00-03f14749eb61 2>&1) -join ' '
    $m = [regex]::Match($raw, '[0-9a-fA-F-]{36}')
    if (-not $m.Success) { throw 'יצירת תוכנית החשמל נכשלה' }
    & powercfg /setactive $m.Value 2>&1 | Out-Null
}
Write-Log '  תוכנית החשמל הופעלה'
'@
   UndoCode=@'
& powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e 2>&1 | Out-Null
'@ }

@{ Id='priority-sep'; Name='תעדוף תהליך החלון הפעיל'; Category='מערכת'; Checked=$true; Restart=$true
   Desc='מגביר תעדוף התהליך שבחזית (Win32PrioritySeparation=38).'
   ApplyCode=@'
Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation' 38
'@
   UndoCode=@'
Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation' 2
'@
   BackupKeys=@('HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl') }

@{ Id='power-throttle'; Name='ביטול החנקת חשמל לתהליכי רקע'; Category='מערכת'; Checked=$true; Restart=$true
   Desc='מבטל Power Throttling שמונע האטת תהליכים ברקע.'
   ApplyCode=@'
Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' 'PowerThrottlingOff' 1
'@
   UndoCode=@'
Set-Reg 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling' 'PowerThrottlingOff' 0
'@
   BackupKeys=@('HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerThrottling') }

@{ Id='hibernate'; Name='ביטול Hibernation ופינוי מקום'; Category='מערכת'
   Desc='מכבה את קובץ השינה ומשחרר מקום בגודל ה-RAM. מבטל גם אתחול מהיר.'
   ApplyCode=@'
& powercfg /h off 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) { throw 'כיבוי Hibernation נכשל' }
Write-Log '  Hibernation כובה'
'@
   UndoCode=@'
& powercfg /h on 2>&1 | Out-Null
'@ }

@{ Id='sysmain'; Name='השבתת SysMain (Superfetch)'; Category='מערכת'; Risk='בינוני'
   Desc='מפסיק את שירות האחסון המקדים. עוזר בדיסקים איטיים.'
   ApplyCode=@'
Stop-Service -Name SysMain -Force -ErrorAction SilentlyContinue
Set-Svc 'SysMain' 'disabled'
'@
   UndoCode=@'
Set-Svc 'SysMain' 'auto'
Start-Service -Name SysMain -ErrorAction SilentlyContinue
'@ }

@{ Id='wsearch'; Name='השבתת אינדקס החיפוש'; Category='מערכת'; Risk='בינוני'
   Desc='מפסיק את WSearch שסורק את הדיסק ברקע. חיפוש בתפריט התחל יהפוך חלקי.'
   ApplyCode=@'
Stop-Service -Name WSearch -Force -ErrorAction SilentlyContinue
Set-Svc 'WSearch' 'disabled'
'@
   UndoCode=@'
Set-Svc 'WSearch' 'delayed-auto'
Start-Service -Name WSearch -ErrorAction SilentlyContinue
'@ }

@{ Id='diagtrack'; Name='השבתת טלמטריית Windows'; Category='מערכת'; Checked=$true
   Desc='מפסיק ומשבית את DiagTrack ו-dmwappushservice.'
   ApplyCode=@'
Stop-Service -Name DiagTrack -Force -ErrorAction SilentlyContinue
Set-Svc 'DiagTrack' 'disabled'
Stop-Service -Name dmwappushservice -Force -ErrorAction SilentlyContinue
Set-Svc 'dmwappushservice' 'disabled'
'@
   UndoCode=@'
Set-Svc 'DiagTrack' 'auto'
Set-Svc 'dmwappushservice' 'demand'
Start-Service -Name DiagTrack -ErrorAction SilentlyContinue
'@ }

)

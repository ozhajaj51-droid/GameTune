#Requires -Version 5.1
param([switch]$SelfTest, [switch]$SmokeTest, [string]$ShotPath = '', [string]$ShotPage = 'Games', [string]$ShotGame = '', [string]$DataDir = '')

# ============================================================
#  GameTune 2.0 - מרכז פרופילי ביצועים למשחקים
#  PowerShell 5.1 + WPF | דורש הרשאות מנהל
# ============================================================

$ErrorActionPreference = 'Stop'

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase
Add-Type -AssemblyName System.Xaml

try {
    Add-Type -TypeDefinition 'using System.Runtime.InteropServices; public class GT_Dpi { [DllImport("user32.dll")] public static extern bool SetProcessDPIAware(); }'
    [void][GT_Dpi]::SetProcessDPIAware()
} catch { }

$script:Root       = Split-Path -Parent $PSCommandPath
$script:Lib        = Join-Path $script:Root 'lib'
$script:Version    = '2.1.0'

# נתוני משתמש (מצב, נתיבים וגיבויים) - נשמרים מחוץ לתיקיית האפליקציה כדי לשרוד עדכונים
$script:DataRoot   = $script:Root
if ($DataDir -and $DataDir.Trim()) { $script:DataRoot = $DataDir.Trim() }
elseif ($env:GAMETUNE_DATA -and $env:GAMETUNE_DATA.Trim()) { $script:DataRoot = $env:GAMETUNE_DATA.Trim() }
try { if (-not (Test-Path -LiteralPath $script:DataRoot)) { New-Item -ItemType Directory -Path $script:DataRoot -Force | Out-Null } } catch { }
$script:StatePath  = Join-Path $script:DataRoot 'state.json'
$script:PathsPath  = Join-Path $script:DataRoot 'paths.json'
$script:BackupRoot = Join-Path $script:DataRoot 'Backups'

. (Join-Path $script:Lib 'core_actions.ps1')
. (Join-Path $script:Lib 'core_tweaks1.ps1')
. (Join-Path $script:Lib 'core_tweaks2.ps1')
. (Join-Path $script:Lib 'games.ps1')
. (Join-Path $script:Lib 'scan1.ps1')
. (Join-Path $script:Lib 'scan2.ps1')
. (Join-Path $script:Lib 'scan3.ps1')

$script:Games = @($GameLibrary | ForEach-Object { [pscustomobject]$_ })
$scanBody = $ScanPart1.ToString() + "`n" + "try {`n" + $ScanPart2.ToString() + "`n" + $ScanPart3.ToString() + "`n} catch {`n" +
    "    `$Queue.Enqueue([pscustomobject]@{ Kind = 'scanerror'; Message = `$_.Exception.Message })`n" +
    "    `$Queue.Enqueue([pscustomobject]@{ Kind = 'scandone' })`n}"
$script:ScanWorker = [scriptblock]::Create($scanBody)

$script:State          = @{ Applied = @() }
$script:GamePaths      = @{}
$script:GameCards      = @{}
$script:CardBadges     = @{}
$script:GameChecks     = @{}
$script:SelectedGame   = $null
$script:SelectedGameId = $null
$script:ScanData       = $null
$script:RunQueue       = $null
$script:ScanQueue      = $null
$script:RunPs          = $null
$script:RunRs          = $null
$script:ScanPs         = $null
$script:ScanRs         = $null
$script:BusyRun        = $false
$script:Scanning       = $false
$script:ActiveGenre    = 'הכל'
$script:NavButtons     = @{}

# ---------- הרשאות מנהל ----------
$identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = New-Object Security.Principal.WindowsPrincipal($identity)
$isAdmin   = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if (-not $isAdmin -and -not $SelfTest -and -not $SmokeTest -and -not $ShotPath) {
    try {
        $argLine = '-NoProfile -STA -ExecutionPolicy Bypass -File "{0}"' -f $PSCommandPath
        Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $argLine | Out-Null
    } catch {
        [System.Windows.MessageBox]::Show('האפליקציה דורשת הרשאות מנהל.', 'GameTune') | Out-Null
    }
    exit
}

# ---------- מנוע ביצוע טוויקים ----------
$script:WorkerCode = {
    param($Queue, $Tasks, $Mode)

    $ErrorActionPreference = 'Stop'
    $ProgressPreference    = 'SilentlyContinue'
    $ConfirmPreference     = 'None'
    Import-Module ScheduledTasks -ErrorAction SilentlyContinue

    function Write-Log {
        param([string]$Message, [string]$Level = 'info')
        $Queue.Enqueue([pscustomobject]@{ Kind = 'log'; Message = $Message; Level = $Level })
    }
    function Set-Reg {
        param([string]$Path, [string]$Name, $Value, [string]$Type = 'DWord')
        if (-not (Test-Path -LiteralPath $Path)) { New-Item -Path $Path -Force -ErrorAction Stop | Out-Null }
        New-ItemProperty -LiteralPath $Path -Name $Name -Value $Value -PropertyType $Type -Force -ErrorAction Stop | Out-Null
        Write-Log ("  → {0}\{1} = {2}" -f $Path, $Name, $Value) 'out'
    }
    function Remove-RegValue {
        param([string]$Path, [string]$Name)
        if (Test-Path -LiteralPath $Path) { Remove-ItemProperty -LiteralPath $Path -Name $Name -Force -ErrorAction SilentlyContinue }
        Write-Log ("  → הוסר {0}\{1}" -f $Path, $Name) 'out'
    }
    function Set-Svc {
        param([string]$Name, [string]$Start)
        if (-not (Get-Service -Name $Name -ErrorAction SilentlyContinue)) {
            Write-Log ("  השירות {0} לא קיים במערכת - מדלג" -f $Name) 'warn'
            return
        }
        $out = (& sc.exe config $Name 'start=' $Start 2>&1) -join ' '
        if ($LASTEXITCODE -ne 0) { throw "עדכון השירות $Name נכשל: $out" }
        Write-Log ("  → שירות {0} = {1}" -f $Name, $Start) 'out'
    }

    try {
        foreach ($task in $Tasks) {
            Write-Log ('▶ ' + $task.Name) 'step'
            try {
                $code = if ($Mode -eq 'apply') { $task.ApplyCode } else { $task.UndoCode }
                if ([string]::IsNullOrWhiteSpace($code)) {
                    Write-Log '  (אין פעולת שחזור לטוויק הזה)' 'warn'
                    $Queue.Enqueue([pscustomobject]@{ Kind = 'result'; Key = $task.Key; Success = $true; Mode = $Mode; HasUndo = $false })
                    continue
                }
                $sb  = [scriptblock]::Create($code)
                $out = & $sb 2>&1
                foreach ($line in @($out)) {
                    if ($null -eq $line) { continue }
                    if ($line -is [System.Management.Automation.ErrorRecord]) {
                        Write-Log ('  ⚠ ' + $line.Exception.Message) 'warn'
                    } elseif (("$line").Trim() -ne '') {
                        Write-Log ('  ' + "$line") 'out'
                    }
                }
                $Queue.Enqueue([pscustomobject]@{ Kind = 'result'; Key = $task.Key; Success = $true; Mode = $Mode; HasUndo = $task.HasUndo })
                Write-Log ('✓ הושלם: ' + $task.Name) 'ok'
            } catch {
                Write-Log ('✗ נכשל: ' + $task.Name + ' — ' + $_.Exception.Message) 'err'
                $Queue.Enqueue([pscustomobject]@{ Kind = 'result'; Key = $task.Key; Success = $false; Mode = $Mode; HasUndo = $task.HasUndo })
            }
        }
    } finally {
        $Queue.Enqueue([pscustomobject]@{ Kind = 'done' })
    }
}



# ---------- פונקציות עזר ----------
function ConvertTo-Brush {
    param([string]$Hex)
    return (New-Object System.Windows.Media.BrushConverter).ConvertFromString($Hex)
}

function ConvertTo-Color {
    param([string]$Hex)
    return [System.Windows.Media.ColorConverter]::ConvertFromString($Hex)
}

function New-Ease {
    $e = New-Object System.Windows.Media.Animation.CubicEase
    $e.EasingMode = [System.Windows.Media.Animation.EasingMode]::EaseOut
    return $e
}

function Animate-In {
    param($Element, [int]$Ms = 240, [double]$FromX = -24)
    if ($null -eq $Element) { return }
    $el = $Element
    $el.Visibility = 'Visible'
    if (-not ($el.RenderTransform -is [System.Windows.Media.TranslateTransform])) {
        $el.RenderTransform = New-Object System.Windows.Media.TranslateTransform 0, 0
    }
    $tt   = $el.RenderTransform
    $ease = New-Ease
    $op = New-Object System.Windows.Media.Animation.DoubleAnimation -ArgumentList @(0.0, 1.0, ([TimeSpan]::FromMilliseconds($Ms)))
    $op.EasingFunction = $ease
    $tx = New-Object System.Windows.Media.Animation.DoubleAnimation -ArgumentList @($FromX, 0.0, ([TimeSpan]::FromMilliseconds($Ms)))
    $tx.EasingFunction = $ease
    $el.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $op)
    $tt.BeginAnimation([System.Windows.Media.TranslateTransform]::XProperty, $tx)
}

function Animate-Scale {
    param($Element, [double]$To = 1.04, [int]$Ms = 120)
    if ($null -eq $Element) { return }
    $scale = $Element.RenderTransform
    if (-not ($scale -is [System.Windows.Media.ScaleTransform])) { return }
    $ease = New-Ease
    $a = New-Object System.Windows.Media.Animation.DoubleAnimation -ArgumentList @(1.0, $To, ([TimeSpan]::FromMilliseconds($Ms)))
    $a.EasingFunction = $ease
    $scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleXProperty, $a)
    $scale.BeginAnimation([System.Windows.Media.ScaleTransform]::ScaleYProperty, $a)
}

function Update-LogWidth {
    if (-not $script:LogPanel -or -not $script:LogScroll) { return }
    $w = 0
    try { $w = [double]$script:LogScroll.ViewportWidth } catch { }
    if ($w -lt 200) { try { $w = [double]$script:LogScroll.ActualWidth - 16 } catch { } }
    if ($w -lt 120) { return }
    $w = [Math]::Floor($w - 14)
    if ($script:LogPanel.Width -gt 0 -and [Math]::Abs($script:LogPanel.Width - $w) -lt 2) { return }
    $script:LogPanel.Width = $w
}

function Add-Log {
    param([string]$Message, [string]$Level = 'info')
    if ($null -eq $script:LogPanel) { return }
    Update-LogWidth
    $color = switch ($Level) {
        'ok'    { '#34D399' }
        'err'   { '#F87171' }
        'warn'  { '#FBBF24' }
        'step'  { '#A78BFA' }
        'out'   { '#8E7BB5' }
        default { '#D8CCF5' }
    }
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.Text = $Message
    $tb.TextWrapping = 'Wrap'
    $tb.FontFamily = 'Consolas, Segoe UI'
    $tb.FontSize = 12
    $tb.Foreground = ConvertTo-Brush $color
    $tb.Margin = '0,2,0,2'
    [void]$script:LogPanel.Children.Add($tb)
    if ($script:LogPanel.Children.Count -gt 1500) { $script:LogPanel.Children.RemoveAt(0) }
    try { $script:LogScroll.ScrollToEnd() } catch { }
}

function Set-Status {
    param([string]$Text, [string]$Color = '#7A6A99')
    if ($script:TxtStatus) {
        $script:TxtStatus.Text = $Text
        $script:TxtStatus.Foreground = ConvertTo-Brush $Color
    }
}

function Update-ActiveLabel {
    if ($null -eq $script:TxtStateGames) { return }
    $n = @($script:State.Applied).Count
    $script:TxtStateGames.Text = "שינויים פעילים: $n"
}

function Load-State {
    if (-not (Test-Path -LiteralPath $script:StatePath)) { return }
    try {
        $data = Get-Content -LiteralPath $script:StatePath -Raw -Encoding UTF8 | ConvertFrom-Json
        $script:State.Applied = @($data.Applied | Where-Object { $_ })
    } catch {
        $script:State.Applied = @()
    }
}

function Save-State {
    try {
        $payload = [ordered]@{
            Applied = @($script:State.Applied)
            Updated = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss')
            Version = $script:Version
        }
        $payload | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $script:StatePath -Encoding UTF8
    } catch {
        Add-Log ('שמירת מצב נכשלה: ' + $_.Exception.Message) 'warn'
    }
}

function Add-AppliedKey {
    param([string]$Key)
    if ($script:State.Applied -notcontains $Key) { $script:State.Applied += $Key }
    Save-State
    Update-ActiveLabel
}

function Remove-AppliedKey {
    param([string]$Key)
    $script:State.Applied = @($script:State.Applied | Where-Object { $_ -ne $Key })
    Save-State
    Update-ActiveLabel
}

function Load-Paths {
    if (-not (Test-Path -LiteralPath $script:PathsPath)) { return }
    try {
        $data = Get-Content -LiteralPath $script:PathsPath -Raw -Encoding UTF8 | ConvertFrom-Json
        foreach ($prop in $data.PSObject.Properties) {
            $val = [string]$prop.Value
            if ($val -and (Test-Path -LiteralPath $val)) {
                $script:GamePaths[$prop.Name] = $val
            }
        }
    } catch { }
}

function Save-Paths {
    try {
        $obj = [ordered]@{}
        foreach ($k in $script:GamePaths.Keys) { $obj[$k] = [string]$script:GamePaths[$k] }
        ($obj | ConvertTo-Json) | Set-Content -LiteralPath $script:PathsPath -Encoding UTF8
    } catch {
        Add-Log ('שמירת נתיבי משחקים נכשלה: ' + $_.Exception.Message) 'warn'
    }
}

# ---------- טעינת ממשק ----------
$xamlText = (@('xaml_a.txt', 'xaml_b.txt', 'xaml_c.txt') | ForEach-Object {
    [IO.File]::ReadAllText((Join-Path $script:Lib $_), [Text.Encoding]::UTF8)
}) -join "`n"

$xmlDoc = [xml]$xamlText
$reader = New-Object System.Xml.XmlNodeReader $xmlDoc
$window = [System.Windows.Markup.XamlReader]::Load($reader)

# ---------- פונט האפליקציה ----------
$script:FontDir = Join-Path $script:Root 'fonts'
$script:AppFont = $null
if (Test-Path -LiteralPath (Join-Path $script:FontDir 'Rubik-Regular.ttf')) {
    try {
        $fontUri = 'file:///' + ($script:FontDir -replace '\\', '/') + '/#Rubik'
        $script:AppFont = New-Object System.Windows.Media.FontFamily($fontUri)
    } catch {
        $script:AppFont = $null
    }
}
if (-not $script:AppFont) { $script:AppFont = New-Object System.Windows.Media.FontFamily('Segoe UI') }
$window.FontFamily = $script:AppFont
$window.Resources['AppFont'] = $script:AppFont

$uiNames = @(
    'NavPanel','AdminBadge','TxtStateGames','TxtVersion','PageTitle','PageSubtitle',
    'ChipGpu','ChipCpu','ChipRam','ChipScore','PagesHost','PageGames','PageTweaks','PageScan','PageLog',
    'GameSearch','GenreBar','GameGrid','GameDetailsEmpty','GameDetailsBody','TxtGameName','TxtGameMeta',
    'TxtGamePath','GameHero','GameActionList','TxtGameHint','BtnApplyGame','BtnRestoreGame','BtnPickPath',
    'TxtSelected','BtnRecommended','BtnClearSel','TweakPanel','BtnApplyTweaks','BtnRestoreTweaks',
    'BtnScan','TxtScoreBig','TxtScoreLabel','TxtScanStep','ScanProgress','ScanCardsPanel',
    'RecoCard','TxtRecoTitle','TxtRecoText','RecoActionsPanel','BtnApplyReco','BtnRecoPick','RecoGamesPanel',
    'BtnClearLog','LogScroll','LogPanel','TxtStatus'
)
foreach ($uiName in $uiNames) {
    $element = $window.FindName($uiName)
    if ($null -eq $element) { throw "רכיב חסר ב-XAML: $uiName" }
    Set-Variable -Name $uiName -Value $element -Scope Script
}


# ---------- ניווט ----------
$script:NavItems = @(
    @{ Id = 'Games';  Icon = '🎮'; Title = 'משחקים';      Sub = 'בחרו משחק וקבלו פרופיל בוסט מותאם' }
    @{ Id = 'Tweaks'; Icon = '⚡'; Title = 'טוויקים';      Sub = 'שיפור ביצועים כללי ל-Windows' }
    @{ Id = 'Scan';   Icon = '🖥️'; Title = 'סריקת חומרה';  Sub = 'בדיקת התאמה והמלצות אישיות' }
    @{ Id = 'Log';    Icon = '📜'; Title = 'יומן';          Sub = 'כל הפעולות, הגיבויים והשגיאות' }
)

foreach ($nav in $script:NavItems) {
    $btn = New-Object System.Windows.Controls.Button
    $btn.Style = $window.FindResource('Nav')
    $btn.Tag = $nav.Id
    $sp = New-Object System.Windows.Controls.StackPanel
    $sp.Orientation = 'Horizontal'
    $icon = New-Object System.Windows.Controls.TextBlock
    $icon.Text = $nav.Icon
    $icon.FontSize = 16
    $icon.Margin = '0,0,10,0'
    $icon.VerticalAlignment = 'Center'
    [void]$sp.Children.Add($icon)
    $label = New-Object System.Windows.Controls.TextBlock
    $label.Text = $nav.Title
    $label.FontSize = 13.5
    $label.VerticalAlignment = 'Center'
    [void]$sp.Children.Add($label)
    $btn.Content = $sp
    $btn.HorizontalContentAlignment = 'Right'
    $btn.Add_Click({ Show-Page ([string]$this.Tag) })
    [void]$script:NavPanel.Children.Add($btn)
    $script:NavButtons[$nav.Id] = $btn
}

function Show-Page {
    param([string]$Id)
    foreach ($nav in $script:NavItems) {
        $page = $window.FindName('Page' + $nav.Id)
        if ($nav.Id -eq $Id) {
            if ($page.Visibility -ne 'Visible') {
                $page.Visibility = 'Visible'
                Animate-In $page 260 -26
            }
            $script:PageTitle.Text = $nav.Title
            $script:PageSubtitle.Text = $nav.Sub
        } else {
            $page.Visibility = 'Collapsed'
        }
        $btn = $script:NavButtons[$nav.Id]
        if ($btn) {
            if ($nav.Id -eq $Id) {
                $btn.Background = ConvertTo-Brush '#241539'
                $btn.Foreground = ConvertTo-Brush '#EDE9FE'
                $btn.BorderBrush = ConvertTo-Brush '#5B21B6'
            } else {
                $btn.Background = ConvertTo-Brush 'Transparent'
                $btn.Foreground = ConvertTo-Brush '#9A8ABD'
                $btn.BorderBrush = ConvertTo-Brush 'Transparent'
            }
        }
    }
}

if ($isAdmin) {
    $script:AdminBadge.Text = 'מנהל מערכת ✓'
    $script:AdminBadge.Foreground = ConvertTo-Brush '#34D399'
} else {
    $script:AdminBadge.Text = 'ללא הרשאות מנהל'
    $script:AdminBadge.Foreground = ConvertTo-Brush '#F87171'
}

Show-Page 'Games'


# ---------- כרטיסי משחקים ----------
$script:ImageBrushCache = @{}

function Get-GameImageBrush {
    param([string]$Id, [int]$DecodeWidth = 460)
    $key = $Id + ':' + $DecodeWidth
    if ($script:ImageBrushCache.ContainsKey($key)) { return $script:ImageBrushCache[$key] }
    $path = Join-Path (Join-Path $script:Root 'images') ($Id + '.jpg')
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    try {
        $bi = New-Object System.Windows.Media.Imaging.BitmapImage
        $bi.BeginInit()
        $bi.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $bi.DecodePixelWidth = $DecodeWidth
        $bi.UriSource = New-Object System.Uri($path)
        $bi.EndInit()
        $bi.Freeze()
        $brush = New-Object System.Windows.Media.ImageBrush($bi)
        $brush.Stretch = [System.Windows.Media.Stretch]::UniformToFill
        $brush.Freeze()
        $script:ImageBrushCache[$key] = $brush
        return $brush
    } catch {
        return $null
    }
}

function Get-GameGradient {
    param($Game)
    $pal = $CardPalette[$Game.Palette % $CardPalette.Count]
    $grad = New-Object System.Windows.Media.LinearGradientBrush
    $grad.StartPoint = '0,0'
    $grad.EndPoint = '1,1'
    $g1 = New-Object System.Windows.Media.GradientStop
    $g1.Color = ConvertTo-Color $pal[0]
    $g1.Offset = 0
    $g2 = New-Object System.Windows.Media.GradientStop
    $g2.Color = ConvertTo-Color $pal[1]
    $g2.Offset = 1
    [void]$grad.GradientStops.Add($g1)
    [void]$grad.GradientStops.Add($g2)
    return $grad
}

function New-GameCard {
    param($Game)

    $grad   = Get-GameGradient $Game
    $border = New-Object System.Windows.Controls.Border
    $border.Width  = 186
    $border.Height = 150
    $border.CornerRadius = 13
    $border.BorderThickness = 1
    $border.BorderBrush = ConvertTo-Brush '#2A1B45'
    $border.Margin = '0,0,10,10'
    $border.Padding = '0'
    $border.Cursor = 'Hand'
    $border.Tag = $Game.Id
    $border.RenderTransform = New-Object System.Windows.Media.ScaleTransform 1, 1
    $border.RenderTransformOrigin = '0.5,0.5'
    $border.Background = $grad

    $grid = New-Object System.Windows.Controls.Grid
    $rd = New-Object System.Windows.Controls.RowDefinition
    $rd.Height = [System.Windows.GridLength]::new(84)
    [void]$grid.RowDefinitions.Add($rd)
    foreach ($h in @('Auto', '*', 'Auto')) {
        $rd = New-Object System.Windows.Controls.RowDefinition
        $rd.Height = $h
        [void]$grid.RowDefinitions.Add($rd)
    }

    $art = New-Object System.Windows.Controls.Border
    $art.Height = 84
    $art.CornerRadius = '13,13,0,0'
    $art.FlowDirection = 'LeftToRight'
    $art.Background = $grad
    $artBrush = Get-GameImageBrush $Game.Id 380
    if ($artBrush) { $art.Background = $artBrush }
    $art.Tag = $Game.Id
    [System.Windows.Controls.Grid]::SetRow($art, 0)
    [void]$grid.Children.Add($art)

    $name = New-Object System.Windows.Controls.TextBlock
    $name.Text = $Game.Name
    $name.FontSize = 13.5
    $name.FontWeight = [System.Windows.FontWeights]::SemiBold
    $name.Foreground = ConvertTo-Brush '#FFFFFF'
    $name.TextTrimming = 'CharacterEllipsis'
    $name.Margin = '10,8,10,0'
    [System.Windows.Controls.Grid]::SetRow($name, 1)
    [void]$grid.Children.Add($name)

    $bottom = New-Object System.Windows.Controls.StackPanel
    $bottom.VerticalAlignment = 'Bottom'
    $bottom.Margin = '10,2,10,9'
    [System.Windows.Controls.Grid]::SetRow($bottom, 3)

    $genre = New-Object System.Windows.Controls.TextBlock
    $genre.Text = $Game.Genre
    $genre.FontSize = 10
    $genre.Foreground = ConvertTo-Brush '#E2D9FF'
    $genre.Opacity = 0.9
    $genre.TextTrimming = 'CharacterEllipsis'
    [void]$bottom.Children.Add($genre)

    $badge = New-Object System.Windows.Controls.TextBlock
    $badge.Text = '○ לא זוהה'
    $badge.FontSize = 10
    $badge.Foreground = ConvertTo-Brush '#CFC2EC'
    $badge.Margin = '0,3,0,0'
    $badge.Tag = $Game.Id
    [void]$bottom.Children.Add($badge)
    $script:CardBadges[$Game.Id] = $badge

    [void]$grid.Children.Add($bottom)
    $border.Child = $grid

    $border.Add_MouseEnter({
        Animate-Scale $this 1.045 110
        if ([string]$this.Tag -ne [string]$script:SelectedGameId) {
            $this.BorderBrush = ConvertTo-Brush '#8B5CF6'
        }
        $this.Opacity = 1.0
    })
    $border.Add_MouseLeave({
        Animate-Scale $this 1.0 140
        if ([string]$this.Tag -ne [string]$script:SelectedGameId) {
            $this.BorderBrush = ConvertTo-Brush '#2A1B45'
        }
    })
    $border.Add_MouseLeftButtonUp({
        Select-Game ([string]$this.Tag)
    })

    return $border
}
foreach ($game in $script:Games) {
    $card = New-GameCard -Game $game
    $script:GameCards[$game.Id] = $card
    [void]$script:GameGrid.Children.Add($card)
}


# ---------- סינון וחיפוש ----------
$script:GenreButtons = @{}

function Update-GenreStyles {
    foreach ($genre in $script:GenreButtons.Keys) {
        $b = $script:GenreButtons[$genre]
        if ($genre -eq $script:ActiveGenre) {
            $b.Background = ConvertTo-Brush '#4C1D95'
            $b.BorderBrush = ConvertTo-Brush '#A78BFA'
            $b.Foreground = ConvertTo-Brush '#FFFFFF'
        } else {
            $b.Background = ConvertTo-Brush 'Transparent'
            $b.BorderBrush = ConvertTo-Brush '#33204F'
            $b.Foreground = ConvertTo-Brush '#B8A6E0'
        }
    }
}

function Update-GameFilter {
    $q = ''
    if ($script:GameSearch) { $q = $script:GameSearch.Text.Trim().ToLower() }
    foreach ($g in $script:Games) {
        $card = $script:GameCards[$g.Id]
        if (-not $card) { continue }
        $ok = $true
        if ($script:ActiveGenre -ne 'הכל' -and $g.Genre -ne $script:ActiveGenre) { $ok = $false }
        if ($ok -and $q) {
            $ok = ($g.Name.ToLower().Contains($q)) -or ($g.Genre.ToLower().Contains($q)) -or ($g.Exe.ToLower().Contains($q))
        }
        $card.Visibility = if ($ok) { 'Visible' } else { 'Collapsed' }
    }
}

function Update-CardSelection {
    foreach ($id in $script:GameCards.Keys) {
        $card = $script:GameCards[$id]
        if ($id -eq $script:SelectedGameId) {
            $card.BorderBrush = ConvertTo-Brush '#A78BFA'
            $card.BorderThickness = 2
        } else {
            $card.BorderBrush = ConvertTo-Brush '#2A1B45'
            $card.BorderThickness = 1
        }
    }
}

function Update-GameBadge {
    param([string]$Id)
    $badge = $script:CardBadges[$Id]
    if (-not $badge) { return }
    if ($script:GamePaths.ContainsKey($Id)) {
        $badge.Text = '● מותקן'
        $badge.Foreground = ConvertTo-Brush '#6EE7B7'
    } else {
        $badge.Text = '○ לא זוהה'
        $badge.Foreground = ConvertTo-Brush '#B9A8D9'
    }
}

$genres = @('הכל') + @($script:Games | Select-Object -ExpandProperty Genre -Unique | Sort-Object)
foreach ($genre in $genres) {
    $chip = New-Object System.Windows.Controls.Button
    $chip.Style = $window.FindResource('Ghost')
    $chip.Content = $genre
    $chip.Tag = $genre
    $chip.Margin = '0,0,8,6'
    $chip.Padding = '12,6'
    $chip.FontSize = 12
    $chip.Add_Click({
        $script:ActiveGenre = [string]$this.Tag
        Update-GenreStyles
        Update-GameFilter
    })
    [void]$script:GenreBar.Children.Add($chip)
    $script:GenreButtons[$genre] = $chip
}

Update-GenreStyles
$script:GameSearch.Add_TextChanged({ Update-GameFilter })

# נתיבים שנשמרו מהפעלה קודמת
Load-Paths
foreach ($id in @($script:GamePaths.Keys)) { Update-GameBadge $id }


# ---------- בחירת משחק ופרופיל ----------
function Build-GameActionList {
    param($Game)
    $path = $null
    if ($script:GamePaths.ContainsKey($Game.Id)) { $path = $script:GamePaths[$Game.Id] }

    $script:GameChecks = @{}
    $script:GameActionList.Children.Clear()

    $reco = @()
    if ($script:ScanData) { $reco = @($script:ScanData.RecoActions) }

    foreach ($aid in @($GameProfiles[$Game.Profile])) {
        $act = New-GameAction -Game $Game -ActionId $aid -Path $path
        if (-not $act) { continue }

        $sp = New-Object System.Windows.Controls.StackPanel
        $title = New-Object System.Windows.Controls.TextBlock
        $title.Text = $act.Name
        if ($reco -contains $aid) { $title.Text = $title.Text + '  ★' }
        $title.FontSize = 13
        $title.Foreground = ConvertTo-Brush '#EDE9FE'
        if (-not $act.Available) { $title.Foreground = ConvertTo-Brush '#6B5A8C' }
        $title.TextWrapping = 'Wrap'

        $sub = New-Object System.Windows.Controls.TextBlock
        if ($act.Available) {
            $sub.Text = $act.Desc
        } else {
            $sub.Text = 'לא זמין - לא זוהה נתיב ההתקנה של המשחק'
        }
        $sub.FontSize = 11
        $sub.TextWrapping = 'Wrap'
        $sub.Margin = '0,2,0,0'
        $sub.Foreground = ConvertTo-Brush $(if ($act.Available) { '#8E7BB5' } else { '#7A5C2E' })

        [void]$sp.Children.Add($title)
        [void]$sp.Children.Add($sub)

        $cb = New-Object System.Windows.Controls.CheckBox
        $cb.Content = $sp
        $cb.Tag = $aid
        $cb.IsEnabled = $act.Available
        $cb.IsChecked = $act.Available
        $cb.Margin = '0,0,0,9'
        [void]$script:GameActionList.Children.Add($cb)
        $script:GameChecks[$aid] = $cb
    }
}

function Select-Game {
    param([string]$Id)
    $game = $script:Games | Where-Object { $_.Id -eq $Id } | Select-Object -First 1
    if (-not $game) { return }

    $script:SelectedGameId = $Id
    $script:SelectedGame   = $game
    Update-CardSelection

    $script:GameDetailsEmpty.Visibility = 'Collapsed'
    $script:GameDetailsBody.Visibility  = 'Visible'
    $script:TxtGameName.Text = $game.Name
    $heroBrush = Get-GameImageBrush $Id 640
    if ($heroBrush) { $script:GameHero.Background = $heroBrush }
    else { $script:GameHero.Background = Get-GameGradient $game }

    $profileLabel = switch ($game.Profile) {
        'competitive' { 'תחרותי' } 'br' { 'Battle Royale' } 'moba' { 'MOBA' }
        'aaa' { 'AAA' } 'casual' { 'קזואל' } 'racing' { 'מירוצים' }
        'mmo' { 'MMO' } 'survival' { 'הישרדות' } default { $game.Profile }
    }
    $script:TxtGameMeta.Text = $game.Genre + '  •  פרופיל ' + $profileLabel

    if ($script:GamePaths.ContainsKey($Id)) {
        $script:TxtGamePath.Text = [string]$script:GamePaths[$Id]
        $script:TxtGamePath.Foreground = ConvertTo-Brush '#8E7BB5'
    } else {        $script:TxtGamePath.Text = 'המשחק לא זוהה - טוויקים שדורשים נתיב התקנה יסומנו כלא זמינים'
        $script:TxtGamePath.Foreground = ConvertTo-Brush '#FBBF24'
    }

    if ($script:ScanData) {
        $script:TxtGameHint.Text = 'טיפ מהסריקה: ' + $script:ScanData.RecoText + ' (★ = מומלץ לחומרה שלך)'
    } else {
        $script:TxtGameHint.Text = 'טיפ: הריצו סריקת חומרה כדי לקבל המלצה מדויקת.'
    }

    Build-GameActionList $game
    Animate-In $script:GameDetailsBody 250 -18

    $prefix = "game:$($Id):"
    $has = @($script:State.Applied | Where-Object { $_ -like ($prefix + '*') }).Count -gt 0
    $script:BtnRestoreGame.IsEnabled = $has
}

$script:BtnPickPath.Add_Click({
    if (-not $script:SelectedGame) { return }
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = 'בחרו קובץ ההפעלה של המשחק'
    $dlg.Filter = 'קובצי הפעלה (*.exe)|*.exe|כל הקבצים (*.*)|*.*'
    $dlg.CheckFileExists = $true
    if ($script:GamePaths.ContainsKey($script:SelectedGameId)) {
        try { $dlg.InitialDirectory = Split-Path -Parent $script:GamePaths[$script:SelectedGameId] } catch { }
    }
    if ($dlg.ShowDialog() -eq $true) {
        $script:GamePaths[$script:SelectedGameId] = $dlg.FileName
        Save-Paths
        Update-GameBadge $script:SelectedGameId
        Select-Game $script:SelectedGameId
        Set-Status ('הנתיב נשמר: ' + $dlg.FileName) '#34D399'
        Add-Log ('נתיב ידני למשחק "' + $script:SelectedGame.Name + '": ' + $dlg.FileName) 'ok'
    }
})


# ---------- החלת פרופיל משחק ----------
function Start-GameApply {
    param($Game, [string[]]$ActionIds)

    $path = $null
    if ($script:GamePaths.ContainsKey($Game.Id)) { $path = $script:GamePaths[$Game.Id] }

    $tasks = @()
    foreach ($aid in $ActionIds) {
        $act = New-GameAction -Game $Game -ActionId $aid -Path $path
        if (-not $act -or -not $act.Available) { continue }
        $tasks += [pscustomobject]@{
            Key        = "game:$($Game.Id):$aid"
            Name       = ($Game.Name + ' — ' + $act.Name)
            ApplyCode  = $act.ApplyCode
            UndoCode   = $act.UndoCode
            HasUndo    = $act.HasUndo
            BackupKeys = @($act.BackupKeys)
        }
    }
    if ($tasks.Count -eq 0) {
        Set-Status 'אין טוויקים זמינים למשחק הזה' '#FBBF24'
        return
    }
    Start-Run -Mode 'apply' -Tasks $tasks -Title ('פרופיל ' + $Game.Name)
}

function Start-GameRestore {
    param($Game)
    $prefix = "game:$($Game.Id):"
    $ids = @($script:State.Applied | Where-Object { $_ -like ($prefix + '*') } |
             ForEach-Object { $_.Substring($prefix.Length) })
    if ($ids.Count -eq 0) {
        Set-Status 'אין שינויים פעילים למשחק הזה' '#FBBF24'
        return
    }
    $path = $null
    if ($script:GamePaths.ContainsKey($Game.Id)) { $path = $script:GamePaths[$Game.Id] }

    $tasks = @()
    foreach ($aid in $ids) {
        $act = New-GameAction -Game $Game -ActionId $aid -Path $path
        if (-not $act) { continue }
        $tasks += [pscustomobject]@{
            Key        = "game:$($Game.Id):$aid"
            Name       = ($Game.Name + ' — שחזור ' + $act.Name)
            ApplyCode  = $act.ApplyCode
            UndoCode   = $act.UndoCode
            HasUndo    = $true
            BackupKeys = @($act.BackupKeys)
        }
    }
    if ($tasks.Count -eq 0) { return }
    Start-Run -Mode 'undo' -Tasks $tasks -Title ('שחזור ' + $Game.Name)
}

function Start-RecoApply {
    if (-not $script:ScanData) {
        Set-Status 'קודם הריצו סריקת חומרה' '#FBBF24'
        return
    }
    $game = $script:SelectedGame
    if (-not $game) {
        $firstId = @($script:ScanData.RecoGames) | Select-Object -First 1
        $game = $script:Games | Where-Object { $_.Id -eq $firstId } | Select-Object -First 1
        if ($game) {
            Select-Game $game.Id
            Show-Page 'Games'
        }
    }
    if (-not $game) { return }
    Start-GameApply -Game $game -ActionIds @($script:ScanData.RecoActions)
}

$script:BtnApplyGame.Add_Click({
    if (-not $script:SelectedGame) { return }
    $ids = @($script:GameChecks.Keys | Where-Object { $script:GameChecks[$_].IsChecked })
    if ($ids.Count -eq 0) { Set-Status 'לא סומנו טוויקים להחלה' '#FBBF24'; return }
    Start-GameApply -Game $script:SelectedGame -ActionIds $ids
})

$script:BtnRestoreGame.Add_Click({
    if ($script:SelectedGame) { Start-GameRestore -Game $script:SelectedGame }
})

$script:BtnApplyReco.Add_Click({ Start-RecoApply })

$script:BtnRecoPick.Add_Click({
    if (-not $script:ScanData) { return }
    $firstId = @($script:ScanData.RecoGames) | Select-Object -First 1
    if ($firstId) {
        Select-Game $firstId
        Show-Page 'Games'
    }
})


# ---------- טוויקים מערכתיים ----------
$script:Checkboxes = @{}
$script:TweakById  = @{}
foreach ($t in $SystemTweaks) { $script:TweakById[$t.Id] = $t }

foreach ($group in ($SystemTweaks | Group-Object -Property Category)) {
    $header = New-Object System.Windows.Controls.TextBlock
    $header.Text = $group.Name
    $header.FontSize = 12
    $header.FontWeight = [System.Windows.FontWeights]::SemiBold
    $header.Foreground = ConvertTo-Brush '#A78BFA'
    $header.Margin = '0,16,0,7'
    [void]$script:TweakPanel.Children.Add($header)

    foreach ($t in $group.Group) {
        $sp = New-Object System.Windows.Controls.StackPanel
        $title = New-Object System.Windows.Controls.TextBlock
        $title.Text = $t.Name
        $title.FontSize = 13
        $title.Foreground = ConvertTo-Brush '#EDE9FE'
        $title.TextWrapping = 'Wrap'

        $sub = New-Object System.Windows.Controls.TextBlock
        $suffix = ''
        if ($t.Risk -and $t.Risk -ne 'בטוח') { $suffix += ' · סיכון: ' + $t.Risk }
        if ($t.Restart) { $suffix += ' · דורש הפעלה מחדש' }
        $sub.Text = $t.Desc + $suffix
        $sub.FontSize = 11
        $sub.TextWrapping = 'Wrap'
        $sub.Margin = '0,2,0,0'
        $sub.Foreground = ConvertTo-Brush '#8E7BB5'

        [void]$sp.Children.Add($title)
        [void]$sp.Children.Add($sub)

        $cb = New-Object System.Windows.Controls.CheckBox
        $cb.Content = $sp
        $cb.Tag = $t.Id
        $cb.ToolTip = $t.Desc
        $cb.IsChecked = [bool]$t.Checked
        $cb.Margin = '0,2,0,10'
        $cb.Add_Checked({ Update-SelectionCount })
        $cb.Add_Unchecked({ Update-SelectionCount })
        [void]$script:TweakPanel.Children.Add($cb)
        $script:Checkboxes[$t.Id] = $cb
    }
}

function Update-SelectionCount {
    if ($null -eq $script:TxtSelected) { return }
    $n = @($script:Checkboxes.Values | Where-Object { $_.IsChecked }).Count
    $script:TxtSelected.Text = "נבחרו $n מתוך $($SystemTweaks.Count) טוויקים"
}
Update-SelectionCount

function Start-SystemApply {
    $ids = @($script:Checkboxes.Keys | Where-Object { $script:Checkboxes[$_].IsChecked })
    if ($ids.Count -eq 0) { Set-Status 'לא נבחרו טוויקים' '#FBBF24'; return }
    $tasks = @()
    foreach ($id in $ids) {
        $t = $script:TweakById[$id]
        $tasks += [pscustomobject]@{
            Key = "tweak:$id"
            Name = $t.Name
            ApplyCode = $t.ApplyCode
            UndoCode = $t.UndoCode
            HasUndo = [bool]$t.UndoCode
            BackupKeys = @($t.BackupKeys)
        }
    }
    Start-Run -Mode 'apply' -Tasks $tasks -Title 'טוויקים מערכתיים'
}

function Start-SystemRestore {
    $prefix = 'tweak:'
    $ids = @($script:State.Applied | Where-Object { $_ -like ($prefix + '*') } |
             ForEach-Object { $_.Substring($prefix.Length) })
    $ids = @($ids | Where-Object { $script:TweakById.ContainsKey($_) })
    if ($ids.Count -eq 0) { Set-Status 'אין טוויקים פעילים לשחזור' '#FBBF24'; return }
    $tasks = @()
    foreach ($id in $ids) {
        $t = $script:TweakById[$id]
        $tasks += [pscustomobject]@{
            Key = "tweak:$id"
            Name = ('שחזור ' + $t.Name)
            ApplyCode = $t.ApplyCode
            UndoCode = $t.UndoCode
            HasUndo = $true
            BackupKeys = @($t.BackupKeys)
        }
    }
    Start-Run -Mode 'undo' -Tasks $tasks -Title 'שחזור טוויקים'
}

$script:BtnRecommended.Add_Click({
    foreach ($t in $SystemTweaks) {
        $cb = $script:Checkboxes[$t.Id]
        if ($cb) { $cb.IsChecked = [bool]$t.Checked }
    }
    Update-SelectionCount
})

$script:BtnClearSel.Add_Click({
    foreach ($cb in $script:Checkboxes.Values) { $cb.IsChecked = $false }
    Update-SelectionCount
})

$script:BtnApplyTweaks.Add_Click({ Start-SystemApply })
$script:BtnRestoreTweaks.Add_Click({ Start-SystemRestore })
$script:BtnClearLog.Add_Click({ $script:LogPanel.Children.Clear() })
$script:LogScroll.Add_SizeChanged({ Update-LogWidth })


# ---------- מנוע הרצה ----------
function New-Backup {
    param([object[]]$Tasks)
    $keys = @($Tasks | ForEach-Object { $_.BackupKeys } | Where-Object { $_ } | Select-Object -Unique)
    if ($keys.Count -eq 0) { return }
    if (-not (Test-Path -LiteralPath $script:BackupRoot)) {
        New-Item -ItemType Directory -Path $script:BackupRoot -Force | Out-Null
    }
    $dir = Join-Path $script:BackupRoot (Get-Date -Format 'yyyy-MM-dd_HH-mm-ss')
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $i = 0
    foreach ($key in $keys) {
        $i++
        $regPath = $key -replace '^HKLM:\\', 'HKLM\' -replace '^HKCU:\\', 'HKCU\'
        $safe = $regPath -replace '[\\/:*?"<>|]', '_'
        $file = Join-Path $dir ('{0:D2}_{1}.reg' -f $i, $safe)
        & reg.exe export $regPath $file /y 2>&1 | Out-Null
        if ($LASTEXITCODE -eq 0) {
            Add-Log ('  גיבוי: ' + $regPath) 'out'
        } else {
            Add-Log ('  לא ניתן לגבות: ' + $regPath) 'warn'
        }
    }
    Add-Log ('הגיבוי נשמר: ' + $dir) 'ok'
}

function Set-UiBusy {
    $busy = ($script:BusyRun -or $script:Scanning)
    foreach ($b in @($script:BtnApplyGame, $script:BtnApplyTweaks, $script:BtnRestoreTweaks,
                     $script:BtnApplyReco, $script:BtnScan, $script:BtnRecommended, $script:BtnClearSel)) {
        if ($b) { $b.IsEnabled = -not $busy }
    }
    if ($script:BtnRestoreGame) { $script:BtnRestoreGame.IsEnabled = -not $busy }
    if ($script:BtnRecoPick) { $script:BtnRecoPick.IsEnabled = -not $busy }

}

function Start-Run {
    param([string]$Mode, [object[]]$Tasks, [string]$Title)

    if ($script:BusyRun -or $script:Scanning) {
        Set-Status 'המתן לסיום הפעולה הנוכחית' '#FBBF24'
        return
    }
    $Tasks = @($Tasks)
    if ($Tasks.Count -eq 0) { return }

    $script:BusyRun    = $true
    $script:RunResults = @()
    $script:RunQueue   = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'
    Set-UiBusy
    Add-Log ('--- ' + $Title + ' ---') 'step'
    Set-Status ('מריץ: ' + $Title + '...') '#A78BFA'

    New-Backup -Tasks $Tasks

    $rs = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace()
    $rs.Open()
    $ps = [System.Management.Automation.PowerShell]::Create()
    $ps.Runspace = $rs
    $cmd = $ps.AddScript($script:WorkerCode.ToString())
    [void]$cmd.AddParameter('Queue', $script:RunQueue)
    [void]$cmd.AddParameter('Tasks', $Tasks)
    [void]$cmd.AddParameter('Mode', $Mode)
    $script:RunPs = $ps
    $script:RunRs = $rs
    [void]$ps.BeginInvoke()
}

function Complete-Run {
    $ok   = @($script:RunResults | Where-Object { $_.Success }).Count
    $fail = @($script:RunResults | Where-Object { -not $_.Success }).Count

    if ($fail -gt 0) {
        Add-Log "סיכום: $ok הצליחו, $fail נכשלו" 'warn'
        Set-Status "הושלם עם $fail כשלונות" '#FBBF24'
    } else {
        Add-Log "סיכום: $ok פעולות הושלמו בהצלחה" 'ok'
        Set-Status 'הפעולה הושלמה בהצלחה' '#34D399'
    }
    Add-Log '----------------------------------------' 'out'

    try { if ($script:RunPs) { $script:RunPs.Dispose() } } catch { }
    try { if ($script:RunRs) { $script:RunRs.Dispose() } } catch { }
    $script:RunPs = $null
    $script:RunRs = $null
    $script:RunQueue = $null
    $script:BusyRun = $false
    Set-UiBusy

    if ($script:SelectedGame) {
        $prefix = "game:$($script:SelectedGameId):"
        $has = @($script:State.Applied | Where-Object { $_ -like ($prefix + '*') }).Count -gt 0
        $script:BtnRestoreGame.IsEnabled = $has
    }
}


# ---------- סריקה: ממשק ותוצאות ----------
function New-InfoCard {
    param([string]$Title, [string]$Value, [string]$Sub, [int]$Score)

    $border = New-Object System.Windows.Controls.Border
    $border.Width = 216
    $border.Height = 104
    $border.Background = ConvertTo-Brush '#110A20'
    $border.BorderBrush = ConvertTo-Brush '#241539'
    $border.BorderThickness = 1
    $border.CornerRadius = 11
    $border.Padding = '12,10,12,9'
    $border.Margin = '0,0,10,10'

    $sp = New-Object System.Windows.Controls.StackPanel
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = $Title
    $t.FontSize = 10.5
    $t.Foreground = ConvertTo-Brush '#8E7BB5'
    $v = New-Object System.Windows.Controls.TextBlock
    $v.Text = $Value
    $v.FontSize = 12.5
    $v.FontWeight = [System.Windows.FontWeights]::SemiBold
    $v.Foreground = ConvertTo-Brush '#EDE9FE'
    $v.TextWrapping = 'Wrap'
    $v.Margin = '0,2,0,0'
    $s = New-Object System.Windows.Controls.TextBlock
    $s.Text = $Sub
    $s.FontSize = 10
    $s.Foreground = ConvertTo-Brush '#6B5A8C'
    $s.TextTrimming = 'CharacterEllipsis'
    $s.Margin = '0,1,0,0'
    $bar = New-Object System.Windows.Controls.ProgressBar
    $bar.Value = [math]::Max(2, [math]::Min(100, $Score))
    $bar.Maximum = 100
    $bar.Height = 3
    $bar.Margin = '0,6,0,0'

    [void]$sp.Children.Add($t)
    [void]$sp.Children.Add($v)
    [void]$sp.Children.Add($s)
    [void]$sp.Children.Add($bar)
    $border.Child = $sp
    return $border
}

function Apply-ScanResult {
    param($Data)
    $script:ScanData = $Data

    $script:ChipGpu.Text   = 'GPU: ' + $Data.Gpu
    $script:ChipCpu.Text   = 'CPU: ' + $Data.Cores + ' ליבות'
    $script:ChipRam.Text   = 'RAM: ' + $Data.RamGB + 'GB'
    $script:ChipScore.Text = 'ציון ' + $Data.Score
    $script:TxtScoreBig.Text = [string]$Data.Score
    $script:TxtScoreLabel.Text = 'ציון • ' + $Data.TierText

    $script:ScanCardsPanel.Children.Clear()
    [void]$script:ScanCardsPanel.Children.Add((New-InfoCard 'מעבד' $Data.Cpu ($Data.Cores.ToString() + ' ליבות') $Data.CpuScore))
    [void]$script:ScanCardsPanel.Children.Add((New-InfoCard 'כרטיס גרפי' $Data.Gpu ($Data.VramGB.ToString() + 'GB VRAM') $Data.GpuScore))
    [void]$script:ScanCardsPanel.Children.Add((New-InfoCard 'זיכרון' ($Data.RamGB.ToString() + 'GB') ($Data.Disk + ' • ' + $Data.Refresh + 'Hz') $Data.RamScore))
    [void]$script:ScanCardsPanel.Children.Add((New-InfoCard 'דיסק' $Data.Disk $Data.Os $Data.DiskScore))

    $script:RecoCard.Visibility = 'Visible'
    $script:TxtRecoTitle.Text = 'ההמלצה שלנו: פרופיל ' + $Data.TierText
    $script:TxtRecoText.Text  = $Data.RecoText

    $script:RecoActionsPanel.Children.Clear()
    foreach ($aid in @($Data.RecoActions)) {
        $meta = $GameActionMeta[$aid]
        if (-not $meta) { continue }
        $chip = New-Object System.Windows.Controls.Border
        $chip.Background = ConvertTo-Brush '#241539'
        $chip.BorderBrush = ConvertTo-Brush '#4C1D95'
        $chip.BorderThickness = 1
        $chip.CornerRadius = 6
        $chip.Padding = '8,3'
        $chip.Margin = '0,0,7,7'
        $txt = New-Object System.Windows.Controls.TextBlock
        $txt.Text = $meta.Name
        $txt.FontSize = 10.5
        $txt.Foreground = ConvertTo-Brush '#C4B5FD'
        $chip.Child = $txt
        [void]$script:RecoActionsPanel.Children.Add($chip)
    }

    $script:RecoGamesPanel.Children.Clear()
    foreach ($gid in @($Data.RecoGames)) {
        $g = $script:Games | Where-Object { $_.Id -eq $gid } | Select-Object -First 1
        if (-not $g) { continue }
        $b = New-Object System.Windows.Controls.Button
        $b.Style = $window.FindResource('Ghost')
        $b.Content = $g.Name
        $b.Tag = $g.Id
        $b.FontSize = 11
        $b.Padding = '10,5'
        $b.Margin = '0,0,8,8'
        $b.Add_Click({ Select-Game ([string]$this.Tag); Show-Page 'Games' })
        [void]$script:RecoGamesPanel.Children.Add($b)
    }

    Animate-In $script:RecoCard 320 -20
    Add-Log ("ציון חומרה: {0} ({1}) | GPU {2} | CPU {3} | RAM {4}GB" -f $Data.Score, $Data.TierText, $Data.Gpu, $Data.Cpu, $Data.RamGB) 'ok'
    if ($script:SelectedGame) { Select-Game $script:SelectedGameId }
}

function Start-Scan {
    if ($script:Scanning -or $script:BusyRun) { return }
    $script:Scanning  = $true
    $script:ScanQueue = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'
    $script:ScanProgress.Value = 0
    $script:TxtScanStep.Text = 'מתחיל סריקה...'
    Set-UiBusy
    Set-Status 'סורק את המחשב...' '#A78BFA'
    Add-Log '--- מתחיל סריקת חומרה ---' 'step'

    $rs = [System.Management.Automation.Runspaces.RunspaceFactory]::CreateRunspace()
    $rs.Open()
    $ps = [System.Management.Automation.PowerShell]::Create()
    $ps.Runspace = $rs
    $cmd = $ps.AddScript($script:ScanWorker.ToString())
    [void]$cmd.AddParameter('Queue', $script:ScanQueue)
    [void]$cmd.AddParameter('Games', $script:Games)
    [void]$cmd.AddParameter('Quick', $false)
    $script:ScanPs = $ps
    $script:ScanRs = $rs
    [void]$ps.BeginInvoke()
}

function Handle-ScanMessage {
    param($Msg)
    switch ($Msg.Kind) {
        'scanstep' {
            $script:TxtScanStep.Text = $Msg.Step
            $script:ScanProgress.Value = [double]$Msg.Percent
        }
        'gamefound' {
            $script:GamePaths[$Msg.Id] = $Msg.Path
            Update-GameBadge $Msg.Id
        }
        'scanresult' {
            Apply-ScanResult $Msg.Data
        }
        'scanerror' {
            Add-Log ('שגיאה בסריקה: ' + $Msg.Message) 'err'
        }
        'scandone' {
            $script:Scanning = $false
            try { if ($script:ScanPs) { $script:ScanPs.Dispose() } } catch { }
            try { if ($script:ScanRs) { $script:ScanRs.Dispose() } } catch { }
            $script:ScanPs = $null
            $script:ScanRs = $null
            $script:ScanProgress.Value = 100
            if (-not $script:ScanData) { $script:TxtScanStep.Text = 'הסריקה נכשלה' }
            else { $script:TxtScanStep.Text = 'הסריקה הושלמה' }
            Set-UiBusy
            $found = @($script:GamePaths.Keys).Count
            if ($script:ScanData) {
                if ($found -gt 0) { Save-Paths }
                $foundText = if ($found -eq 0) { 'לא זוהו משחקים מותקנים' }
                             elseif ($found -eq 1) { 'זוהה משחק אחד' }
                             else { "זוהו $found משחקים" }
                Add-Log ("סריקה הושלמה: " + $foundText) 'ok'
                Set-Status ("סריקה הושלמה — " + $foundText) '#34D399'
            }
        }
    }
}


# ---------- טיימר הודעות ----------
$script:RunResults = @()

$script:Timer = New-Object System.Windows.Threading.DispatcherTimer
$script:Timer.Interval = [TimeSpan]::FromMilliseconds(110)
$script:Timer.Add_Tick({
    $rq = $script:RunQueue
    if ($rq) {
        $m = $null
        while ($rq.TryDequeue([ref]$m)) {
            switch ($m.Kind) {
                'log'    { Add-Log $m.Message $m.Level }
                'result' {
                    if ($m.Success) {
                        if ($m.Mode -eq 'apply') { Add-AppliedKey $m.Key } else { Remove-AppliedKey $m.Key }
                    }
                    $script:RunResults += $m
                }
                'done'   { Complete-Run }
            }
            $m = $null
        }
    }
    $sq = $script:ScanQueue
    if ($sq) {
        $s = $null
        while ($sq.TryDequeue([ref]$s)) { Handle-ScanMessage $s }
        $s = $null
    }
})
$script:Timer.Start()

Load-State
Update-ActiveLabel

Add-Log ('GameTune v' + $script:Version + ' | ' + $script:Games.Count + ' משחקים | ' + $SystemTweaks.Count + ' טוויקים') 'step'
if (@($script:State.Applied).Count -gt 0) {
    Add-Log ('נטענו ' + @($script:State.Applied).Count + ' שינויים פעילים מקובץ המצב') 'info'
}

# ---------- בדיקה עצמית ----------
if ($SelfTest) {
    $sample = $script:Games | Select-Object -First 1
    foreach ($aid in @('gpu', 'fullscreen', 'priority', 'gamemode', 'dvr', 'gamebar', 'nagle', 'mouse', 'power', 'hags')) {
        $a = New-GameAction -Game $sample -ActionId $aid -Path 'C:\Test\game.exe'
        if (-not $a -or -not $a.ApplyCode) { throw "action build failed: $aid" }
        $errs = $null
        [void][System.Management.Automation.Language.Parser]::ParseInput($a.ApplyCode, [ref]$null, [ref]$errs)
        if ($errs) { throw ("action parse failed: $aid - " + $errs[0].Message) }
    }

    $q = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'
    $testPs = [System.Management.Automation.PowerShell]::Create()
    $testCmd = $testPs.AddScript($script:ScanWorker.ToString())
    [void]$testCmd.AddParameter('Queue', $q)
    [void]$testCmd.AddParameter('Games', $script:Games)
    [void]$testCmd.AddParameter('Quick', $true)
    [void]$testPs.Invoke()
    $testPs.Dispose()

    $msgs = @()
    $o = $null
    while ($q.TryDequeue([ref]$o)) { $msgs += $o }
    if (-not ($msgs | Where-Object { $_.Kind -eq 'scanresult' })) { throw 'scan result missing' }
    if (-not ($msgs | Where-Object { $_.Kind -eq 'scandone' })) { throw 'scandone missing' }

    $scan = ($msgs | Where-Object { $_.Kind -eq 'scanresult' } | Select-Object -First 1).Data

    Select-Game $script:Games[0].Id
    if ($script:GameChecks.Count -eq 0) { throw 'game action list was not built' }
    foreach ($pageId in @('Games', 'Tweaks', 'Scan', 'Log')) { Show-Page $pageId }
    Apply-ScanResult $scan
    if ($script:RecoGamesPanel.Children.Count -eq 0) { throw 'recommended games not rendered' }
    Show-Page 'Games'

    Write-Host ''
    Write-Host 'SELFTEST OK: UI + games + actions + scan worker'
    Write-Host ('Games: ' + $script:Games.Count + ' | Tweaks: ' + $SystemTweaks.Count + ' | Actions: ' + $GameActionMeta.Count)
    Write-Host ('GPU: ' + $scan.Gpu + ' | VRAM: ' + $scan.VramGB + 'GB | Score: ' + $scan.Score + ' (' + $scan.Tier + ')')
    Write-Host ('CPU: ' + $scan.Cpu + ' | RAM: ' + $scan.RamGB + 'GB | Disk: ' + $scan.Disk)
    return
}

$window.Opacity = 0
$window.Add_Loaded({
    $a = New-Object System.Windows.Media.Animation.DoubleAnimation -ArgumentList @(0.0, 1.0, ([TimeSpan]::FromMilliseconds(420)))
    $a.EasingFunction = New-Ease
    $window.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $a)

    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromMilliseconds(700)
    $timer.Add_Tick({
        $this.Stop()
        if (-not $script:Scanning -and -not $script:ScanData) { Start-Scan }
    })
    $timer.Start()
})

$window.Add_Closing({
    param($sender, $args)
    if ($script:BusyRun) {
        $answer = [System.Windows.MessageBox]::Show('פעולה עדיין מתבצעת. לסגור בכל זאת?', 'GameTune',
            [System.Windows.MessageBoxButton]::YesNo, [System.Windows.MessageBoxImage]::Warning)
        if ($answer -ne [System.Windows.MessageBoxResult]::Yes) { $args.Cancel = $true }
    }
})

$window.Add_Closed({
    try { $script:Timer.Stop() } catch { }
    try { if ($script:RunPs)  { $script:RunPs.Dispose() } } catch { }
    try { if ($script:RunRs)  { $script:RunRs.Dispose() } } catch { }
    try { if ($script:ScanPs) { $script:ScanPs.Dispose() } } catch { }
    try { if ($script:ScanRs) { $script:ScanRs.Dispose() } } catch { }
})

if ($SmokeTest) {
    $closeTimer = New-Object System.Windows.Threading.DispatcherTimer
    $closeTimer.Interval = [TimeSpan]::FromSeconds(4)
    $closeTimer.Add_Tick({
        $this.Stop()
        Write-Host ('SMOKE OK: window rendered | pages: ' + $script:Games.Count + ' games, ' + $SystemTweaks.Count + ' tweaks')
        $window.Close()
    })
    $closeTimer.Start()
}

if ($ShotPath) {
    $shotTimer = New-Object System.Windows.Threading.DispatcherTimer
    $shotTimer.Interval = [TimeSpan]::FromMilliseconds(4200)
    $shotTimer.Add_Tick({
        $this.Stop()
        try { Show-Page ([string]$ShotPage) } catch { }
        if ($ShotGame) { try { Select-Game ([string]$ShotGame) } catch { } }
        $settle = New-Object System.Windows.Threading.DispatcherTimer
        $settle.Interval = [TimeSpan]::FromMilliseconds(1600)
        $settle.Add_Tick({
            $this.Stop()
            try {
                $w = $window
                $rtb = New-Object System.Windows.Media.Imaging.RenderTargetBitmap ([int]$w.ActualWidth), ([int]$w.ActualHeight), 96, 96, ([System.Windows.Media.PixelFormats]::Pbgra32)
                $rtb.Render($w)
                $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
                $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($rtb))
                $fs = [IO.File]::Create($ShotPath)
                $enc.Save($fs)
                $fs.Close()
                Write-Host ('SHOT SAVED: ' + $ShotPath)
            } catch {
                Write-Host ('SHOT FAILED: ' + $_.Exception.Message)
            }
            $window.Close()
        })
        $settle.Start()
    })
    $shotTimer.Start()
}

[void]$window.ShowDialog()


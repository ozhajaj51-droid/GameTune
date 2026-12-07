# GameTune - סורק חומרה (חלק 2: איסוף חומרה)
$ScanPart2 = {
    function Step {
        param([string]$Text, [int]$Percent)
        $Queue.Enqueue([pscustomobject]@{ Kind = 'scanstep'; Step = $Text; Percent = $Percent })
    }

    Step 'קורא מידע על המעבד...' 8
    $cpu = Get-CimInstance -ClassName Win32_Processor -ErrorAction SilentlyContinue | Select-Object -First 1
    $cpuName = if ($cpu) { ($cpu.Name -replace '\s+', ' ').Trim() } else { 'לא ידוע' }
    $cores = if ($cpu -and $cpu.NumberOfCores) { [int]$cpu.NumberOfCores } else { 4 }
    $mhz = if ($cpu -and $cpu.MaxClockSpeed) { [int]$cpu.MaxClockSpeed } else { 2500 }

    Step 'מזהה כרטיס גרפי...' 18
    $vc = @(Get-CimInstance -ClassName Win32_VideoController -ErrorAction SilentlyContinue)
    $gpu = @($vc | Where-Object { $_.Name -and $_.Name -notmatch 'Microsoft Basic' })
    $gpu = @($gpu | Sort-Object -Property @{ Expression = { if ($_.Name -match 'Intel') { 0 } else { 1 } }; Descending = $true },
                                            @{ Expression = { [int64]$_.AdapterRAM }; Descending = $true }) | Select-Object -First 1
    if (-not $gpu) { $gpu = $vc | Select-Object -First 1 }
    $gpuName = if ($gpu) { [string]$gpu.Name } else { 'לא ידוע' }
    $refresh = 60
    if ($gpu -and $gpu.CurrentRefreshRate) { $refresh = [int]$gpu.CurrentRefreshRate }

    $vramBytes = [int64]0
    try {
        $cls = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
        Get-ChildItem -Path $cls -ErrorAction SilentlyContinue | ForEach-Object {
            $q = Get-ItemProperty -Path $_.PSPath -Name 'HardwareInformation.qwMemorySize' -ErrorAction SilentlyContinue
            if ($q -and $q.'HardwareInformation.qwMemorySize' -gt $vramBytes) {
                $vramBytes = [int64]$q.'HardwareInformation.qwMemorySize'
            }
        }
    } catch { }
    if ($vramBytes -eq 0 -and $gpu -and $gpu.AdapterRAM) { $vramBytes = [int64]$gpu.AdapterRAM }
    $vramGB = [math]::Round($vramBytes / 1GB, 1)

    Step 'בודק זיכרון ומערכת הפעלה...' 28
    $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction SilentlyContinue
    $cs = Get-CimInstance -ClassName Win32_ComputerSystem -ErrorAction SilentlyContinue
    $ramGB = if ($cs -and $cs.TotalPhysicalMemory) { [math]::Round($cs.TotalPhysicalMemory / 1GB, 1) } else { 8 }
    $osName = if ($os) { [string]$os.Caption } else { 'Windows' }
    $osBuild = if ($os) { [string]$os.BuildNumber } else { '' }

    Step 'בודק את סוג הדיסק...' 36
    $media = 'לא ידוע'
    try {
        $letter = ([string]$env:SystemDrive).TrimEnd(':')
        $pd = Get-Partition -DriveLetter $letter -ErrorAction Stop |
              Get-Disk -ErrorAction Stop | Get-PhysicalDisk -ErrorAction Stop
        if ($pd -and $pd.MediaType) { $media = [string]$pd.MediaType }
    } catch { }
    if ($media -eq 'Unspecified') { $media = 'לא ידוע' }
    if ($media -eq 'SSD') { $diskLabel = 'SSD' }
    elseif ($media -eq 'HDD') { $diskLabel = 'HDD' }
    else { $diskLabel = 'לא ידוע' }
}

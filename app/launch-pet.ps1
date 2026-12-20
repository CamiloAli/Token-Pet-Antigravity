#Requires -Version 5.1
param(
    [ValidateSet("", "gato", "robot", "fantasma", "capibara", "ajolote")]
    [string]$Pet = "",
    [ValidateSet("", "ninguno", "lentes", "corona", "audifonos", "gorrito")]
    [string]$Accessory = "",
    [double]$Scale = 0,
    [ValidateSet("", "on", "off", "true", "false")]
    [string]$Sound = "",
    [ValidateSet("", "on", "off", "true", "false")]
    [string]$ShowUsage = "",
    [ValidateSet("", "on", "off", "true", "false")]
    [string]$HideHud = "",
    [ValidateSet("", "on", "off", "true", "false")]
    [string]$Walk = "",
    [ValidateSet("", "on", "off", "true", "false")]
    [string]$Physics = "",
    [switch]$Celebrate,
    [switch]$Stop,
    [switch]$Status
)

$ErrorActionPreference = "Stop"
$DataDir     = Join-Path $env:USERPROFILE ".gemini\antigravity\plugin_data\token-pet"
$CommandFile = Join-Path $DataDir "command.json"
$PidFile     = Join-Path $DataDir "pet.pid"
$StateFile   = Join-Path $DataDir "state.json"
$PetScript   = Join-Path $PSScriptRoot "token-pet.ps1"

if (-not (Test-Path $DataDir)) {
    New-Item -ItemType Directory -Path $DataDir -Force | Out-Null
}

function Get-RunningPetProcess {
    if (Test-Path $PidFile) {
        $rawPid = (Get-Content $PidFile -Raw -ErrorAction SilentlyContinue).Trim()
        if ($rawPid -match '^\d+$') {
            $p = Get-Process -Id ([int]$rawPid) -ErrorAction SilentlyContinue
            if ($p -and $p.ProcessName -match 'powershell') {
                return $p
            }
        }
    }
    return $null
}

$running = Get-RunningPetProcess

if ($Status) {
    $st = if (Test-Path $StateFile) { Get-Content $StateFile -Raw -Encoding UTF8 | ConvertFrom-Json } else { $null }
    [pscustomobject]@{
        running = [bool]$running
        pid     = if ($running) { $running.Id } else { $null }
        state   = $st
    } | ConvertTo-Json -Depth 4
    exit 0
}

if ($Stop) {
    if ($running) {
        @{ action = "close"; ts = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() } |
            ConvertTo-Json -Compress | Set-Content -Path $CommandFile -Encoding UTF8
        Start-Sleep -Milliseconds 900
        $still = Get-Process -Id $running.Id -ErrorAction SilentlyContinue
        if ($still) { Stop-Process -Id $running.Id -Force -ErrorAction SilentlyContinue }
        Remove-Item $PidFile -Force -ErrorAction SilentlyContinue
        Write-Output "Token Pet cerrado."
    } else {
        Write-Output "Token Pet no estaba abierto."
    }
    exit 0
}

if ($running) {
    $cmd = @{ ts = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() }
    if ($Pet) { $cmd["pet"] = $Pet.ToLower() }
    if ($Accessory) { $cmd["accessory"] = $Accessory.ToLower() }
    if ($Scale -gt 0) { $cmd["scale"] = $Scale }
    if ($Sound -ne "") { $cmd["sound"] = ($Sound -eq "on" -or $Sound -eq "true") }
    if ($ShowUsage -ne "") { $cmd["showUsage"] = ($ShowUsage -eq "on" -or $ShowUsage -eq "true") }
    if ($HideHud -ne "") { $cmd["hideHud"] = ($HideHud -eq "on" -or $HideHud -eq "true") }
    if ($Walk -ne "") { $cmd["walk"] = ($Walk -eq "on" -or $Walk -eq "true") }
    if ($Physics -ne "") { $cmd["physics"] = ($Physics -eq "on" -or $Physics -eq "true") }
    if ($Celebrate) { $cmd["action"] = "celebrate" }
    if ($cmd.Count -gt 1) {
        ($cmd | ConvertTo-Json -Compress) | Set-Content -Path $CommandFile -Encoding UTF8
        Write-Output "Token Pet actualizado en vivo (PID $($running.Id))."
    } else {
        Write-Output "Token Pet ya esta abierto en tu pantalla (PID $($running.Id))."
    }
    exit 0
}

# Save current Antigravity LS connection info so detached process can read live 5h quota
$ConnFile = Join-Path $DataDir "conn.json"
if ($env:ANTIGRAVITY_LS_ADDRESS) {
    @{
        lsAddress = $env:ANTIGRAVITY_LS_ADDRESS
        csrfToken = $env:ANTIGRAVITY_CSRF_TOKEN
    } | ConvertTo-Json -Compress | Set-Content -Path $ConnFile -Encoding UTF8
}

$argParts = @(
    "-NoProfile",
    "-ExecutionPolicy", "Bypass",
    "-STA",
    "-WindowStyle", "Hidden",
    "-File", "`"$PetScript`""
)
if ($Pet) { $argParts += @("-Pet", $Pet) }
if ($Accessory) { $argParts += @("-Accessory", $Accessory) }
if ($Scale -gt 0) { $argParts += @("-Scale", $Scale) }
if ($Sound -ne "") { $argParts += @("-Sound", $Sound) }
if ($ShowUsage -ne "") { $argParts += @("-ShowUsage", $ShowUsage) }
if ($HideHud -ne "") { $argParts += @("-HideHud", $HideHud) }
if ($Walk -ne "") { $argParts += @("-Walk", $Walk) }
if ($Physics -ne "") { $argParts += @("-Physics", $Physics) }

$cmdLine = "powershell.exe " + ($argParts -join " ")
$launchedPid = $null
try {
    # Launch detached via WMI Win32_Process so it lives independently of the parent shell/job
    $res = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = $cmdLine } -ErrorAction Stop
    if ($res.ReturnValue -eq 0 -and $res.ProcessId) {
        $launchedPid = $res.ProcessId
    }
} catch { }

if (-not $launchedPid) {
    $proc = Start-Process -FilePath "powershell.exe" -ArgumentList $argParts -WindowStyle Hidden -PassThru
    $launchedPid = $proc.Id
}
Start-Sleep -Milliseconds 1200
Write-Output "Token Pet lanzado de forma independiente en tu escritorio (PID $launchedPid)."

<#
.SYNOPSIS
    Run the NewSEGS app on Windows, with conda and without Docker.

.DESCRIPTION
    Starts the processes that docker-compose.yml runs as services:

      1. the dispatcher, which hands calculations to its background workers;
      2. the maintenance scheduler, which backs up the database daily (unless
         NEWSEGS_MAINTENANCE=0);
      3. the web app, served by waitress,

    then opens the app in the browser. Press Ctrl+C, or close the window, to stop them all.

    Settings are read from .env in the root of the repository (created by install.bat from
    scripts\windows\newsegs.env.example), unless already set in the environment.

    Run it through run.bat, which bypasses the PowerShell execution policy for this script:

        scripts\windows\run.bat
#>

. (Join-Path $PSScriptRoot 'common.ps1')
Set-Location $RepoRoot

# --- Settings ------------------------------------------------------------------------------
Import-DotEnv (Join-Path $RepoRoot '.env')

$dataDir = Join-Path $env:LOCALAPPDATA 'NewSEGS'

Set-DefaultEnv 'NEWSEGS_CONDA_ENV' $DefaultCondaEnv
Set-DefaultEnv 'NEWSEGS_ENV' 'production'
Set-DefaultEnv 'NEWSEGS_HOST' '127.0.0.1'
Set-DefaultEnv 'NEWSEGS_PORT' '8050'
Set-DefaultEnv 'NEWSEGS_THREADS' '8'
Set-DefaultEnv 'NEWSEGS_OPEN_BROWSER' '1'
Set-DefaultEnv 'NEWSEGS_MAINTENANCE' '1'

# Storage. These are the app's own defaults outside production (config/default_paths.py); in
# production the app has no defaults, so they are set here.
Set-DefaultEnv 'DYNACONF_DB_PATH' (Join-Path $dataDir 'db\newsegs_db.db')
Set-DefaultEnv 'DYNACONF_RESULTS_STORE' (Join-Path $dataDir 'results_store')
Set-DefaultEnv 'DYNACONF_DB_BACKUP_PATH' (Join-Path $dataDir 'db_backups')
Set-DefaultEnv 'DYNACONF_ENV_CACHE_PATH' (Join-Path $dataDir 'env_cache')
# Production's default heartbeat file is /tmp/..., the path the Docker health check watches
Set-DefaultEnv 'DYNACONF_HEARTBEAT_FILE' (Join-Path $env:TEMP 'newsegs_dispatcher_heartbeat.txt')

# The dispatcher binds to, and the app connects to, this computer only. (In Docker the app
# connects to the zmq-dispatcher service, which does not exist here.)
Set-DefaultEnv 'DYNACONF_DISPATCHSERVERS' '["127.0.0.1", "127.0.0.1"]'
Set-DefaultEnv 'DYNACONF_FRONTENDPORT' '8555'
Set-DefaultEnv 'DYNACONF_BACKENDPORT' '8556'

$env:PYTHONPATH = 'src'
# Show the log of each process as it is written
$env:PYTHONUNBUFFERED = '1'

$hostAddress = $env:NEWSEGS_HOST
$port = [int] $env:NEWSEGS_PORT
$browseHost = if ($hostAddress -eq '0.0.0.0') { 'localhost' } else { $hostAddress }
$appUrl = "http://${browseHost}:$port"

Write-Host 'Starting the NewSEGS app'
Write-Note "Environment:       $env:NEWSEGS_ENV"
Write-Note "Conda environment: $env:NEWSEGS_CONDA_ENV"
Write-Note "Database:          $env:DYNACONF_DB_PATH"
Write-Note "Results store:     $env:DYNACONF_RESULTS_STORE"
Write-Note "Backups:           $env:DYNACONF_DB_BACKUP_PATH"

# --- Conda environment ---------------------------------------------------------------------
Write-Step "Activating the conda environment $env:NEWSEGS_CONDA_ENV"
$condaBat = Get-CondaBat
if (-not (Enable-CondaEnv $condaBat $env:NEWSEGS_CONDA_ENV)) {
    Write-Problem "Could not activate the conda environment $env:NEWSEGS_CONDA_ENV. Run scripts\windows\install.bat first."
    exit 1
}
$python = Join-Path $env:CONDA_PREFIX 'python.exe'
& cmd.exe /d /c "`"$python`" -c `"import waitress`" >nul 2>&1"
if ($LASTEXITCODE -ne 0) {
    Write-Problem 'The waitress web server is not installed. Run scripts\windows\install.bat first.'
    exit 1
}

# --- Ports ---------------------------------------------------------------------------------
function Test-PortFree([string] $Address, [int] $Port) {
    $listener = $null
    try {
        $listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Parse($Address), $Port)
        $listener.Start()
        return $true
    }
    catch { return $false }
    finally { if ($listener) { $listener.Stop() } }
}

$ports = @(
    @{ Address = $hostAddress; Port = $port; Use = 'the web app (NEWSEGS_PORT)' },
    @{ Address = '127.0.0.1'; Port = [int] $env:DYNACONF_FRONTENDPORT; Use = 'the dispatcher (DYNACONF_FRONTENDPORT)' },
    @{ Address = '127.0.0.1'; Port = [int] $env:DYNACONF_BACKENDPORT; Use = 'the dispatcher (DYNACONF_BACKENDPORT)' }
)
foreach ($p in $ports) {
    if (-not (Test-PortFree $p.Address $p.Port)) {
        Write-Problem "Port $($p.Port), for $($p.Use), is in use."
        Write-Note 'The app may already be running (look for another NewSEGS window), or another program uses'
        Write-Note 'the port: choose another in .env.'
        exit 1
    }
}

# --- Processes -----------------------------------------------------------------------------
$processes = [ordered] @{}

function Start-AppProcess([string] $Name, [string[]] $Arguments) {
    # Started in this console, so that its log shows here, and Ctrl+C reaches it
    $process = Start-Process -FilePath $python -ArgumentList $Arguments -NoNewWindow -PassThru
    $processes[$Name] = $process
    Write-Note "$Name started (process $($process.Id))"
}

function Get-ExitedProcess {
    foreach ($name in $processes.Keys) {
        if ($processes[$name].HasExited) { return $name }
    }
    return $null
}

# Every process started by the app's processes (the dispatcher's proxy and workers), by ID, with
# its creation time. Recorded while they run, because a worker whose dispatcher has died has no
# parent left to find it by, and would keep its port.
$descendants = @{}

function Update-Descendants {
    $all = @(Get-CimInstance Win32_Process -Property ProcessId, ParentProcessId, CreationDate -ErrorAction SilentlyContinue)
    $parents = New-Object System.Collections.Generic.HashSet[int]
    foreach ($process in $processes.Values) { [void] $parents.Add($process.Id) }
    foreach ($id in $descendants.Keys) { [void] $parents.Add($id) }
    $added = $true
    while ($added) {
        $added = $false
        foreach ($p in $all) {
            $id = [int] $p.ProcessId
            if ($parents.Contains([int] $p.ParentProcessId) -and -not $parents.Contains($id)) {
                [void] $parents.Add($id)
                $descendants[$id] = $p.CreationDate
                $added = $true
            }
        }
    }
}

function Stop-AppProcesses {
    # Ctrl+C has already reached the processes; give them time to stop cleanly, then end them
    # and the processes they started
    try { Update-Descendants } catch { }
    $deadline = (Get-Date).AddSeconds(15)
    foreach ($process in $processes.Values) {
        while (-not $process.HasExited -and (Get-Date) -lt $deadline) { Start-Sleep -Milliseconds 250 }
        if (-not $process.HasExited) {
            & cmd.exe /d /c "taskkill /T /F /PID $($process.Id) >nul 2>&1"
        }
    }
    foreach ($id in $descendants.Keys) {
        $p = Get-CimInstance Win32_Process -Filter "ProcessId = $id" -ErrorAction SilentlyContinue
        # The same process, not a later one given the same ID
        if ($p -and $p.CreationDate -eq $descendants[$id]) {
            Stop-Process -Id $id -Force -ErrorAction SilentlyContinue
        }
    }
}

function Start-NewsegsApp {
    # Start the processes, and wait while they run. Returns the exit code of this script.
    Write-Step 'Starting the dispatcher and its workers'
    $heartbeat = $env:DYNACONF_HEARTBEAT_FILE
    $started = Get-Date
    Start-AppProcess 'Dispatcher' @('src/newsegsmodelapp/backend/dispatcher.py')

    # The dispatcher creates or updates the database, then touches the heartbeat file once it
    # supervises its workers. Start the app after that, as docker-compose.yml does.
    $ready = $false
    $deadline = $started.AddMinutes(3)
    while ((Get-Date) -lt $deadline) {
        if ((Test-Path $heartbeat) -and (Get-Item $heartbeat).LastWriteTime -ge $started) { $ready = $true; break }
        if ($processes['Dispatcher'].HasExited) { break }
        Start-Sleep -Milliseconds 500
    }
    if (-not $ready) {
        Write-Problem 'The dispatcher did not start; see its log above.'
        return 1
    }

    if ($env:NEWSEGS_MAINTENANCE -ne '0') {
        Write-Step 'Starting the maintenance scheduler (daily database backups)'
        Start-AppProcess 'Maintenance' @('src/newsegsmodelapp/backend/maintenance.py')
    }

    Write-Step "Starting the web app on ${hostAddress}:$port (this takes a minute)"
    Start-AppProcess 'Web app' @(
        '-m', 'waitress', "--listen=${hostAddress}:$port", "--threads=$env:NEWSEGS_THREADS",
        '--channel-timeout=300', 'app:server'
    )

    # Wait for the app to answer its health check
    $deadline = (Get-Date).AddMinutes(5)
    $ready = $false
    while ((Get-Date) -lt $deadline -and -not (Get-ExitedProcess)) {
        try {
            $response = Invoke-WebRequest -Uri "$appUrl/health" -UseBasicParsing -TimeoutSec 5
            if ($response.StatusCode -eq 200) { $ready = $true; break }
        }
        catch { }
        Update-Descendants
        Start-Sleep -Seconds 1
    }

    $exited = Get-ExitedProcess
    if ($exited) {
        Write-Problem "The $exited process stopped; see its log above."
        return 1
    }
    if (-not $ready) {
        Write-Problem "The web app did not answer at $appUrl/health; see its log above."
        return 1
    }

    Write-Host ''
    Write-Host "The NewSEGS app is running at $appUrl" -ForegroundColor Green
    if ($hostAddress -eq '0.0.0.0') {
        Write-Host "Other computers on the network can open http://$($env:COMPUTERNAME):$port"
    }
    Write-Host 'Keep this window open while you use the app. Press Ctrl+C to stop it.'
    Write-Host ''
    if ($env:NEWSEGS_OPEN_BROWSER -ne '0') { Start-Process $appUrl }

    # Run until a process stops, or until Ctrl+C. The dispatcher restarts workers that die, so
    # keep the record of the processes started up to date.
    $tick = 0
    while (-not ($exited = Get-ExitedProcess)) {
        if ($tick % 5 -eq 0) { Update-Descendants }
        $tick++
        Start-Sleep -Seconds 1
    }
    Write-Problem "The $exited process stopped; stopping the app. See its log above."
    return 1
}

$exitCode = 1
try {
    $exitCode = Start-NewsegsApp
}
finally {
    Write-Host ''
    Write-Host 'Stopping the NewSEGS app...'
    Stop-AppProcesses
    Write-Host 'Stopped.'
}
exit $exitCode

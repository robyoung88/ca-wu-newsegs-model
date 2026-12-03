<#
.SYNOPSIS
    Install the NewSEGS app on Windows, with conda and without Docker.

.DESCRIPTION
    Creates the conda environment from conda-environment.yml, without gunicorn (unless it exists), installs the pip
    packages and the waitress web server into it, builds the documentation that the app serves,
    and creates the settings file .env from scripts\windows\newsegs.env.example (unless .env
    exists).

    Run it through install.bat, which bypasses the PowerShell execution policy for this script:

        scripts\windows\install.bat
        scripts\windows\install.bat -Recreate

.PARAMETER EnvName
    The name of the conda environment. Defaults to NEWSEGS_CONDA_ENV (in .env or the
    environment), or else ca-wu-newsegs-mod.

.PARAMETER Recreate
    Remove the conda environment and create it again, for example after an update that changes
    conda-environment.yml.
#>
param(
    [string] $EnvName,
    [switch] $Recreate
)

. (Join-Path $PSScriptRoot 'common.ps1')
Set-Location $RepoRoot

Import-DotEnv (Join-Path $RepoRoot '.env')
if (-not $EnvName) { $EnvName = $env:NEWSEGS_CONDA_ENV }
if (-not $EnvName) { $EnvName = $DefaultCondaEnv }

Write-Host 'Installing the NewSEGS app'
Write-Note "Repository:        $RepoRoot"
Write-Note "Conda environment: $EnvName"

# --- Conda ---------------------------------------------------------------------------------
Write-Step 'Finding conda'
$condaBat = Get-CondaBat
Write-Note $condaBat

# --- Conda environment ---------------------------------------------------------------------
$exists = Test-CondaEnv $condaBat $EnvName
if ($exists -and $Recreate) {
    Write-Step "Removing the conda environment $EnvName"
    if ((Invoke-CondaCommand $condaBat "env remove --yes --name `"$EnvName`"") -ne 0) {
        Write-Problem "Could not remove the conda environment $EnvName. Close any program using it, and try again."
        exit 1
    }
    $exists = $false
}

if ($exists) {
    Write-Step "The conda environment $EnvName exists; keeping it"
    Write-Note 'To create it again from conda-environment.yml, run: scripts\windows\install.bat -Recreate'
}
else {
    # The environment of the Docker image, conda-environment.yml, without gunicorn: it does not run
    # on Windows (and has no Windows package), so waitress serves the app instead.
    Write-Step "Creating the conda environment $EnvName from conda-environment.yml (this takes several minutes)"
    $spec = Join-Path $env:TEMP 'newsegs-conda-environment.yml'
    Get-Content (Join-Path $RepoRoot 'conda-environment.yml') |
        Where-Object { $_ -notmatch '^\s*-\s*gunicorn\b' } |
        Set-Content -Path $spec -Encoding ASCII
    $code = Invoke-CondaCommand $condaBat "env create --yes --name `"$EnvName`" --file `"$spec`""
    Remove-Item $spec -ErrorAction SilentlyContinue
    if ($code -ne 0) {
        Write-Problem 'Could not create the conda environment.'
        Write-Note 'Check your network connection (and proxy settings, if any), and update conda with'
        Write-Note '"conda update -n base conda", then try again.'
        exit 1
    }
}

if (-not (Enable-CondaEnv $condaBat $EnvName)) {
    Write-Problem "Could not activate the conda environment $EnvName."
    exit 1
}

# --- Pip packages --------------------------------------------------------------------------
Write-Step 'Installing the pip packages, the documentation tools and the waitress web server'
& python -m pip install --disable-pip-version-check `
    -r requirements-pip.txt -r requirements-docs.txt -r requirements-windows.txt
if ($LASTEXITCODE -ne 0) {
    Write-Problem 'Could not install the pip packages.'
    exit 1
}

# --- Documentation -------------------------------------------------------------------------
Write-Step 'Building the documentation served by the app at /documentation/'
& python -m mkdocs build --quiet --site-dir site
if ($LASTEXITCODE -ne 0) {
    # The app runs without it; its documentation link shows a message instead
    Write-Host 'WARNING: Could not build the documentation. The app will run, but not show its documentation.' -ForegroundColor Yellow
}

# --- Settings ------------------------------------------------------------------------------
$envFile = Join-Path $RepoRoot '.env'
if (Test-Path $envFile) {
    Write-Step 'Keeping the existing settings file .env'
}
else {
    Write-Step 'Creating the settings file .env'
    Copy-Item (Join-Path $PSScriptRoot 'newsegs.env.example') $envFile
    if ($EnvName -ne $DefaultCondaEnv) {
        Add-Content -Path $envFile -Value "`r`nNEWSEGS_CONDA_ENV=$EnvName"
    }
}
Write-Note $envFile

Write-Host ''
Write-Host 'The NewSEGS app is installed.' -ForegroundColor Green
Write-Host 'Start it with scripts\windows\run.bat; it opens in your browser at http://localhost:8050'
exit 0

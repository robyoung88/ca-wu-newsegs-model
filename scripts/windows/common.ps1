# Helpers shared by install.ps1 and run.ps1. Dot-source this file; it does nothing on its own.
#
# Written for Windows PowerShell 5.1 (the version included with Windows), so it avoids the
# operators that only PowerShell 7 has. Keep this file ASCII: PowerShell 5.1 reads a script
# without a byte order mark in the system code page.

$ErrorActionPreference = 'Stop'

# The root of the repository: scripts\windows\..\..
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path

$DefaultCondaEnv = 'ca-wu-newsegs-mod'

function Write-Step([string] $Message) {
    Write-Host ''
    Write-Host "==> $Message" -ForegroundColor Cyan
}

function Write-Note([string] $Message) {
    Write-Host "    $Message"
}

function Write-Problem([string] $Message) {
    Write-Host "ERROR: $Message" -ForegroundColor Red
}

function Import-DotEnv([string] $Path) {
    <#
    Set the variables in a .env file in this process, unless they are already set.

    Follows the parts of the python-dotenv format that the app's own reading of .env (through
    dynaconf) also follows: KEY=VALUE lines, # comments, an optional "export " prefix, and
    values in matching single or double quotes.
    #>
    if (-not (Test-Path $Path)) { return }
    foreach ($line in Get-Content -Path $Path) {
        $text = $line.Trim()
        if ($text -eq '' -or $text.StartsWith('#')) { continue }
        if ($text.StartsWith('export ')) { $text = $text.Substring(7).Trim() }
        $eq = $text.IndexOf('=')
        if ($eq -lt 1) { continue }
        $name = $text.Substring(0, $eq).Trim()
        $value = $text.Substring($eq + 1).Trim()
        if ($value.Length -ge 2 -and (
                ($value.StartsWith('"') -and $value.EndsWith('"')) -or
                ($value.StartsWith("'") -and $value.EndsWith("'")))) {
            $value = $value.Substring(1, $value.Length - 2)
        }
        elseif ($value -match '^(.*?)\s+#') {
            # An unquoted value ends at a comment
            $value = $Matches[1]
        }
        if ($value -eq '') { continue }
        if (-not (Test-Path "Env:$name")) {
            Set-Item -Path "Env:$name" -Value $value
        }
    }
}

function Set-DefaultEnv([string] $Name, [string] $Value) {
    # Set an environment variable of this process, unless it is already set
    $current = [Environment]::GetEnvironmentVariable($Name, 'Process')
    if ([string]::IsNullOrEmpty($current)) {
        Set-Item -Path "Env:$Name" -Value $Value
    }
}

function Find-CondaRoot {
    <#
    Find the conda installation: the directory holding condabin\conda.bat.

    Looks at NEWSEGS_CONDA_ROOT, then the conda of the current shell (CONDA_EXE, or conda on
    the PATH), then the usual install locations of Anaconda, Miniconda and Miniforge.
    #>
    $candidates = New-Object System.Collections.Generic.List[string]

    if ($env:NEWSEGS_CONDA_ROOT) { $candidates.Add($env:NEWSEGS_CONDA_ROOT) }
    if ($env:CONDA_EXE) { $candidates.Add((Split-Path (Split-Path $env:CONDA_EXE))) }
    foreach ($command in @(Get-Command conda -All -ErrorAction SilentlyContinue)) {
        # conda.exe is in <root>\Scripts, conda.bat in <root>\condabin
        if ($command.Source) { $candidates.Add((Split-Path (Split-Path $command.Source))) }
    }
    $bases = @($env:USERPROFILE, $env:LOCALAPPDATA, $env:ProgramData, 'C:\')
    $names = @('miniconda3', 'anaconda3', 'miniforge3', 'mambaforge', 'Miniconda3', 'Anaconda3')
    foreach ($base in $bases) {
        if (-not $base) { continue }
        foreach ($name in $names) { $candidates.Add((Join-Path $base $name)) }
    }

    foreach ($root in $candidates) {
        if ($root -and (Test-Path (Join-Path $root 'condabin\conda.bat'))) {
            return (Resolve-Path $root).Path
        }
    }
    return $null
}

function Get-CondaBat {
    $root = Find-CondaRoot
    if (-not $root) {
        Write-Problem 'Conda was not found.'
        Write-Note 'Run this script from an Anaconda Prompt, or set NEWSEGS_CONDA_ROOT to the folder where'
        Write-Note 'Anaconda or Miniconda is installed (the folder that contains "condabin").'
        exit 1
    }
    return (Join-Path $root 'condabin\conda.bat')
}

function Invoke-CondaCommand([string] $CondaBat, [string] $Arguments) {
    # Run conda through cmd.exe, as conda.bat is a batch file. Returns conda's exit code.
    # Conda's output goes to the console, not into the return value of this function
    & cmd.exe /d /c "call `"$CondaBat`" $Arguments" | Out-Host
    return $LASTEXITCODE
}

function Test-CondaEnv([string] $CondaBat, [string] $EnvName) {
    # True when a conda environment of this name exists
    $output = (& cmd.exe /d /c "call `"$CondaBat`" env list --json 2>nul") | Out-String
    # Conda plugins may print messages before the JSON, so read from the first brace to the last
    $start = $output.IndexOf('{')
    $end = $output.LastIndexOf('}')
    $envs = @()
    if ($start -ge 0 -and $end -gt $start) {
        try { $envs = ($output.Substring($start, $end - $start + 1) | ConvertFrom-Json).envs } catch { }
    }
    if (-not $envs) {
        # Fall back on the environments folder of this installation
        $condaRoot = Split-Path (Split-Path $CondaBat)
        return (Test-Path (Join-Path $condaRoot "envs\$EnvName\python.exe"))
    }
    foreach ($prefix in $envs) {
        if ((Split-Path $prefix -Leaf) -ieq $EnvName -and (Split-Path (Split-Path $prefix) -Leaf) -ieq 'envs') {
            return $true
        }
    }
    return $false
}

function Enable-CondaEnv([string] $CondaBat, [string] $EnvName) {
    <#
    Activate a conda environment in this PowerShell process.

    Activates it in cmd.exe, as conda's own activation does (including the environment's
    activation scripts), then copies the resulting environment variables into this process,
    so that python and the processes started from here run inside the environment.
    #>
    $marker = '__NEWSEGS_ENVIRONMENT__'
    $output = @(& cmd.exe /d /c "call `"$CondaBat`" activate `"$EnvName`" >nul 2>&1 && echo $marker&& set")
    if ($LASTEXITCODE -ne 0 -or -not ($output | Where-Object { $_.Trim() -eq $marker })) {
        return $false
    }
    $after = $false
    foreach ($line in $output) {
        if ($line.Trim() -eq $marker) { $after = $true; continue }
        if (-not $after) { continue }
        $eq = $line.IndexOf('=')
        if ($eq -lt 1) { continue }
        Set-Item -Path ("Env:" + $line.Substring(0, $eq)) -Value $line.Substring($eq + 1)
    }
    return $true
}

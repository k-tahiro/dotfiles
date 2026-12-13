$ErrorActionPreference = 'Stop'

function Refresh-Path {
    $machinePath = [System.Environment]::GetEnvironmentVariable('Path', 'Machine')
    $userPath = [System.Environment]::GetEnvironmentVariable('Path', 'User')
    $extra = @(
        (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links'),
        (Join-Path $env:LOCALAPPDATA 'mise\shims'),
        (Join-Path $env:USERPROFILE '.local\bin')
    ) | Where-Object { $_ -and (Test-Path $_) }
    $env:PATH = (@($machinePath, $userPath) + $extra | Where-Object { $_ }) -join ';'
}

Refresh-Path

if (Get-Command mise -ErrorAction SilentlyContinue) {
    Write-Host "mise is already installed. Skipping."
    exit 0
}

if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    Write-Error "winget is not available. Please install mise manually."
    exit 1
}

Write-Host "Installing mise via winget..."
winget install --id jdx.mise -e --silent --accept-source-agreements --accept-package-agreements
if ($LASTEXITCODE -ne 0) {
    Write-Error "winget install jdx.mise failed with exit code $LASTEXITCODE."
    exit $LASTEXITCODE
}

Refresh-Path

if (-not (Get-Command mise -ErrorAction SilentlyContinue)) {
    Write-Error "mise installation failed: command not found in PATH."
    exit 1
}

Write-Host "mise $(mise --version) installed."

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

if (-not (Get-Command mise -ErrorAction SilentlyContinue)) {
    Write-Error "Error: mise is not installed. Please install mise first."
    exit 1
}

mise self-update -y
if ($LASTEXITCODE -ne 0) {
    Write-Warning "mise self-update failed (binary locked or managed by an external package manager). Continuing."
}

mise bootstrap packages upgrade -y
if ($LASTEXITCODE -ne 0) {
    Write-Warning "mise bootstrap packages upgrade failed. Skipping."
}

mise upgrade -y
if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}

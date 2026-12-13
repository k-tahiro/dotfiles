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

if (-not (Get-Command apm -ErrorAction SilentlyContinue)) {
    Write-Error "Error: apm is not installed. Please install mise first."
    exit 1
}

apm install --update --global
if ($LASTEXITCODE -ne 0) {
    exit $LASTEXITCODE
}

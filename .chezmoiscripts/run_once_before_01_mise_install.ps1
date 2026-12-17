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

Write-Host "Installing mise via official installer..."
try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
} catch {
    Write-Warning "Failed to enable TLS 1.2: $_"
}

$prevHelp = $env:MISE_INSTALL_HELP
try {
    $env:MISE_INSTALL_HELP = '0'
    $installer = Invoke-RestMethod -Uri 'https://mise.run/powershell'
    Invoke-Expression $installer
} finally {
    if ($null -eq $prevHelp) {
        Remove-Item Env:MISE_INSTALL_HELP -ErrorAction SilentlyContinue
    } else {
        $env:MISE_INSTALL_HELP = $prevHelp
    }
}

Refresh-Path

if (-not (Get-Command mise -ErrorAction SilentlyContinue)) {
    Write-Error "mise installation failed: command not found in PATH."
    exit 1
}

Write-Host "mise $(mise --version) installed."

# PowerShell 7 profile (loaded from Documents\PowerShell\Microsoft.PowerShell_profile.ps1)

if (Get-Command mise -ErrorAction SilentlyContinue) {
    (& mise activate pwsh) | Out-String | Invoke-Expression
}

# Local overrides (not managed by chezmoi)
$localProfile = Join-Path $HOME '.config\powershell\profile.local.ps1'
if (Test-Path $localProfile) {
    . $localProfile
}

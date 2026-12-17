$ErrorActionPreference = 'Stop'

# Ensure %LOCALAPPDATA%\mise\shims is persisted at the front of the User PATH
# (ASCII-only for Windows PowerShell 5.1 without BOM).

$targetEntry = '%LOCALAPPDATA%\mise\shims'
$targetExpanded = [System.Environment]::ExpandEnvironmentVariables($targetEntry).TrimEnd('\')

$envKey = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
if ($null -eq $envKey) {
    Write-Error 'Failed to open HKCU:\Environment registry key.'
    exit 1
}

$updated = $false
try {
    $rawPath = [string]$envKey.GetValue(
        'Path',
        '',
        [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames
    )

    $entries = @($rawPath -split ';' | Where-Object { $_ -ne '' })
    $alreadyPresent = $false
    foreach ($entry in $entries) {
        $expanded = [System.Environment]::ExpandEnvironmentVariables($entry).TrimEnd('\')
        if ($expanded -ieq $targetExpanded) {
            $alreadyPresent = $true
            break
        }
    }

    if (-not $alreadyPresent) {
        $newPath = (@($targetEntry) + $entries) -join ';'
        $envKey.SetValue('Path', $newPath, [Microsoft.Win32.RegistryValueKind]::ExpandString)
        $updated = $true
    }
} finally {
    $envKey.Dispose()
}

if (-not $updated) {
    exit 0
}

try {
    if (-not ('Win32.NativeMethods' -as [type])) {
        Add-Type -Namespace Win32 -Name NativeMethods -MemberDefinition @'
[DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)]
public static extern IntPtr SendMessageTimeout(
    IntPtr hWnd,
    uint Msg,
    UIntPtr wParam,
    string lParam,
    uint fuFlags,
    uint uTimeout,
    out UIntPtr lpdwResult
);
'@
    }
    $HWND_BROADCAST = [IntPtr]0xffff
    $WM_SETTINGCHANGE = [uint32]0x001A
    $SMTO_ABORTIFHUNG = [uint32]0x0002
    $result = [UIntPtr]::Zero
    [void][Win32.NativeMethods]::SendMessageTimeout(
        $HWND_BROADCAST,
        $WM_SETTINGCHANGE,
        [UIntPtr]::Zero,
        'Environment',
        $SMTO_ABORTIFHUNG,
        5000,
        [ref]$result
    )
} catch {
    Write-Warning "Failed to broadcast WM_SETTINGCHANGE: $_"
}

Write-Host "Added $targetEntry to User PATH. Restart shells or apps to apply."

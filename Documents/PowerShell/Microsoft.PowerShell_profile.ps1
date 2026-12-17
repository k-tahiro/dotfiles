# ==============================================================================
# PowerShell 7 Profile
# ==============================================================================

# 1. Encoding & PATH Bootstrap
# ------------------------------------------------------------------------------
try {
    [Console]::InputEncoding = [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
} catch {}
$OutputEncoding = [System.Text.UTF8Encoding]::new($false)

if ($env:LOCALAPPDATA) {
    $miseShims = Join-Path $env:LOCALAPPDATA 'mise\shims'
    if (Test-Path -LiteralPath $miseShims) {
        $pathEntries = @($env:PATH -split ';' | Where-Object { $_ -ne '' })
        $normalizedTarget = $miseShims.TrimEnd('\')
        $hasShims = $false
        foreach ($entry in $pathEntries) {
            if ($entry.TrimEnd('\') -ieq $normalizedTarget) {
                $hasShims = $true
                break
            }
        }
        if (-not $hasShims) {
            $env:PATH = (@($miseShims) + $pathEntries) -join ';'
        }
    }
}

# 2. Environment Variables
# ------------------------------------------------------------------------------
if (-not $env:XDG_CONFIG_HOME) { $env:XDG_CONFIG_HOME = Join-Path $HOME '.config' }
if (-not $env:XDG_CACHE_HOME)  { $env:XDG_CACHE_HOME  = Join-Path $HOME '.cache' }
if (-not $env:XDG_DATA_HOME)   { $env:XDG_DATA_HOME   = Join-Path $HOME '.local\share' }
if (-not $env:XDG_STATE_HOME)  { $env:XDG_STATE_HOME  = Join-Path $HOME '.local\state' }

$env:EDITOR = 'nvim'
$env:VISUAL = 'nvim'

$env:FZF_DEFAULT_COMMAND = 'fd --type f --hidden --exclude .git'
$env:FZF_CTRL_T_COMMAND  = $env:FZF_DEFAULT_COMMAND
$env:FZF_ALT_C_COMMAND   = 'fd --type d --hidden --exclude .git'
$env:FZF_DEFAULT_OPTS    = '--height 40% --layout=reverse --border --inline-info --color=hl:#ffb86c,hl+:#ff79c6,pointer:#bd93f9,info:#ffb86c,prompt:#50fa7b'
$env:FZF_CTRL_T_OPTS     = "--preview 'bat --color=always --style=numbers --line-range=:500 {}'"
$env:FZF_ALT_C_OPTS      = "--preview 'eza -T -L 2 --icons {}'"
$env:FZF_CTRL_R_OPTS     = "--preview 'echo {}' --preview-window up:3:hidden:wrap --bind '?:toggle-preview'"

if (-not $env:GITHUB_TOKEN -and (Get-Command gh -ErrorAction SilentlyContinue)) {
    $ghToken = (& gh auth token 2>$null)
    if ($LASTEXITCODE -eq 0) {
        $trimmedToken = ($ghToken | Out-String).Trim()
        if (-not [string]::IsNullOrWhiteSpace($trimmedToken)) {
            $env:GITHUB_TOKEN = $trimmedToken
            $env:GITHUB_PAT = $trimmedToken
            $env:GITHUB_PERSONAL_ACCESS_TOKEN = $trimmedToken
        }
    }
}

# 3. PSReadLine & fzf Keybindings
# ------------------------------------------------------------------------------
if ($Host.Name -eq 'ConsoleHost' -and (Get-Module -ListAvailable PSReadLine)) {
    Set-PSReadLineOption -HistoryNoDuplicates:$true -MaximumHistoryCount 10000
    try {
        Set-PSReadLineOption -PredictionSource History -PredictionViewStyle InlineView
    } catch {}

    if (Get-Command fzf -ErrorAction SilentlyContinue) {
        Set-PSReadLineKeyHandler -Key 'Ctrl+t' -BriefDescription 'FzfSelectFile' -ScriptBlock {
            $files = if (Get-Command fd -ErrorAction SilentlyContinue) {
                & fd --type f --hidden --exclude .git |
                    & fzf --multi --preview 'bat --color=always --style=numbers --line-range=:500 {}'
            } else {
                Get-ChildItem -File -Recurse -Name -ErrorAction SilentlyContinue |
                    & fzf --multi --preview 'bat --color=always --style=numbers --line-range=:500 {}'
            }

            $quoted = foreach ($item in @($files)) {
                $text = ([string]$item).Trim()
                if (-not [string]::IsNullOrWhiteSpace($text)) {
                    if ($text -match "[\s'""`$&|;()<>[\]{}*?#~]") {
                        "'" + $text.Replace("'", "''") + "'"
                    } else {
                        $text
                    }
                }
            }

            if ($quoted) {
                [Microsoft.PowerShell.PSConsoleReadLine]::Insert(($quoted -join ' '))
            }
            [Microsoft.PowerShell.PSConsoleReadLine]::InvokePrompt()
        }

        Set-PSReadLineKeyHandler -Key 'Alt+c' -BriefDescription 'FzfChangeDirectory' -ScriptBlock {
            $dir = if (Get-Command fd -ErrorAction SilentlyContinue) {
                & fd --type d --hidden --exclude .git |
                    & fzf --preview 'eza -T -L 2 --icons {}'
            } else {
                Get-ChildItem -Directory -Recurse -Name -ErrorAction SilentlyContinue |
                    & fzf --preview 'eza -T -L 2 --icons {}'
            }

            $selected = ($dir | Out-String).Trim()
            if (-not [string]::IsNullOrWhiteSpace($selected)) {
                $escaped = $selected.Replace("'", "''")
                [Microsoft.PowerShell.PSConsoleReadLine]::RevertLine()
                [Microsoft.PowerShell.PSConsoleReadLine]::Insert("cd '$escaped'")
                [Microsoft.PowerShell.PSConsoleReadLine]::AcceptLine()
            } else {
                [Microsoft.PowerShell.PSConsoleReadLine]::InvokePrompt()
            }
        }

        Set-PSReadLineKeyHandler -Key 'Ctrl+r' -BriefDescription 'FzfHistorySearch' -ScriptBlock {
            $historyPath = (Get-PSReadLineOption).HistorySavePath
            $uniqueHistory = New-Object System.Collections.Generic.List[string]
            if ($historyPath -and (Test-Path -LiteralPath $historyPath)) {
                $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::Ordinal)
                $lines = [System.IO.File]::ReadAllLines($historyPath)
                for ($i = $lines.Count - 1; $i -ge 0; $i--) {
                    $entry = $lines[$i]
                    if (-not [string]::IsNullOrWhiteSpace($entry) -and $seen.Add($entry)) {
                        $uniqueHistory.Add($entry)
                    }
                }
            }

            $line = $null
            $cursor = $null
            [Microsoft.PowerShell.PSConsoleReadLine]::GetBufferState([ref]$line, [ref]$cursor)

            $selected = $uniqueHistory |
                & fzf --no-sort --exact --query="$line" --preview 'echo {}' --preview-window 'up:3:hidden:wrap' --bind '?:toggle-preview'
            if ($null -ne $selected) {
                $chosen = ($selected | Out-String).TrimEnd("`r", "`n")
                if (-not [string]::IsNullOrWhiteSpace($chosen)) {
                    [Microsoft.PowerShell.PSConsoleReadLine]::Replace(0, $line.Length, $chosen)
                }
            }
            [Microsoft.PowerShell.PSConsoleReadLine]::InvokePrompt()
        }

        if (Get-Command ghq -ErrorAction SilentlyContinue) {
            Set-PSReadLineKeyHandler -Key 'Alt+g' -BriefDescription 'GhqFzf' -ScriptBlock {
                $ghqRoot = (& ghq root 2>$null | Out-String).Trim()
                if (-not [string]::IsNullOrWhiteSpace($ghqRoot) -and (Test-Path -LiteralPath $ghqRoot)) {
                    $repo = $null
                    Push-Location -LiteralPath $ghqRoot
                    try {
                        $repo = & ghq list | & fzf --preview 'eza -la --icons {}'
                    } finally {
                        Pop-Location
                    }
                    $selected = ($repo | Out-String).Trim()
                    if (-not [string]::IsNullOrWhiteSpace($selected)) {
                        $target = Join-Path $ghqRoot $selected
                        $escaped = $target.Replace("'", "''")
                        [Microsoft.PowerShell.PSConsoleReadLine]::RevertLine()
                        [Microsoft.PowerShell.PSConsoleReadLine]::Insert("cd '$escaped'")
                        [Microsoft.PowerShell.PSConsoleReadLine]::AcceptLine()
                        return
                    }
                }
                [Microsoft.PowerShell.PSConsoleReadLine]::InvokePrompt()
            }
        }
    }
}

# 4. Tools Initialization
# ------------------------------------------------------------------------------
if (Get-Command zoxide -ErrorAction SilentlyContinue) {
    (& zoxide init powershell --cmd cd) | Out-String | Invoke-Expression
}

# 5. Aliases & Wrapper Functions
# ------------------------------------------------------------------------------
if (Get-Command eza -ErrorAction SilentlyContinue) {
    Remove-Alias -Name ls -Force -ErrorAction SilentlyContinue
    function ls   { & eza --icons --group-directories-first @args }
    function ll   { & eza -l --icons --group-directories-first --time-style=long-iso @args }
    function la   { & eza -la --icons --group-directories-first --time-style=long-iso @args }
    function tree { & eza -T --icons @args }
}

if (Get-Command bat -ErrorAction SilentlyContinue) {
    Remove-Alias -Name cat -Force -ErrorAction SilentlyContinue
    function cat { & bat --theme=TwoDark @args }
}

if (Get-Command rg -ErrorAction SilentlyContinue) {
    function grep { & rg @args }
    function rgi  { & rg -i @args }
    function rgh  { & rg --hidden @args }
}

if (Get-Command nvim -ErrorAction SilentlyContinue) {
    Set-Alias -Name vi -Value nvim
    Set-Alias -Name vim -Value nvim
}

if (Get-Command lazygit -ErrorAction SilentlyContinue) {
    Set-Alias -Name lg -Value lazygit
}

if (Get-Command chezmoi -ErrorAction SilentlyContinue) {
    Set-Alias -Name cm -Value chezmoi
    function cma { & chezmoi apply @args }
}

if (Get-Command mise -ErrorAction SilentlyContinue) {
    function mr { & mise run @args }
    function mx { & mise exec -- @args }
}

function ..      { cd .. }
function ...     { cd ../.. }
function relogin { . $PROFILE }
Set-Alias -Name pbcopy -Value Set-Clipboard

if (Get-Command git -ErrorAction SilentlyContinue) {
    Set-Alias -Name g -Value git
    function gst { & git status @args }
    function gd  { & git diff @args }
    function gco { & git checkout @args }
    Remove-Alias -Name gcm -Force -ErrorAction SilentlyContinue
    function gcm { & git commit -m @args }
    function gpb { & git prune-branches @args }
}

# 6. Custom Functions
# ------------------------------------------------------------------------------
function fgrep {
    if (-not (Get-Command rg -ErrorAction SilentlyContinue) -or -not (Get-Command fzf -ErrorAction SilentlyContinue)) {
        Write-Warning 'fgrep requires rg and fzf.'
        return
    }

    $rgOutput = if ($args.Count -eq 0) {
        & rg --line-number --no-heading --color=always --smart-case ''
    } else {
        & rg --line-number --no-heading --color=always --smart-case @args
    }

    $fileLine = $rgOutput | & fzf --ansi `
        --color 'hl:-1:underline,hl+:-1:underline:reverse' `
        --delimiter ':' `
        --preview 'bat --color=always --style=numbers {1} --highlight-line {2}' `
        --preview-window 'up,60%,border-bottom,+{2}+3/3,~3'

    $selected = ($fileLine | Out-String).Trim()
    if ($selected -match '^(.*?):(\d+):') {
        & nvim $Matches[1] "+$($Matches[2])"
    }
}

function gcb {
    if (-not (Get-Command git -ErrorAction SilentlyContinue) -or -not (Get-Command fzf -ErrorAction SilentlyContinue)) {
        Write-Warning 'gcb requires git and fzf.'
        return
    }

    $branch = & git branch -a --format='%(refname:short)' |
        & fzf --height 30% --prompt='Branch> ' --preview 'git log -n 10 --color=always {}'
    $selected = ($branch | Out-String).Trim()
    if (-not [string]::IsNullOrWhiteSpace($selected)) {
        & git checkout $selected
    }
}

function y {
    if (-not (Get-Command yazi -ErrorAction SilentlyContinue)) {
        Write-Warning 'yazi is not installed.'
        return
    }

    $tmp = (New-TemporaryFile).FullName
    try {
        & yazi @args --cwd-file="$tmp"
        if (Test-Path -LiteralPath $tmp) {
            $cwd = Get-Content -LiteralPath $tmp -Raw -ErrorAction SilentlyContinue
            if (-not [string]::IsNullOrWhiteSpace($cwd)) {
                $fullTarget = [System.IO.Path]::GetFullPath($cwd.Trim())
                if ($fullTarget -ne $PWD.ProviderPath) {
                    Set-Location -LiteralPath $fullTarget
                }
            }
        }
    } finally {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
    }
}

# 7. Local Overrides (not managed by chezmoi)
# ------------------------------------------------------------------------------
$localProfile = Join-Path $PSScriptRoot 'profile.local.ps1'
if (Test-Path -LiteralPath $localProfile) {
    . $localProfile
}

# 8. Prompt & Shell Hooks (Order: starship -> mise -> direnv)
# ------------------------------------------------------------------------------
if (Get-Command starship -ErrorAction SilentlyContinue) {
    (& starship init powershell) | Out-String | Invoke-Expression
}

if (Get-Command mise -ErrorAction SilentlyContinue) {
    (& mise activate pwsh) | Out-String | Invoke-Expression
}

if (Get-Command direnv -ErrorAction SilentlyContinue) {
    $direnvBash = $null
    if ($env:DIRENV_BASH -and (Test-Path -LiteralPath $env:DIRENV_BASH)) {
        $direnvBash = $env:DIRENV_BASH
    } else {
        $bashCandidates = New-Object System.Collections.Generic.List[string]
        $gitCmd = Get-Command git -ErrorAction SilentlyContinue
        if ($gitCmd -and $gitCmd.Source) {
            $gitParent = Split-Path -Parent (Split-Path -Parent $gitCmd.Source)
            $bashCandidates.Add((Join-Path $gitParent 'bin\bash.exe'))
            $bashCandidates.Add((Join-Path $gitParent 'usr\bin\bash.exe'))
        }
        $bashCandidates.Add('C:\Program Files\Git\bin\bash.exe')
        $bashCandidates.Add('C:\Program Files\Git\usr\bin\bash.exe')
        if ($env:LOCALAPPDATA) {
            $bashCandidates.Add((Join-Path $env:LOCALAPPDATA 'Programs\Git\bin\bash.exe'))
            $bashCandidates.Add((Join-Path $env:LOCALAPPDATA 'Programs\Git\usr\bin\bash.exe'))
        }
        foreach ($candidate in $bashCandidates) {
            if ($candidate -and (Test-Path -LiteralPath $candidate)) {
                $direnvBash = $candidate
                break
            }
        }
        if (-not $direnvBash) {
            $system32Bash = Join-Path $env:SystemRoot 'System32\bash.exe'
            $bashCmd = Get-Command bash -All -ErrorAction SilentlyContinue |
                Where-Object { $_.Source -and ($_.Source -ine $system32Bash) } |
                Select-Object -First 1
            if ($bashCmd) {
                $direnvBash = $bashCmd.Source
            }
        }
    }

    if ($direnvBash) {
        $env:DIRENV_BASH = $direnvBash
        (& direnv hook pwsh) | Out-String | Invoke-Expression
    }
}

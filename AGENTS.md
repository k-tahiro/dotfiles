## このリポジトリについて

[chezmoi](https://www.chezmoi.io/) を使ったdotfiles管理リポジトリ。Windows / macOS / Linux (WSL含む) のマルチOS環境に対応し、Work/Private・GUI有無で設定を切り替える。

## 開発ワークフロー（AI エージェント必須）

AI エージェントによるファイル変更・コミット・プッシュは、**必ず専用 Git worktree から PR 作成まで行うこと**。メイン作業ツリー（`~/.local/share/chezmoi`）での直接編集や `main` への直接プッシュは禁止する。

### 必須手順

1. **最新 `origin/main` から専用 worktree と作業ブランチを作成**
   ```bash
   git fetch origin
   git worktree add .worktrees/<task-name> -b <type>/<task-name> origin/main
   ```
   - `<type>` は `feat` / `fix` / `chore` / `docs` 等。Claude Code の worktree 機能を使う場合は `.claude/worktrees/<task-name>` でも可。
2. **worktree 内で編集・検証**
   - すべての編集と検証は worktree 内で完結させ、メイン作業ツリーは触らない。
   - 検証時は `--source` で worktree を指定する（例: `chezmoi --source <worktree-path> diff`、`chezmoi execute-template -f <worktree-path>/<file.tmpl>`）。
3. **worktree からコミット・プッシュ・PR 作成まで完了させる**
   ```bash
   git -C <worktree-path> push -u origin <branch>
   gh pr create --base main --head <branch>
   ```
   - `main` ブランチへの直接プッシュ、およびユーザー確認なしのマージは禁止。
4. **後片付け**
   - PR 作成後（またはマージ後）に不要な worktree を `git worktree remove <worktree-path>` で削除する。

### 機械的ガード

- `.claude/settings.json`（Claude Code）と `.agents/hooks.json`（Antigravity）が共通の `PreToolUse` フック `.agents/hooks/enforce-worktree.mjs` を実行し、メイン作業ツリーでの直接編集・変更系 `git` 操作、および `main` への直接プッシュを自動ブロックする。
- `.chezmoi.toml.tmpl` の `git.autoCommit` / `git.autoPush` はユーザー自身による `chezmoi edit` / `chezmoi add` 向けの設定であり、エージェントの PR ベース開発とは棲み分ける。

## よく使うコマンド

```bash
chezmoi apply          # ホームディレクトリに設定を適用
chezmoi diff           # 適用前の差分を確認
chezmoi status         # 管理ファイルの状態確認
chezmoi add <file>     # ファイルをchezmoi管理下に追加
chezmoi edit <file>    # 管理ファイルを編集（ソースを直接開く）
chezmoi data           # テンプレートで使える変数一覧を表示
chezmoi execute-template < <file.tmpl>  # テンプレートのレンダリング確認
```

## アーキテクチャ

### ファイル命名規則

chezmoi固有のプレフィックス・サフィックスでファイルの役割を定義する：

| ソースファイル | 展開先 |
|---|---|
| `dot_foo` | `~/.foo` |
| `dot_config/bar` | `~/.config/bar` |
| `foo.tmpl` | テンプレートとして処理してから展開 |
| `modify_foo` | 既存ファイルにパッチを適用するスクリプト |
| `private_foo` | パーミッション600で展開 |
| `readonly_foo` | パーミッション444で展開 |
| 先頭が `{{- /* chezmoi:modify-template */ -}}` | 既存JSONファイルへ patch を当てる |

### テンプレート変数

`.chezmoidata/` 配下のデータファイルと、`.chezmoi.toml.tmpl` で計算される変数を使う。

**`.chezmoidata/` 配下**（chezmoi が自動ロード）：

- `claude.json` — Claude Code の permissions / hooks / env 設定

**`.chezmoi.toml.tmpl` で計算**:

| 変数 | 意味 |
|---|---|
| `data.isWsl` | WSL 環境か（`.chezmoi.os == "linux"` かつ kernel に `microsoft` を含む） |
| `data.isWork` | `promptBool "Is this a work machine"`（既定: 非 Windows かつ WSL 以外で true） |
| `data.isHeadless` | `promptBool "Is this a headless machine"`（既定: Windows / macOS 以外で true） |
| `data.brewPrefix` | `/opt/homebrew`（macOS）/ `/home/linuxbrew/.linuxbrew`（その他） |
| `data.brewBin` | `${brewPrefix}/bin/brew` |

> OS 判定はテンプレートローカル変数 `$isWindows` / `$isMac` / `$isWsl` / `$isLinux` として存在するが、これらは `[data]` にはエクスポートされない。テンプレートから OS を見るときは `.chezmoi.os` を直接参照する。

> Homebrew パッケージ定義はかつて `.chezmoidata/homebrew.toml` だったが、`dot_config/mise/config.toml.tmpl` の `[bootstrap.packages]`（`brew:` / `brew-cask:` バックエンド）に統合済み。Single Source of Truth は mise。

`chezmoi data` で現在の変数値を確認できる。

### MCP サーバー設定

MCP サーバーおよびエージェントスキルは APM（mise の `[tools]` で導入）で配布する。管理定義は `private_dot_apm/modify_apm.yml`（→ `~/.apm/apm.yml`）：

| サーバー | 定義 |
|---|---|
| `github` | `io.github.github/github-mcp-server`（HTTP transport, `Authorization: Bearer ${GITHUB_TOKEN}`） |
| `serena` | `oraios/serena` |

`targets` は `lookPath` で `claude` / `codex` / `opencode` の有無を判定し、存在するツールにのみ設定を配布する。リポジトリ内で明示管理するのは共通（`mattpocock/skills`, `nanaism/yomiyasu`, 上記 MCP）と Private（`not .isWork`: `helpfeel/cosense-cli`, `langfuse/skills`, `typesafe-ai/skills`）のみであり、Work 環境（`.isWork`）では既存の `~/.apm/apm.yml` に含まれる `dependencies.apm` / `dependencies.mcp`（アドホックに追加したスキル/MCP）や `scripts` を保持したまま不足している共通エントリのみ補完する（Private 環境では共通＋Private の内容で宣言的に上書きする）。

> かつて `.chezmoidata/mcp.toml` と `modify_*` テンプレートで work/private を出し分けていたが、APM 移行に伴い削除済み。

### Claude Code の日本語ガード hook

[minorun365/claude-code-japanese-guard](https://github.com/minorun365/claude-code-japanese-guard)（Apache-2.0）を `.chezmoiexternal.toml.tmpl` で `~/.claude/hooks/japanese-guard.py` に配布し、`dot_claude/modify_settings.json` で `hooks.Stop` と `hooks.PreToolUse`（matcher `mcp__.*__wrap_up`）に登録する。英語主体の応答をターン終了時に差し戻させる hook。

- 上流は `hooks/*.json` を持たない（`.py` 単体）ため、APM の依存としては解決できない。chezmoi の externals で配布する。
- `url` は commit SHA でピン留めし、`checksum.sha256` と**セットで**更新する。更新手順はファイル内のコメントに記載。
- `claude` 未導入の環境では、配布も hook 登録も行わない（`lookPath` で判定）。
- 登録前に `contains` で重複チェックするので、apply を繰り返しても増えない。手で消せば次の apply で戻る。
- Claude Code 専用。Codex / OpenCode には効かない。

### ツール管理の責務分担

**Single Source of Truth は mise**（`dot_config/mise/config.toml.tmpl`）。リポジトリ内では**共通**と **Private（`not .isWork`）** の CLI ツール・言語ランタイム・システムパッケージのみを明示管理する。

- **Work 環境でのアドホック管理** — `.isWork` が `true` の環境では、`[settings.write_targets]` で `tools` / `packages` の書き込み先を `~/.config/mise/config.local.toml` に向ける。Work 固有のツールやシステムパッケージは `mise use -g` / `mise bootstrap packages use -g` でローカルにアドホック管理し、必要であれば `[settings]`（例: `disable_backends`）も `config.local.toml` で上書きする。
- **`[tools]`** — CLI と言語ランタイム。共通: `apm`, `bat`, `bottom`, `chezmoi`, `claude-code`, `direnv`, `eza`（非 Windows）, `fd`, `fzf`, `gh`, `ghq`, `herdr`, `jq`, `lazygit`, `marp-cli`, `neovim`, `node` (lts), `ripgrep`, `rtk`, `starship`, `uv`, `yazi`, `yq`, `zoxide`（macOS のみ `colima`, `lima`）。Private 限定（`not .isWork`）: `opencode`, `bun`, `pi`, `npm:@deepseek-ai/dsh`, `pnpm`, `npm:zenn-cli`, `npm:@helpfeel/cosense-cli`
- **`[bootstrap.packages]`** — バックエンド指定付きのパッケージ
  - `apt:` — Linux（`apt` がある場合）。例: `build-essential`, `zsh-autosuggestions`, `zsh-syntax-highlighting`
  - `brew:` — macOS の CLI パッケージ。例: `gcc`, `zsh-autosuggestions`, `zsh-syntax-highlighting`
  - `brew-cask:` — macOS の GUI アプリ。例: `claude`, `codexbar`, `firefox`, `ghostty`, `karabiner-elements`, `obsidian`, `raycast`, `rectangle`, `visual-studio-code`, `zed`
  - `winget:` — Windows のパッケージ。例: `Git.MinGit`, `Microsoft.PowerShell`, `eza-community.eza`

> Homebrew 自体は mise の `brew:` / `brew-cask:` バックエンドのランタイム依存としてのみ動作する。Homebrew を直接インストールするスクリプトは存在しない。

mise 本体の導入は `run_once_before_01_mise_install.sh`（公式インストーラ）。config の反映は `run_onchange_after_02_mise_apply.sh.tmpl`、日次アップグレードは `run_after_03_mise_upgrade.sh` で運用する。

### 環境分岐の仕組み

`.chezmoi.toml.tmpl` で初回セットアップ時にプロンプト入力し、`data.isWork` / `data.isHeadless` を確定する。OS 判定は自動（`$isWindows` / `$isMac` / `$isWsl` / `$isLinux`）。これらは `.chezmoiignore.tmpl` と各テンプレートファイルの条件分岐で使われる。

### スクリプト実行条件

`.chezmoiscripts/` 内のスクリプトはファイル名のプレフィックスで実行タイミングが決まる：

| プレフィックス | 実行タイミング | 現在の使用例 |
|---|---|---|
| `run_once_before_` | `chezmoi apply` の前、初回のみ | `01_mise_install` |
| `run_onchange_after_` | `apply` の後、内容変化時のみ | `02_mise_apply` |
| `run_after_` | `apply` の後、毎回 | `03_mise_upgrade` |

> timing（`_once_` / `_onchange_`）と position（`_before_` / `_after_`）の修飾子は組み合わせて使う。

### スクリプトの追加ルール

ファイル名は以下のパターンに従う：

```
run_<timing>[_<position>]_<NN>_<tool>[_<descriptor>]_<action>.sh[.tmpl]
```

| 要素 | 値 |
|---|---|
| `timing` | `once` / `onchange` / (空) |
| `position` | `before` / `after` / (空) |
| `NN` | 2桁数字。タイミングクラスをまたいで**パイプライン全体**の実行順に連番 |
| `tool` | 操作対象（`brew`, `mise`, `zsh`, `herdr` 等） |
| `descriptor` | 任意（`bundle` 等） |
| `action` | **必ず動詞**（`install` / `apply` / `upgrade` / `check` / `set_default` 等） |

**追加時の必須チェック**：

1. **ベース名の一意性** — chezmoi は `run_<timing>[_<position>]_` を除いた残り（`<NN>_<tool>..._<action>`）でスクリプトを識別する。**同じベース名が複数存在すると `inconsistent state` エラーで `chezmoi diff` が失敗する**。特に同じ `tool` を複数タイミングで扱う場合は `action` で必ず区別する（例：`01_mise_install`（バイナリ導入）と `02_mise_apply`（config 適用））。
2. **番号はパイプライン全体**で振る — `run_once_before_*` の最大値より大きい数字を次の `run_onchange_after_*` に振る、という流れ。
3. **アクション動詞の明示** — 末尾に必ず動詞を付ける。`01_brew` のような動詞なしの名前は禁止。
4. **冪等性** — `run_once_*` はリネーム・状態リセット・chezmoi バージョンアップ等で再実行され得る。冒頭に `command -v <tool> &> /dev/null` 等のガードを入れ、既存環境では `exit 0` で no-op にする。
5. **追加前の検証** — 新規 / リネーム後は必ず `chezmoi execute-template < <file.tmpl>` でレンダリング確認し、`chezmoi diff` で `inconsistent state` が出ていないことを確認する。
6. **履歴保持** — リネームは `git mv` で行い、ファイル削除→新規作成にすると履歴が切れる。

### Git自動コミット

`.chezmoi.toml.tmpl` で `git.autoCommit = true` と `git.autoPush = true` が設定されているため、`chezmoi apply` 実行時にソースディレクトリへの変更が自動コミット・プッシュされる。

## 主要ファイル

### リポジトリルート

| ファイル | 用途 |
|---|---|
| `.chezmoi.toml.tmpl` | chezmoi 本体設定・OS 検出・プロンプト・data 変数・auto commit/push |
| `.chezmoiignore.tmpl` | OS / CLI ツール有無で dotfile ソースを除外（always / not-darwin / no-claude / no-codex / no-opencode の5セクション） |
| `.chezmoiexternal.toml.tmpl` | 外部ファイルの取得定義（`~/.claude/hooks/japanese-guard.py` を commit SHA ピン留めで配布） |
| `.chezmoidata/claude.json` | Claude Code の permissions / hooks / env 設定 |
| `private_dot_apm/modify_apm.yml` | `~/.apm/apm.yml` への modify-template（共通・Private 定義を管理し、Work 環境のローカル追記を保持） |
| `dot_zshenv` | XDG ディレクトリ・`ZDOTDIR`・PATH・`.zshenv.local` の読み込み |
| `dot_vimrc.tmpl` | 最小 vimrc（`defaults.vim` + fzf runtimepath） |
| `dot_claude/modify_settings.json` | `~/.claude/settings.json` への modify-template（permissions / 日本語ガード hook を patch。既存の hook は保持し、重複登録しない） |
| `dot_codex/modify_config.toml` | `~/.codex/config.toml` への modify-template（`project_doc_fallback_filenames` に `CLAUDE.md` を追加） |
| `dot_codex/modify_AGENTS.md` | `~/.codex/AGENTS.md` への modify-template（内容は素通し） |

### `dot_config/` 配下

| パス | 用途 |
|---|---|
| `dot_config/mise/config.toml.tmpl` | ツール管理の **Single Source of Truth**（`[tools]` / `[bootstrap.packages]`） |
| `dot_config/zsh/dot_zshrc.tmpl` | Zsh 設定（基本設定・fzf・エイリアス・関数・プラグイン・Starship） |
| `dot_config/zsh/dot_zprofile.tmpl` | Zsh profile（`mise activate` / `direnv` / `EDITOR=nvim` / `GITHUB_PAT` / macOS LM Studio PATH） |
| `dot_config/git/config` | Git 設定（user / credential helper / pull.rebase / `prune-branches` alias） |
| `dot_config/ghostty/config.ghostty` | Ghostty ターミナル設定（font-family ほか） |
| `dot_config/private_karabiner/private_karabiner.json` | Karabiner-Elements キーリマップ（macOS のみ、mode 600） |
| `dot_config/starship.toml` | Starship プロンプト（catppuccin テーマ） |
| `dot_config/yazi/yazi.toml` | Yazi ファイルマネージャ レイアウト |
| `dot_config/herdr/config.toml` | herdr（AI ターミナル）設定（catppuccin テーマ、cwd 追従、sound off） |
| `dot_config/opencode/modify_opencode.json` | `~/.config/opencode.json` への modify-template（`plugin` に `oh-my-opencode-slim` を設定） |
| `dot_config/opencode/modify_oh-my-opencode-slim.json` | `~/.config/oh-my-opencode-slim.json` の multiplexer レイアウト patch |

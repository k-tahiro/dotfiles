#!/usr/bin/env node
/**
 * Shared PreToolUse hook for Claude Code (.claude/settings.json) and
 * Antigravity (.agents/hooks.json).
 *
 * Enforces the AI agent workflow:
 * - Block file edits/writes directly in the main working tree
 * - Block mutating git commands targeting the main working tree
 * - Block direct git push to main/master
 *
 * Linked worktrees (e.g. .worktrees/<name>, .claude/worktrees/<name>, or
 * external worktrees) and read-only/worktree-management commands are allowed.
 */

import { execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const MUTATING_GIT_SUBCOMMANDS = new Set([
  "add",
  "am",
  "apply",
  "checkout",
  "cherry-pick",
  "clean",
  "commit",
  "merge",
  "mv",
  "push",
  "rebase",
  "reset",
  "restore",
  "revert",
  "rm",
  "stash",
  "switch",
]);

const IS_WIN = process.platform === "win32";

function normalizePath(p) {
  const resolved = path.resolve(p).replace(/\\/g, "/").replace(/\/+$/, "");
  return IS_WIN ? resolved.toLowerCase() : resolved;
}

function getCommonGitDir(dir) {
  try {
    const out = execFileSync(
      "git",
      ["-C", dir, "rev-parse", "--path-format=absolute", "--git-common-dir"],
      { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] },
    ).trim();
    return out ? normalizePath(out) : null;
  } catch {
    return null;
  }
}

function getGitDir(dir) {
  try {
    const out = execFileSync(
      "git",
      ["-C", dir, "rev-parse", "--path-format=absolute", "--git-dir"],
      { encoding: "utf8", stdio: ["ignore", "pipe", "ignore"] },
    ).trim();
    return out ? normalizePath(out) : null;
  } catch {
    return null;
  }
}

function getCurrentBranch(dir) {
  try {
    return execFileSync("git", ["-C", dir, "branch", "--show-current"], {
      encoding: "utf8",
      stdio: ["ignore", "pipe", "ignore"],
    }).trim();
  } catch {
    return "";
  }
}

function isInside(target, parent) {
  return target === parent || target.startsWith(`${parent}/`);
}

function isMainWorktreeFile(filePath, cwd, mainRepoRoot) {
  const abs = path.isAbsolute(filePath) ? filePath : path.resolve(cwd, filePath);
  const norm = normalizePath(abs);
  if (!isInside(norm, mainRepoRoot)) {
    return false;
  }
  const allowedPrefixes = [
    `${mainRepoRoot}/.worktrees`,
    `${mainRepoRoot}/.claude/worktrees`,
    `${mainRepoRoot}/.git`,
  ];
  return !allowedPrefixes.some((prefix) => isInside(norm, prefix));
}

function tokenizeSegment(segment) {
  const tokens = [];
  const regex = /"([^"\\]*(?:\\.[^"\\]*)*)"|'([^']*)'|(\S+)/g;
  let match;
  while ((match = regex.exec(segment)) !== null) {
    tokens.push(match[1] ?? match[2] ?? match[3]);
  }
  return tokens;
}

function parseGitInvocation(tokens, cwd) {
  const gitIdx = tokens.findIndex((t) => {
    const base = t.replace(/\\/g, "/").split("/").pop().toLowerCase();
    return base === "git" || base === "git.exe";
  });
  if (gitIdx === -1) return null;

  let targetDir = cwd;
  let subcommand = null;
  const subArgs = [];

  for (let i = gitIdx + 1; i < tokens.length; i++) {
    const tok = tokens[i];
    if (subcommand) {
      subArgs.push(tok);
      continue;
    }
    if (tok === "-C" && i + 1 < tokens.length) {
      const next = tokens[++i];
      targetDir = path.isAbsolute(next) ? next : path.resolve(targetDir, next);
      continue;
    }
    if (tok.startsWith("-C") && tok.length > 2) {
      const next = tok.slice(2);
      targetDir = path.isAbsolute(next) ? next : path.resolve(targetDir, next);
      continue;
    }
    if ((tok === "-c" || tok === "--git-dir" || tok === "--work-tree") && i + 1 < tokens.length) {
      i++;
      continue;
    }
    if (tok.startsWith("-")) {
      continue;
    }
    subcommand = tok;
  }

  return subcommand ? { targetDir, subcommand, subArgs } : null;
}

function isProtectedPush(subArgs, targetDir) {
  const positional = [];
  for (let i = 0; i < subArgs.length; i++) {
    const tok = subArgs[i];
    if (tok === "--repo" || tok === "-o" || tok === "--push-option" || tok === "--receive-pack" || tok === "--exec") {
      i++;
      continue;
    }
    if (tok.startsWith("-")) continue;
    positional.push(tok);
  }

  const refspecs = positional.slice(1);
  for (const ref of refspecs) {
    const dest = ref.includes(":") ? ref.split(":").pop() : ref;
    const cleaned = dest.replace(/^\+/, "").replace(/^refs\/heads\//, "");
    if (cleaned === "main" || cleaned === "master") {
      return true;
    }
  }

  if (refspecs.length === 0) {
    const branch = getCurrentBranch(targetDir);
    if (branch === "main" || branch === "master") {
      return true;
    }
  }

  return false;
}

function checkCommand(command, cwd, mainRepoRoot, commonGitDir) {
  let effectiveCwd = cwd;
  const segments = command.split(/&&|\|\||;|\r?\n/);
  for (const rawSegment of segments) {
    const segment = rawSegment.trim();
    if (!segment) continue;

    const tokens = tokenizeSegment(segment);
    if (tokens.length >= 2) {
      const cmd0 = tokens[0].toLowerCase();
      if ((cmd0 === "cd" || cmd0 === "set-location" || cmd0 === "pushd" || cmd0 === "push-location") && !tokens[1].startsWith("-")) {
        effectiveCwd = path.isAbsolute(tokens[1]) ? tokens[1] : path.resolve(effectiveCwd, tokens[1]);
        continue;
      }
    }

    const git = parseGitInvocation(tokens, effectiveCwd);
    if (!git) continue;

    if (!fs.existsSync(git.targetDir)) continue;
    const targetCommon = getCommonGitDir(git.targetDir);
    if (targetCommon !== commonGitDir) continue;

    if (git.subcommand === "push" && isProtectedPush(git.subArgs, git.targetDir)) {
      return (
        "main ブランチへの直接プッシュは禁止です。" +
        "worktree の作業ブランチをプッシュし、`gh pr create --base main` で PR を作成してください。"
      );
    }

    if (MUTATING_GIT_SUBCOMMANDS.has(git.subcommand)) {
      const targetGitDir = getGitDir(git.targetDir);
      if (targetGitDir === commonGitDir) {
        return (
          `メイン作業ツリー上での \`git ${git.subcommand}\` は禁止です。` +
          "`git fetch origin && git worktree add .worktrees/<task> -b <type>/<task> origin/main` " +
          "で worktree を作成し、worktree 内で作業・コミット・PR 作成を行ってください。"
        );
      }
    }
  }
  return null;
}

function emitResult(isAntigravity, denyReason) {
  if (isAntigravity) {
    const out = denyReason
      ? { decision: "deny", reason: denyReason }
      : { decision: "allow" };
    process.stdout.write(`${JSON.stringify(out)}\n`);
    process.exit(0);
  }

  if (denyReason) {
    const out = {
      hookSpecificOutput: {
        hookEventName: "PreToolUse",
        permissionDecision: "deny",
        permissionDecisionReason: denyReason,
      },
    };
    process.stdout.write(`${JSON.stringify(out)}\n`);
  }
  process.exit(0);
}

function main() {
  let raw = "";
  try {
    raw = fs.readFileSync(0, "utf8");
  } catch {
    process.exit(0);
  }
  if (!raw.trim()) process.exit(0);

  let payload;
  try {
    payload = JSON.parse(raw);
  } catch {
    process.exit(0);
  }

  const isAntigravity = Boolean(payload && typeof payload.toolCall === "object" && payload.toolCall !== null);
  const isClaude = Boolean(payload && typeof payload.tool_name === "string");
  if (!isAntigravity && !isClaude) {
    process.exit(0);
  }

  const scriptDir = path.dirname(fileURLToPath(import.meta.url));
  const commonGitDir = getCommonGitDir(scriptDir);
  if (!commonGitDir || path.basename(commonGitDir) !== ".git") {
    emitResult(isAntigravity, null);
  }
  const mainRepoRoot = normalizePath(path.dirname(commonGitDir));

  const toolName = isAntigravity ? payload.toolCall.name : payload.tool_name;
  const args = (isAntigravity ? payload.toolCall.args : payload.tool_input) || {};
  const cwd = payload.cwd || process.cwd();

  const fileTools = new Set([
    "Edit",
    "Write",
    "MultiEdit",
    "NotebookEdit",
    "edit_file",
    "write_file",
  ]);
  if (fileTools.has(toolName)) {
    const targetFile = args.file_path || args.notebook_path || args.Path || "";
    if (targetFile && isMainWorktreeFile(targetFile, cwd, mainRepoRoot)) {
      emitResult(
        isAntigravity,
        "メイン作業ツリーは直接編集できません。" +
          "`git fetch origin && git worktree add .worktrees/<task> -b <type>/<task> origin/main` " +
          "で worktree を作成し、worktree 内で編集してください。",
      );
    }
    emitResult(isAntigravity, null);
  }

  if (toolName === "Bash" || toolName === "run_command") {
    const command = args.command || args.CommandLine || "";
    if (command) {
      const reason = checkCommand(command, cwd, mainRepoRoot, commonGitDir);
      emitResult(isAntigravity, reason);
    }
  }

  emitResult(isAntigravity, null);
}

main();

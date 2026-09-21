# Project Development Workflow (Zellij + Direnv + Nix Flakes)

This guide documents the devshell workflow powered by **Zellij**, **direnv**, **nix-direnv**, and the **`denv`** wrapper.

---

## How It Works

- **Multiplexer:** `zdev` starts a named Zellij session using `dev.kdl` (or falls back to `~/.config/home-manager/dev.kdl`).
- **Interactive Shells (`term`):** `direnv hook zsh` automatically activates the flake environment on prompt. When `flake.nix` is edited, pressing Enter in the shell reloads `$PATH` and environment variables with zero restart.
- **Command Panes (`nvim`, `agyd`, tools):** Zellij command panes do not spawn an interactive shell, so they are launched with `command="denv"`. `denv` executes the command inside the direnv flake environment if `.envrc` exists, or runs it plain if it doesn't.
- **Garbage Collection Protection:** `nix-direnv` automatically generates GC roots inside `.direnv/`, preventing `nix-collect-garbage` from wiping out active dev dependencies.

---

## 3-Step Recipe: Enabling in an Existing or Old Project

Whenever you want to activate this workflow on an old or new project:

### Step 1: Create `.envrc` and allow it
Inside the project root:
```sh
echo "use flake" > .envrc
direnv allow
```

### Step 2: Clean up `flake.nix` (`shellHook`)
Ensure `shellHook` contains no nested shell executions.
Remove lines like:
```nix
# ❌ REMOVE THESE:
export SHELL=/home/khemi/.nix-profile/bin/zsh
exec /home/khemi/.nix-profile/bin/zsh
```
*(Note: Zellij's `default_shell` already starts Nix's Zsh automatically. Keep project environment variables like `export KUBECONFIG=...` intact).*

### Step 3: Update `dev.kdl`
Change pane commands from running binaries directly to using `denv`:
```kdl
tab name="nvim" focus=true {
    pane command="denv" {
        args "nvim" "."
    }
}

tab name="agyd" {
    pane command="denv" {
        args "agy" "-c" "--dangerously-skip-permissions"
    }
}

// Any custom tool pane (e.g. jupyter lab via uv):
pane name="jptr" command="denv" {
    args "uv" "run" "jupyter" "lab"
}
```

---

## Daily Usage Cheat Sheet

| Action | How-To |
| :--- | :--- |
| **Start / Resume Project** | `cd <project> && zdev` |
| **Update `flake.nix` dependencies** | Edit `flake.nix`. In the `term` pane, hit Enter. Direnv updates the environment live. |
| **Reload Neovim with new tools** | Inside nvim: `:qa` → press `Enter` in the pane to relaunch via `denv`. Zellij stays open. |
| **Force direnv reload manually** | `direnv reload` |
| **Bypass devshell in command pane** | `denv <cmd>` automatically bypasses devshell if `.envrc` is missing. |

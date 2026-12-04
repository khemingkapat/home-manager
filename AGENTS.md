# Repo-Local Agent Guidelines: home-manager

> Extends `~/.gemini/config/AGENTS.md`. Solo dotfiles & workstation control plane (`khemlaptop`).

## 1. Machine & Nix Baseline
- **Hardware (`khemlaptop`):** Dell 7306 2-in-1 running Ubuntu 26.04 with **no NVIDIA GPU** (`nixGL` uses `mesa`; GPU compute runs remotely on KMUTT Slurm HPC).
- **Channel & Flake:** Prefer **stable** `nixpkgs` (`home.stateVersion = "26.05"`). Flake lives at `~/.config/home-manager` with an `isDesktop` toggle supporting desktop + WSL (`flake.nix`, `home.nix`).
- **Branching:** Solo config repo — direct commits on `main` are allowed (still confirm before `git push`).

## 2. Declarative & Toolchain Boundaries
- **Declarative-first:** When configuring OS/desktop settings (power, fonts, shell helpers, keyboard layouts), propose bundling them into `home.nix` / `modules/*.nix` rather than leaving one-off manual tweaks.
- **LSP / Toolchain split:** Keep universal tools/LSPs (`lua-language-server`, `nil`, `nixpkgs-fmt`, `uv`) in `home.nix`; per-language toolchains (Python, Go, TS/JS) belong in each project's own `flake.nix` + `direnv`.
- **Protected setups:** Never regress the Manoonchai Thai keyboard layout on `home-manager switch`. **Never touch Antigravity CLI (`agy`)** when troubleshooting or removing desktop packages.

## 3. Verification & Reversibility
- **Verify shell changes empirically:** After editing shell aliases or functions, verify via `type <cmd>` and real execution in a target directory.
- **Keep risky OS experiments reversible:** Preserve a clean rollback path for system-level tweaks and document only minimal working steps in `docs/`.

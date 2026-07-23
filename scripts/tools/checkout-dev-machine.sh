#!/usr/bin/env bash
# One-time setup for a fresh Linux dev machine: clones phobos + fbneo-rr
# (with the vsav-knowledge submodule) into ~/dev/, matching this machine's
# layout, then sets up the parallel-fbneo worktree used for isolated
# native dispatches. Run from anywhere; idempotent (skips anything that
# already exists rather than failing).
#
# Usage: ./checkout-dev-machine.sh

set -euo pipefail

DEV_DIR="$HOME/dev"
mkdir -p "$DEV_DIR"
cd "$DEV_DIR"

clone_if_missing() {
	local dir="$1" url="$2" branch="${3:-}"
	if [ -d "$dir/.git" ]; then
		echo "== $dir already exists, skipping clone =="
		return
	fi
	echo "== cloning $url -> $dir =="
	if [ -n "$branch" ]; then
		git clone --branch "$branch" "$url" "$dir"
	else
		git clone "$url" "$dir"
	fi
}

# --- phobos (Lua training-mode script) --------------------------------
clone_if_missing "phobos" "git@github.com:open-source-arcade/phobos.git"
if [ -d phobos/.git ]; then
	(
		cd phobos
		git remote set-url origin git@github.com:open-source-arcade/phobos.git 2>/dev/null || true
		# Rename convention this project actually uses: "fgc" is the org
		# remote (despite the org having since been renamed to
		# open-source-arcade), "origin" is the author's personal mirror.
		git remote remove fgc 2>/dev/null || true
		git remote add fgc git@github.com:open-source-arcade/phobos.git 2>/dev/null || true
		git remote remove origin 2>/dev/null || true
		git remote add origin git@github.com:NBeing/VSAV_Training 2>/dev/null || true
		echo "phobos remotes:"
		git remote -v
	)
fi

# --- fbneo-rr (native FBNeo fork), with vsav-knowledge submodule --------
if [ ! -d fightcade-fbneo/.git ]; then
	echo "== cloning fbneo-rr -> fightcade-fbneo (with submodules) =="
	git clone --recurse-submodules git@github.com:open-source-arcade/fbneo-rr.git fightcade-fbneo
else
	echo "== fightcade-fbneo already exists, skipping clone =="
	(cd fightcade-fbneo && git submodule update --init --recursive)
fi
(
	cd fightcade-fbneo
	# Public upstream, read-only by convention -- push deliberately disabled.
	git remote remove upstream 2>/dev/null || true
	git remote add upstream git@github.com:fightcadeorg/fightcade-fbneo 2>/dev/null || true
	git remote set-url --push upstream DISABLED_no_push_to_public_fork
	echo "fightcade-fbneo remotes:"
	git remote -v
)

# --- parallel-fbneo worktree (isolated checkout for native dispatches) -
if [ -d parallel-fbneo ]; then
	echo "== parallel-fbneo already exists, skipping worktree setup =="
else
	echo "== setting up parallel-fbneo worktree (feature/macro-editor-lockstep) =="
	(
		cd fightcade-fbneo
		git fetch origin feature/macro-editor-lockstep
		git worktree add "$DEV_DIR/parallel-fbneo" feature/macro-editor-lockstep
	)
fi

cat <<'EOF'

== Done. Repos are cloned; nothing has been built yet. ==

Still needed before building fbneo-rr (not done by this script):
  - mingw-w64/wine/nasm toolchain for the Windows cross-compile
  - cd ~/dev/parallel-fbneo && ./build-luajit.sh   (once, per fresh checkout)
  - cd ~/dev/parallel-fbneo && ./build-windows.sh  (or ./orchestrate.py, if present)

phobos itself needs no build step -- it's loaded directly by FBNeo's Lua
scripting layer at runtime (symlink scripts/ to phobos's scripts/ dir, or
point TRAINING_LUA at it, matching this machine's existing harness setup).
EOF

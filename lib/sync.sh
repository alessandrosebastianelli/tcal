# Synchronise the data folder with its own private Git repository.
data_sync() {
  have git || { echo "git is not installed."; return 1; }
  [ -d "$DATA/.git" ] || { echo "Data folder is not a Git repository. Run install.sh."; return 1; }
  git -C "$DATA" add -A
  git -C "$DATA" diff --cached --quiet || git -C "$DATA" commit -qm "tcal sync $(date '+%Y-%m-%d %H:%M:%S')" || return 1
  git -C "$DATA" remote get-url origin >/dev/null 2>&1 || { echo "Committed locally (no remote)."; return 0; }
  local b; b=$(git -C "$DATA" symbolic-ref --short HEAD)
  if git -C "$DATA" ls-remote --exit-code --heads origin "$b" >/dev/null 2>&1; then
    git -C "$DATA" pull --rebase -q origin "$b" || { echo "Pull failed: resolve conflicts in $DATA"; return 1; }
  fi
  git -C "$DATA" push -qu origin "$b" && echo "Synced."
}

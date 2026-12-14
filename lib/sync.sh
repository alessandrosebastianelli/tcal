# Synchronise the data folder with its own private Git repository.
data_sync() {
  gcal_sync
  have git || { echo "git is not installed."; return 1; }
  repo_ok || { echo "Data folder is not a Git repository. Run install.sh."; return 1; }
  commit_changes || return 1
  git -C "$DATA" remote get-url origin >/dev/null 2>&1 || { echo "Committed locally (no remote)."; return 0; }
  local b; b=$(git -C "$DATA" symbolic-ref --short HEAD)
  if git -C "$DATA" ls-remote --exit-code --heads origin "$b" >/dev/null 2>&1; then
    git -C "$DATA" pull --rebase --autostash -q origin "$b" || { echo "Pull failed: resolve conflicts in $DATA"; return 1; }
  fi
  git -C "$DATA" push -qu origin "$b" && echo "Synced."
}

# Automatic sync of the data folder (in vault mode: only the TCAL folder): pull when tcal opens, push when it closes.
# It needs a Git repository with a remote; tcal autosync turns it off. Failures only print a warning.
auto_sync_ready() {
  [ "${AUTOSYNC:-1}" = 1 ] || return 1
  jobs_running && return 1
  repo_ok && git -C "$DATA" remote get-url origin >/dev/null 2>&1
}
git_net() { if have timeout; then GIT_TERMINAL_PROMPT=0 timeout 30 git "$@"; else GIT_TERMINAL_PROMPT=0 git "$@"; fi; }
auto_pull() {
  auto_sync_ready || return 0
  commit_changes >/dev/null 2>&1
  local b; b=$(git -C "$DATA" symbolic-ref --short HEAD 2>/dev/null) || return 0
  git_net -C "$DATA" ls-remote --exit-code --heads origin "$b" >/dev/null 2>&1 || return 0
  git_net -C "$DATA" pull --rebase --autostash -q origin "$b" >/dev/null 2>&1 || echo "tcal: sync on open failed (offline or conflict in $DATA)." >&2
  return 0
}
auto_push() {
  auto_sync_ready || return 0
  commit_changes >/dev/null 2>&1
  local b; b=$(git -C "$DATA" symbolic-ref --short HEAD 2>/dev/null) || return 0
  git_net -C "$DATA" push -qu origin "$b" >/dev/null 2>&1 || echo "tcal: sync on close failed (offline?). Run 'tcal sync' later." >&2
  return 0
}
# Create the Git repository of the data folder (also inside a vault: only TCAL) and set the remote.
sync_setup() {
  have git || { echo "git is not installed."; return 1; }
  mkdir -p "$DATA"
  # An empty repository nested in a vault that is already under Git would hide TCAL from it: remove it.
  if [ -d "$DATA/.git" ] && ! git -C "$DATA" rev-parse HEAD >/dev/null 2>&1 && \
     [ "$(git -C "$DATA/.." rev-parse --is-inside-work-tree 2>/dev/null)" = true ] && [ "$(git -C "$DATA/.." rev-parse --show-toplevel)" != "$(cd "$DATA" && pwd -P)" ]; then
    rm -rf "$DATA/.git"; echo "Removed an empty Git repository inside TCAL (the vault repository is used instead)."
  fi
  if repo_ok && [ ! -d "$DATA/.git" ]; then
    echo "TCAL is already inside the Git repository $(git -C "$DATA" rev-parse --show-toplevel): tcal syncs that repository (pull on open, push on close). Nothing to create."
    return 0
  fi
  [ -d "$DATA/.git" ] || { git -C "$DATA" init -q && git -C "$DATA" symbolic-ref HEAD refs/heads/main; }
  if ! git -C "$DATA" remote get-url origin >/dev/null 2>&1; then
    local url; read -r -p "Private remote URL (empty to skip): " url
    [ -n "$url" ] && git -C "$DATA" remote add origin "$url"
  fi
  echo "Git ready in $DATA. tcal pulls when it opens and pushes when it closes (tcal autosync turns it off)."
}

#!/usr/bin/env bash
# Drives the real bin/fm-claude-stop-autoarm.sh (base vs target) as a Claude Stop hook
# in disposable fixture homes. Usage: drive-autoarm.sh <worktree> <base-sha>
set -u
WT=$1 BASE=$2
TMP=$(mktemp -d "${TMPDIR:-/tmp}/fm-autoarm-drive.XXXXXX"); trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/fakebin"; ln -s /bin/bash "$TMP/fakebin/claude"
LIBS="fm-primary-scope-lib.sh fm-supervision-lib.sh fm-wake-lib.sh fm-path-lib.sh fm-session-lock-lib.sh fm-omp-process-lib.sh fm-cursor-lib.sh fm-hook-host-lib.sh fm-lock.sh fm-lease-lib.sh fm-afk-contract.sh fm-classify-lib.sh fm-timeout-lib.sh fm-supervision-engine-lib.sh"
mkhome() { # <dir> <rev> <marker|NONE> <reason-line> <hostmode 0|1>
  local d=$1 rev=$2 marker=$3 reason=$4 host=$5 f
  mkdir -p "$d/state" "$d/config" "$d/bin"; git init -q "$d"; git -C "$d" -c user.name=t -c user.email=t@e.invalid commit -q --allow-empty -m init
  : > "$d/AGENTS.md"; : > "$d/state/task.meta"
  [ "$host" = 1 ] || : > "$d/config/supervision-host-off"
  for f in fm-claude-stop-autoarm.sh $LIBS; do git -C "$WT" show "$rev:bin/$f" > "$d/bin/$f"; done
  chmod +x "$d/bin/"*.sh
  local writer
  if [ "$marker" = NONE ]; then writer='rm -f "$FM_HOME/state/.watcher-down"'
  else writer="printf '%s\n' '$marker' > \"\$FM_HOME/state/.watcher-down\""; fi
  local script; [ "$host" = 1 ] && script=fm-supervision-host.sh || script=fm-watch-arm.sh
  cat > "$d/bin/$script" <<SH
#!/usr/bin/env bash
$writer
touch "\$FM_HOME/state/.last-watcher-beat"
printf 'watcher: started pid=%s (beacon fresh)\n' "\$\$"
printf '%s\n' '$reason'
exit 0
SH
  chmod +x "$d/bin/$script"
}
run() { # <label> <rev> <marker> <reason> <host>
  local d="$TMP/$1-$2" rc=0 out
  mkhome "$d" "$2" "$3" "$4" "$5"
  out=$(printf '%s\n' '{"session_id":"sess-drive","stop_hook_active":false}' | FM_HOME="$d" "$TMP/fakebin/claude" -c 'printf "%s\n" "$$" > "$FM_HOME/state/.lock"; exec "$FM_HOME/bin/fm-claude-stop-autoarm.sh"' 2>&1) || rc=$?
  echo "=== scenario=$1 rev=$2 host_mode=$5 marker=$3"
  echo "exit=$rc"
  echo "--- hook stderr/stdout (delivered to Claude on exit 2):"; printf '%s\n' "$out" | sed 's/^/  | /'
  echo "--- state/.claude-autoarm-epoch:"; sed 's/^/  | /' "$d/state/.claude-autoarm-epoch" 2>/dev/null || echo "  | (absent)"
  echo
}
for rev in "$BASE" HEAD; do
  run handling-pending "$rev" 'pending:handling:gen-h1' 'stale: fixture-win actionable' 0
  run handling-announced "$rev" 'announced:handling:gen-h2' 'signal: fixture actionable' 0
  run markerless "$rev" NONE 'check: inactive-outcome' 0
  run downtime-regression "$rev" 'pending:downtime:gen-d1' 'stale: fixture-win actionable' 0
  run adversarial-unknown-token "$rev" 'acked:handling:gen-x' 'stale: fixture-win actionable' 0
  run adversarial-hostmode-handling "$rev" 'pending:handling:gen-h3' 'supervision-host: cycle boundary - fixture' 1
  run adversarial-hostmode-markerless "$rev" NONE 'supervision-host: cycle boundary - fixture' 1
done

#!/bin/bash
# Dispatch a task to opencode and survive model rate limits.
#
# Usage: docs/tasks/dispatch.sh <TASK_ID> [message]
#   No message: start/continue task per docs/tasks/<TASK_ID>.md.
#   Message given (e.g. rework): sent to the task's existing session.
#
# Loop: run opencode -> if report written => exit 0.
#   If output shows a rate limit => wait until reset (parsed "reset at
#   YYYY-MM-DD HH:MM:SS", local time) or back off 15/30/60 min, then continue
#   the same session. Otherwise exit 2 (needs a human/reviewer look).
# Log: build/logs/<TASK_ID>.log (appended).
set -uo pipefail

TASK="$1"; shift
MSG="${1:-}"
OC=${OC:-/Users/lizhuo/.opencode/bin/opencode}
MODEL=zai-coding-plan/glm-5.3
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
LOG="$ROOT/build/logs/$TASK.log"
REPORT="$ROOT/docs/tasks/reports/$TASK.md"
# Strict on purpose: bazel progress "[429 / 1,200]" must not match.
RL='(HTTP|[Ss]tatus|statusCode|code)[^0-9]{0,4}429|429 Too Many|[Tt]oo [Mm]any [Rr]equests|[Rr]ate.?limit(ed| exceeded| reached)|[Uu]sage limit|limit will reset|"code": *"?13(02|08|10|13)"?|AI_RetryError|insufficient_quota|[Qq]uota exceeded'
MAX_ATTEMPTS=${MAX_ATTEMPTS:-30}
cd "$ROOT"; mkdir -p build/logs; touch "$LOG"

session_id() { "$OC" session list 2>/dev/null | awk -F'\t' -v t="$TASK" '$2 == t { print $1; exit }'; }

report_mtime() { [ -f "$REPORT" ] && stat -f %m "$REPORT" || echo 0; }

backoff=900
for attempt in $(seq 1 $MAX_ATTEMPTS); do
  before=$(report_mtime)
  start_line=$(( $(wc -l < "$LOG" 2>/dev/null || echo 0) + 1 ))
  sid=$(session_id)
  echo "=== [$(date '+%F %T')] $TASK attempt $attempt session=${sid:-new}" >> "$LOG"
  if [ -z "$sid" ]; then
    "$OC" run -m "$MODEL" --auto --title "$TASK" -f AGENTS.md -f "docs/tasks/$TASK.md" \
      "${MSG:-执行 docs/tasks/$TASK.md。严格遵守 AGENTS.md。完成后写 docs/tasks/reports/$TASK.md。}" >> "$LOG" 2>&1 &
  else
    if [ "$attempt" -gt 1 ] || [ -z "$MSG" ]; then
      m="继续执行 docs/tasks/$TASK.md（上次因模型 rate limit 中断）。先检查已完成的部分，再接着做，完成后写/更新 docs/tasks/reports/$TASK.md。"
    else
      m="$MSG"
    fi
    "$OC" run -m "$MODEL" --auto -s "$sid" "$m" >> "$LOG" 2>&1 &
  fi
  pid=$!

  # Watchdog: kill opencode if it sits idle on a rate-limit message (internal retry loop).
  last_size=-1; idle=0; limited=0
  while kill -0 $pid 2>/dev/null; do
    sleep 30
    size=$(wc -c < "$LOG")
    if [ "$size" = "$last_size" ]; then idle=$((idle + 30)); else idle=0; last_size=$size; fi
    if [ $idle -ge 300 ] && tail -n +"$start_line" "$LOG" | tail -20 | grep -Eq "$RL"; then
      echo "=== watchdog: idle ${idle}s on rate-limit message, stopping opencode" >> "$LOG"
      kill $pid 2>/dev/null; sleep 5; kill -9 $pid 2>/dev/null
      limited=1; break
    fi
  done
  wait $pid 2>/dev/null; code=$?

  if [ "$(report_mtime)" -gt "$before" ] && [ $limited = 0 ]; then
    echo "=== [$(date '+%F %T')] $TASK finished (exit $code), report updated" >> "$LOG"
    exit 0
  fi
  out=$(tail -n +"$start_line" "$LOG")
  if [ $limited = 1 ] || echo "$out" | tail -40 | grep -Eq "$RL"; then
    reset=$(echo "$out" | grep -Eo 'reset at [0-9]{4}-[0-9]{2}-[0-9]{2} [0-9]{2}:[0-9]{2}:[0-9]{2}' | tail -1 | cut -c10-)
    if [ -n "$reset" ] && rt=$(date -j -f '%Y-%m-%d %H:%M:%S' "$reset" +%s 2>/dev/null); then
      wait_s=$(( rt - $(date +%s) + 60 )); [ $wait_s -lt 60 ] && wait_s=60
    else
      wait_s=$backoff; [ $backoff -lt 3600 ] && backoff=$((backoff * 2))
    fi
    echo "=== [$(date '+%F %T')] rate limited; sleeping ${wait_s}s (until $(date -r $(( $(date +%s) + wait_s )) '+%F %T'))" >> "$LOG"
    sleep "$wait_s"
    continue
  fi
  echo "=== [$(date '+%F %T')] $TASK stopped (exit $code) without report and no rate limit detected" >> "$LOG"
  exit 2
done
echo "=== gave up after $MAX_ATTEMPTS attempts" >> "$LOG"; exit 3

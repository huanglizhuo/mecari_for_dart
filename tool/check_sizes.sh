#!/usr/bin/env bash
set -euo pipefail

cd "${BASH_SOURCE[0]%/*}/.."

valid_target() {
  case "$1" in
    macos-arm64|macos-x64|ios-arm64|ios-sim-arm64|ios-sim-x64|\
    android-arm64|android-x64|linux-arm64|linux-x64|windows-x64|web)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

for requested in "$@"; do
  if ! valid_target "$requested"; then
    echo "error: unknown target: $requested" >&2
    exit 2
  fi
done

file_size() {
  local size
  if size=$(stat -c %s "$1" 2>/dev/null); then
    printf '%s\n' "$size"
  else
    stat -f %z "$1"
  fi
}

printf '%-16s %12s %12s  %s\n' TARGET ACTUAL BUDGET STATUS
printf '%-16s %12s %12s  %s\n' '----------------' '------------' '------------' '------'

failures=0
checked=0
while read -r path budget extra; do
  if [ -z "${path:-}" ]; then
    continue
  fi
  if [ -n "${extra:-}" ] || [[ "$path" != build/out/* ]] ||
      [[ ! "$budget" =~ ^[0-9]+$ ]]; then
    echo "error: invalid size budget entry: $path $budget $extra" >&2
    exit 2
  fi

  target=${path#build/out/}
  target=${target%%/*}
  selected=false
  if [ "$#" -eq 0 ]; then
    selected=true
  else
    for requested in "$@"; do
      if [ "$target" = "$requested" ]; then
        selected=true
        break
      fi
    done
  fi
  if [ "$selected" = false ] || [ ! -f "$path" ]; then
    continue
  fi

  actual=$(file_size "$path")
  checked=$((checked + 1))
  if [ "$actual" -gt "$budget" ]; then
    over=$(( (actual - budget) * 10000 / budget ))
    status=$(printf 'OVER +%d.%02d%%' $((over / 100)) $((over % 100)))
    failures=$((failures + 1))
  else
    status=OK
  fi
  printf '%-16s %12s %12s  %s\n' "$target" "$actual" "$budget" "$status"
done < tool/size_budget.txt

if [ "$checked" -eq 0 ]; then
  echo 'No existing artifacts matched.'
fi
if [ "$failures" -gt 0 ]; then
  echo "Size budget failed for $failures artifact(s)." >&2
  exit 1
fi

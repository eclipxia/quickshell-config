#!/bin/sh
# For every niri window, print: pid<TAB>app_id<TAB>state<TAB>cpu%<TAB>title<TAB>window_id
# state = R/S/D/... of the process; D means any thread is in uninterruptible sleep.
# cpu% is measured over a 1s sample (100 = one full core).
wins=$(niri msg --json windows 2>/dev/null | jq -r '.[] | select(.pid != null) | [.pid, .app_id // "", .title // "", .id] | @tsv') || exit 0
[ -z "$wins" ] && exit 0

ticks() { # pid -> utime+stime
  sed 's/^.*) //' "/proc/$1/stat" 2>/dev/null | awk '{print $12+$13}'
}

tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
printf '%s\n' "$wins" | while IFS="$(printf '\t')" read -r pid _; do
  t=$(ticks "$pid"); [ -n "$t" ] && echo "$t" > "$tmp/$pid"
done
sleep 1
hz=$(getconf CLK_TCK)
printf '%s\n' "$wins" | while IFS="$(printf '\t')" read -r pid app title wid; do
  [ -f "$tmp/$pid" ] || continue
  t2=$(ticks "$pid"); [ -n "$t2" ] || continue
  cpu=$(( (t2 - $(cat "$tmp/$pid")) * 100 / hz ))
  state=$(sed 's/^.*) //' "/proc/$pid/stat" 2>/dev/null | cut -c1)
  # any thread stuck in D counts
  for t in /proc/$pid/task/*/stat; do
    s=$(sed 's/^.*) //' "$t" 2>/dev/null | cut -c1)
    [ "$s" = "D" ] && { state=D; break; }
  done
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$pid" "$app" "$state" "$cpu" "$title" "$wid"
done

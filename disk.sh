#!/bin/sh
# prints "M<TAB>mount<TAB>pct<TAB>used<TAB>size" per real mount and
# "D<TAB>device<TAB>readMiB/s<TAB>writeMiB/s<TAB>busy%" per physical disk (sampled over 1s)
df -P -B1 -x tmpfs -x devtmpfs -x efivarfs -x squashfs -x overlay -x fuse.portal 2>/dev/null | awk '
NR>1 && $1 ~ /^\/dev\// && !seen[$1]++ {
  p=$5; sub(/%/,"",p); printf "M\t%s\t%d\t%.1f\t%.1f\n", $6, p, $3/1073741824, $2/1073741824 }'
snap() { awk '$3 ~ /^(sd[a-z]+|nvme[0-9]+n[0-9]+|vd[a-z]+)$/ {print $3, $6, $10, $13}' /proc/diskstats; }
a=$(snap); sleep 1; b=$(snap)
printf '%s\n---\n%s\n' "$a" "$b" | awk '
/^---/{s=1;next}
!s {R[$1]=$2; W[$1]=$3; B[$1]=$4; next}
{ printf "D\t%s\t%.1f\t%.1f\t%d\n", $1, ($2-R[$1])*512/1048576, ($3-W[$1])*512/1048576, ($4-B[$1])/10 }'

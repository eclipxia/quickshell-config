#!/bin/sh
# prints per-core cpu% (space separated), sampled over 0.5s
snap() { grep '^cpu[0-9]' /proc/stat; }
a=$(snap); sleep 0.5; b=$(snap)
printf '%s\n---\n%s\n' "$a" "$b" | awk '
/^---/{s=1;next}
{ t=0; for(i=2;i<=NF;i++) t+=$i; idle=$5+$6
  if(!s){T[$1]=t;I[$1]=idle;n++;o[n]=$1} else {dt=t-T[$1]; di=idle-I[$1]; P[$1]=dt>0?int((dt-di)*100/dt):0} }
END{for(i=1;i<=n;i++) printf "%d%s",P[o[i]],(i<n?" ":"\n")}'

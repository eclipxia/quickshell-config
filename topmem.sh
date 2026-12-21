#!/bin/sh
# prints top 3 apps by memory: "name<TAB>MiB" (processes with the same name are summed)
ps -eo comm=,rss= | awk '{r=$NF; $NF=""; sub(/ +$/,""); m[$0]+=r}
END{for(k in m) printf "%d\t%s\n", m[k]/1024, k}' | sort -rn | head -3 | awk -F'\t' '{print $2"\t"$1}'

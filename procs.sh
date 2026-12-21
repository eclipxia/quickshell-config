#!/bin/sh
# top 10 processes by cpu: "name<TAB>cpu%<TAB>MiB"
ps -eo comm=,pcpu=,rss= --sort=-pcpu | head -10 | awk '{r=$NF; c=$(NF-1); $NF=""; $(NF-1)=""; sub(/ +$/,""); printf "%s\t%s\t%d\n", $0, c, r/1024}'

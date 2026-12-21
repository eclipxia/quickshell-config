#!/bin/sh
# prints: cpu% mem% tempC
read -r _ u1 n1 s1 i1 w1 q1 sq1 _ < /proc/stat
sleep 1
read -r _ u2 n2 s2 i2 w2 q2 sq2 _ < /proc/stat
t1=$((u1+n1+s1+i1+w1+q1+sq1)); t2=$((u2+n2+s2+i2+w2+q2+sq2))
dt=$((t2-t1)); di=$(((i2+w2)-(i1+w1)))
cpu=0; [ "$dt" -gt 0 ] && cpu=$(((dt-di)*100/dt))
mem=$(awk '/MemTotal/{t=$2} /MemAvailable/{a=$2} END{printf "%d", (t-a)*100/t}' /proc/meminfo)
temp=0
for h in /sys/class/hwmon/hwmon*; do
  case "$(cat "$h/name" 2>/dev/null)" in
    k10temp|coretemp) temp=$(($(cat "$h/temp1_input")/1000)); break ;;
  esac
done
[ "$temp" -eq 0 ] && [ -r /sys/class/thermal/thermal_zone0/temp ] && temp=$(($(cat /sys/class/thermal/thermal_zone0/temp)/1000))
echo "$cpu $mem $temp"

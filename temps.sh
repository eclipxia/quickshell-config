#!/bin/sh
# prints "label<TAB>tempC" for every hwmon sensor worth showing (cpu, nvme, gpu, wifi...)
for h in /sys/class/hwmon/hwmon*; do
  n=$(cat "$h/name" 2>/dev/null)
  case "$n" in k10temp|coretemp) l=CPU ;; nvme) l=NVMe ;; amdgpu|nouveau) l=GPU ;; iwlwifi*|mt7*) l=WiFi ;; *) continue ;; esac
  for t in "$h"/temp*_input; do
    [ -r "$t" ] || continue
    lab=$(cat "${t%_input}_label" 2>/dev/null)
    case "$n" in nvme) [ "$lab" = "Composite" ] || continue; lab="" ;; k10temp) [ "$lab" = "Tctl" ] || continue; lab="" ;; esac
    printf '%s%s\t%d\n' "$l" "${lab:+ $lab}" $(( $(cat "$t") / 1000 ))
  done
done

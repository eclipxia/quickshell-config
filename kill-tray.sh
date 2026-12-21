#!/bin/sh
# usage: kill-tray.sh <StatusNotifierItem Id>  — kills the process owning that tray item
want="$1"
for s in $(busctl --user get-property org.kde.StatusNotifierWatcher /StatusNotifierWatcher org.kde.StatusNotifierWatcher RegisteredStatusNotifierItems | grep -o '"[^"]*"' | tr -d '"'); do
  n=${s%%/*}; p=/${s#*/}
  [ "$p" = "/$s" ] && p=/StatusNotifierItem
  id=$(busctl --user get-property "$n" "$p" org.kde.StatusNotifierItem Id 2>/dev/null | sed 's/^s "\(.*\)"$/\1/')
  [ "$id" = "$want" ] || continue
  pid=$(busctl --user call org.freedesktop.DBus /org/freedesktop/DBus org.freedesktop.DBus GetConnectionUnixProcessID s "$n" 2>/dev/null | awk '{print $2}')
  [ -n "$pid" ] && kill "$pid"
done

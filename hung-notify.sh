#!/bin/sh
# usage: hung-notify.sh hung    <pid> <app_id> <title> <reason> <window_id>
#        hung-notify.sh recover <pid> <app_id>
# "hung" blocks until the notification is closed, then runs the chosen action.
mode=$1 pid=$2 app=$3
tag="hung-$pid"
name=${app:-process $pid}
icon=$(printf '%s' "$app" | awk -F. '{print tolower($NF)}')   # org.mozilla.firefox -> firefox

case "$mode" in
hung)
  title=$4 reason=$5 win=$6
  action=$(notify-send -u critical -a "Hung program" -i "${icon:-dialog-warning}" \
    -h "string:x-dunst-stack-tag:$tag" \
    -A "focus=Focus window" -A "term=Terminate" -A "kill=Force kill" -A "ignore=Ignore" \
    "󰀦  $name is not responding" \
    "<b>$title</b>
$reason
<i>pid $pid · middle-click to focus</i>")
  case "$action" in
    focus)  [ -n "$win" ] && niri msg action focus-window --id "$win" ;;
    term)   kill -TERM "$pid" ;;
    kill)   kill -KILL "$pid" ;;
    ignore) qs -p "$(dirname "$0")" ipc call hung ignore "$pid" ;;
  esac
  ;;
recover)
  if kill -0 "$pid" 2>/dev/null; then
    notify-send -u normal -t 4000 -a "Hung program" -i "${icon:-dialog-information}" \
      -h "string:x-dunst-stack-tag:$tag" "󰄬  $name is responding again"
  else # process is gone: just replace the old popup with an instantly-expiring one
    notify-send -u low -t 1 -a "Hung program" -h "string:x-dunst-stack-tag:$tag" " " " "
  fi
  ;;
esac

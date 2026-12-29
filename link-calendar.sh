#!/usr/bin/env bash
# Adds the calendar link on the clipboard to proton.ics.url and prints what happened.
# The link is a secret, so it never appears in a process argument or in the output.
set -u
umask 077

data=${QS_DATA_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/quickshell}
file=$data/proton.ics.url

fail() {
  echo "$1"
  exit 1
}

url=$(wl-paste --no-newline --type text 2>/dev/null) || fail "The clipboard has no text"
url=${url#"${url%%[![:space:]]*}"}
url=${url%"${url##*[![:space:]]}"}
url=${url/#webcal:/https:}
[[ $url =~ ^https://[^[:space:]\"\\]+$ ]] || fail "Copy an https or webcal calendar link first"

mkdir -p "$data" || fail "Could not create $data"
if [[ -f $file ]] && printf '%s\n' "$url" | grep -qxFf - "$file"; then
  fail "That calendar is already linked"
fi

printf 'url = "%s"\n' "$url" \
  | curl --config - --silent --fail --location --proto '=https' --max-time 20 2>/dev/null \
  | grep -c 'BEGIN:VCALENDAR' >/dev/null || fail "That link did not return a calendar"

# start on a new line if the file was edited by hand and lacks a final one
[[ -s $file && -n $(tail -c 1 "$file") ]] && echo >>"$file"
printf '%s\n' "$url" >>"$file" || fail "Could not save the link"
echo "Calendar linked"

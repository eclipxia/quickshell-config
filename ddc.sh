#!/bin/sh
# ddc.sh get            -> "bus<TAB>model<TAB>brightness<TAB>max" per DDC monitor
# ddc.sh set BUS VALUE  -> set brightness on that monitor
case "$1" in
  get)
    ddcutil detect --brief 2>/dev/null | awk '
      /I2C bus:/ { sub(/.*i2c-/,""); bus=$0 }
      /Monitor:/ { sub(/^[ \t]*Monitor:[ \t]*/,""); print bus "\t" $0 }' |
    while IFS="$(printf '\t')" read -r bus model; do
      v=$(ddcutil --bus "$bus" getvcp 10 --brief 2>/dev/null)
      set -- $v
      [ "$1" = VCP ] && printf '%s\t%s\t%s\t%s\n' "$bus" "${model#*:}" "$4" "$5"
    done ;;
  set) exec ddcutil --bus "$2" setvcp 10 "$3" --noverify ;;
esac

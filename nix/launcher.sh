#!/bin/sh

app="@out@/Applications/Origami Studio.app"

# Launch Services opens documents. CLI operations need the real bundle path
# (a symlink to the executable breaks resource lookup) and the caller's stdio.
case "$1" in
  -*) exec "$app/Contents/MacOS/Origami Studio" "$@" ;;
  *)  exec /usr/bin/open -a "$app" "$@" ;;
esac

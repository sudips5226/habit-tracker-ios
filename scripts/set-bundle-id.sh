#!/bin/sh
# Sets the app's bundle ID everywhere: the 4 targets (app, widgets, watch app, watch
# complication), the App Group, entitlements, Info.plists, the Pro product ID, the
# background refresh ID and the screenshot workflow.
#
#   sh scripts/set-bundle-id.sh app.daystrong
#
# The widgets become app.daystrong.widgets, the watch app app.daystrong.watchkitapp and its
# complication app.daystrong.watchkitapp.widgets; the App Group becomes group.app.daystrong
# and Pro app.daystrong.pro. Register the same IDs at developer.apple.com before the first
# signed build. A bundle ID can't change once a build has been uploaded.
#
# Left alone on purpose: DECISIONS.md (history) and HabitCore's backup format name, so
# backups made before the change still restore.
set -e
NEW="$1"
case "$NEW" in
  ""|*[!a-z0-9.-]*|.*|*.|*..*) echo "Usage: sh scripts/set-bundle-id.sh app.yourname   (lower case letters, digits, dots)"; exit 1 ;;
esac
cd "$(dirname "$0")/.."
OLD=$(sed -n 's/^ *PRODUCT_BUNDLE_IDENTIFIER: *\([^ ]*\) *$/\1/p' project.yml | head -1)
OLD_PREFIX=$(sed -n 's/^ *bundleIdPrefix: *\([^ ]*\) *$/\1/p' project.yml | head -1)
NEW_PREFIX="${NEW%.*}"
[ "$OLD" = "$NEW" ] && { echo "Already $NEW"; exit 0; }
OLD_RE=$(printf '%s' "$OLD" | sed 's/\./\\./g')
FILES=$(grep -rlF "$OLD" --exclude-dir=.git --exclude-dir=Packages --exclude-dir=build \
          --exclude=set-bundle-id.sh --exclude=DECISIONS.md --exclude='*.png' .)
for f in $FILES; do
  # Only whole IDs: app.habittracker, app.habittracker.widgets, group.app.habittracker…
  sed -i.bak "s/$OLD_RE\([^a-zA-Z0-9]\|\$\)/$NEW\1/g" "$f" && rm -f "$f.bak"
done
sed -i.bak "s/bundleIdPrefix: $OLD_PREFIX\$/bundleIdPrefix: $NEW_PREFIX/" project.yml && rm -f project.yml.bak
echo "Bundle ID: $OLD -> $NEW"
echo "App Group: group.$NEW"
grep -rlF "$NEW" --exclude-dir=.git --exclude=set-bundle-id.sh . | sed 's/^/  updated /'

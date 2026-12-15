#!/bin/sh
# Xcode build phase: leaves out of the app every language not listed in
# scripts/shipping-languages.txt. The translations stay in Shared/Localizable.xcstrings; a
# language ships once its line is added (Dec 14, Sam: "Keep the languages out for now" for
# 1.10, until the drafts are reviewed).
#
# Xcode runs build scripts in a sandbox that may only write the phase's declared output paths,
# so every language folder the catalog can make is listed there. Without them an archive
# (Product > Archive) could not see the app's Resources, the script stopped quietly, and every
# language shipped (found Dec 15 before uploading 1.10). It now fails the build instead.
set -eu
list="$SRCROOT/scripts/shipping-languages.txt"
resources="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
if [ ! -d "$resources" ]; then
  echo "error: Ship Languages: cannot read $resources" >&2
  exit 1
fi
for dir in "$resources"/*.lproj; do
  [ -d "$dir" ] || continue
  name=$(basename "$dir" .lproj)
  [ "$name" = "Base" ] && continue
  if ! grep -qx "$name" "$list"; then
    rm -rf "$dir"
  fi
done
for dir in "$resources"/*.lproj; do
  [ -d "$dir" ] || continue
  name=$(basename "$dir" .lproj)
  [ "$name" = "Base" ] && continue
  if ! grep -qx "$name" "$list"; then
    echo "error: Ship Languages: $name.lproj is still in the app" >&2
    exit 1
  fi
done

# Sourced by build scripts. Sets SWIFT_EXTRA with flags that work around a Command Line Tools bug:
# a stale usr/include/swift/module.modulemap duplicates bridging.modulemap
# ("redefinition of module 'SwiftBridging'"). We hide the stale file with a VFS overlay
# instead of touching system files. Usage: swift_env <scratch-dir>
swift_env() {
  local dir="$1"
  SWIFT_EXTRA=()
  local inc="$(dirname "$(dirname "$(xcrun --find swiftc)")")/include/swift"
  if [[ -f "$inc/module.modulemap" && -f "$inc/bridging.modulemap" ]]; then
    mkdir -p "$dir"
    : > "$dir/empty.modulemap"
    print -r -- "{ \"version\": 0, \"roots\": [ { \"type\": \"directory\", \"name\": \"$inc\", \"contents\": [ { \"type\": \"file\", \"name\": \"module.modulemap\", \"external-contents\": \"$dir/empty.modulemap\" } ] } ] }" > "$dir/overlay.yaml"
    SWIFT_EXTRA=(-vfsoverlay "$dir/overlay.yaml" -Xcc -ivfsoverlay -Xcc "$dir/overlay.yaml"
                 -module-cache-path "$dir/module-cache")
  fi
}

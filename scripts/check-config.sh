#!/bin/bash
# check-config.sh CONFIG FRAGMENT: every line of the fragment must have
# survived olddefconfig (kconfig silently drops options with unmet dependencies).
set -euo pipefail
bad=0
while IFS= read -r line; do
    case "$line" in
        CONFIG_*=*) grep -qxF -- "$line" "$1" || { echo "not set: $line" >&2; bad=1; } ;;
        "# CONFIG_"*" is not set")
            sym=${line#\# }; sym=${sym%% *}
            if grep -q "^$sym=" "$1"; then echo "still set: $sym" >&2; bad=1; fi ;;
    esac
done < "$2"
[ "$bad" = 0 ] || { echo "Kernel config does not match the fragment" >&2; exit 1; }
echo "Kernel config OK"

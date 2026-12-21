#!/bin/sh
set -eu

# Intermediate dependency trees (.dep-*) clear ImageId= so they don't emit
# extension-release.* files.
if [ -z "${IMAGE_ID:-}" ]; then
    exit 0
fi

# Runs in finalize (after Overlay=yes unmounts BaseTrees and strips duplicate
# files) so we only inspect systemd units actually shipped by this extension,
# ignoring leftover empty directories.
has_units() {
    for d in "$@"; do
        [ -d "${d}" ] || continue
        if [ -n "$(find "${d}" -type f 2> /dev/null)" ] \
            || [ -n "$(find "${d}" -type l 2> /dev/null)" ]; then
            return 0
        fi
    done
    return 1
}

if has_units "${BUILDROOT}/usr/lib/systemd/system" "${BUILDROOT}/usr/lib/systemd/user"; then
    printf 'EXTENSION_RELOAD_MANAGER=1\n' \
        >> "${BUILDROOT}/usr/lib/extension-release.d/extension-release.${IMAGE_ID}"
fi

if has_units "${BUILDROOT}/etc/systemd/system" "${BUILDROOT}/etc/systemd/user"; then
    printf 'EXTENSION_RELOAD_MANAGER=1\n' \
        >> "${BUILDROOT}/etc/extension-release.d/extension-release.${IMAGE_ID}"
fi

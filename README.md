# not-so-immutable-os
A system built with mkosi for my own usage.

This system is based on Debian, using as many systemd components as we can. Basically it is based on the idea of [immutable `/usr`](https://0pointer.net/blog/fitting-everything-together.html), but it does not enable secure boot and verity by default.

## How `/etc` works

Unlike original [ParticleOS](https://github.com/systemd/particleos), which relies on `systemd-tmpfiles` to populate a writable `/etc` by manually maintaining a long allowlist of `L` symlinks pointing into `/usr/share/factory/etc`, `/etc` here is **read-only and assembled as a whole in the initrd before `switch-root`** out of three clean layers:

1. **Factory base (read-only)**: `sysroot-etc.mount` bind-mounts `/sysroot/usr/share/factory/etc` directly onto `/sysroot/etc` (`Options=bind,ro,private,shared` — breaking away from `/sysroot/usr`'s peer group to prevent `systemd-sysext-sysroot` from detaching the confext, while creating an independent shared peer group so `systemd-confext`'s mount-namespace helper can propagate the overlay back to PID 1). Factory defaults therefore switch atomically with every A/B `/usr` update, with zero copying and no stale files.
2. **Extensions (read-only)**: `systemd-confext-sysroot.service` merges `/var/lib/confexts/*.raw` on top in the initrd, so real-root PID 1 already sees the complete `/etc` (including enabled units and drop-ins) when calculating the initial boot transaction.
3. **Host state (single source of truth)**: all machine-specific files (including `machine-id`, first-boot config, and changes made via `mutablectl unlock`) live exclusively under `/var/lib/extensions.mutable/etc/`, which is imported read-only (`--mutable=import`) on normal boots.

On **first boot** (when `/sysroot/var/lib/extensions.mutable/etc/machine-id` does not exist yet), `systemd-confext-sysroot-firstboot.service` mounts `/sysroot/etc` writable (`--mutable=yes`) in the initrd and leaves a `/run/confext-firstboot` latch so `systemd-firstboot` can write directly into the mutable layer. Once `first-boot-complete.target` and `systemd-machine-id-commit.service` finish, `systemd-confext-firstboot-lock.service` removes the latch and locks `/etc` back to read-only `import` mode.

## Extension accounts (`20-userdb.py`)

Because extension images cannot ship their own `/etc/passwd` or `/etc/group` (mkosi drops overlay files that collide with `BaseTrees`, and `/etc` is read-only at runtime), `extension-shared/mkosi.postinst.d/20-userdb.py` automatically runs during every `ext-*` image build: it invokes `systemd-sysusers`, diffs the image's `/etc/{passwd,group}` against `BaseTrees`, assigns deterministic UIDs/GIDs (`300..899`), and converts all newly added users, groups, and memberships into `systemd-userdbd` `.user` / `.group` / `.membership` definitions under `/usr/lib/userdb/` (hand-maintained drop-ins always take precedence).

Profiles:
- `ext-only`: Enable some special config to build sysext images only.

Sysext apps:
- `ext-desktop`: Desktop environment, it has these profiles:
  - `xfce`: Include XFCE desktop environment in the ext.
  - `mate`: Include MATE desktop environment in the ext.
  - `gnome`: Include GNOME desktop environment in the ext.
  - `lxqt`: Include LXQT desktop environment in the ext.
- `ext-zsh`: Zsh.
- `ext-chromium`: Chromium browser.
- `ext-incus`: Incus system container and VM manager, plus qemu.
- `ext-libvirt`: Libvirt virtualization stack.
- `ext-podman`: Podman container tool and `podman-docker` symlink.
- `ext-vmware`: VMWare tools.
- `ext-qemu-agent`: QEMU guest agent.
- `ext-sshd`: OpenSSH server.
- `ext-breeze`: KDE Breeze dependencies.
- `ext-kate`: Kate editor.
- `ext-helix`: Helix editor (with `xsel`).
- `ext-java`: Headless JDK.
- `ext-qq`: LinuxQQ.
- `ext-ncat`: Netcat.
- `ext-virt-viewer`: Virt viewer tool.
- `ext-apt-file`: apt-file command-line tool.
- `ext-mkosi-tools`: Tools for using mkosi to build other distros.
- `ext-gnome-boxes`: GNOME Boxes VM tool.
- `ext-gnome-connections`: GNOME Connections.

To build it:

```
mkosi --dependency base -B build
```

To test it in an VM:

```
mkosi --console gui vm
```

To apply update:

```
mkosi --dependency base sysupdate update
```

To build sysext images:

```
# Enable profiles you are using.
mkosi --profile ext-only [--dependency <APP>] build
```

For example, to build XFCE:
```
mkosi --profile ext-only --dependency base build

mkosi --profile ext-only --dependency ext-desktop --profile xfce build
```

Enter volatile RW mode:
```
mutablectl enter
```

`enter` makes `/etc`, `/usr` and the metadata of the package managers writable.
The package manager directories are the ones mkosi cleans up, so that every
package manager we know of can be used: `/var/lib/apt`, `/var/cache/apt`,
`/var/lib/dpkg`, `/var/lib/dnf`, `/var/cache/dnf`, `/var/lib/libdnf5`,
`/var/cache/libdnf5`, `/var/lib/rpm`, `/var/lib/pacman`, `/var/cache/pacman`,
`/var/lib/zypp`, `/var/cache/zypp`, `/var/lib/apk` and `/var/cache/apk`.

Exit volatile RW mode and drop all operations:
```
mutablectl exit
```

Execute command with `/etc` writable:
```
mutablectl unlock [--ephemeral] <command>
```

`unlock` has two modes.  By default the changes are merged into a mutable
confext, they are **not** thrown away when the command is done.  With
`--ephemeral` they land in a temporary directory and are discarded.

Show the state of every layer:
```
mutablectl status [--json]
```

Make any directory disposable:
```
tmpify <directory>
```

`tmpify` is a general purpose tool: it mounts an overlay filesystem on the
directory, so that every write ends up in a throw away layer under
`/run/tmpify`.  Use it to try something out without touching the real files.

```
tmpify /some/directory       # Mount a disposable overlay on /some/directory
tmpify --restore /some/directory   # Unmount it and throw the writes away
tmpify --status /some/directory --json   # Report how it is mounted
tmpify --list                # List every overlay tmpify manages
```

`tmpify` only unmounts the overlays it created itself, it refuses to touch a
foreign overlay that happens to sit on the same path.

Tips:
- After attaching sysext (and their confext dependencies) images, you are recommended to run `mutablectl unlock systemd-tmpfiles --create`.
- After attaching GNOME-related sysext images (for example, `ext-gnome-boxes`), you **HAVE TO** run `run0 glib-compile-schemas /usr/share/glib-2.0/schemas/ --targetdir=/var/lib/glib-2.0/schemas/` to use these apps.

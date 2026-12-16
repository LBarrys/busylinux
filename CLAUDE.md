# BusyLinux

Alpine edge (musl) with BusyBox init and runit, for one machine: Ryzen 7
7800X3D, RX 7900 GRE. Recipes are in `pkgs/`, documentation in `wiki/`.

## Updating Firefox

Every Firefox update, point releases included, also checks the settings:

1. Run `python3 .github/firefox-check.py OLD NEW` (e.g. `162.0 162.0.1`).
2. For each pref set here that lost its default or whose default changed,
   find in Firefox's source what replaced it or why it changed, and update
   or drop it in `pkgs/firefox/files/syspref.js`, `busylinux.js` or
   `policies.json`.
3. Look through the new prefs and policies for privacy, security,
   performance and Wayland ones worth setting; verify each in the source.
4. Fix anything in `policies.json` the new schema does not know.
5. Check that every patch in `pkgs/firefox/files/patches/` still applies, in
   order, to the new source, and that Mozilla's signed `SHA256SUMS` matches
   the tarball.

`syspref.js` and `busylinux.js` are appended to Firefox's `firefox.js`: no
line may start with `#` or contain `@`.

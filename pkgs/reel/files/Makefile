.POSIX:
.SUFFIXES:

include config.mk

# flags for compiling
REELCPPFLAGS = -I. -DWLR_USE_UNSTABLE -D_POSIX_C_SOURCE=200809L \
	-DVERSION=\"$(VERSION)\" $(XWAYLAND) $(CPPFLAGS)
REELDEVCFLAGS = -g -Wpedantic -Wall -Wextra -Wdeclaration-after-statement \
	-Wno-unused-parameter -Wshadow -Wunused-macros -Werror=strict-prototypes \
	-Werror=implicit -Werror=return-type -Werror=incompatible-pointer-types \
	-Wfloat-conversion

# CFLAGS / LDFLAGS
PKGS      = wayland-server xkbcommon libinput pixman-1 fcft dbus-1 $(XLIBS)
REELCFLAGS = `$(PKG_CONFIG) --cflags $(PKGS)` $(WLR_INCS) $(REELCPPFLAGS) $(REELDEVCFLAGS) $(CFLAGS)
LDLIBS    = `$(PKG_CONFIG) --libs $(PKGS)` $(WLR_LIBS) -lm $(LIBS)

TRAYOBJS = dbus.o systray/watcher.o systray/tray.o systray/item.o systray/icon.o systray/menu.o systray/helpers.o
TRAYDEPS = dbus.h systray/watcher.h systray/tray.h systray/item.h systray/icon.h systray/menu.h systray/helpers.h

all: reel
reel: reel.c client.h config.h ime.h util.h config.mk cursor-shape-v1-protocol.h \
	ext-image-copy-capture-v1-protocol.h \
	pointer-constraints-unstable-v1-protocol.h wlr-layer-shell-unstable-v1-protocol.h \
	wlr-output-power-management-unstable-v1-protocol.h xdg-shell-protocol.h \
	simple_scratchpad.h $(TRAYOBJS) $(TRAYDEPS)
	$(CC) reel.c $(TRAYOBJS) $(REELCFLAGS) $(LDFLAGS) $(LDLIBS) -o $@
dbus.o: dbus.c $(TRAYDEPS)
	$(CC) -c dbus.c $(REELCFLAGS) -o $@
systray/watcher.o: systray/watcher.c $(TRAYDEPS)
	$(CC) -c systray/watcher.c $(REELCFLAGS) -o $@
systray/tray.o: systray/tray.c $(TRAYDEPS)
	$(CC) -c systray/tray.c $(REELCFLAGS) -o $@
systray/item.o: systray/item.c $(TRAYDEPS)
	$(CC) -c systray/item.c $(REELCFLAGS) -o $@
systray/icon.o: systray/icon.c $(TRAYDEPS)
	$(CC) -c systray/icon.c $(REELCFLAGS) -o $@
systray/menu.o: systray/menu.c $(TRAYDEPS)
	$(CC) -c systray/menu.c $(REELCFLAGS) -o $@
systray/helpers.o: systray/helpers.c $(TRAYDEPS)
	$(CC) -c systray/helpers.c $(REELCFLAGS) -o $@

# wayland-scanner is a tool which generates C headers and rigging for Wayland
# protocols, which are specified in XML. wlroots requires you to rig these up
# to your build system yourself and provide them in the include path.
WAYLAND_SCANNER   = `$(PKG_CONFIG) --variable=wayland_scanner wayland-scanner`
WAYLAND_PROTOCOLS = `$(PKG_CONFIG) --variable=pkgdatadir wayland-protocols`

cursor-shape-v1-protocol.h:
	$(WAYLAND_SCANNER) enum-header \
		$(WAYLAND_PROTOCOLS)/staging/cursor-shape/cursor-shape-v1.xml $@
ext-image-copy-capture-v1-protocol.h:
	$(WAYLAND_SCANNER) enum-header \
		$(WAYLAND_PROTOCOLS)/staging/ext-image-copy-capture/ext-image-copy-capture-v1.xml $@
pointer-constraints-unstable-v1-protocol.h:
	$(WAYLAND_SCANNER) enum-header \
		$(WAYLAND_PROTOCOLS)/unstable/pointer-constraints/pointer-constraints-unstable-v1.xml $@
wlr-layer-shell-unstable-v1-protocol.h:
	$(WAYLAND_SCANNER) enum-header \
		protocols/wlr-layer-shell-unstable-v1.xml $@
wlr-output-power-management-unstable-v1-protocol.h:
	$(WAYLAND_SCANNER) server-header \
		protocols/wlr-output-power-management-unstable-v1.xml $@
xdg-shell-protocol.h:
	$(WAYLAND_SCANNER) server-header \
		$(WAYLAND_PROTOCOLS)/stable/xdg-shell/xdg-shell.xml $@

clean:
	rm -f reel *.o *-protocol.h systray/*.o


install: reel
	mkdir -p $(DESTDIR)$(PREFIX)/bin
	rm -f $(DESTDIR)$(PREFIX)/bin/reel
	cp -f reel $(DESTDIR)$(PREFIX)/bin
	chmod 755 $(DESTDIR)$(PREFIX)/bin/reel
	mkdir -p $(DESTDIR)$(MANDIR)/man1
	cp -f reel.1 $(DESTDIR)$(MANDIR)/man1
	chmod 644 $(DESTDIR)$(MANDIR)/man1/reel.1
	mkdir -p $(DESTDIR)$(DATADIR)/wayland-sessions
	cp -f reel.desktop $(DESTDIR)$(DATADIR)/wayland-sessions/reel.desktop
	chmod 644 $(DESTDIR)$(DATADIR)/wayland-sessions/reel.desktop
uninstall:
	rm -f $(DESTDIR)$(PREFIX)/bin/reel $(DESTDIR)$(MANDIR)/man1/reel.1 \
		$(DESTDIR)$(DATADIR)/wayland-sessions/reel.desktop

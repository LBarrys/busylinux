#!/bin/sh
# Installs out/rootfs.tar.gz with install.sh onto a disk image, boots it under
# QEMU with UEFI firmware and Limine, and checks it over the serial console.
# Run as root; needs qemu-system-x86_64, OVMF, sgdisk and dosfstools.
set -eu

top=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
log=$top/out/boot-test.log
qpid='' loop=''
cleanup() {
    [ -z "$qpid" ] || kill "$qpid" 2>/dev/null || :
    umount "$work/mnt/boot" "$work/mnt" 2>/dev/null || :
    [ -z "$loop" ] || losetup -d "$loop" 2>/dev/null || :
    rm -rf "$work"
}
trap cleanup EXIT

pass() { printf '\033[1;32m  ok   %s\033[0m\n' "$*"; }
fail() {
    printf '\033[1;31m  FAIL %s\033[0m\n' "$*" >&2
    console | tail -n 40 >&2
    exit 1
}
# The log without CRs and escapes (ash queries the cursor after each prompt).
console() { tr -d '\r' < "$log" | sed 's/\x1b\[[0-9;?]*[A-Za-z]//g'; }
wait_for() {
    i=0
    while [ "$i" -lt "$2" ]; do
        console | grep -Eq -- "$1" && return 0
        kill -0 "$qpid" 2>/dev/null || return 1
        sleep 1; i=$((i + 1))
    done
    return 1
}
send() { printf '%s\r' "$*" > "$work/serial.in"; }
# printf builds the marker, so the echoed command line cannot match it.
check() {
    name=$1; shift
    send "$* && printf 'CHECK-%s\\n' $name"
    wait_for "CHECK-$name\$" "${limit:-90}" || fail "$name"
    pass "$name"
}

truncate -s 4G "$work/disk.img"
loop=$(losetup -fP --show "$work/disk.img")
(cd "$top" && tools/install.sh --disk "$loop" --yes) > "$work/install.log" 2>&1 ||
    { cat "$work/install.log"; exit 1; }
pass "install.sh"

# Boot the serial entry with a login on ttyS0; add a checkout for update.sh
# a service that needs 3 s to stop, to show rcK waits for it, and a login's
# program that notes whether that service still ran when it was told to quit.
mkdir "$work/mnt"
mount "${loop}p2" "$work/mnt"
mount "${loop}p1" "$work/mnt/boot"
sed -i 's/^timeout: 3$/timeout: 1\ndefault_entry: 2/' "$work/mnt/boot/EFI/BOOT/limine.conf"
echo 'ttyS0::respawn:/sbin/getty -L 115200 ttyS0 vt100' >> "$work/mnt/etc/inittab"
mkdir -p "$work/mnt/root/busylinux/pkgs" "$work/mnt/root/busylinux/tools" "$work/mnt/root/keys" "$work/mnt/etc/service/slowstop"
cp "$top/tools/update.sh" "$top/tools/lib.sh" "$top/tools/doctor" "$top/tools/claude-box" \
    "$top/tools/rollback" "$top/tools/dot" "$work/mnt/root/busylinux/tools/"
cp -R "$top/pkgs/busylinux-init" "$top/pkgs/libudev-zero" "$work/mnt/root/busylinux/pkgs/"
openssl genrsa -out "$work/mnt/root/keys/local.rsa" 2048 2>/dev/null
openssl rsa -in "$work/mnt/root/keys/local.rsa" -pubout \
    -out "$work/mnt/etc/apk/keys/local.rsa.pub" 2>/dev/null
cat > "$work/mnt/etc/service/slowstop/run" <<'EOF'
#!/bin/sh
touch /tmp/slowstop.up
trap 'rm -f /tmp/slowstop.up; sleep 3; echo "slowstop: stopped cleanly" > /dev/console; exit 0' TERM
while :; do sleep 1; done
EOF
chmod 755 "$work/mnt/etc/service/slowstop/run"
mkdir -p "$work/mnt/usr/local/bin"
cat > "$work/mnt/usr/local/bin/session-prog" <<'PROG'
#!/bin/sh
trap 'if [ -e /tmp/slowstop.up ]; then echo before; else echo after; fi > "$HOME/quit"; exit 0' TERM
while :; do sleep 1; done
PROG
chmod 755 "$work/mnt/usr/local/bin/session-prog"
umount "$work/mnt/boot" "$work/mnt"
losetup -d "$loop"
loop=''

ovmf=''
for f in /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_CODE.fd; do
    [ -f "$f" ] && [ -f "${f%CODE*}VARS${f#*CODE}" ] && ovmf=$f && break
done
[ -n "$ovmf" ] || { echo "boot-test: no OVMF firmware" >&2; exit 1; }
cp "${ovmf%CODE*}VARS${ovmf#*CODE}" "$work/vars.fd"
# The kernel is built for Zen 4: offer the guest every instruction there is.
accel=tcg cpu=max
[ -w /dev/kvm ] && accel=kvm cpu=host
truncate -s 64M "$work/usb.img"
mkfs.vfat -n BLTEST "$work/usb.img" > /dev/null
mkfifo "$work/serial.in" "$work/serial.out" "$work/mon.in" "$work/mon.out"
: > "$log"
qemu-system-x86_64 -nodefaults -display none -no-reboot \
    -machine q35,accel=$accel -cpu $cpu -m 1G -smp 2 \
    -drive if=pflash,format=raw,readonly=on,file="$ovmf" \
    -drive if=pflash,format=raw,file="$work/vars.fd" \
    -drive file="$work/disk.img",format=raw,if=virtio \
    -nic user,model=virtio-net-pci \
    -device qemu-xhci,id=xhci -audiodev none,id=snd0 \
    -drive if=none,id=usbstick,format=raw,file="$work/usb.img" \
    -chardev pipe,id=ser,path="$work/serial" -serial chardev:ser \
    -chardev pipe,id=mon,path="$work/mon" -mon chardev=mon,mode=readline &
qpid=$!
cat "$work/serial.out" >> "$log" &
cat "$work/mon.out" > /dev/null &

wait_for 'login: *$' 300 || fail "login prompt"
pass "UEFI, Limine and login prompt"
# The kernel mounts the root by partition name; rcS must still find and check it.
console | grep -q '^Checking /dev/vda2$' || fail "rcS did not check the root file system"
pass "root found and checked"
send root
wait_for '# *$' 30 || fail "root shell"
send 'stty -echo 2>/dev/null; export PS1="# "'
sleep 1

check firewall    'nft list chain inet filter input | grep -q "policy drop" && nft list chain inet filter input | grep -q "meta l4proto ipv6-icmp accept"'
check forward     'nft list chain inet filter forward | grep -q "policy drop"'
check dhcp        'for i in $(seq 60); do ip -4 addr show | grep -q "inet 10\.0\.2\." && break; sleep 1; done; ip -4 addr show | grep -q "inet 10\.0\.2\."'
check services    'for i in $(seq 10); do [ "$(for s in syslogd klogd crond acpid dhcp slowstop cpu; do sv status /etc/service/$s; done | grep -c "^run:")" = 7 ] && break; sleep 1; done; [ "$i" -lt 10 ]'
check esp         'grep -q " /boot vfat " /proc/mounts && [ -f /boot/vmlinuz-busylinux ]'
check cgroup2     'grep -q "^cgroup2 /sys/fs/cgroup " /proc/mounts'
check devfd       '[ -L /dev/fd ] && [ "$(echo fd-ok | cat /dev/stdin)" = fd-ok ] && [ -e /dev/fd/0 ]'
check tmp         'grep -q "^tmpfs /tmp tmpfs rw,nosuid,nodev" /proc/mounts'
check ntsync      '[ "$(stat -c %a /dev/ntsync)" = 666 ]'
check uinput      '[ "$(stat -c %G:%a /dev/uinput)" = input:660 ]'
check sysrq       '[ "$(cat /proc/sys/kernel/sysrq)" = 244 ]'
check ptrace      '[ "$(cat /proc/sys/kernel/yama/ptrace_scope)" = 2 ]'
check no-gnu      '! apk info -e gmp >/dev/null && ! apk info -e readline >/dev/null && nft -V | grep -q "json:.*yes"'
check syslog      'grep -q "udhcpc.*lease" /var/log/messages && ! pgrep -f "logger -t dhcp" >/dev/null'
check zram        'grep -q "^/dev/zram0 " /proc/swaps && [ "$(cat /proc/sys/vm/swappiness)" = 180 ]'
check rtprio      'grep -q "^Max realtime priority *95 *95 " /proc/$(pgrep -f "getty 38400 tty1" | head -n1)/limits'
check nofile      'grep -q "^Max open files *1024 *524288 " /proc/$(pgrep -f "getty 38400 tty1" | head -n1)/limits'
check map-count   '[ "$(cat /proc/sys/vm/max_map_count)" = 1048576 ]'
check mimalloc    'grep -q libmimalloc /proc/self/maps && grep -q libmimalloc /proc/$(pidof syslogd)/maps'
check io-uring    '[ "$(cat /proc/sys/kernel/io_uring_disabled)" = 2 ]'
check mmap-min    '[ "$(cat /proc/sys/vm/mmap_min_addr)" = 65536 ]'
check ipv6-privacy '[ "$(cat /proc/sys/net/ipv6/conf/eth0/addr_gen_mode)" = 3 ] && [ "$(cat /proc/sys/net/ipv6/conf/eth0/use_tempaddr)" = 2 ]'
check landlock    'dmesg | grep -q "landlock: Up and running"'
check mglru       '[ "$(cat /sys/kernel/mm/lru_gen/enabled)" != 0x0000 ]'
check mglru-ttl   '[ "$(cat /sys/kernel/mm/lru_gen/min_ttl_ms)" = 1000 ]'
check cfi         '[ "$(dmesg | grep -c "CFI failure")" = 0 ] && grep -q " __cfi_" /proc/kallsyms'
check bore        '[ "$(cat /proc/sys/kernel/sched_bore)" = 1 ]'
check bbr         '[ "$(cat /proc/sys/net/ipv4/tcp_congestion_control)" = bbr ] && [ "$(cat /proc/sys/net/core/default_qdisc)" = fq ]'
# sched_ext: off by default; the scx service runs what /etc/scx.conf names
# and stops it again; the config is put back as it was, so apk sees no edit.
check sched-ext   'c=/etc/scx.conf st=/sys/kernel/sched_ext/state ok=0; [ "$(cat $st)" = disabled ] && cp $c /tmp/scx.conf && sed -i "s/^SCHEDULER=.*/SCHEDULER=scx_simple/" $c && sv restart /etc/service/scx >/dev/null && for i in $(seq 30); do [ "$(cat $st)" = enabled ] && break; sleep 1; done; [ "$(cat /sys/kernel/sched_ext/root/ops 2>/dev/null)" = simple ] && ok=1; grep scx /var/log/messages | tail -n 5; cp /tmp/scx.conf $c; sv restart /etc/service/scx >/dev/null; for i in $(seq 10); do [ "$(cat $st)" = disabled ] && break; sleep 1; done; [ "$ok" = 1 ] && [ "$(cat $st)" = disabled ]'
check busybox-runit '[ "$(readlink /usr/sbin/runsvdir)" = ../bin/busybox-runit ] && ! apk info -e runit >/dev/null && sv status /etc/service/syslogd | grep -q "^run:"'
check setuid      '[ "$(find / -xdev -type f -perm -4000)" = /usr/bin/doas ]'
# Removing busybox-suid from an installed system breaks mount, su and the rest;
# the wiki's relinking brings them back without setuid.
check suid-removal 'apk add -q busybox-suid >/dev/null 2>&1 && apk del -q busybox-suid >/dev/null 2>&1 && for f in /bin/mount /bin/umount /bin/su /usr/bin/passwd /usr/bin/crontab /usr/bin/vlock /usr/bin/traceroute /usr/bin/traceroute6; do [ "$(readlink "$f")" = /bin/bbsuid ] && ln -sf /bin/busybox "$f"; [ -x "$f" ]; done && mount >/dev/null && [ "$(find / -xdev -type f -perm -4000)" = /usr/bin/doas ]'
check pinned      'grep -q "^v3 @busylinux " /etc/apk/repositories && grep -qx "busylinux-init@busylinux" /etc/apk/world'
check fail-closed 'nft flush ruleset && sv restart /etc/service/dhcp >/dev/null; sleep 3; grep -q "no firewall ruleset is loaded" /var/log/messages'
check reload      'nft -f /etc/nftables.conf && sv restart /etc/service/dhcp >/dev/null'
# A bridge sorts before eth0; DHCP must still go to the network card.
check dhcp-bridge 'ip link add br-test type bridge && ip link set br-test up && sv restart /etc/service/dhcp >/dev/null; sleep 2; pgrep -f "udhcpc .*-i eth0" >/dev/null && ! pgrep -f "udhcpc .*-i br-test" >/dev/null && ip link del br-test'
check libudev-zero 'apk add -q libudev-zero@busylinux >/dev/null 2>&1 && grep -q SOUND_INITIALIZED /usr/lib/libudev.so.1'
# mdevd: a hot-plugged sound card gets module and node.
check mdevd       'pidof mdevd >/dev/null'
echo 'device_add usb-audio,id=usbsnd,audiodev=snd0,bus=xhci.0' > "$work/mon.in"
check hotplug     'for i in $(seq 30); do [ -c /dev/snd/controlC0 ] && break; sleep 1; done; grep -q "^snd_usb_audio " /proc/modules && [ "$(stat -c %G:%a /dev/snd/controlC0)" = audio:660 ]'
limit=600
# In the build root: libudev-zero needs build-base, beside the installed libudev-zero.
check update      'b=$(apk list -I busylinux-init libudev-zero) && /root/busylinux/tools/update.sh --yes busylinux-init libudev-zero >/tmp/update.log 2>&1 && a=$(apk list -I busylinux-init libudev-zero) && [ "$(echo "$a" | wc -l)" = 2 ] && [ -z "$(printf "%s\n%s\n" "$a" "$b" | sort | uniq -d)" ] && ! apk info -e build-base || { tail -n 20 /tmp/update.log; false; }'
limit=90

# Packages built here must bring their libraries: each program must load.
send 'ok=0; apk add -q dwl@busylinux gammastep@busylinux pipemixer@busylinux cclip@busylinux lbsutils@busylinux busylinux-themes@busylinux >/tmp/desktop.log 2>&1 && ok=1; for t in themes/Colloid-Green-Dark-Gruvbox/gtk-3.0/gtk.css icons/Papirus-Gruvbox-Dark/16x16/places/folder.svg icons/Papirus-Gruvbox/48x48/places/folder.svg icons/Breeze-Gruvbox/cursors/left_ptr; do [ -e /usr/share/$t ] || { echo "$t: missing"; ok=0; }; done; for b in dwl gammastep pipemixer cclip cclipd file-manager viewer extract screenshot; do if ldd /usr/bin/$b 2>&1 | grep -qi error; then echo "$b: libraries missing"; ok=0; fi; done; [ "$ok" = 1 ] && printf "CHECK-%s\\n" desktop || tail -n 5 /tmp/desktop.log'
wait_for 'CHECK-desktop$' 600 || fail "desktop packages load"
pass "desktop packages load"

# dwl itself, with its patches and config.h: wlroots' headless backend, a session
# bus for the systray, and a font for the bar; it must stay up, serve Wayland,
# and leave cleanly on SIGTERM.
limit=300
check dwl         'apk add -q dbus font-dejavu "!dbus-daemon-launch-helper" >/dev/null 2>&1 && mkdir -p -m 700 /tmp/xdg && (XDG_RUNTIME_DIR=/tmp/xdg WLR_BACKENDS=headless WLR_RENDERER=pixman dbus-run-session -- sh -c "dwl; echo exit=\$? >/tmp/dwl.exit" >/tmp/dwl.log 2>&1 &) && sleep 10 && pidof dwl >/dev/null && ls /tmp/xdg/wayland-* >/dev/null && kill $(pidof dwl) && sleep 3 && grep -q "^exit=0$" /tmp/dwl.exit || { tail -n 20 /tmp/dwl.log; cat /tmp/dwl.exit; false; }'
limit=90
# claude-box as a normal user, on this kernel: confined to its directory, with
# bash as SHELL; with -i, apk add into its own system and not this one.
limit=300
check claude-box  'adduser -D boxtest >/dev/null 2>&1; apk add -q bubblewrap bash >/dev/null 2>&1 && install -m755 /root/busylinux/tools/claude-box /usr/local/bin/ && printf "#!/bin/sh\ntouch ok && ! touch /usr/x 2>/dev/null && [ \"\$SHELL\" = /bin/bash ] && [ -z \"\${LEAK:-}\" ] && [ ! -e /root/busylinux ]\n" > /usr/local/bin/boxcheck && chmod 755 /usr/local/bin/boxcheck && cd /home/boxtest && su boxtest -c "LEAK=1 CLAUDE_BOX_CMD=boxcheck claude-box" && [ -e ok ] && [ ! -e /usr/x ] && su boxtest -c "CLAUDE_BOX_CMD=sh claude-box -i -- -c \"apk add -q jq && jq --version\"" >/tmp/box.log 2>&1 && grep -q "^jq-" /tmp/box.log && ! command -v jq >/dev/null; s=$?; cd /; [ "$s" = 0 ] || { tail -n 10 /tmp/box.log; false; }'
limit=90
# Lockdown, from the kernel's configuration: root cannot change the running kernel.
check lockdown    'dmesg | grep -q "Kernel is locked down from Kernel configuration"'
# apk's hook keeps snapshots; rollback reads them, and apk's cache is on.
check snapshots   '[ -n "$(ls /var/lib/busylinux/snapshots)" ] && [ -L /etc/apk/cache ] && /root/busylinux/tools/rollback show 1 | grep -q "^Packages" && [ -z "$(grep "[=<>~]" /etc/apk/world)" ]'
# A USB stick: mounted under /media for plugdev, and unmounted once pulled out.
check plugdev     'grep -q "^plugdev:" /etc/group'
echo 'device_add usb-storage,drive=usbstick,id=stick,bus=xhci.0' > "$work/mon.in"
check claude-conf 'cd /home/boxtest && su boxtest -c "CLAUDE_CONFIG_DIR=cc CLAUDE_BOX_CMD=sh claude-box -- -c \"touch \\\$CLAUDE_CONFIG_DIR/x\""; s=$?; cd /; [ "$s" = 0 ] && [ -e /home/boxtest/cc/x ] && [ -e /home/boxtest/cc/.claude.json ]'
check automount   'for i in $(seq 30); do mountpoint -q /media/BLTEST && break; sleep 1; done; adduser -D usbtest >/dev/null 2>&1; addgroup usbtest plugdev && grep " /media/BLTEST vfat " /proc/mounts | grep -q "gid=$(grep "^plugdev:" /etc/group | cut -d: -f3)" && su usbtest -c "touch /media/BLTEST/written" && [ -e /media/BLTEST/written ]'
echo 'device_del stick' > "$work/mon.in"
check unmount     'for i in $(seq 30); do mountpoint -q /media/BLTEST || break; sleep 1; done; ! mountpoint -q /media/BLTEST && [ ! -e /media/BLTEST ]'
# DNS over TLS through unbound, and back to DHCP's servers.
limit=180
check dot         '/root/busylinux/tools/dot on >/tmp/dot.log 2>&1 && grep -qx "nameserver 127.0.0.1" /etc/resolv.conf && nslookup example.com >/dev/null && /root/busylinux/tools/dot off >>/tmp/dot.log 2>&1 && ! grep -q 127.0.0.1 /etc/resolv.conf && nslookup example.com >/dev/null || { cat /tmp/dot.log; false; }'
limit=90
# The test edited /etc/inittab, so updating busylinux-init left inittab.apk-new.
check apk-new     'grep -q "/etc/inittab.apk-new" /tmp/update.log'
# Only the line tools/dot adds: nothing to merge. With another edit: a warning.
check doctor-dot  'u=/etc/udhcpc/udhcpc.conf; mkdir -p /etc/udhcpc; [ ! -f $u ] || cp $u /tmp/udhcpc.bak; echo "#new" > $u.apk-new; printf "#new\nRESOLV_CONF=no # tools/dot\n" > $u; /root/busylinux/tools/doctor 2>/dev/null | grep -q "^ok .*udhcpc.conf.apk-new has nothing new" && echo "NO_DNS=eth1" >> $u && /root/busylinux/tools/doctor 2>/dev/null | grep -q "^WARN .*udhcpc.conf.apk-new"; s=$?; rm -f $u $u.apk-new; [ ! -f /tmp/udhcpc.bak ] || mv /tmp/udhcpc.bak $u; [ "$s" = 0 ]'
check doctor      '/root/busylinux/tools/doctor >/tmp/doctor.log 2>&1; grep -q "^WARN  /etc/inittab.apk-new" /tmp/doctor.log && [ "$(grep -c "^WARN" /tmp/doctor.log)" = "$(grep -c "^WARN.*apk-new" /tmp/doctor.log)" ] || { cat /tmp/doctor.log; false; }'

# A login's program, to be told to quit before the services stop.
check session     'adduser -D sesstest >/dev/null 2>&1; su sesstest -c "session-prog >/dev/null 2>&1 &"; sleep 1; [ -e /tmp/slowstop.up ] && ps -o user,args | grep -q "^sesstest .*session-prog"'

echo system_powerdown > "$work/mon.in"
i=0
while kill -0 "$qpid" 2>/dev/null && [ "$i" -lt 90 ]; do sleep 1; i=$((i + 1)); done
kill -0 "$qpid" 2>/dev/null && fail "power button: still running after 90 s"
qpid=''
console | grep -q 'Shutting down' || fail "power button: rcK never ran"
pass "power button"
console | grep -q 'slowstop: stopped cleanly' || fail "shutdown: services were not given time to stop"
pass "services stopped"
loop=$(losetup -fP --show "$work/disk.img")
q=$(debugfs -R "cat /home/sesstest/quit" "${loop}p2" 2>/dev/null)
losetup -d "$loop"
loop=''
[ "$q" = before ] || fail "shutdown: a login's program was told to quit ${q:-never}, not before the services"
pass "logins quit before services"
loop=$(losetup -fP --show "$work/disk.img")
if dumpe2fs -h "${loop}p2" 2>/dev/null | grep -q '^Filesystem features:.*needs_recovery'; then
    fail "shutdown: the root file system was left dirty"
fi
pass "clean root file system"
if console | grep -Eq '(crond|udhcpc|dbus-daemon)\[[0-9]+\]:'; then
    fail "services logged to the console instead of syslog"
fi
pass "quiet console"
echo "boot-test: all checks passed"

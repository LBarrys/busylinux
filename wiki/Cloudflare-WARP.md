# Cloudflare WARP

Cloudflare's own WARP client needs glibc and policy routing (`ip rule`
with fwmarks), and the kernel leaves policy routing out. But WARP is plain
WireGuard, which the kernel has. So BusyLinux uses:

- **`tools/warp-setup`**, a short `sh` script, to register an account and
  write a WireGuard profile, once, with Cloudflare's API over BusyBox `wget`;
- **`tools/warp`**, a short `sh` script, to bring the tunnel up and down
  with `wg` and BusyBox `ip` alone. No bash `wg-quick`, no daemon.

## Set up

```sh
tools/warp-setup          # through doas
doas warp on
wget -qO- https://www.cloudflare.com/cdn-cgi/trace | grep warp    # warp=on
doas warp off
```

`warp-setup`:

1. installs `wireguard-tools-wg` (`wg` alone, without `wg-quick` and bash);
2. registers a free account unless one exists: a new WireGuard key, one
   `POST` to `api.cloudflareclient.com`, and the reply kept in
   `/etc/wireguard/wgcf-account.toml`;
3. asks the API for the account's peer and addresses, and writes
   `/etc/wireguard/wgcf-profile.conf`, mode 600;
4. installs `tools/warp` as `/usr/sbin/warp`.

The files keep wgcf's names and format, which BusyLinux used before: an
account made with wgcf carries over, and `wgcf` still reads these.

The API is Cloudflare's app API, which is undocumented. Cloudflare turns away
clients that do not look like its Android app, so `warp-setup` sends the
app's version and headers, as wgcf does. If registering starts failing, take
the new values from wgcf's `cloudflare/api.go` (`ApiVersion` and
`DefaultHeaders`) and set `API`, `VERSION` and `AGENT` at the top of
`tools/warp-setup`.

### WARP+

```sh
tools/warp-setup YOUR-LICENSE-KEY
```

This binds the key to the account and writes the profile anew. Run it while
WARP is off. BusyBox `wget` cannot send the `PUT` this takes, so `curl` is
installed for that run alone.

## What `warp on` does

1. Creates a WireGuard interface `wgcf` from the profile, with MTU 1280
   (safe on any path, including PPPoE and mobile), and adds the profile's
   IPv4 and IPv6 addresses. With IPv6 disabled for new interfaces (the
   `30-no-ipv6.conf` workaround in [Troubleshooting](Troubleshooting.md)),
   it adds only the IPv4 one and says so.
2. Routes the WARP endpoint itself through your current default gateway, so
   the tunnel's own packets do not loop into the tunnel.
3. Routes `0.0.0.0/1` and `128.0.0.0/1` (and `::/1`, `8000::/1` for IPv6) into
   the tunnel. Two halves are more specific than the default route, so they
   win, and the default route stays as it is. When `udhcpc` renews the lease and
   replaces the default route, the tunnel is untouched.
4. Waits for Cloudflare to answer (a WireGuard handshake), up to 7 seconds on
   each WARP port: the one that answered last time (`/etc/wireguard/wgcf.port`),
   the profile's, then 2408, 500, 1701 and 4500 (`WARP_PORTS`). Some networks
   block or drop 2408. If no port answers, it takes the tunnel down again and
   says so, rather than leave every page loading forever.
5. Saves `/etc/resolv.conf`, points it at Cloudflare's resolvers, and makes it
   immutable (`chattr +i`), so a DHCP renewal cannot put your ISP's DNS back.

`warp off` reverses all of it and restores `resolv.conf`, also after a reboot
left WARP's DNS locked in place (`doctor` warns then). `warp status` shows
`wg show wgcf`, with a warning when there has been no handshake: then nothing
goes through, and `warp off`, `warp on` tries the ports again. When no port
answers at all, the account may be gone on Cloudflare's side:
`doas tools/warp-setup` registers a new one.

## Limits

- **Not a kill switch.** If the tunnel drops, traffic goes out directly. For
  a kill switch, add an nftables rule that drops output not to the endpoint
  and not via `wgcf`.
- **No split tunnelling**: everything goes through it.
- **Speed**: WARP's free tier was about as fast as no WARP here (about 200 Mbit/s
  on, 170 off). Your result depends on the nearest Cloudflare location.
- Cloudflare sees all your traffic instead of your ISP. That is the trade.

## Start it at boot

Give it a runit service. `/etc/service/warp/run` (mode 755) waits for a
default route, brings the tunnel up, then stays, so `sv down` can end it:

```sh
#!/bin/sh
exec 2>&1
ip route show default | grep -q . || exec sleep 5
warp on || exec sleep 30
exec sleep 2147483647
```

and `/etc/service/warp/finish` (mode 755) takes it down again:

```sh
#!/bin/sh
if ip link show wgcf > /dev/null 2>&1; then warp off; fi
```

`doas sv down /etc/service/warp` turns it off until you `sv up` it.

Setup (new adsbexchange guest)
==============================

The guest is a Debian trixie rootfs unpacked at activation time. It starts
EMPTY: feedclient, mlat-client and the stats poster are NOT in the image —
the installer sets them up.

Before re-creating the guest (i.e. after deleting /var/lib/machines/adsbexchange,
which is what forces a fresh unpack on the next switch), copy the feeder
identity and config to a safe place on the host:

  /usr/local/share/adsbexchange/adsbx-uuid        (feeder identity — keep!)
  /etc/default/adsbexchange                        (feed + MLAT config)
  /lib/systemd/system/adsbexchange-feed.service
  /lib/systemd/system/adsbexchange-mlat.service
  /etc/systemd/system/adsbexchange-stats.service

Then install (standard upstream installer):

  sudo machinectl shell adsbexchange
  curl -L -o /tmp/axfeed.sh https://adsbexchange.com/feed.sh
  apt install -y pkg-config     # needed for the readsb build
  bash /tmp/axfeed.sh

Notes
=====

- NB — if setting up a NEW env, copy the old adsbx-uuid into place BEFORE
  running setup. The installer keeps any valid UUID it finds; a missing one
  gets regenerated, which loses the feeder identity on the sync map and stats.

- pkg-config: upstream's readsb Makefile links ncurses via
  `pkg-config --libs ncurses`, but the installer never installs pkg-config.
  Without it the build fails at the link step with undefined `initscr`/`stdscr`
  references. Installing it is the standard fix — the upstream install works on
  trixie with it; no fork or patch is needed. If the standard install fails for
  a reason other than a missing system dependency, the fork fallback is
  icalder/feedclient @ readsb-makefile-updates (readsb Makefile hard-codes
  -lncurses), documented in the adsbexchange repo's README.md.

- The whiptail installer asks for the lat/long/altitude/feeder-name — enter
  the same values as the previous installation (51.87696, -2.20132, 27m,
  icalder-egbj) so /etc/default/adsbexchange matches the old one.

- The freshly-built feed service comes up automatically; verification:
  - inside the guest: systemctl status adsbexchange-feed adsbexchange-mlat
  - data: ls -la /run/adsbexchange-feed/ (aircraft.json updates)
  - URLs: https://adsbexchange.com/myip/
           MLAT map: https://map.adsbexchange.com/mlat-map/
           MLAT region 21 sync details: https://map.adsbexchange.com/sync/21
           My MLAT sync details: https://map.adsbexchange.com/sync/feeder.html?21&icalder-egbj

Also install the stats package (separate installer, non-interactive):

  curl -L -o /tmp/axstats.sh https://adsbexchange.com/stats.sh
  bash /tmp/axstats.sh

then:

  adsbexchange-showurl

Update procedure
================

Updates use the official upstream update script (same pattern as the install):

  sudo machinectl shell adsbexchange
  curl -L -o /tmp/axupdate.sh https://www.adsbexchange.com/feed-update.sh
  sudo bash /tmp/axupdate.sh

What it actually does:

- re-fetches the feedclient repo and the readsb/mlat-client git trees, installs
  the current upstream packages, then:
  - reinstalls mlat-client only if the upstream hash changed, the venv's
    mlat-client is broken (missing shebang), or the service is down — otherwise
    it prints "mlat-client already installed, git hash: <hash>" and skips.
  - rebuilds readsb only if the upstream hash changed, the installed
    feed-adsbx fails its `-V` check, or the feed service is down — otherwise it
    prints "Feed client already installed, git hash: <hash>" and skips.
- runs `make` for readsb — the same pkg-config gap applies on trixie: install
  pkg-config first. If the build fails, the script aborts and the feed service
  keeps running the existing binary.
- restarts and verifies both services — if feed or mlat (when enabled) isn't
  active after the restart, the script prints the failure and aborts.

Add the word `reinstall` as the first argument (e.g. `sudo bash /tmp/axupdate.sh reinstall`)
to force a full rebuild of both components (skips the already-installed shortcuts) —
useful after fixing a build environment or when a service is in an unknown state.

Not covered by this procedure: the stats poster. adsbexchange-stats (json-status)
is not self-updating and is not touched by feed-update.sh. To (re)install/update
it, rerun the stats installer (https://adsbexchange.com/stats.sh).

Trust note: this downloads and executes a script from adsbexchange.com with root
privileges, exactly like the installer itself. The only lever you have is whether
you trust that domain — pinning is not currently possible. If you don't want to
run it, the equivalent flow is: clone feedclient separately, read the diff, and
install the parts you trust.

Keeping the Debian base up to date
==================================

The guest is intentionally not automated: root-only, no user accounts, no
host-listening services, and all listeners are localhost — so there is no
inbound surface to patch, and `apt upgrade` churn would just restart services
you don't want churning. Keep it manual and occasional instead (a few times a
year is sensible):

  sudo machinectl shell adsbexchange
  apt-get update && apt list --upgradable

If anything comes up, apply it and restart the services:

  apt-get upgrade -y
  systemctl restart adsbexchange-feed adsbexchange-mlat adsbexchange-stats

A full rebuild of the guest (deleting /var/lib/machines/adsbexchange and
re-installing) refreshes the base image — do that when a major Debian release
lands rather than chasing a point release inside the guest.

Note this covers the Debian base only. The feed/MLAT binaries themselves track
upstream via the Update procedure above — that is the freshness surface that
matters; the Debian base does not need to churn with it.

Host-side checks (from nixos-3a):
  systemctl is-active fr24feed dump1090-fa nginx systemd-nspawn@adsbexchange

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

Host-side checks (from nixos-3a):
  systemctl is-active fr24feed dump1090-fa nginx systemd-nspawn@adsbexchange

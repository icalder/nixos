# Reclaim disk from superseded k3s version payloads.
#
# Every k3s version that runs on a node extracts ~289 MB of binaries into
# /var/lib/rancher/k3s/data/<hash>/, and k3s never removes the old ones --
# upstream has confirmed there is no GC for this directory (k3s-io/k3s#716,
# #1905, and the maintainer comment in #1976: "we don't ever clean up old
# data directories"). On a host that auto-upgrades, one payload accumulates
# per k3s bump. rpi4-1 had 27 of them -- 7.2 GB, a quarter of its 30 GB SD
# card -- after roughly two years of weekly upgrades.
#
# Only the directory behind the `current` symlink is in use; `previous`,
# when k3s has one (it maintains both symlinks across upgrades), is kept as
# a one-cycle rollback cushion. Deleting the rest is also the documented
# recovery path when extraction goes wrong: k3s re-extracts a missing
# payload on demand, so even rolling the nix generation back self-heals.
#
# The name filter is load-bearing, not belt-and-braces. On 2026-12-16 an
# earlier unfiltered variant of this loop, run by hand while testing, deleted
# everything in the data dir except the current payload -- including `cni/`,
# the stable CNI plugin dir that containerd's `bin_dirs` points at. Both
# nodes then silently refused every new pod sandbox ("failed to find plugin
# flannel") for a day while staying Ready and keeping running pods alive.
# Nothing re-creates that dir: upstream's extract() in cmd/k3s/main.go builds
# `cni/` only when it unpacks a NEW payload and returns early whenever
# `<hash>/bin/k3s` already exists, so the damage cannot self-heal until the
# next k3s version bump. The 64-char-hex filter below makes the same mistake
# structurally impossible.
#
# Upstream writes absolute symlink targets (extract() calls
# os.Symlink with a joined-absolute path); the fleet's relative `current`
# targets are leftovers of the manual repair above. The script strips
# directory components before comparing so both shapes work, and refuses to
# run at all unless `current` resolves to a bare 64-char lowercase hash, the
# shape of a version payload. That same filter excludes `cni`, the symlinks
# themselves, and `<hash>-tmp` staging directories, so the cleanup can never
# touch anything k3s did not create as a version payload.
#
# Inert unless services.k3s is enabled, so importing it on a host that does
# not run k3s is harmless.
{ config, lib, ... }:
let
  inherit (lib) mkIf;
in
{
  config = mkIf config.services.k3s.enable {
    systemd.services.k3s-data-cleanup = {
      description = "Remove superseded k3s version payloads from the data directory";

      # Ordering only, not a Wants: the name filter already excludes k3s's
      # `<hash>-tmp` staging directories, so this just keeps the run out of
      # the extraction window without force-starting k3s if it is down.
      after = [ "k3s.service" ];

      serviceConfig = {
        Type = "oneshot";
        ProtectSystem = "strict";
        ReadWritePaths = [ "/var/lib/rancher/k3s/data" ];
        NoNewPrivileges = true;
        PrivateTmp = true;
      };

      # No need to stop k3s around the cleanup: it only ever unlinks
      # directories nothing references, and the running k3s holds its own
      # payload via its executable path.
      script = ''
        set -eu

        # Assumes the default data directory. Neither k3s host passes
        # --data-dir / K3S_DATA_DIR today, and the NixOS rancher module
        # offers no option to change it; revisit if that ever changes.
        dataDir=/var/lib/rancher/k3s/data
        if ! cd "$dataDir"; then
          echo "$dataDir absent; nothing to clean"
          exit 0
        fi

        current=$(readlink current 2>/dev/null || true)
        previous=$(readlink previous 2>/dev/null || true)
        # Strip any directory component so absolute and relative symlink
        # targets both compare equal to the loop's bare names.
        current=''${current##*/}
        previous=''${previous##*/}

        # The active payload must be protected exactly. A target that is not
        # a bare 64-char lowercase hash means the layout changed under us;
        # skip rather than guess and delete the wrong directory.
        case "$current" in
          *[!0-9a-f]*)
            echo "unexpected current target '$current'; skipping"
            exit 0
            ;;
        esac
        if [ "''${#current}" -ne 64 ]; then
          echo "unexpected current target '$current'; skipping"
          exit 0
        fi

        # A missing or unexpected `previous` simply protects nothing extra.
        case "$previous" in
          *[!0-9a-f]*) previous= ;;
        esac

        removed=0
        for d in */; do
          h="''${d%/}"
          [ "''${#h}" -eq 64 ] || continue
          case "$h" in
            *[!0-9a-f]*) continue ;;
          esac
          if [ "$h" = "$current" ] || [ "$h" = "$previous" ]; then
            continue
          fi
          echo "removing $h"
          rm -rf -- "$h"
          removed=$((removed + 1))
        done
        echo "removed $removed superseded k3s version payload(s)"
      '';
    };

    systemd.timers.k3s-data-cleanup = {
      wantedBy = [ "timers.target" ];
      partOf = [ "k3s-data-cleanup.service" ];
      timerConfig = {
        # Monday morning: after Sunday's auto-upgrade (which is what adds a
        # new payload) and the Monday 00:00 nix garbage collection.
        OnCalendar = "Mon *-*-* 04:00:00";
        RandomizedDelaySec = "30min";
        Persistent = true;
      };
    };
  };
}
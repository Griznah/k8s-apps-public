***REMOVED***!/usr/bin/env bash
***REMOVED*** Mint a WireGuard client config for the cluster WireGuard server and update
***REMOVED*** the GitOps manifests -- no cluster access needed (server pubkey is derived
***REMOVED*** from the SOPS-encrypted server key).
***REMOVED***
***REMOVED*** Usage: ./add-client.sh <friendly-name> <last-octet> [--replace <old-name>]
***REMOVED***   e.g. ./add-client.sh bombom-s22 100 --replace bombom-s22
set -euo pipefail
cd "$(dirname "$0")"

usage() {
  echo "Usage: $0 <friendly-name> <last-octet> [--replace <old-name>]" >&2
  exit 1
}

[ "$***REMOVED***" -ge 2 ] || usage

NAME=$1
OCTET=$2
REPLACE_MODE=0
OLD=""

shift 2
while [ "$***REMOVED***" -gt 0 ]; do
  case "$1" in
    --replace)
      [ "$***REMOVED***" -ge 2 ] && [ -n "$2" ] || usage
      REPLACE_MODE=1
      OLD=$2
      shift 2
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage
      ;;
  esac
done

[ -n "$NAME" ] || usage
if ! [[ "$OCTET" =~ ^[0-9]+$ ]] || [ "$OCTET" -lt 1 ] || [ "$OCTET" -gt 254 ]; then
  echo "Invalid last octet '$OCTET': expected integer between 1 and 254" >&2
  exit 1
fi

NET=10.34.0
IP=$NET.$OCTET   ***REMOVED*** var split so the scrubbed prefix never appears literally in this file

for cmd in wg qrencode sops; do
  command -v "$cmd" >/dev/null || { echo "Missing required command: $cmd" >&2; exit 1; }
done

PRIV=$(wg genkey)
PUB=$(printf '%s' "$PRIV" | wg pubkey)

SRV_PRIV=$(sops -d secrets/secret.yaml | sed -n 's/^    privatekey: //p' | head -n 1)
[ -n "$SRV_PRIV" ] || { echo "Failed to extract server privatekey from secrets/secret.yaml" >&2; exit 1; }
SRV_PUB=$(printf '%s' "$SRV_PRIV" | base64 -d | wg pubkey)

CLIENT_CONF=$(
  printf '[Interface]\nPrivateKey = %s\nAddress = %s/32\nDNS = 10.0.10.200, 10.0.10.201\n\n[Peer]\nPublicKey = %s\nAllowedIPs = 0.0.0.0/0\nEndpoint = example.com:53\nPersistentKeepalive = 25\n' \
    "$PRIV" "$IP" "$SRV_PUB"
)

***REMOVED*** --- 1. SOPS-encrypted archive first (before mutating GitOps manifests) ----
mkdir -p secrets/clients
ARCHIVE="secrets/clients/$NAME.yaml"
{
  printf 'data:\n  %s.conf: |\n' "$NAME"
  printf '%s\n' "$CLIENT_CONF" | sed 's/^/    /'
} > "$ARCHIVE"
sops -e -i "$ARCHIVE"

***REMOVED*** --- 2. wg-config.yaml peer block -----------------------------------------
WG_FILE="resources/wg-config.yaml"
WG_TMP=$(mktemp "${WG_FILE}.XXXXXX")
trap 'rm -f "$WG_TMP" "${VALUES_TMP:-}"' EXIT

OLD_COMMENT="    ***REMOVED*** friendly_name = $OLD" \
NEW_NAME="$NAME" \
NEW_PUB="$PUB" \
NEW_IP="$IP" \
REPLACE_MODE="$REPLACE_MODE" \
awk '
  BEGIN {
    rm = (ENVIRON["REPLACE_MODE"] + 0)
    old_comment = ENVIRON["OLD_COMMENT"]
    new_name = ENVIRON["NEW_NAME"]
    new_pub = ENVIRON["NEW_PUB"]
    new_ip = ENVIRON["NEW_IP"]
  }
  { lines[NR] = $0 }
  END {
    if (rm == 1 && old_comment != "    ***REMOVED*** friendly_name = ") {
      for (i = 1; i <= NR; i++) {
        if (lines[i] == old_comment) {
          if (i > 1 && lines[i - 1] ~ /^[[:space:]]*\[Peer\][[:space:]]*$/) drop[i - 1] = 1
          drop[i] = 1
          if (i + 1 <= NR) drop[i + 1] = 1
          if (i + 2 <= NR) drop[i + 2] = 1
        }
      }
    }
    for (i = 1; i <= NR; i++) {
      if (!drop[i]) print lines[i]
    }
    printf "\n    [Peer]\n    ***REMOVED*** friendly_name = %s\n    PublicKey = %s\n    AllowedIPs = %s/32\n", new_name, new_pub, new_ip
  }
' "$WG_FILE" > "$WG_TMP"
mv "$WG_TMP" "$WG_FILE"

***REMOVED*** --- 3. values.yaml clients list -------------------------------------------
VALUES_FILE="values.yaml"
grep -q '^      AllowedIPs' "$VALUES_FILE" || { echo "no AllowedIPs entries found in $VALUES_FILE" >&2; exit 1; }

VALUES_TMP=$(mktemp "${VALUES_FILE}.XXXXXX")

OLD_FRIENDLY="    - FriendlyName: $OLD" \
NEW_NAME="$NAME" \
NEW_PUB="$PUB" \
NEW_IP="$IP" \
REPLACE_MODE="$REPLACE_MODE" \
awk '
  BEGIN {
    rm = (ENVIRON["REPLACE_MODE"] + 0)
    old_friendly = ENVIRON["OLD_FRIENDLY"]
    e1 = "    - FriendlyName: " ENVIRON["NEW_NAME"]
    e2 = "      PublicKey: " ENVIRON["NEW_PUB"]
    e3 = "      AllowedIPs: " ENVIRON["NEW_IP"] "/32"
  }
  { lines[NR] = $0 }
  END {
    if (rm == 1 && old_friendly != "    - FriendlyName: ") {
      for (i = 1; i <= NR; i++) {
        if (lines[i] == old_friendly) {
          drop[i] = 1
          if (i + 1 <= NR) drop[i + 1] = 1
          if (i + 2 <= NR) drop[i + 2] = 1
        }
      }
    }

    last_allowed = 0
    for (i = 1; i <= NR; i++) {
      if (!drop[i] && lines[i] ~ /^      AllowedIPs/) {
        last_allowed = i
      }
    }
    if (last_allowed == 0) {
      print "no AllowedIPs entries remaining in values.yaml" > "/dev/stderr"
      exit 1
    }

    for (i = 1; i <= NR; i++) {
      if (!drop[i]) {
        print lines[i]
        if (i == last_allowed) {
          print e1
          print e2
          print e3
        }
      }
    }
  }
' "$VALUES_FILE" > "$VALUES_TMP"
mv "$VALUES_TMP" "$VALUES_FILE"

***REMOVED*** --- 4. QR ------------------------------------------------------------------
TMP=$(mktemp /tmp/wg-client-XXXXXX.conf)
chmod 600 "$TMP"
printf '%s\n' "$CLIENT_CONF" > "$TMP"

echo "== peer '$NAME' ($IP) written to $WG_FILE + $VALUES_FILE"
echo "== client config archived (SOPS): $ARCHIVE"
echo "== plaintext copy (delete after import): $TMP"
echo
printf '%s\n' "$CLIENT_CONF" | qrencode -t ansiutf8
echo
echo "Next steps:"
echo "  1. commit+push: detect-secrets baseline may need merge for $ARCHIVE"
echo "  2. argocd app sync wireguard-system"
echo "  3. kubectl -n wireguard-system rollout restart deploy/wireguard-wireguard"
echo "     (seconds of tunnel downtime for ALL clients)"

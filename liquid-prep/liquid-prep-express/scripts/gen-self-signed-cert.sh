#!/usr/bin/env bash
# Generate a self-signed TLS key/cert pair for the Liquid Prep Express server.
#
# The server (src/server.ts) reads, by default:
#   star_liquid-prep_org.key / star_liquid-prep_org.crt
# in its working directory (normally this package's root). Those filenames are
# covered by the repo .gitignore (*.key, *.crt) — do not commit the outputs.
#
# Usage:
#   ./scripts/gen-self-signed-cert.sh
#   CERT_CN=local.liquid-prep.org CERT_DAYS=825 ./scripts/gen-self-signed-cert.sh
#   FORCE=1 ./scripts/gen-self-signed-cert.sh        # overwrite existing files
#
# Environment overrides:
#   CERT_CN    Common Name / primary DNS name (default: local.liquid-prep.org,
#              matching the /etc/hosts entry documented in ../README.md)
#   CERT_DAYS  Validity in days (default: 365)
#   CERT_DIR   Output directory (default: the express package root, i.e. the
#              parent of this script's directory)
#   KEY_FILE   Key filename (default: star_liquid-prep_org.key)
#   CERT_FILE  Cert filename (default: star_liquid-prep_org.crt)
#   FORCE=1    Overwrite existing key/cert instead of refusing
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CERT_DIR="${CERT_DIR:-$(dirname "$SCRIPT_DIR")}"
CERT_CN="${CERT_CN:-local.liquid-prep.org}"
CERT_DAYS="${CERT_DAYS:-365}"
KEY_FILE="${KEY_FILE:-star_liquid-prep_org.key}"
CERT_FILE="${CERT_FILE:-star_liquid-prep_org.crt}"
KEY_PATH="$CERT_DIR/$KEY_FILE"
CERT_PATH="$CERT_DIR/$CERT_FILE"

command -v openssl >/dev/null 2>&1 || { echo "ERROR: openssl is required but was not found in PATH" >&2; exit 1; }

if [ "${FORCE:-0}" != "1" ] && { [ -e "$KEY_PATH" ] || [ -e "$CERT_PATH" ]; }; then
  echo "ERROR: $KEY_PATH and/or $CERT_PATH already exist; refusing to overwrite." >&2
  echo "Re-run with FORCE=1 to replace them (e.g. when your current cert has expired)." >&2
  exit 1
fi

mkdir -p "$CERT_DIR"

# SAN covers the documented local name plus localhost so both
# https://local.liquid-prep.org:<port> and https://localhost:<port> work.
openssl req -x509 -newkey rsa:2048 -nodes \
  -keyout "$KEY_PATH" \
  -out "$CERT_PATH" \
  -days "$CERT_DAYS" \
  -subj "/CN=$CERT_CN" \
  -addext "subjectAltName=DNS:$CERT_CN,DNS:localhost,IP:127.0.0.1"

chmod 600 "$KEY_PATH"
chmod 644 "$CERT_PATH"

echo "Wrote $KEY_PATH"
echo "Wrote $CERT_PATH"
echo "These files are git-ignored; mount or copy them into the container at"
echo "runtime (or set TLS_KEY_PATH / TLS_CERT_PATH) — do not commit them or"
echo "bake them into a Docker image."

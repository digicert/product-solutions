#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")"
mvn clean package -s settings.xml

archive="tlm-plugin-akamai-cps-delivery-0.1.0-SNAPSHOT.zip"
if command -v sha256sum >/dev/null 2>&1; then
    (cd plugin-dist && sha256sum "$archive" > checksums)
elif command -v shasum >/dev/null 2>&1; then
    (cd plugin-dist && shasum -a 256 "$archive" > checksums)
else
    echo "ERROR: sha256sum or shasum is required" >&2
    exit 1
fi

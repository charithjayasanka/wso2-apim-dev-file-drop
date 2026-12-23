#!/usr/bin/env bash
# Adds the script-mediator class allow-list to <APIM_HOME>/repository/conf/deployment.toml.
# Usage: scripts/1-configure.sh /path/to/wso2am-4.7.0
set -euo pipefail
HOME_DIR="${1:?usage: $0 <APIM_HOME>}"
CONF="$HOME_DIR/repository/conf/deployment.toml"
HERE="$(cd "$(dirname "$0")/.." && pwd)"
[ -f "$CONF" ] || { echo "ERROR: $CONF not found"; exit 1; }
if grep -q "limit_java_class_access_in_scripts" "$CONF"; then
  echo "Allow-list already present in $CONF. Nothing to do."; exit 0
fi
if grep -q '^\[synapse_properties\]' "$CONF"; then
  echo "Your deployment.toml already has a [synapse_properties] section."
  echo "Add this line inside it yourself (a second section header would break the file):"
  grep "limit_java" "$HERE/config/deployment-toml-snippet.toml"; exit 1
fi
cp "$CONF" "$CONF.bak.$(date +%s)"
printf '\n' >> "$CONF"; grep -v '^#' "$HERE/config/deployment-toml-snippet.toml" >> "$CONF"
echo "Updated $CONF (backup saved next to it). Restart APIM now."

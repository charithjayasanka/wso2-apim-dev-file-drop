#!/usr/bin/env bash
# Removes the API and the policy created by 2-deploy-api.sh. Leaves deployment.toml alone.
set -euo pipefail
cd "$(dirname "$0")/.."; . scripts/common.sh
get_token
AID=$(api "$PUB/apis?query=name:$API_NAME" | jget '[a["id"] for a in d["list"] if a["name"]=="'"$API_NAME"'" and a["version"]=="'"$API_VERSION"'"][0]' 2>/dev/null) || { echo "API not found, skipping"; AID=""; }
if [ -n "$AID" ]; then
  for R in $(api "$PUB/apis/$AID/revisions" | jget '" ".join(r["id"] for r in d["list"])'); do
    api -o /dev/null -X POST -H 'Content-Type: application/json' -d '[{"name":"Default","vhost":"'"$VHOST"'"}]' "$PUB/apis/$AID/undeploy-revision?revisionId=$R" || true
  done
  for A in Deprecate Retire; do api -o /dev/null -X POST "$PUB/apis/change-lifecycle?apiId=$AID&action=$A" || true; done
  for R in $(api "$PUB/apis/$AID/revisions" | jget '" ".join(r["id"] for r in d["list"])'); do api -o /dev/null -X DELETE "$PUB/apis/$AID/revisions/$R" || true; done
  echo "delete api: HTTP $(api -o /dev/null -w '%{http_code}' -X DELETE "$PUB/apis/$AID")"
fi
PID=$(api "$PUB/operation-policies?limit=100" | jget '[p["id"] for p in d["list"] if p["name"]=="'"$POLICY_NAME"'"][0]' 2>/dev/null) || PID=""
[ -n "$PID" ] && echo "delete policy: HTTP $(api -o /dev/null -w '%{http_code}' -X DELETE "$PUB/operation-policies/$PID")" || echo "policy not found, skipping"

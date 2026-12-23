#!/usr/bin/env bash
# Creates the policy and the API, deploys a revision and publishes it.
# Secured by default (OAuth2). Use OPEN=1 for a quick no-auth test on a throwaway box.
set -euo pipefail
cd "$(dirname "$0")/.."; . scripts/common.sh
get_token
AUTH="Application & Application User"; [ "${OPEN:-0}" = "1" ] && AUTH="None"

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
sed "s/\"name\":\"file-store\"/\"name\":\"$POLICY_NAME\"/" policy/policy-spec.json > "$TMP/spec.json"
P=$(api -F policySpecFile=@"$TMP/spec.json" -F synapsePolicyDefinitionFile=@policy/file-store.j2 "$PUB/operation-policies")
PID=$(echo "$P" | jget 'd["id"]' 2>/dev/null) || { echo "ERROR creating policy (does '$POLICY_NAME' already exist? set POLICY_NAME or run uninstall): $P"; exit 1; }
echo "policy created: $POLICY_NAME ($PID)"

OP='{"policyName":"'$POLICY_NAME'","policyVersion":"v1","policyId":"'$PID'","parameters":{}}'
cat > "$TMP/api.json" <<J
{"name":"$API_NAME","context":"$API_CONTEXT","version":"$API_VERSION","type":"HTTP",
 "endpointConfig":{"endpoint_type":"http","production_endpoints":{"url":"http://localhost:9999"},"sandbox_endpoints":{"url":"http://localhost:9999"}},
 "policies":["Unlimited"],"operations":[
 {"target":"/{name}","verb":"POST","authType":"$AUTH","throttlingPolicy":"Unlimited","operationPolicies":{"request":[$OP],"response":[],"fault":[]}},
 {"target":"/{name}","verb":"GET","authType":"$AUTH","throttlingPolicy":"Unlimited","operationPolicies":{"request":[$OP],"response":[],"fault":[]}}]}
J
A=$(api -H 'Content-Type: application/json' -d @"$TMP/api.json" "$PUB/apis")
AID=$(echo "$A" | jget 'd["id"]' 2>/dev/null) || { echo "ERROR creating API: $A"; exit 1; }
echo "api created: $AID"
RV=$(api -H 'Content-Type: application/json' -d '{"description":"file drop"}' "$PUB/apis/$AID/revisions" | jget 'd["id"]')
CODE=$(api -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' \
  -d '[{"name":"Default","vhost":"'"$VHOST"'","displayOnDevportal":true}]' "$PUB/apis/$AID/deploy-revision?revisionId=$RV")
echo "deploy revision: HTTP $CODE"
CODE=$(api -o /dev/null -w '%{http_code}' -X POST "$PUB/apis/change-lifecycle?apiId=$AID&action=Publish")
echo "publish: HTTP $CODE"
echo; echo "Ready: https://$APIM_HOST:$GATEWAY_PORT${API_CONTEXT}/${API_VERSION}/<name>   (auth: $AUTH)"
echo "Wait ~30 s for the gateway to pick up the revision, then run scripts/3-test.sh"

# Shared settings. Override any of these with environment variables.
: "${APIM_HOST:=localhost}"
: "${PUBLISHER_PORT:=9443}"
: "${GATEWAY_PORT:=8243}"
: "${ADMIN_USER:=admin}"
: "${ADMIN_PASS:=admin}"
: "${POLICY_NAME:=file-store}"
: "${API_NAME:=FileStore}"
: "${API_CONTEXT:=/files}"
: "${API_VERSION:=1.0.0}"
: "${VHOST:=$APIM_HOST}"
H="https://${APIM_HOST}:${PUBLISHER_PORT}"
PUB="$H/api/am/publisher/v4"

need() { command -v "$1" >/dev/null 2>&1 || { echo "ERROR: '$1' is required" >&2; exit 1; }; }
need curl; need python3
jget() { python3 -c "import sys,json; d=json.load(sys.stdin); print($1)"; }

get_token() {
  local r cid cs
  r=$(curl -sk -u "$ADMIN_USER:$ADMIN_PASS" -H 'Content-Type: application/json' \
      -d '{"clientName":"file-drop-'$RANDOM'","owner":"'"$ADMIN_USER"'","grantType":"password refresh_token","saasApp":true}' \
      "$H/client-registration/v0.17/register")
  cid=$(echo "$r" | jget 'd["clientId"]' 2>/dev/null) || { echo "ERROR: client registration failed: $r" >&2; exit 1; }
  cs=$(echo "$r" | jget 'd["clientSecret"]')
  TOKEN=$(curl -sk -u "$cid:$cs" \
      -d "grant_type=password&username=$ADMIN_USER&password=$ADMIN_PASS&scope=apim:api_create apim:api_publish apim:api_view apim:api_delete apim:common_operation_policy_manage apim:common_operation_policy_view" \
      "$H/oauth2/token" | jget 'd["access_token"]' 2>/dev/null) || { echo "ERROR: could not get a token. Check ADMIN_USER/ADMIN_PASS and that APIM is up on $H" >&2; exit 1; }
}
api() { curl -sk -H "Authorization: Bearer $TOKEN" "$@"; }

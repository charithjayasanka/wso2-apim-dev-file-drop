#!/usr/bin/env bash
# Round-trip test: upload (form-data, raw binary, JSON base64), download, compare SHA-256, tail a log.
# Secured API: TOKEN=<access token> scripts/3-test.sh      Open API: just run it.
set -euo pipefail
cd "$(dirname "$0")/.."; . scripts/common.sh
BASE="https://$APIM_HOST:$GATEWAY_PORT${API_CONTEXT}/${API_VERSION}"
AUTHH=(); [ -n "${TOKEN:-}" ] && AUTHH=(-H "Authorization: Bearer $TOKEN")
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
head -c 50000 /dev/urandom > "$T/src.bin"
sha() { python3 -c "import hashlib,sys;print(hashlib.sha256(open(sys.argv[1],'rb').read()).hexdigest()[:16])" "$1"; }
SRC=$(sha "$T/src.bin"); echo "source sha: $SRC"; FAIL=0
fetch() { curl -sk ${AUTHH[@]+"${AUTHH[@]}"} "$BASE/$1$2" | python3 -c "import sys,json,base64;d=json.load(sys.stdin);open('$T/out.bin','wb').write(base64.b64decode(d['data']))"; }
check() { local got; got=$(sha "$T/out.bin" 2>/dev/null || echo none); [ "$got" = "$SRC" ] && echo "PASS  $1" || { echo "FAIL  $1 (got $got)"; FAIL=1; }; }

curl -sk ${AUTHH[@]+"${AUTHH[@]}"} -X POST "$BASE/t-form.bin" -F "file=@$T/src.bin" >/dev/null; fetch t-form.bin ""; check "form-data upload + download"
curl -sk ${AUTHH[@]+"${AUTHH[@]}"} -X POST "$BASE/t-raw.bin" -H 'Content-Type: application/octet-stream' --data-binary @"$T/src.bin" >/dev/null; fetch t-raw.bin ""; check "raw binary upload + download"
python3 -c "import base64,json;print(json.dumps({'data':base64.b64encode(open('$T/src.bin','rb').read()).decode()}))" > "$T/j.json"
curl -sk ${AUTHH[@]+"${AUTHH[@]}"} -X POST "$BASE/t-json.bin" -H 'Content-Type: application/json' -d @"$T/j.json" >/dev/null; fetch t-json.bin ""; check "JSON base64 upload + download"
R=$(curl -sk ${AUTHH[@]+"${AUTHH[@]}"} "$BASE/wso2carbon.log?dir=logs&kb=1")
echo "$R" | python3 -c "import sys,json;d=json.load(sys.stdin);assert d['returnedSize']<=1024 and d['truncated'];print('PASS  wso2carbon.log tail (1 KB of',d['totalSize'],'bytes)')" || { echo "FAIL  log tail: $R" | head -c 300; FAIL=1; }
exit $FAIL

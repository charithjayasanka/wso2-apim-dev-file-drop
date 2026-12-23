# wso2-apim-dev-file-drop

> **DEV AND TEST SERVERS ONLY. Never deploy this on production, staging with real data, or anything reachable from the internet.**
> It makes the API Manager gateway write files to its own disk, serve its own log files, and loosens a script-mediator security setting.

Upload files to a WSO2 API Manager server and pull `wso2carbon.log` back through a normal API, with no SFTP or SSH. It is one custom operation policy (a script mediator) attached to a throwaway API.

Tested on **WSO2 API Manager 4.7.0** (JDK 21, macOS). Other versions are untested; the `deployment.toml` allow-list in step 1 is a 4.7 behaviour.

## What you get

| Call | Result |
|---|---|
| `POST /files/1.0.0/<name>` | Saves the body to `<APIM_HOME>/uploads/<name>`. Accepts form-data, raw binary or JSON `{"data":"<base64>"}`. |
| `GET /files/1.0.0/<name>` | Returns an uploaded file as JSON with base64 `data` (refused above 50 MB). |
| `GET /files/1.0.0/wso2carbon.log?dir=logs` | Last 256 KB of the log. Add `&kb=N` for the last N KB, or `&full=true` for the whole file (50 MB cap). |

Files are located through the `carbon.home` system property, so it works on any OS.

## Quick start

Prerequisites: a running APIM 4.7.0, `curl`, `python3`.

```bash
# 1. Allow the script to use java.io (edits deployment.toml, keeps a backup), then RESTART APIM
scripts/1-configure.sh /path/to/wso2am-4.7.0

# 2. Create the policy and API, deploy and publish
OPEN=1 scripts/2-deploy-api.sh      # no auth, quick throwaway test
scripts/2-deploy-api.sh             # OAuth2-secured (recommended even on dev)

# 3. Wait about 30 seconds, then check the round trip
scripts/3-test.sh                   # open API
TOKEN=<access token> scripts/3-test.sh   # secured API

# Remove the API and policy again
scripts/uninstall.sh
```

Settings are environment variables (see `scripts/common.sh`): `APIM_HOST`, `PUBLISHER_PORT` (9443), `GATEWAY_PORT` (8243), `ADMIN_USER`/`ADMIN_PASS` (admin/admin), `API_NAME`, `API_CONTEXT`, `API_VERSION`, `POLICY_NAME`.

If you prefer the UI: **Publisher → Policies → Add New Policy** with `policy/policy-spec.json` values and `policy/file-store.j2`, then create a REST API with `POST /{name}` and `GET /{name}`, attach the policy to the request flow of both, deploy and publish.

## Examples

```bash
# upload (form-data)
curl -k -X POST https://localhost:8243/files/1.0.0/myfile.bin -F file=@./myfile.bin

# tail the server log (decode the base64 in the response)
curl -sk 'https://localhost:8243/files/1.0.0/wso2carbon.log?dir=logs&kb=64' \
  | python3 -c "import sys,json,base64;print(base64.b64decode(json.load(sys.stdin)['data']).decode(errors='replace'))"
```

Add `-H "Authorization: Bearer $TOKEN"` when the API is secured.

## Security notes

- Anyone who can call the API can read your server logs and write files into `<APIM_HOME>/uploads/`. Logs can contain tokens and personal data. Keep the secured default unless the box is isolated.
- The file name is taken from the last URL segment only, so `../` traversal is rejected. Uploads always go to `uploads/`; only `dir=logs` reads from `repository/logs/`.
- The `deployment.toml` change widens which Java classes a script mediator may use (`java.io.`, `java.nio.`, `java.lang.System` and a few more). That applies to every script mediator on the gateway, not just this one. Remove the line when you are done.
- Files live inside the APIM folder, so a pack replacement or update can wipe them.

## Limits

- Everything is held in memory as base64, so keep files to a few MB. Downloads over 50 MB are refused. Heap dumps and other large files are not a use case.
- A missing file returns `{"error":"not found"}` with HTTP 200 (no status-code mapping).
- The gateway can stop applying new API revisions after a long idle period; a restart fixes it.

## How it works

The API's backend is never called. The request-flow policy runs a script mediator that reads the body, writes or reads the file with `java.io`, sets the JSON payload and answers with `<respond/>`. It uses `java.io` rather than `java.nio.file`, because APIM 4.7 blocks the internal `sun.nio.fs` classes that `Paths` and `Files` need.

## License

Apache License 2.0. Provided as is, without warranty.

# wso2-apim-dev-file-drop

**Upload files to a WSO2 API Manager server and pull `wso2carbon.log` back with one API call. No SFTP, no SSH, no extra backend.**

> ## ⚠️ Dev and test servers only
> This makes the API Manager gateway write files to its own disk, serve its own log files, and loosens a script-mediator security setting.
> **Never deploy it on production, on staging that holds real data, or on anything reachable from the internet.** Read [Safety](#safety-why-this-is-dev-only) before you start.

Tested on **WSO2 API Manager 4.7.0** (JDK 21, macOS). Full write-up: [How to Upload Files and Pull wso2carbon.log from a WSO2 API Manager Dev Server (No SFTP)](https://charithcj.medium.com/how-to-upload-files-and-pull-wso2carbon-log-from-a-wso2-api-manager-dev-server-no-sftp-d65b503c9a99).

## Table of contents

- [TL;DR](#tldr)
- [The problem](#the-problem-moving-files-to-a-dev-server-is-annoying)
- [What you get](#what-you-get)
- [Why this is worth setting up](#why-this-is-worth-setting-up)
- [How it works](#how-it-works)
- [Prerequisites](#prerequisites)
- [Quick start (scripted)](#quick-start-scripted)
- [Manual setup, step by step](#manual-setup-step-by-step)
- [Test it from Postman or curl](#test-it-from-postman-or-curl)
- [Pull wso2carbon.log from the server](#pull-wso2carbonlog-from-the-server)
- [When this is genuinely useful](#when-this-is-genuinely-useful)
- [Safety: why this is dev-only](#safety-why-this-is-dev-only)
- [Troubleshooting](#troubleshooting-the-errors-i-actually-hit)
- [Going further](#going-further)
- [FAQ](#faq)
- [Repository layout](#repository-layout)
- [License](#license)

## TL;DR

```bash
scripts/1-configure.sh /path/to/wso2am-4.7.0   # allow-list java.io in deployment.toml, then RESTART APIM
OPEN=1 scripts/2-deploy-api.sh                 # create policy + API, deploy, publish (OPEN=1 = no auth, throwaway boxes)
scripts/3-test.sh                              # round-trip check (wait ~30 s first)

curl -k -X POST https://localhost:8243/files/1.0.0/myfile.bin -F file=@./myfile.bin          # upload
curl -sk 'https://localhost:8243/files/1.0.0/wso2carbon.log?dir=logs&kb=512'                  # last 512 KB of the log
```

## The problem: moving files to a dev server is annoying

You have a WSO2 API Manager dev server. Sometimes you need to get a file **onto** it: a test payload, a certificate, a sample CSV, a config snippet. Other times you need to get a file **off** it: the latest `wso2carbon.log` after you reproduce an error. Normally that means asking for SSH or SFTP access, opening a firewall port or a jump host, waiting for a ticket, and fumbling with `scp` paths and permissions. All of that for a throwaway file on a throwaway box.

You already have a tool that talks to the server: **the API gateway itself**. This repo publishes a small API in WSO2 API Manager that:

- accepts a file you attach in **Postman** (or curl) and saves it on the server,
- returns a file you saved earlier, and
- returns the tail of `wso2carbon.log` (or any other server log) with one GET.

It uses a **custom operation policy** and the **script mediator** that ship with API Manager. No extra process, no extra port.

## What you get

| Call | Result |
|---|---|
| `POST /files/1.0.0/<name>` | Saves the body as `<APIM_HOME>/uploads/<name>`. Accepts **form-data**, a **raw binary** body, or **JSON** `{"data":"<base64>"}`. |
| `GET /files/1.0.0/<name>` | Returns an uploaded file as JSON with base64 `data` (refused above 50 MB). |
| `GET /files/1.0.0/<name>?dir=logs` | Last 256 KB of a file in `<APIM_HOME>/repository/logs/`, e.g. `wso2carbon.log`. Add `&kb=N` for the last N KB. |
| `GET /files/1.0.0/<name>?dir=logs&full=true` | The whole log file, capped at 50 MB so it cannot exhaust gateway memory. |

Paths are resolved from the `carbon.home` system property, so it works on macOS, Linux and Windows without hard-coded directories.

## Why this is worth setting up

- **No access requests.** Anyone who can already call the gateway can move files. No SSH keys, no SFTP user, no firewall change, no ticket.
- **Works from tools you already have open.** Postman, curl, a browser REST client or a CI job.
- **Faster debugging loops.** Pull the last 256 KB of `wso2carbon.log` seconds after you reproduce an error instead of logging in, finding the path and copying the file out.
- **Logs on demand.** `wso2carbon.log`, `audit.log` or an access log: one GET returns the part you need, so you never copy a multi-megabyte file just to read the last error.
- **Share evidence with the team.** Send a curl or a Postman collection instead of a screenshot or a pasted excerpt.
- **Fits locked-down networks.** If only the gateway ports are reachable, you can still move files.
- **Same OS, same command.** One policy works on macOS, Linux and Windows hosts.
- **Zero extra infrastructure.** One policy and one API on the gateway you already run.
- **Easy to remove.** Delete the policy and the API, remove one `deployment.toml` entry, and the server is back to normal (`scripts/uninstall.sh` does the first two).

## How it works

The gateway is built on Apache Synapse, which lets you attach a **mediation policy** to an API operation. A policy can contain a **script mediator**, a small JavaScript block that runs inside the gateway on every call.

```
Postman / curl ──► Gateway :8243 ──► request-flow policy (script mediator) ──► <APIM_HOME>/uploads/
                                      │                                    └─► <APIM_HOME>/repository/logs/ (read only)
                                      └─ <respond/> answers the client; the placeholder backend is never called
```

The policy:

1. Reads the request body (raw bytes arrive as a base64 string).
2. Writes the decoded bytes to `<APIM_HOME>/uploads/<name>` using plain Java file classes, or reads a file or log tail for a GET.
3. Answers the client itself with the **respond mediator**.

The API needs a backend endpoint on paper (`http://localhost:9999`), but it is never called.

## Prerequisites

- WSO2 API Manager **4.x**, tested on **4.7.0**. Operation policies need **4.1 or later**.
- **Java 17 or 21** for APIM 4.7 (Java 11 will not start it).
- `curl` and `python3` for the scripts; Postman or curl for testing.
- Admin access to the Publisher and to `repository/conf/deployment.toml`.

## Quick start (scripted)

```bash
# 1. Allow the script to use java.io (edits deployment.toml, keeps a backup), then RESTART APIM
scripts/1-configure.sh /path/to/wso2am-4.7.0

# 2. Create the policy and API, deploy a revision and publish it
OPEN=1 scripts/2-deploy-api.sh      # no auth: quick test on a throwaway box
scripts/2-deploy-api.sh             # OAuth2-secured (recommended)

# 3. Wait about 30 seconds, then check the round trip
scripts/3-test.sh                        # open API
TOKEN=<access token> scripts/3-test.sh   # secured API

# Remove the API and policy again
scripts/uninstall.sh
```

Settings are environment variables (see [`scripts/common.sh`](scripts/common.sh)): `APIM_HOST`, `PUBLISHER_PORT` (9443), `GATEWAY_PORT` (8243), `ADMIN_USER` / `ADMIN_PASS` (admin / admin), `API_NAME`, `API_CONTEXT`, `API_VERSION`, `POLICY_NAME`.

The scripts were tested on APIM 4.7.0: open mode passes the four round-trip checks, the secured API returns HTTP 401 without a token, and `uninstall.sh` removes everything it created. I have not tested a call with a valid token.

## Manual setup, step by step

### Step 1: Allow the script to use file classes (the step that trips everyone)

Since 4.7, the script mediator **restricts which Java classes scripts can touch**. The default allow-list contains only `java.lang.String` and one Synapse class. Without a change, every Java call fails:

```
Access to Java class "java.lang.System" is prohibited
```

Add this to `<APIM_HOME>/repository/conf/deployment.toml` (this is what `1-configure.sh` does):

```toml
[synapse_properties]
'limit_java_class_access_in_scripts.class_prefixes' = "org.apache.synapse.mediators.bsf.CommonScriptMessageContext,java.lang.String,java.lang.System,java.io.,java.nio.,java.util.Base64,java.lang.Object,org.apache.xmlbeans."
```

What each addition is for:

- `java.lang.System`: read the `carbon.home` property.
- `java.io.`: `File`, `FileInputStream`, `FileOutputStream`.
- `java.nio.`: the NIO classes the file streams use internally.
- `java.util.Base64`: encode and decode file bytes.
- `java.lang.Object`: needed for method overload resolution on `write(bytes)`.
- `org.apache.xmlbeans.`: lets the script read non-JSON request bodies.

The restriction stays **on** and the list is widened. Switching `limit_java_class_access_in_scripts.enable` off would also work, but it removes the safety net entirely. A targeted allow-list is the better habit, even on dev. **Restart APIM** after saving.

### Step 2: The policy file

[`policy/file-store.j2`](policy/file-store.j2) is the policy. Keep the `.j2` extension: in testing, the same content uploaded as `.xml` through the REST API was rejected as an unsupported file type. Do **not** add an XML prolog (`<?xml ...?>`) or a `<sequence>` wrapper; a custom policy is just a fragment of mediators.

<details>
<summary>Show the full policy</summary>

```xml
<property name="NO_ENTITY_BODY" value="false" scope="axis2" type="BOOLEAN"/>
<property name="messageType" value="application/json" scope="axis2"/>
<property name="ContentType" value="application/json" scope="axis2"/>
<script language="js"><![CDATA[
  var home = new java.io.File(String(java.lang.System.getProperty("carbon.home")));
  var uploads = new java.io.File(home, "uploads");
  uploads.mkdirs();
  var logs = new java.io.File(new java.io.File(home, "repository"), "logs");
  var MAX_FULL_MB = 50;            // refuse whole-file downloads above this (protects gateway memory)
  var DEFAULT_TAIL_KB = 256;       // for log files, return only the last N KB unless full=true

  var method = String(mc.getProperty("api.ut.HTTP_METHOD"));
  var rawPath = String(mc.getProperty("REST_SUB_REQUEST_PATH"));
  var qs = rawPath.indexOf("?") >= 0 ? rawPath.substring(rawPath.indexOf("?") + 1) : "";
  function qp(k) { var m = new RegExp("(?:^|&)" + k + "=([^&]*)").exec(qs); return m ? m[1] : ""; }
  var name = rawPath.split("?")[0].replace(/^\/+/, "").split("/").pop();
  var fromLogs = (qp("dir") == "logs");
  var target = new java.io.File(fromLogs ? logs : uploads, name);

  if (name == "" || name == "..") {
    mc.setPayloadJSON({ error: "file name required" });
  } else if (method == "POST") {
    var s = String(mc.getPayloadXML());
    var b64;
    if (s.indexOf("<jsonObject") == 0) {
      b64 = String(mc.getPayloadJSON().data);
    } else if (s.indexOf("<mediate") == 0) {
      b64 = s.replace(/^[\s\S]*?<file[^>]*>/, "").replace(/<\/file>[\s\S]*$/, "");
    } else {
      b64 = s;
    }
    var bytes = java.util.Base64.getDecoder().decode(b64.replace(/\s+/g, ""));
    var os = new java.io.FileOutputStream(new java.io.File(uploads, name));
    os.write(bytes);
    os.close();
    mc.setPayloadJSON({ saved: name, size: Number(bytes.length), path: String(new java.io.File(uploads, name).getAbsolutePath()) });
  } else if (!target.exists() || target.isDirectory()) {
    mc.setPayloadJSON({ error: "not found", name: name, dir: fromLogs ? "logs" : "uploads" });
  } else {
    var total = Number(target.length());
    var full = (qp("full") == "true");
    var kbParam = Number(qp("kb"));
    var tailBytes = (kbParam > 0 ? kbParam : DEFAULT_TAIL_KB) * 1024;
    var wantTail = fromLogs && !full && total > tailBytes;
    if (!wantTail && total > MAX_FULL_MB * 1024 * 1024) {
      mc.setPayloadJSON({ error: "file too large for a full download", name: name, sizeMB: Math.round(total / 1048576), maxMB: MAX_FULL_MB, hint: "add &kb=N to get the last N KB instead" });
    } else {
      var is = new java.io.FileInputStream(target);
      if (wantTail) { is.skip(total - tailBytes); }
      var b = is.readAllBytes();
      is.close();
      mc.setPayloadJSON({ name: name, totalSize: total, returnedSize: Number(b.length), truncated: wantTail, data: String(java.util.Base64.getEncoder().encodeToString(b)) });
    }
  }
]]></script>
<respond/>
```

</details>

What the important lines do:

- `System.getProperty("carbon.home")` points at the product folder, so there are no OS-specific paths. Files land in `<APIM_HOME>/uploads/`.
- `REST_SUB_REQUEST_PATH` is the part of the URL after the API version. The **last segment becomes the file name**. Taking only the last segment also stops `../../` style path traversal.
- `NO_ENTITY_BODY=false` is easy to miss. Without it, the response to a **GET** has an empty body even when the script ran fine, because the gateway marks a GET as having no body.
- The two `messageType` and `ContentType` properties make the response JSON.
- `<respond/>` sends the answer back from the gateway, so your dummy backend is never hit.
- Query parameters such as `dir`, `kb` and `full` are parsed from the text after the `?` in `REST_SUB_REQUEST_PATH`. In testing, the usual `query.param.*` properties were not visible to the script, but the raw query string was.
- For logs, the script skips to the end of the file and returns only the last N KB (default 256), so a multi-hundred-MB log is not loaded into memory.
- A whole-file download (`full=true`) is refused above 50 MB. The pack I tested defaults to a 1 GB gateway heap, and base64 plus JSON roughly doubles or triples the memory a file needs.

### Step 3: Add the policy in the Publisher

1. Open `https://<host>:9443/publisher`.
2. Go to **Policies** in the left menu and choose **Add New Policy**.
3. Name `file-store`, version `v1`, applicable flows **Request**, supported gateways **Regular Gateway (Synapse)**, and upload `file-store.j2`. (The same values are in [`policy/policy-spec.json`](policy/policy-spec.json).)
4. Leave attributes empty, since the policy has no template variables, then save.

> The Publisher UI steps follow the documentation. The scripts in this repo create the same objects through the REST APIs, and that is what I tested.

### Step 4: Create the API and attach the policy

1. Create a REST API from scratch. Name `FileStore`, context `/files`, version `1.0.0`.
2. For the endpoint, use any placeholder, for example `http://localhost:9999`. It is never called.
3. Add two operations: `POST /{name}` and `GET /{name}`.
4. Keep the operations' security on. Set it to **None** only for a throwaway first test, and switch it back afterwards.
5. Open the **Policies** tab and drag `file-store` onto the **request** flow of **both** operations.
6. Deploy a revision and publish.

## Test it from Postman or curl

Add `-H "Authorization: Bearer $TOKEN"` to every call when the API is secured.

**Upload with form-data**

```bash
curl --location --insecure --request POST 'https://localhost:8243/files/1.0.0/myfile.bin' --form 'file=@"/path/to/your/file"'
```

In Postman: **Body, form-data**, key `file`, change the type from Text to **File**, then choose your file. Import the curl through **Import, Raw text**. Turn off SSL verification in Postman settings, because the gateway uses a self-signed certificate by default. The saved name comes from the URL (`myfile.bin`), not from the file you pick.

**Upload as a raw binary body**

```bash
curl --location --insecure --request POST 'https://localhost:8243/files/1.0.0/myfile.bin' --header 'Content-Type: application/octet-stream' --data-binary '@/path/to/your/file'
```

**Upload as JSON**

```bash
curl -sk -X POST 'https://localhost:8243/files/1.0.0/myfile.bin' -H 'Content-Type: application/json' -d "{\"data\":\"$(base64 < myfile.bin | tr -d '\n')\"}"
```

**Download**

```bash
curl --location --insecure --request GET 'https://localhost:8243/files/1.0.0/myfile.bin'
```

The response is JSON: `{"name":"myfile.bin","data":"<base64>", ...}`. Decode it:

```bash
echo '<data value>' | base64 -d > myfile.bin
```

**Verify it landed.** Check `<APIM_HOME>/uploads/`. In testing, a random 50,000-byte binary uploaded all three ways came out with an identical SHA-256 checksum, so there was no corruption.

## Pull wso2carbon.log from the server

With `?dir=logs` the same API reads from `<APIM_HOME>/repository/logs/` instead of `uploads/`.

**The last part of wso2carbon.log**

```bash
curl --location --insecure 'https://localhost:8243/files/1.0.0/wso2carbon.log?dir=logs&kb=1024'
```

`kb=1024` means "the last 1024 KB". Leave it out and you get the last 256 KB. The response is JSON with the file as base64. Decode it into a plain log file:

```bash
curl -sk 'https://localhost:8243/files/1.0.0/wso2carbon.log?dir=logs&kb=1024' \
  | python3 -c "import sys,json,base64; d=json.load(sys.stdin); sys.stdout.write(base64.b64decode(d['data']).decode(errors='replace'))" > wso2carbon-tail.log
```

The JSON also tells you `totalSize`, `returnedSize` and `truncated`, so you know how much of the file you received. In testing, a 3.1 MB `wso2carbon.log` returned exactly the last 1 KB that was requested.

**Other logs work the same way.** Change the file name to read any file in `repository/logs`, for example `audit.log` or `http_access.log`:

```bash
curl -sk 'https://localhost:8243/files/1.0.0/audit.log?dir=logs&kb=512'
```

Add `&full=true` for a whole file. Whole-file downloads are capped at 50 MB, and larger files are refused with a message that suggests `kb=N`.

**Why the tail, and why the cap.** The script holds whatever it returns in gateway memory as base64 inside JSON. Reading only the end of the file keeps the cost small even when `wso2carbon.log` has grown large, and the 50 MB cap stops a careless request from starving the gateway. This is meant for log files and small artifacts. It is not suited to very large files such as full heap dumps.

**Quick triage routine**

1. Reproduce the problem.
2. Call `wso2carbon.log?dir=logs&kb=512`.
3. Decode, search for the error and the stack trace, and paste what you need into the ticket or chat.

## When this is genuinely useful

- **Moving test fixtures to a remote dev box** without opening SFTP.
- **Sharing sample payloads and CSVs** with teammates through the gateway they already use.
- **Grabbing `wso2carbon.log` or audit logs** from a remote dev or test node right after an error.
- **Quick reproduction of file-handling issues** on a throwaway server.
- **Environments where SSH is locked down** but the API port is reachable, such as dev VMs behind a jump host.
- **Demos and training**, where you want a working upload endpoint in ten minutes without standing up another service.

The feature that makes it work is the same one that makes it risky: it lets anyone who can call the API write to the server's disk.

## Safety: why this is dev-only

1. **It writes to the product folder.** A product update, pack replacement or container redeploy can wipe `<APIM_HOME>/uploads/`. Treat everything in it as disposable.
2. **Logs are sensitive.** Server logs can hold usernames, tokens, internal hostnames and request data, and anyone who can call the log endpoint can read them. Keep it on a trusted network, protect it with OAuth2 and a dedicated scope, and never use it on a server that handles real user data.
3. **It widens a security control.** The class-access allow-list exists to stop gateway scripts reaching powerful Java classes. Allowing `java.io.` and `java.nio.` lets any policy author do file I/O on the gateway host, and it applies to every script mediator on that gateway.
4. **No validation of upload file type or size.** It accepts anything and holds the whole file in memory as base64. A big upload can exhaust gateway memory. Testing went up to 50 KB, so keep dev files small.
5. **Authentication is your only gate.** `scripts/2-deploy-api.sh` secures the API with OAuth2 by default; `OPEN=1` removes that for quick tests. Do not leave an open API running, and expose it only on a trusted network.
6. **Clean up.** When you are done, run `scripts/uninstall.sh`, remove the `[synapse_properties]` entry from `deployment.toml`, and delete the `uploads` folder.
7. **Not clustered.** In a multi-node gateway, a file is saved, and logs are read, only on the node that handled the request.

If you need real file handling in production, build a proper service behind the gateway, or use object storage. This trick is for dev.

## Troubleshooting: the errors I actually hit

- **`Access to Java class "…" is prohibited`**: the class-access allow-list in 4.7. Add the class prefix in `deployment.toml` and restart.
- **`Cannot call property get in object [JavaPackage …]`**: the same restriction, shown differently by the JS engine. Same fix.
- **`Access to Java class "sun.nio.fs.UnixPath" is prohibited`**: `Paths.get(...)` returns an internal class. Use `java.io.File` instead of `Paths` and `Files`.
- **Policy upload says "Unsupported file type"**: seen with a `.xml` extension through the REST API. Use `.j2`.
- **GET returns HTTP 200 with an empty body**: the gateway treats a GET as having no body. Add `NO_ENTITY_BODY=false` before the script.
- **`Last unit does not have enough valid bits`**: a raw binary body was being decoded as JSON. Use the multi-format script in this repo.
- **A new policy revision deploys but the old behaviour persists**: after a long idle period the gateway stopped applying new revisions. Restart APIM.
- **`dir=logs` is ignored and you get a not-found from `uploads`**: the script must read the query string from `REST_SUB_REQUEST_PATH`; `query.param.*` was not visible to it.
- **A file name arrives with `?dir=logs` stuck on it**: same cause. Split the path at `?` before taking the last segment.
- **APIM fails to start on Java 11**: 4.7 needs Java 17 or 21. Set `JAVA_HOME` to a newer JDK.
- **`2-deploy-api.sh` says the policy already exists**: set a different `POLICY_NAME`, or run `scripts/uninstall.sh` first.

A missing file returns `{"error":"not found"}` with HTTP 200 (no status-code mapping yet).

## Going further

- Add a **separate scope** for the log endpoint so only a few users can read logs.
- Add **throttling** on the API so a runaway script cannot fill the disk.
- Restrict uploads by file extension with a simple check on `name` in the script.
- Return an HTTP 404 for missing files by setting the `HTTP_SC` property before `<respond/>`.
- Move the base folder out of the product directory by reading your own system property in place of `carbon.home`.

## FAQ

**Can I upload files to a WSO2 API Manager server through an API?**
Yes, on a dev server, by attaching a custom policy with a script mediator that writes the request body to disk. API Manager does not ship a built-in "save to disk" feature, so it needs this custom policy and one `deployment.toml` change.

**Which API Manager versions does this work on?**
Tested on 4.7.0. Custom operation policies exist from 4.1. The class-access restriction is a 4.7 behaviour. Older versions may not need the `deployment.toml` step, but that is untested.

**Does it work with Postman form-data?**
Yes. Form-data, a raw binary body and JSON with base64 were all verified.

**Can I download wso2carbon.log through the API?**
Yes, on a dev server. Add `?dir=logs` to read from `repository/logs`, use `kb=N` for the last N KB, or `full=true` for a whole file under 50 MB.

**Is it safe for production?**
No. It is a dev convenience, as explained above.

**Where do the files go?**
`<APIM_HOME>/uploads/`, resolved from the `carbon.home` system property.

## Repository layout

```
policy/file-store.j2                  the script-mediator policy
policy/policy-spec.json               the policy definition used when creating it
config/deployment-toml-snippet.toml   the allow-list entry for APIM 4.7
scripts/1-configure.sh                adds the allow-list to deployment.toml (with backup)
scripts/2-deploy-api.sh               creates the policy and API, deploys and publishes
scripts/3-test.sh                     round-trip test (3 upload styles + log tail)
scripts/uninstall.sh                  removes the API and policy
scripts/common.sh                     shared settings
```

## License

Apache License 2.0, see [LICENSE](LICENSE). Provided as is, without warranty. Not an official WSO2 product or supported feature.

#!/bin/bash
# Управляющий агент ТОПОРа v2: команды из GitHub, вывод обратно в репозиторий.
TOKEN_FILE=/root/.ghtok
API="https://api.github.com/repos/playtoball/topor-ctl/contents"
LAST_FILE=/root/.lastcmd
push_out() {
python3 - "$1" <<'PY'
import sys, json, base64, urllib.request
token = open('/root/.ghtok').read().strip()
repo = "playtoball/topor-ctl"
url = f"https://api.github.com/repos/{repo}/contents/out"
def req(u, data=None, method="GET"):
    r = urllib.request.Request(u, data=data, method=method, headers={
        "Authorization": f"Bearer {token}",
        "Accept": "application/vnd.github+json",
        "Content-Type": "application/json"})
    return json.load(urllib.request.urlopen(r, timeout=30))
try:
    sha = req(url)["sha"]
except Exception:
    sha = None
body = {"message": "result", "content": base64.b64encode(sys.argv[1].encode()).decode()}
if sha:
    body["sha"] = sha
req(url, json.dumps(body).encode(), "PUT")
PY
}

LAST=$(cat "$LAST_FILE" 2>/dev/null || echo "")
while true; do
  CMDJSON=$(curl -s -m 25 -H "Authorization: Bearer $(cat $TOKEN_FILE)" \
    -H "Accept: application/vnd.github+json" "$API/cmd?x=$(date +%s)")
  SHA=$(printf '%s' "$CMDJSON" | python3 -c 'import sys,json
try:
    print(json.load(sys.stdin).get("sha",""))
except Exception:
    print("")' 2>/dev/null)
  if [ -n "$SHA" ] && [ "$SHA" != "$LAST" ]; then
    CMD=$(printf '%s' "$CMDJSON" | python3 -c 'import sys,json,base64
d=json.load(sys.stdin)
print(base64.b64decode(d["content"]).decode())' 2>/dev/null)
    OUT=$(timeout 240 bash -c "$CMD" 2>&1 | tail -c 40000)
    push_out "=== $(date -u) ===
$OUT"
    LAST="$SHA"
    echo "$SHA" > "$LAST_FILE"
  fi
  sleep 4
done

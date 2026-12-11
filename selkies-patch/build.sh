#!/usr/bin/env bash
# Regenerate the patched Selkies client from the image, version-stamp it, and
# restart the stack.
#
# Two files are mounted into the container, both under
# /usr/share/selkies/selkies-dashboard (NOT /usr/share/selkies/web): the image's
# init-nginx deletes web/ and re-copies it from selkies-dashboard on every boot,
# so a mount inside web/ is destroyed before anything is served.
#
# index.html is regenerated from the image every run because it references
# content-hashed assets (assets/index-<hash>.js); a stale copy breaks the page
# after an image update. The ?v= stamp is what makes Cloudflare and the browser
# skip their cached selkies-core.js — the edge ignores origin revalidation until
# its 4 h TTL lapses, so a same-URL patch would never reach the client.
set -euo pipefail
cd "$(dirname "$0")"

IMAGE="${IMAGE:-lscr.io/linuxserver/chromium:latest}"

cid="$(docker create "$IMAGE")"
trap 'docker rm -f "$cid" >/dev/null 2>&1 || true' EXIT

docker cp "$cid:/usr/share/selkies/selkies-dashboard/selkies-core.js" ./selkies-core.js
docker cp "$cid:/usr/share/selkies/selkies-dashboard/index.html" ./index.html

python3 apply.py ./selkies-core.js

cp ./selkies-core.js /tmp/.selkies-core-check.mjs
node --check /tmp/.selkies-core-check.mjs
rm -f /tmp/.selkies-core-check.mjs

# Drive the patched emitters with a fake `this`: a bundle that parses can still
# drop clicks if the accumulator math is wrong.
node ./scrolltest.mjs ./selkies-core.js

ver="$(md5sum ./selkies-core.js | cut -c1-10)"
sed -i "s|src=\"selkies-core\.js\"|src=\"./selkies-core.js?v=$ver\"|" ./index.html
grep -q "selkies-core.js?v=$ver" ./index.html || {
  echo "FAIL: index.html has no selkies-core.js script tag to stamp" >&2
  exit 1
}

echo "patched core: $ver"
docker compose -f ../docker-compose.yml up -d

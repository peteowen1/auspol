#!/usr/bin/env bash
# Upload the VEC three-candidate counts by voting centre to the site's data bucket, every 6 minutes, only when the file changed
# (2 Dec 2026, Pete: everything the VEC publishes goes on the site). The file is rebuilt each round by live_3cp_booth.sh.
# Start: Start-Process "C:\Program Files\Git\bin\bash.exe" -ArgumentList scripts/night_side/launchers/live_3cp_upload.sh
exec >> /c/night28/3cp-booth.log 2>&1
cd /c/dev/auspol || exit 1
F=C:/night28/3cp-booths-vic2026.json; last=""
echo "=== 3cp upload start $(date '+%H:%M:%S')"
while true; do
  if [ -s "$F" ]; then
    # the build time changes every round; compare the content without it
    now=$(python -c "import json,sys,hashlib;d=json.load(open(sys.argv[1],encoding='utf-8'));d.pop('built_at',None);[v.pop('fetched_at',None) for v in d['seats'].values()];print(hashlib.md5(json.dumps(d,sort_keys=True).encode()).hexdigest())" "$F" 2>/dev/null)
    if [ -n "$now" ] && [ "$now" != "$last" ]; then
      r=$(timeout 90 wrangler r2 object put "inthegame-data/auspol/night/3cp-booths-vic2026.json" --file "$F" --content-type application/json --cache-control "public, max-age=60" --remote 2>&1 | grep -E "Upload complete|rror" | head -1)
      echo "$(date '+%H:%M:%S') T3U0 uploaded 3cp-booths-vic2026.json: $r"
      [ -n "$r" ] && echo "$r" | grep -q "Upload complete" && last="$now"
    fi
  fi
  sleep 360
done

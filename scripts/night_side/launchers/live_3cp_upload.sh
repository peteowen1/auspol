#!/usr/bin/env bash
# Upload the VEC three-candidate counts by voting centre to the site's data bucket, every 6 minutes, only when the file changed
# (2 Dec 2026, Pete: everything the VEC publishes goes on the site). The file is rebuilt each round by live_3cp_booth.sh.
# An EMPTY seat list (the VEC withdrew every workbook) is uploaded too, so a withdrawal reaches the site; an unreadable file logs T3U1!.
# Start: Start-Process "C:\Program Files\Git\bin\bash.exe" -ArgumentList scripts/night_side/launchers/live_3cp_upload.sh
exec >> /c/night28/3cp-booth.log 2>&1
cd /c/dev/auspol || exit 1
F=C:/night28/3cp-booths-vic2026.json; last=""
echo "=== 3cp upload start $(date '+%H:%M:%S')"
while true; do
  if [ -s "$F" ]; then
    # the build time changes every round; compare the content without it. A list-valued or missing `seats` counts as no seats.
    now=$(python -c "
import json,sys,hashlib
d=json.load(open(sys.argv[1],encoding='utf-8'))
d.pop('built_at',None)
s=d.get('seats')
if not isinstance(s,dict): s={}; d['seats']={}
for v in s.values(): v.pop('fetched_at',None)
print(hashlib.md5(json.dumps(d,sort_keys=True).encode()).hexdigest())" "$F")
    if [ -z "$now" ]; then
      echo "$(date '+%H:%M:%S') T3U1! cannot read $F as JSON: nothing uploaded this round"
    elif [ "$now" != "$last" ]; then
      r=$(timeout 90 wrangler r2 object put "inthegame-data/auspol/night/3cp-booths-vic2026.json" --file "$F" --content-type application/json --cache-control "public, max-age=60" --remote 2>&1 | grep -E "Upload complete|rror" | head -1)
      echo "$(date '+%H:%M:%S') T3U0 uploaded 3cp-booths-vic2026.json: $r"
      [ -n "$r" ] && echo "$r" | grep -q "Upload complete" && last="$now"
    fi
  else
    echo "$(date '+%H:%M:%S') T3U1! $F is missing or empty: nothing uploaded this round"
  fi
  sleep 360
done

#!/usr/bin/env bash
# The two swing videos on the current count, uploaded for the What Swung page (ITG for Pete, 29 Nov 2026: "the videos
# we made should be at the top"). Run from the repo root:
#   bash scripts/night_side/what_swung/video_publish.sh <frozen forecast json>
# Writes C:/night28/videos/*.mp4 and *.png (H.264, 1080 x 1080, about 20 s) and uploads them, with video.json saying
# which count they show, under auspol/what-swung/video/. Reads the blog's map code and fonts (C:/dev/inthegame-blog),
# changes nothing there.
set -u
FZ="$1"; V=C:/night28/videos; T=scripts/night_side/video; mkdir -p "$V"
cp C:/night28/forecast-night.json "$V/night-now.json"
M=$(python -I -c "import json;r=json.load(open('C:/night28/raw-vic2026.json',encoding='utf-8'));print('%.2f'%(sum(s['formal_votes'] for s in r['seats'])/1e6))")
ST=$(python -I -c "import json;print(json.load(open('$V/night-now.json',encoding='utf-8'))['night']['snapshot_stamp'])")
CK=$(python -I -c "s='$ST';h=int(s[9:11]);print('%d:%s%s'%((h-1)%12+1,s[11:13],'am' if h<12 else 'pm'))")
DY=$(python -I -c "s='$ST';m=['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'][int(s[4:6])-1];print('%d %s'%(int(s[6:8]),m))")
if [ "${WS_FINAL:-0}" = "1" ]; then
  EN="Final VEC result: $M million formal votes across all 88 districts ($DY). Margins are official final two-candidate margins."
  T1="From the 2022 result to the final 2026 result"
  T2="From our forecast to the final 2026 result"
  ENDL="Final 2026"
else
  EN="Provisional: $M million votes counted, $CK $DY. Margins are our model's projected two-candidate margins."
  T1="From the 2022 result to who is ahead now"
  T2="From our forecast to who is ahead now"
  ENDL="Ahead now"
fi
N1=$(node $T/make-video.mjs --order margin --doc "$V/night-now.json" --out "$V/vic2026-2022-to-now.mp4" --title "$T1" --end "$ENDL" --chance 0 --endnote "$EN" 2>&1 | grep -o '"N":[0-9]*' | head -1 | cut -d: -f2)
N2=$(node $T/make-video.mjs --order margin --doc "$V/night-now.json" --from "$FZ" --out "$V/vic2026-forecast-to-now.mp4" --title "$T2" --start "Our forecast" --startline "Our final forecast's favourites" --end "$ENDL" --chance 0 --endnote "$EN" 2>&1 | grep -o '"N":[0-9]*' | head -1 | cut -d: -f2)
[ -n "$N1" ] && [ -n "$N2" ] || { echo "VIDEO FAILED: a video did not render (N1='$N1' N2='$N2'); nothing uploaded"; exit 1; }
# the list is rebuilt from nothing each run, and a failure stops here: an old video.json must never be uploaded beside new videos
rm -f "$V/video.json"
python -I - "$V" "$ST" "$CK" "$M" "$N1" "$N2" "$DY" "${WS_FINAL:-0}" <<'PYEOF'
import json, os, sys, time
V, st, ck, m, n1, n2, dy, is_f = sys.argv[1:9]
fin = is_f == "1"
item = lambda f, title, what, n: {"file": f + ".mp4", "poster": f + ".png", "title": title, "shows": what, "seats_that_flip": int(n), "seconds": 20, "width": 1080, "height": 1080,
                                  "codec": "H.264 (avc1)", "bytes": os.path.getsize(os.path.join(V, f + ".mp4"))}
doc = ({"election": "vic2026", "kind": "swing_videos", "counted_as_at": st, "clock": ck + " " + dy, "votes_millions": float(m), "provisional": (not fin), "built_at": time.strftime("%Y-%m-%dT%H:%M:%S+1100"),
           "note": ("Seats flip in order of official final two-candidate margin, biggest first. All 88 districts have completed VEC preference distributions. The poster is the last frame." if fin else "Seats flip in order of our model's projected two-candidate margin, biggest first; the margin is in the caption. 'Ahead now' is the model's favourite on a provisional count. The poster is the last frame."),
           "videos": [item("vic2026-2022-to-now", "From the 2022 result to the final 2026 result" if fin else "From the 2022 result to who is ahead now", "Each seat that changed hands flips from its 2022 winner to its final 2026 winner." if fin else "Each seat that has changed hands flips from its 2022 winner to the party ahead now.", n1),
                      item("vic2026-forecast-to-now", "From our forecast to the final 2026 result" if fin else "From our forecast to who is ahead now", "Each seat where our final pre-election favourite differed from the final 2026 winner flips from one to the other." if fin else "Each seat where our final pre-election favourite is not the party ahead now flips from one to the other.", n2)]}
          )
# the count-timeline video is made by the blog session from vic2026-timeline.json (ITG, 29 Nov) and kept here beside the
# others; when it is present it stays in the list, with its own length and no seats_that_flip
T = os.path.join(V, "vic2026-count-timeline.mp4")
if os.path.exists(T):
    doc["videos"].append({"file": "vic2026-count-timeline.mp4", "poster": "vic2026-count-timeline.png", "title": "How the count unfolded, 6:15pm Saturday to 9:04pm Sunday",
        "shows": "One step each time new results came in: the party our model had ahead in each seat, and its projected first preferences. It starts on our final forecast. Diamonds mark the eight times we corrected the model.",
        "seconds": 31, "width": 1080, "height": 1080, "codec": "H.264 (avc1)", "bytes": os.path.getsize(T)})
# the raw-count video (ITG, 30 Nov 12:30am; built from the timeline's raw_first_* keys, no forecast in it). The page
# picks the count video by this exact file name, so it must stay in the list whenever the file is here.
R = os.path.join(V, "vic2026-count-raw.mp4")
if os.path.exists(R):
    doc["videos"].append({"file": "vic2026-count-raw.mp4", "poster": "vic2026-count-raw.png", "title": "The count as it came in, 6:15pm Saturday to 9:04pm Sunday",
        "shows": "One step each time new results came in. Each seat is coloured by the party with the most first preferences counted so far, and the bars are first preferences across Victoria. No forecast or model. Most first preferences is not a win: preferences decide the close seats.",
        "seconds": 31, "width": 1080, "height": 1080, "codec": "H.264 (avc1)", "bytes": os.path.getsize(R)})
json.dump(doc, open(os.path.join(V, "video.json"), "w", encoding="utf-8"), indent=1)
PYEOF
[ -s "$V/video.json" ] || { echo "VIDEO FAILED: the video list was not written; nothing uploaded"; exit 1; }
cd /c/night28 || exit 1; ok=0
up() { timeout 180 wrangler r2 object put "inthegame-data/auspol/what-swung/video/$1" --file "C:/night28/videos/$1" --content-type "$2" --cache-control "public, max-age=300" --remote 2>&1 | grep -qE "Upload complete" && ok=$((ok+1)) || echo "VIDEO UPLOAD FAILED: $1"; }
for f in vic2026-2022-to-now vic2026-forecast-to-now; do up "$f.mp4" video/mp4; up "$f.png" image/png; done; up video.json application/json
echo "videos: $N1 and $N2 flips at $CK ($ST); $ok of 5 files uploaded"

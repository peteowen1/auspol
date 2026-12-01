#!/usr/bin/env bash
# THREE-CANDIDATE COUNTS BY VOTING CENTRE (2 Dec 2026, Pete): every 6 minutes, the VEC's "3CP results by voting centre"
# workbook for each seat whose district page links one (pages saved by check_tcp.py in C:/night28/tcpcheck/district-pages).
# Latest workbook per seat in C:/night28/3cp-booth (read by the night model with NIGHT_TCP_3CP_BOOTH=1, live_take12.sh),
# every response kept raw in C:/night28/3cp-booth/raw, a seat the VEC takes off its 3CP count retired.
# Start with C:\Program Files\Git\bin\bash.exe (not usr\bin\bash.exe).
exec >> /c/night28/3cp-booth.log 2>&1
cd /c/dev/auspol || exit 1
mkdir -p /c/night28/3cp-booth
echo "=== 3cp booth start $(date '+%Y-%m-%d %H:%M:%S')"
while true; do
  python -I scripts/night_side/fetch_3cp_booth.py C:/night28/tcpcheck/district-pages C:/night28/3cp-booth 2>&1 | sed "s/^/$(date '+%H:%M:%S') /"
  # the site's booth-level JSON, built locally (never uploaded here); skipped under 1,300 MB free so the live run keeps room
  free=$(powershell.exe -Command "[int](Get-Counter '\Memory\Available MBytes').CounterSamples.CookedValue" | tr -d '\r')
  if [ "${free:-0}" -lt 1300 ]; then echo "$(date '+%H:%M:%S') T3J skipped: $free MB free"
  else Rscript scripts/night_side/build_3cp_booths_json.R C:/night28/3cp-booth C:/night28/3cp-booths-vic2026.json 2>&1 | grep -E "T3J|T3B5|rror" | sed "s/^/$(date '+%H:%M:%S') /"; fi
  sleep 360
done

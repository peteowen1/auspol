"""One-off edit of draw-map.html (29 Nov 2026, Pete): a two-candidate estimate for the WHOLE drawn area for a chosen
pair of parties, and a toggle to colour the dots by first-preference leader or by estimated two-candidate winner.
  python -I patch_whole_area.py <draw-map.html>"""
import sys
p = sys.argv[1]; s = open(p, encoding="utf-8", newline="").read()
def rep(a, b):
    global s
    assert s.count(a) == 1, (s.count(a), a[:70]); s = s.replace(a, b)
Q = chr(39)  # a single quote, so no escapes are typed into this file
# 1. the whole-area estimate inside the area function
rep("  var pairs={};\n  Object.keys(groups)".replace("\n", "\r\n" if "\r\n" in s else "\n"),
    ("  var whole={};\n"
     "  Object.keys(FLOWS).forEach(function(name){\n"
     "    var F=FLOWS[name], ia=PARTIES.indexOf(F.a), ib=PARTIES.indexOf(F.b), a=0, tot=0, own=0;\n"
     "    idx.forEach(function(i){\n"
     "      var b=B[i], pr=DATA.pairs[b.d], av;\n"
     "      if(pr&&b.ta!=null&&((pr.a===F.a&&pr.b===F.b)||(pr.a===F.b&&pr.b===F.a))){av=pr.a===F.a?b.ta:b.tot-b.ta;own+=b.tot;}\n"
     "      else{av=0;for(var k=0;k<nP;k++)av+=F.to_a[k]*b.v[k];}\n"
     "      a+=av;tot+=b.tot;\n"
     "    });\n"
     "    whole[name]={a:F.a,b:F.b,a_votes:a,b_votes:tot-a,votes:tot,own_pair_votes:own,seats_fitted:F.seats,typical_gap:F.typical_gap_points};\n"
     "  });\n"
     "  var pairs={};\n  Object.keys(groups)").replace("\n", "\r\n" if "\r\n" in s else "\n"))
rep("var res={centres:idx.length,votes:votes,by_party:by,pairs:pairs,matched:matched,districts:dist};", "var res={centres:idx.length,votes:votes,by_party:by,pairs:pairs,whole:whole,matched:matched,districts:dist};")
rep("var r=areaFull(s).res, out={centres:r.centres,votes:r.votes,by_party:r.by_party,matched:r.matched,pairs:{}};", "var r=areaFull(s).res, out={centres:r.centres,votes:r.votes,by_party:r.by_party,matched:r.matched,whole:r.whole,pairs:{}};")
rep("var DATA=null, B=[], PARTIES=[],", "var FLOWS={}, wholePair=lsGetSafe(\"dv-pair\")||\"Labor v Coalition\", colourBy=lsGetSafe(\"dv-colour\")||\"first\";\nfunction lsGetSafe(k){try{return localStorage.getItem(k);}catch(e){return null;}}\nvar DATA=null, B=[], PARTIES=[],")
rep("  DATA=d;PARTIES=d.parties;", "  DATA=d;PARTIES=d.parties;FLOWS=d.flows||{};if(!FLOWS[wholePair])wholePair=Object.keys(FLOWS)[0]||\"\";")
# 2. dots: first-preference leader or estimated two-candidate winner in the seat's own final pair
rep("  B.forEach(function(b){b.top=topParty(b);});", "  B.forEach(function(b){b.top=topParty(b);var pr=d.pairs[b.d];b.tw=(pr&&b.ta!=null)?PARTIES.indexOf(b.ta*2>=b.tot?pr.a:pr.b):b.top;});")
rep("    ctx.fillStyle=T[\"p\"+b.top];", "    ctx.fillStyle=T[\"p\"+(colourBy===\"tcp\"?b.tw:b.top)];")
rep('        <div class="legend" id="legend"></div>', '        <div class="legend" id="legend"></div>\n      </div>\n      <div class="views">\n        <span class="small" id="cbl">Colour the dots by</span>\n        <div class="seg" role="group" aria-labelledby="cbl"><button type="button" id="cbfirst" aria-pressed="true">First preferences</button><button type="button" id="cbtcp" aria-pressed="false">Two-candidate winner</button></div>')
rep('document.getElementById("vmel").addEventListener("click",function(){fitMel();draw();});',
    'document.getElementById("vmel").addEventListener("click",function(){fitMel();draw();});\n'
    'function setColour(m){colourBy=m;lsSet("dv-colour",m);document.getElementById("cbfirst").setAttribute("aria-pressed",m==="first");document.getElementById("cbtcp").setAttribute("aria-pressed",m==="tcp");draw();}\n'
    'document.getElementById("cbfirst").addEventListener("click",function(){setColour("first");});\n'
    'document.getElementById("cbtcp").addEventListener("click",function(){setColour("tcp");});\n'
    'document.addEventListener("change",function(e){if(e.target&&e.target.id==="wholesel"){wholePair=e.target.value;lsSet("dv-pair",wholePair);renderResults();}});')
rep("  var share=d.election_day_votes/d.all_votes_counted*100;", "  setColour(colourBy===\"tcp\"?\"tcp\":\"first\");\n  var share=d.election_day_votes/d.all_votes_counted*100;")
# 3. the results block: one estimate for the whole area first, the by-pair breakdown folded away under it
i = s.index("  // two-candidate"); j = s.index("  // districts", i)
blk = '''  // two-candidate: one estimate for the WHOLE area for a chosen pair, then the seats' own pairs folded away
  h+='<h2>Two-candidate estimate<span class="est">estimate</span></h2>';
  var wn=Object.keys(r.whole||{});
  if(wn.length&&r.whole[wholePair]){
    var wp=r.whole[wholePair], wt=wp.a_votes+wp.b_votes, wa=wt>0?wp.a_votes/wt*100:0, wb=100-wa, wia=PARTIES.indexOf(wp.a), wib=PARTIES.indexOf(wp.b);
    h+='<p class="small"><label for="wholesel">If the final two were </label><select id="wholesel">'+wn.map(function(n){return "<option"+(n===wholePair?" selected":"")+">"+esc(n)+"</option>";}).join("")+"</select> across the whole area</p>";
    h+='<div class="pair"><div class="split"><i style="width:'+wa.toFixed(2)+'%;background:var(--p'+wia+')"></i><i style="width:'+wb.toFixed(2)+'%;background:var(--p'+wib+')"></i></div>'+
      '<div class="m"><span class="num">'+esc(wp.a)+" "+pct(wa)+"</span> &middot; <span class=\\"num\\">"+esc(wp.b)+" "+pct(wb)+"</span><br>All "+fmt(wp.votes)+" votes in the area. "+
      (wp.votes>0?pct(wp.own_pair_votes/wp.votes*100):"0.0%")+" of them are in seats where this pair was the real final two.</div></div>";
    h+='<p class="small">How this is worked out: in seats where this pair was the real contest, each voting centre uses that seat\\u2019s counted preference flow. Everywhere else, each party\\u2019s votes are split between the two at the rate measured across the '+wp.seats_fitted+" seats that did have this contest (typically within "+pts(wp.typical_gap)+" points of the counted seat result there). It is an estimate of a contest that was not held in every seat.</p>";
  }else{h+='<p class="small">No two-candidate estimate is available for this area.</p>';}
  var pk=Object.keys(r.pairs).sort(function(a,b){return r.pairs[b].votes-r.pairs[a].votes;});
  if(pk.length){
    h+='<details class="dlist"><summary>By each seat\\u2019s own final two ('+pk.length+(pk.length===1?" pair":" pairs")+")</summary>";
    pk.forEach(function(k){
      var p=r.pairs[k], tot=p.a_votes+p.b_votes, sa=tot>0?p.a_votes/tot*100:0, sb=100-sa;
      var ia=PARTIES.indexOf(p.first), ib=PARTIES.indexOf(p.second);
      h+='<div class="pair"><div class="t">'+esc(k)+'</div><div class="split"><i style="width:'+sa.toFixed(2)+'%;background:var(--p'+ia+')"></i><i style="width:'+sb.toFixed(2)+'%;background:var(--p'+ib+')"></i></div>'+
        '<div class="m"><span class="num">'+esc(p.first)+" "+pct(sa)+"</span> &middot; <span class=\\"num\\">"+esc(p.second)+" "+pct(sb)+"</span><br>"+fmt(p.votes)+" votes covered in "+p.districts+(p.districts===1?" district":" districts")+"</div></div>";
    });
    h+='<p class="small">Each voting centre here is counted in its own seat\\u2019s final two, so different pairs cover different parts of the area and are not added together.</p></details>';
  }
'''
nl = "\r\n" if "\r\n" in s else "\n"
s = s[:i] + blk.replace("\n", nl) + s[j:]
rep("</style>", "#wholesel{font:inherit;color:var(--fg,inherit);background:var(--panel);border:1px solid var(--line);border-radius:8px;padding:6px 8px;min-height:40px;margin:0 4px}\n</style>")
open(p, "w", encoding="utf-8", newline="").write(s)
print("patched", len(s))

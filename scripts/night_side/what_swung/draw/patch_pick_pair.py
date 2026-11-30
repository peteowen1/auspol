r"""One-off edit of draw-map.html (29 Nov 2026, Pete): pick the two parties for the two-candidate estimate, a "Show all
pairs" button that lists every pairing, and the explanation folded into a drop-down.
  python -I patch_pick_pair.py <draw-map.html>"""
import sys
p = sys.argv[1]; s = open(p, encoding="utf-8", newline="").read(); nl = "\r\n" if "\r\n" in s else "\n"
def rep(a, b):
    global s
    assert s.count(a) == 1, (s.count(a), a[:70]); s = s.replace(a, b.replace("\n", nl))
i = s.index("  // two-candidate: one estimate for the WHOLE area"); j = s.index("  var pk=Object.keys(r.pairs)", i)
blk = r'''  // two-candidate: the reader picks the two parties; one estimate for the WHOLE area; "Show all pairs" lists every pairing
  h+="<h2>Two-candidate estimate<span class=\"est\">estimate</span></h2>";
  var PICK=["Labor","Coalition","Greens","One Nation"];
  function findPair(x,y){var w=r.whole||{};return w[x+" v "+y]?{p:w[x+" v "+y],flip:false}:(w[y+" v "+x]?{p:w[y+" v "+x],flip:true}:null);}
  function pairRow(x,y,big){
    var f=findPair(x,y);if(!f)return "";
    var wp=f.p, wt=wp.a_votes+wp.b_votes, xa=wt>0?(f.flip?wp.b_votes:wp.a_votes)/wt*100:0, xb=100-xa, ix=PARTIES.indexOf(x), iy=PARTIES.indexOf(y);
    return "<div class=\"pair\">"+(big?"":"<div class=\"t\">"+esc(x)+" v "+esc(y)+(wp.rough?" <span class=\"est\">rough</span>":"")+"</div>")+
      "<div class=\"split\"><i style=\"width:"+xa.toFixed(2)+"%;background:var(--p"+ix+")\"></i><i style=\"width:"+xb.toFixed(2)+"%;background:var(--p"+iy+")\"></i></div>"+
      "<div class=\"m\"><span class=\"num\">"+esc(x)+" "+pct(xa)+"</span> &middot; <span class=\"num\">"+esc(y)+" "+pct(xb)+"</span>"+
      (big?"<br>All "+fmt(wp.votes)+" votes in the area. "+(wp.votes>0?pct(wp.own_pair_votes/wp.votes*100):"0.0%")+" of them are in seats where this pair was the real final two.":"")+"</div></div>";
  }
  var opt=function(sel){return PICK.map(function(n){return "<option"+(n===sel?" selected":"")+">"+esc(n)+"</option>";}).join("");};
  h+="<div class=\"pick\"><label for=\"selA\" class=\"small\">Between</label><select id=\"selA\">"+opt(pickA)+"</select><label for=\"selB\" class=\"small\">and</label><select id=\"selB\">"+opt(pickB)+"</select>"+
     "<button type=\"button\" id=\"showall\" aria-pressed=\""+(showAll?"true":"false")+"\">"+(showAll?"Show one pair":"Show all pairs")+"</button></div>";
  if(showAll){
    for(var a1=0;a1<PICK.length;a1++)for(var b1=a1+1;b1<PICK.length;b1++)h+=pairRow(PICK[a1],PICK[b1],false);
    h+="<p class=\"small\">Each row is the whole area ("+fmt(r.votes)+" votes) as if those two parties were the final two.</p>";
  }else if(pickA===pickB){h+="<p class=\"small\">Pick two different parties.</p>";}
  else{
    var fp0=findPair(pickA,pickB);
    if(!fp0){h+="<p class=\"small\">No estimate is available for that pair.</p>";}
    else{
      h+=pairRow(pickA,pickB,true);
      var wq=fp0.p;
      h+="<details class=\"how\"><summary>How this is worked out"+(wq.rough?" (rough for this pair)":"")+"</summary><p class=\"small\">In seats where these two were the real final two, each voting centre uses that seat’s counted preference flow. Everywhere else, each other party’s votes are split between the two using preference flows counted on ballots at earlier elections"+
        (wq.seats_fitted>0?", all moved by one shift ("+(wq.shift>0?"+":"")+pts(wq.shift)+" points) so that they reproduce this election’s counted results in the "+wq.seats_fitted+(wq.seats_fitted===1?" seat":" seats")+" that had this contest (typically within "+pts(wq.typical_gap)+" points there).":". No seat had this contest at this election, so nothing here is checked against a count.")+
        " It is an estimate of a contest that was not held in every seat."+(wq.rough?" <b>Rough:</b> few or no seats had this contest and there is little ballot history for it, so treat it as a guide.":"")+"</p></details>";
    }
  }
'''
s = s[:i] + blk.replace("\n", nl) + s[j:]
# the seats' own pairs stay folded away; its old note is fine. State and events:
rep('wholePair=lsGetSafe("dv-pair")||"Labor v Coalition",', 'wholePair="Labor v Coalition", pickA=lsGetSafe("dv-a")||"Labor", pickB=lsGetSafe("dv-b")||"Coalition", showAll=false,')
rep('document.addEventListener("change",function(e){if(e.target&&e.target.id==="wholesel"){wholePair=e.target.value;lsSet("dv-pair",wholePair);renderResults();}});',
    'document.addEventListener("change",function(e){var t=e.target;if(!t)return;if(t.id==="selA"){pickA=t.value;lsSet("dv-a",pickA);renderResults();}else if(t.id==="selB"){pickB=t.value;lsSet("dv-b",pickB);renderResults();}});\n'
    'document.addEventListener("click",function(e){var t=e.target;if(t&&t.id==="showall"){showAll=!showAll;renderResults();}});')
rep("</style>", ".pick{display:flex;flex-wrap:wrap;gap:8px;align-items:center;margin:4px 0 10px}.pick select{font:inherit;color:var(--text);background:var(--panel);border:1px solid var(--line);border-radius:8px;padding:6px 8px;min-height:40px}.pick button{min-height:40px}.pick button[aria-pressed=\"true\"]{background:var(--seg-on);color:var(--seg-on-text)}details.how{margin-top:6px}\n</style>")
open(p, "w", encoding="utf-8", newline="").write(s)
print("patched", len(s))

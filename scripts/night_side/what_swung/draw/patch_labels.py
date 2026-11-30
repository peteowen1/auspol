"""One-off edit of draw-map.html (29 Nov 2026): place names on the map, so a reader can tell where a shape is being
drawn. There is no street map (the artifact sandbox blocks map tiles), so the names come from the data itself: each
district's name at the centre of its voting centres, and, once zoomed in, the names of the largest voting centres
(which are named after their suburb or town). Labels never overlap: larger places claim their space first.
  python -I patch_labels.py <draw-map.html>"""
import sys
p = sys.argv[1]; s = open(p, encoding="utf-8", newline="").read(); nl = "\r\n" if "\r\n" in s else "\n"
def rep(a, b):
    global s
    assert s.count(a) == 1, (s.count(a), a[:70]); s = s.replace(a, b.replace("\n", nl))
rep("  ctx.globalAlpha=1;" + nl + "  if(shape)drawShapePath(false);" + nl + "}", "  ctx.globalAlpha=1;\n  drawLabels();\n  if(shape)drawShapePath(false);\n}")
rep("function drawShapePath(fillOnly){", '''// place names: districts always, the largest voting centres once zoomed in; a label is skipped if it would overlap one already drawn
var DCENT=[];
function drawLabels(){
  var placed=[[W-70,0,70,120]];   // keep clear of the zoom buttons
  function put(txt,x,y,px,wt,col){
    ctx.font=wt+" "+px+"px \\"Libre Franklin\\", system-ui, sans-serif";
    var tw=ctx.measureText(txt).width,bx=x-tw/2-4,by=y-px/2-3,bw=tw+8,bh=px+6;
    if(bx<2||by<2||bx+bw>W-2||by+bh>H-2)return false;
    for(var i=0;i<placed.length;i++){var q=placed[i];if(bx<q[0]+q[2]&&bx+bw>q[0]&&by<q[1]+q[3]&&by+bh>q[1])return false;}
    placed.push([bx,by,bw,bh]);
    ctx.textAlign="center";ctx.textBaseline="middle";ctx.lineJoin="round";ctx.lineWidth=3.5;ctx.strokeStyle=T.mapbg;ctx.strokeText(txt,x,y);
    ctx.fillStyle=col;ctx.fillText(txt,x,y);return true;
  }
  var i,s;
  for(i=0;i<DCENT.length;i++){s=w2s(DCENT[i].x,DCENT[i].y);put(DCENT[i].name.toUpperCase(),s[0],s[1],view.scale>=3?11:10,600,T.text);}
  if(view.scale>=4.5){
    var n=0,zf=clamp(Math.pow(view.scale/4,0.4),0.6,2.6);
    for(i=0;i<B.length&&n<90;i++){
      s=w2s(B[i].x,B[i].y);
      if(s[0]<0||s[1]<0||s[0]>W||s[1]>H)continue;
      if(put(B[i].n,s[0],s[1]+(1.3+Math.sqrt(B[i].tot)*0.06)*zf+9,11,400,T.muted))n++;
    }
  }
}
function drawShapePath(fillOnly){''')
rep("  B.sort(function(a,b){return b.tot-a.tot;}); // small dots drawn last, on top", '''  B.sort(function(a,b){return b.tot-a.tot;}); // small dots drawn last, on top
  (function(){var acc={};B.forEach(function(b){var a=acc[b.d]||(acc[b.d]={x:0,y:0,w:0});a.x+=b.x*b.tot;a.y+=b.y*b.tot;a.w+=b.tot;});
    DCENT=Object.keys(acc).map(function(k){return {name:k,x:acc[k].x/acc[k].w,y:acc[k].y/acc[k].w,w:acc[k].w};}).sort(function(a,b){return b.w-a.w;});})();''')
open(p, "w", encoding="utf-8", newline="").write(s)
print("labels patched", len(s))

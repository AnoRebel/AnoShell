// Check for the connected-frame slot packing (meniscus swell, detached neck). Run: node scripts/dev/test-frame-geometry.js
const fs=require('fs'); const src=fs.readFileSync(require('path').join(__dirname,'../../modules/anoScreen/ConnectedSurfaceGeometry.js'),'utf8').replace('.pragma library','');
const G=new Function(src+';return {packSlot,meniscusK,fillets,squareFlush};')();
const ctx={cutL:5,cutT:5,cutR:1275,cutB:795,connectedRadius:18,surfaceRadius:12,dpr:1.5};
const a=(c,m)=>{if(!c)throw new Error(m)};
const full=G.packSlot({side:'left',x:0,y:42,w:460,h:758},ctx);
a(full.k[0]===18,'full open: k = connectedRadius');
const half=G.packSlot({side:'left',x:-230,y:42,w:460,h:758,progress:0.5},ctx);
a(Math.abs(half.k[0]-18*1.6)<1e-9,'half open: k swells 60%');
const young=G.packSlot({side:'left',x:-455,y:42,w:460,h:758,progress:0.02},ctx);
a(young.k[0]>18,'young body keeps swollen k despite tiny depth');
const isl=G.packSlot({side:'top',x:100,y:50,w:80,h:30,detached:true,neckK:24},ctx);
a(isl.rect[1]===50&&isl.k.every(k=>k===24),'detached keeps near edge, neck k on all corners');
// Fillets: a popout under a top bar fillets into the bar's bottom edge on both
// sides; one flush with the right band fillets into it below its far corner.
const fc={...ctx,width:1280,height:800};
const bar=G.packSlot({side:'top',x:0,y:0,w:1280,h:42},fc);
const pop=G.packSlot({side:'top',x:900,y:42,w:300,h:385},fc);
let f=G.fillets([bar,pop],fc);
a(f.some(q=>q.x===900-18&&q.y===42&&q.cx===900-18&&q.cy===60),'popout start fillet under the bar');
a(f.some(q=>q.x===1200&&q.y===42),'popout end fillet under the bar');
const flush=G.packSlot({side:'top',x:980,y:42,w:300,h:385,omitEndConnector:true},fc);
f=G.fillets([bar,flush],fc);
a(f.some(q=>q.x===1275-12&&Math.abs(q.y-427)<1&&q.cx===1263&&Math.abs(q.cy-439)<1),'flush end fillets into the right band');
const sb=G.packSlot({side:'left',x:5,y:42,w:460,h:753,omitStartConnector:true,omitEndConnector:true},fc);
f=G.fillets([bar,sb],fc);
a(f.some(q=>Math.abs(q.x-465)<1&&q.y===42&&Math.abs(q.cx-477)<1&&q.cy===54),'sidebar fillets into the bar');
a(f.some(q=>Math.abs(q.x-465)<1&&Math.abs(q.y-(795-12))<1),'sidebar fillets into the bottom band');
a(sb.corner[1]===12&&sb.k[1]===12,'omitted far corner stays round, k fillets it');
// A flush end is square (shader and blur region), or its rounding leaves an unblurred notch
// between the band and the body; an end in open air keeps its corners.
{ const fl=[]; G.fillets([bar,sb],fc,fl); const b=G.squareFlush([bar,sb],fl)[1];
  a(b.corner.join()==='12,0,0,12'&&sb.corner[1]===12,'without ctx: flush ends square on the inner corners only, packSlot untouched');
  a(G.squareFlush([bar,sb],fl,fc)[1].corner.join()==='0,0,0,0','on the band: the outer corners square too (no crescent against the screen corner)');
  const sr=G.packSlot({side:'right',x:815,y:5,w:460,h:790,omitStartConnector:true,omitEndConnector:true},fc);
  const fr=[]; G.fillets([sr],fc,fr); a(G.squareFlush([sr],fr,fc)[0].corner.join()==='0,0,0,0','right sidebar on the band: all four square'); }
// Beside a pill (nothing above most of its top), the sidebar's top end gets no
// fillet in open air; with the pill over its corner, it does.
const pill=G.packSlot({side:'top',x:600,y:0,w:300,h:36},fc);
const sb2=G.packSlot({side:'left',x:5,y:36,w:460,h:759,omitStartConnector:true,omitEndConnector:true},fc);
a(!G.fillets([pill,sb2],fc).some(q=>Math.abs(q.x-465)<1&&q.y===36),'no fillet into open desktop');
{ const fl=[]; G.fillets([pill,sb2],fc,fl); a(G.squareFlush([pill,sb2],fl,fc)[1].corner[1]===12,'blur: end in open air stays round'); }
const pill2=G.packSlot({side:'top',x:400,y:0,w:300,h:36},fc);
a(G.fillets([pill2,sb2],fc).some(q=>Math.abs(q.x-465)<1&&q.y===36),'fillet into the pill above');
// A young OSD (shallower than its swollen fillet) uses one k per side, so the
// meniscus has no terrace at mid-height; fully open, far corners go back to fc.
const osdY=G.packSlot({side:'bottom',x:500,y:790,w:300,h:10,progress:0.3},fc);
a(osdY.k[0]===osdY.k[3]&&osdY.k[1]===osdY.k[2]&&osdY.k[3]>18,'young body: same k top and bottom of each side');
const osdF=G.packSlot({side:'bottom',x:500,y:740,w:300,h:60},fc);
a(osdF.k[0]===12&&osdF.k[3]===18,'open body: far fc, near connectedRadius');
// Floating notch (farFillet:false): far corners stay convex, no fillet into
// the window's far edge (they flared outward, like feet).
const notch=G.packSlot({side:'top',x:480,y:0,w:330,h:28,farFillet:false},ctx);
a(notch.k[2]===0&&notch.k[3]===0&&notch.corner[2]>0&&notch.k[0]>0,'floating notch: convex far corners, near junctions kept');
console.log('geometry ok');

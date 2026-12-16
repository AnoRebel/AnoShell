// Check for the bar form geometry. Run: node scripts/dev/test-bar-layout.js
const fs=require('fs'); const src=fs.readFileSync(require('path').join(__dirname,'../../modules/bar/BarLayout.js'),'utf8').replace('.pragma library','');
const B=new Function(src+';return {place,bodies,sepTarget,groupsFromModules,formOf,neckK};')();
const a=(c,m)=>{if(!c)throw new Error(m)};
const groups=[{id:'start',zone:'start',len:200},{id:'center',zone:'center',len:120},{id:'end',zone:'end',len:300}];
const o={length:1280,padding:8,spacing:8,gap:10,islandPad:4,margin:6};
const live=(form,seps)=>{const p=B.place({...o,form},groups);return groups.map(g=>({id:g.id,len:g.len,pos:p[g.id],sep:seps[g.id]??0}));};

let p=B.place({...o,form:'full'},groups);
a(p.start===8 && p.end===1280-8-300 && p.center===(1280-120)/2,'full placement');
let b=B.bodies({...o,form:'full'},live('full',{}));
a(b.length===1 && b[0].pos===0 && b[0].len===1280 && !b[0].island,'full, all attached: one edge-to-edge body');

// Detaching the end group (clock): one body + one island, separated by the gap.
b=B.bodies({...o,form:'full'},live('full',{end:1}));
a(b.length===2 && !b[0].island && b[1].island && b[1].id==='end','full + detached end: body + island');
a(Math.abs((b[1].pos)-(b[0].pos+b[0].len)-10)<1e-9,'gap of 10 between body and island');
// Halfway: half the gap.
b=B.bodies({...o,form:'full'},live('full',{end:0.5}));
a(Math.abs(b[1].pos-(b[0].pos+b[0].len)-5)<1e-9,'gap follows sep');
// Detached centre splits the body in two.
b=B.bodies({...o,form:'full'},live('full',{center:1}));
a(b.filter(x=>!x.island).length===2 && b.filter(x=>x.island).length===1,'detached centre splits the body');

// Islands: no body, one island per group.
b=B.bodies({...o,form:'islands'},live('islands',{start:1,center:1,end:1}));
a(b.length===3 && b.every(x=>x.island),'islands: three islands');
a(B.sepTarget('islands',{attached:true})===1 && B.sepTarget('full',{attached:true})===0 && B.sepTarget('full',{attached:false})===1,'sep targets');

// Notch: packed and centred, body shrinks to content.
p=B.place({...o,form:'notch'},groups);
const total=200+120+300+16;
a(p.start===(1280-total)/2 && p.center===p.start+208 && p.end===p.center+128,'notch packs in zone order, centred');
b=B.bodies({...o,form:'notch'},live('notch',{}));
a(b.length===1 && b[0].pos===p.start-8 && b[0].len===total+16,'notch body hugs the content');

// Fit: inset by the margin.
b=B.bodies({...o,form:'fit'},live('fit',{}));
a(b.length===1 && b[0].pos===6 && b[0].len===1280-12,'fit body is inset');
a(B.formOf('bogus')==='full','unknown form falls back to full');
a(B.groupsFromModules({left:['a'],right:['b']}).map(g=>g.id).join()==='start,center,end','migration');
a(B.neckK(14,0)===14 && B.neckK(14,1)===0 && B.neckK(14,0.5)===7,'neck thins to nothing as the island separates');
// A pill inside the bar: centre groups move past it, others don't.
const hg=[{id:'m',zone:'center',len:100}];
a(B.place({length:1000,padding:8,spacing:8,form:'full',hole:[430,570]},hg).m===578,'centre moves past the pill');
a(B.place({length:1000,padding:8,spacing:8,form:'full',hole:[10,50]},hg).m===450,'a pill elsewhere leaves the centre alone');
const hs=[{id:'l',zone:'start',len:300},{id:'m',zone:'center',len:100},{id:'r',zone:'end',len:300}];
a(B.place({length:1000,padding:8,spacing:8,form:'full',hole:[420,620]},hs).$hideCenter===true,'no room either side, nothing to squeeze: centre hides');
a(B.place({length:1000,padding:8,spacing:8,form:'full',hole:[440,640]},hs).m===332,'room only before the pill: centre goes before it');
a(B.place({length:1000,padding:8,spacing:8,form:'full',hole:[360,520]},hs).m===528,'room after the pill: centre goes after it');
const hf=[{id:'l',zone:'start',len:300,flex:200},{id:'m',zone:'center',len:100},{id:'r',zone:'end',len:300}];
let pf=B.place({length:1000,padding:8,spacing:8,form:'full',hole:[420,620]},hf);
a(pf.$squeeze.l===4 && pf.m===312,'the title gives way just enough for the centre before the pill');
a(B.place({length:1000,padding:8,spacing:8,form:'full',hole:[420,620]},[{id:'l',zone:'start',len:300},{id:'m',zone:'center',len:300},{id:'r',zone:'end',len:300}]).$hideCenter===true,'no room and nothing to squeeze: centre hides');
// A start zone running into the centre: its flexible title gives way by the overlap.
{ const gs=[{id:'s',zone:'start',len:648,flex:600},{id:'c',zone:'center',len:60},{id:'e',zone:'end',len:226}];
  const r=B.place({...o,form:'full'},gs);
  a(r.$squeeze&&r.$squeeze.s>0,'overlapping title squeezed');
  a(r.s+648-r.$squeeze.s<=r.c-8+1e-9,'start zone ends a spacing before the centre');
  const e=B.place({...o,form:'full'},[{id:'s',zone:'start',len:40},{id:'c',zone:'center',len:60},{id:'e',zone:'end',len:700,flex:600}]);
  a(e.$squeeze&&e.c+60<=e.e-8+1e-9,'end zone gives way too');
  a(!B.place({...o,form:'full'},groups).$squeeze,'no overlap: no squeeze'); }
console.log('bar layout ok');

// BarEdit: module moves, add/remove groups.
const esrc=fs.readFileSync(require('path').join(__dirname,'../../modules/bar/BarEdit.js'),'utf8').replace('.pragma library','').replace(/^\.import.*$/m,'');
const E=new Function('BarLayout',esrc+';return {editable,patch,moveModule,addGroup,removeGroup};')(B);
let g=E.editable({modules:{left:['a','b'],center:['w'],right:['c']}});
a(g.length===3 && g[0].modules.join()==='a,b','editable migrates');
g=E.moveModule(g,'b','start','end',0);
a(g[0].modules.join()==='a' && g[2].modules.join()==='b,c','move module between groups');
g=E.addGroup(g,'end'); a(g[3].id==='group1' && g[3].zone==='end','add group');
g=E.moveModule(g,'c','end','group1');
g=E.removeGroup(g,'group1'); a(g.length===3 && g[2].modules.join()==='b,c','removed group hands modules to its zone');
g=E.patch(g,'end',{attached:false}); a(g[2].attached===false && g[0].attached===true,'patch one group');
console.log('bar edit ok');

// In-bar drag (BarContent): a gap's slot, moving a group, a new group at a gap, module widths.
const D=new Function('BarLayout',esrc+';return {gapSlot,moveGroup,spawnGroup,dropEmpty,clampWidth,defWidth,WIDTHS};')(B);
const rects=[{gid:'s1',zone:'start',from:8,to:100},{gid:'s2',zone:'start',from:108,to:200},
  {gid:'c',zone:'center',from:600,to:680},{gid:'e',zone:'end',from:1100,to:1272}];
let s=D.gapSlot(rects,104,1280); a(s.zone==='start'&&s.before==='s2','gap between two start groups: before the second');
s=D.gapSlot(rects,4,1280); a(s.zone==='start'&&s.before==='s1','before the first group');
s=D.gapSlot(rects,1276,1280); a(s.zone==='end'&&s.before==='','past the last group: end of its zone');
s=D.gapSlot(rects,240,1280); a(s.zone==='start'&&s.before==='','just past the start groups: end of start');
s=D.gapSlot(rects,560,1280); a(s.zone==='center'&&s.before==='c','just before the centre');
s=D.gapSlot(rects.filter(r=>r.zone!=='center'),640,1280); a(s.zone==='center'&&s.before==='','an empty centre between start and end takes the middle');
s=D.gapSlot(rects.filter(r=>r.zone!=='start'),5,1280); a(s.zone==='start'&&s.before==='','far start edge, start zone empty: start');
s=D.gapSlot(rects.filter(r=>r.zone!=='end'),1275,1280); a(s.zone==='end'&&s.before==='','far end edge, end zone empty: end');
s=D.gapSlot([],100,1280); a(s.zone==='start','no groups: by thirds');
s=D.gapSlot(rects,170,1280); a(s.zone==='start'&&s.before==='','over s2 past its middle: after it');
const G=[{id:'s1',zone:'start',modules:['a']},{id:'s2',zone:'start',modules:['b','c'],attached:false},
  {id:'c',zone:'center',modules:['w']},{id:'e',zone:'end',modules:['clock']}];
let m=D.moveGroup(G,'s2',{zone:'start',before:'s1'});
a(m.map(x=>x.id).join()==='s2,s1,c,e'&&m[0].attached===false,'move a group before another, keeping its fields');
m=D.moveGroup(G,'s1',{zone:'end',before:''}); a(m.map(x=>x.id).join()==='s2,c,e,s1'&&m[3].zone==='end','move a group to the end of another zone');
m=D.moveGroup(G,'s1',{zone:'center',before:''}); a(m.map(x=>x.id).join()==='s2,c,s1,e'&&m[2].zone==='center','to a zone: after its last group');
m=D.moveGroup(G.filter(x=>x.zone!=='center'),'e',{zone:'center',before:''}); a(m.map(x=>x.id).join()==='s1,s2,e'&&m[2].zone==='center','to an empty zone: in zone order');
a(JSON.stringify(D.moveGroup(G,'s2',{zone:'start',before:'s2'}))===JSON.stringify(G),'before itself: unchanged');
a(G[0].zone==='start'&&G.length===4,'inputs untouched');
m=D.spawnGroup(G,'c','s2',{zone:'center',before:'c'});
a(m.length===5&&m[2].zone==='center'&&m[2].modules.join()==='c'&&m[3].id==='c'&&m[1].modules.join()==='b','new group at a gap holds the module');
a(m[2].id==='group1'&&m[2].attached===true,'new group id and attached');
m=D.spawnGroup(G,'a','s1',{zone:'end',before:''}); a(!m.some(x=>x.id==='s1')&&m[m.length-1].modules.join()==='a','an emptied source group goes');
a(JSON.stringify(D.spawnGroup(G,'zz','s1',{zone:'end',before:''}))===JSON.stringify(G),'unknown module: unchanged');
m=D.dropEmpty([{id:'x',modules:[]},{id:'y',modules:['q']}],'x'); a(m.length===1&&m[0].id==='y','dropEmpty removes the emptied group');
a(D.dropEmpty([{id:'y',modules:['q']}],'y').length===1,'dropEmpty keeps a group with modules');
a(D.clampWidth('activeWindow',5000)===D.WIDTHS.activeWindow.max&&D.clampWidth('activeWindow',1)===D.WIDTHS.activeWindow.min,'widths clamp');
a(D.clampWidth('clock',100)===null,'no width option: null');
a(D.defWidth('activeWindow',true)===160&&D.defWidth('activeWindow',false)===300&&D.defWidth('media',true)===150,'default length per orientation');
console.log('bar drag ok');

// Group lengths: clamp to content…60 % of the bar, fit the bar by shrinking extras alike, reset.
const L=new Function('BarLayout',esrc+';return {clampLength,fitLengths,resetLengths,patch};')(B);
a(L.clampLength(10,120,1000)===120&&L.clampLength(900,120,1000)===600&&L.clampLength(300.4,120,1000)===300,'group length clamps to content and 60 %');
a(L.clampLength(900,700,1000)===700,'content past the cap: the content');
const fo={length:1000,padding:8,spacing:8};
let f=L.fitLengths(fo,[{id:'s',natural:100,length:300},{id:'c',natural:80},{id:'e',natural:100,length:50}]);
a(f.s===200&&f.c===0&&f.e===0,'room: a group grows to its length, shorter lengths are ignored');
f=L.fitLengths(fo,[{id:'s',natural:100,length:600},{id:'e',natural:100,length:600}]);
// used = 16 + 8 + 200 = 224, room 776 for 1000 of extra: both shrink alike
a(f.s===f.e&&f.s===388,'overflow: extras shrink alike to fit');
f=L.fitLengths({length:200,padding:8,spacing:8},[{id:'s',natural:100,length:120},{id:'e',natural:100,length:120}]);
a(f.s===0&&f.e===0,'no room at all: back to content');
f=L.fitLengths(fo,[{id:'x',natural:0,length:300}]); a(f.x===undefined,'an empty group takes no length');
const R=L.resetLengths([{id:'a',length:200,zone:'start'},{id:'b'}]);
a(R[0].length===undefined&&!('length' in R[0])&&R[0].zone==='start'&&R[1].id==='b','reset drops every length');
a(!('length' in L.patch([{id:'a',length:3}],'a',{length:undefined})[0]),'patch with undefined removes the key');
// A long centre group (as _doRelayout): its extra goes first, so it never overlaps a neighbour,
// and with a pill hole the layout settles (it used to hide, un-hide and hide the centre forever).
const relayout=(gs,hole,passes)=>{let prev=null,t,ex;
  for(let i=0;i<passes;i++){ex=L.fitLengths(fo0,gs);
    t=B.place({...fo0,form:'full',hole},gs.map(g=>({id:g.id,zone:g.zone,len:g.natural+(ex[g.id]??0),flex:ex[g.id]??0,extra:g.zone==='center'?(ex[g.id]??0):0})));
    const k=JSON.stringify(t); if(k===prev) return {t,ex,settled:i}; prev=k;}
  return {t,ex,settled:-1};};
const fo0={length:1280,padding:8,spacing:8};
const lg=[{id:'s',zone:'start',natural:300,length:0},{id:'c',zone:'center',natural:100,length:768},{id:'e',zone:'end',natural:200,length:0}];
const shown=(r,g)=>g.natural+(r.ex[g.id]??0)-((r.t.$squeeze||{})[g.id]??0);
let rr=relayout(lg,null,5);
a(rr.settled>=0&&rr.settled<=1,'long centre: settles');
a(rr.t.s+300<=rr.t.c-8&&rr.t.c+shown(rr,lg[1])<=rr.t.e-8,'long centre: no overlap with start or end ('+JSON.stringify(rr.t)+')');
a(shown(rr,lg[1])>100,'long centre: keeps what fits');
rr=relayout(lg,[540,740],5);
a(rr.settled>=0&&rr.settled<=1&&!rr.t.$hideCenter,'long centre + pill hole: settles within 2 passes, centre shown');
const cs=shown(rr,lg[1]);
a((rr.t.c+cs<=540-8||rr.t.c>=740+8)&&rr.t.s+300<=rr.t.c-8&&rr.t.c+cs<=rr.t.e-8,'long centre + hole: beside the hole, no overlap ('+JSON.stringify(rr.t)+' '+cs+')');
// No room for even the content: hidden, and stays hidden.
const big=[{id:'s',zone:'start',natural:500,length:0},{id:'c',zone:'center',natural:100,length:600},{id:'e',zone:'end',natural:500,length:0}];
rr=relayout(big,[540,740],5); a(rr.settled>=0&&rr.settled<=1&&rr.t.$hideCenter===true,'no room: centre hidden, stably');
console.log('group lengths ok');

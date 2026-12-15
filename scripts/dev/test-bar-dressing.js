// Bar dressing geometry (services/desktopThemes/barDressing.js). Run: node scripts/dev/test-bar-dressing.js
const fs=require('fs'), path=require('path');
const src=fs.readFileSync(path.join(__dirname,'../../services/desktopThemes/barDressing.js'),'utf8').replace('.pragma library','');
const D=new Function(src+';return {kindOf,outline,mark,pip,rules};')();
const a=(c,m)=>{if(!c)throw new Error(m)};
const eq=(x,y,m)=>a(JSON.stringify(x)===JSON.stringify(y),`${m}: got ${JSON.stringify(x)}, want ${JSON.stringify(y)}`);

// Kinds: the three, anything else is no dressing.
eq(['chamfer','boxed','neon','print','','nonsense',undefined,null,'Chamfer'].map(D.kindOf),['chamfer','boxed','neon','print','','','','',''],'kindOf');

// Outlines (inset 0 here): chamfer cuts top-left and bottom-right, neon the top-right, boxed none.
eq(D.outline('chamfer',100,30,8,0),[[8,0],[100,0],[100,22],[92,30],[0,30],[0,8]],'chamfer outline');
eq(D.outline('neon',100,30,8,0),[[0,0],[92,0],[100,8],[100,30],[0,30]],'neon outline');
eq(D.outline('boxed',100,30,8,0),[[0,0],[100,0],[100,30],[0,30]],'boxed outline');
eq(D.outline('',100,30,8,0),[],'no dressing, no outline');
// The cut never passes half the shorter side (a 20 px tag can't take a 12 cut).
eq(D.outline('neon',60,20,12,0)[1],[50,0],'cut clamped to half the height');
// Inset keeps the hairline inside the tag.
eq(D.outline('boxed',100,30,8,0.5),[[0.5,0.5],[99.5,0.5],[99.5,29.5],[0.5,29.5]],'boxed outline inset');

// The accent mark runs along the cut (chamfer: top-left; neon: top-right), none for boxed.
eq(D.mark('chamfer',100,30,8,0.75)[1],[0.75,8],'chamfer tick starts on the left edge at the cut');
eq(D.mark('neon',100,30,8,0.5).length,4,'neon mark is four points');
eq(D.mark('boxed',100,30,8,0.5),[],'boxed has no mark');

// Pips: chamfer diamonds, boxed squares, neon cut-corner bars (taller when occupied), swapped on a vertical bar.
eq(D.pip('chamfer',true,false),{w:6,h:6,rotation:45},'chamfer occupied');
eq(D.pip('chamfer',false,false),{w:4,h:4,rotation:45},'chamfer empty');
eq(D.pip('boxed',true,false),{w:6,h:6,rotation:0},'boxed occupied');
eq(D.pip('neon',true,false),{w:3,h:12,rotation:0},'neon occupied bar');
eq(D.pip('neon',false,false),{w:3,h:6,rotation:0},'neon empty bar');
eq(D.pip('neon',true,true),{w:12,h:3,rotation:0},'neon bar across a vertical bar');
a(D.pip('',true,false)===null,'no dressing, no pip');
// Print (Broadsheet): a plain box to fill, no hairline round it, no mark; ruled instead, a thin rule
// above and a heavy one below ([y, thickness]); square pips. The other kinds have no rules.
eq(D.outline('print',100,30,8,0),[[0,0],[100,0],[100,30],[0,30]],'print outline is the box');
eq(D.mark('print',100,30,8,0.5),[],'print has no mark');
eq(D.rules('print',30),[[0,1],[28,2]],'print: thin rule above, heavy below');
eq(['chamfer','boxed','neon',''].map(k=>D.rules(k,30)),[[],[],[],[]],'only print is ruled');
eq(D.pip('print',true,false),{w:6,h:6,rotation:0},'print occupied');
console.log('bar dressing ok');

// Check for the night light's schedule. Run: node scripts/dev/test-night-light.js
const fs=require('fs'); const src=fs.readFileSync(require('path').join(__dirname,'../../services/nightLight.js'),'utf8').replace('.pragma library','');
const N=new Function(src+';return {minutes,shift,mix,warmthByTimes,sunElevation,warmthBySun};')();
const eq=(g,w,m)=>{if(Math.abs(g-w)>1e-9)throw new Error(`${m}: ${g} != ${w}`)}, near=(g,w,t,m)=>{if(Math.abs(g-w)>t)throw new Error(`${m}: ${g} is not near ${w}`)};
const at=(t,s='20:00',e='07:00',f=30)=>N.warmthByTimes(N.minutes(t),N.minutes(s),N.minutes(e),f);
eq(at('19:59'),0,'before'); eq(at('20:00'),0,'start'); eq(at('20:15'),0.5,'fading in'); eq(at('20:30'),1,'warm'); eq(at('00:00'),1,'past midnight');
eq(at('06:45'),0.5,'fading out'); eq(at('07:00'),0,'end'); eq(at('12:00'),0,'noon');
eq(at('20:00','20:00','07:00',0),1,'no fade'); eq(at('10:00','09:00','11:00',600),1,'fade longer than the night'); eq(at('09:00','09:00','09:00'),0,'empty night');
eq(N.mix(6500,4000,0),6500,'day'); eq(N.mix(6500,4000,1),4000,'night'); eq(N.mix(6500,4000,0.5),5250,'between');
for(const [a,b,w] of [['20:00',30,'20:30'],['23:45',30,'00:15'],['00:00',-30,'23:30']])if(N.shift(a,b)!==w)throw new Error(`shift ${a} ${b}: ${N.shift(a,b)}`);
// Known heights: equinox and solstices at noon on the Greenwich meridian.
near(N.sunElevation(Date.UTC(2026,2,20,12,7),0,0),90,1,'equinox noon at the equator'); near(N.sunElevation(Date.UTC(2026,5,21,12,2),51.48,0),61.96,0.6,'June noon in Greenwich');
near(N.sunElevation(Date.UTC(2026,11,21,11,58),51.48,0),15.1,0.6,'December noon in Greenwich'); near(N.sunElevation(Date.UTC(2026,11,21,15,53),51.48,0),-0.8,0.7,'December sunset in Greenwich');
near(N.sunElevation(Date.UTC(2026,2,20,6,7),0,90),90,1,'noon comes earlier in the east');
eq(N.warmthBySun(Date.UTC(2026,5,21,12),51.48,0),0,'day'); eq(N.warmthBySun(Date.UTC(2026,11,21,0),51.48,0),1,'night'); eq(N.warmthBySun(Date.UTC(2026,5,21,0),78,15),0,'midnight sun');
console.log('night light ok');

// Desktop theme tones (services/desktopThemes/tone.js) against the vectors shared with
// anod (anod/internal/desktoptheme), made with Qt's own colours. Run: node scripts/dev/test-desktop-theme-tone.js
const fs=require('fs'), path=require('path');
const src=fs.readFileSync(path.join(__dirname,'../../services/desktopThemes/tone.js'),'utf8').replace('.pragma library','');
const T=new Function(src+';return {tone};')();
const vectors=JSON.parse(fs.readFileSync(path.join(__dirname,'fixtures/desktop-themes/tone-vectors.json'),'utf8'));
let bad=0;
for(const v of vectors){
  const got=T.tone(v.tone,v.palette);
  if(got.accent!==v.accent||got.accent2!==v.accent2){bad++;console.error(`tone ${JSON.stringify(v.tone)} ${JSON.stringify(v.palette)}: got ${got.accent} ${got.accent2}, want ${v.accent} ${v.accent2}`);}
}
// Unknown tone: as it is; missing palette roles don't throw.
const u=T.tone('nonsense',{primary:'#112233',tertiary:'#445566',background:'#000000'});
if(u.accent!=='#112233'||u.accent2!=='#445566'){bad++;console.error('unknown tone must leave the accents as they are',u);}
T.tone('neon',{});
if(bad){console.error(`${bad} failed`);process.exit(1);}
console.log(`ok: ${vectors.length} tone vectors`);

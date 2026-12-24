// Check for the VPN options parser. Run: node scripts/dev/test-vpn-options.js
const fs=require('fs'); const src=fs.readFileSync(require('path').join(__dirname,'../../services/vpnOptions.js'),'utf8').replace('.pragma library','');
const V=new Function(src+';return {words,parse,join,upCommand};')();
const eq=(g,w,m)=>{if(JSON.stringify(g)!==JSON.stringify(w))throw new Error(`${m}: ${JSON.stringify(g)} != ${JSON.stringify(w)}`)};
const p=V.parse('sudo netbird up --setup-key AAAA-BBBB --management-url https://nb.example.com --allow-server-ssh \\\n --enable-ssh-root --hostname "my pc"','netbird');
eq(p,{args:['--allow-server-ssh','--enable-ssh-root','--hostname','my pc'],admin:true,server:'https://nb.example.com',setupKey:'AAAA-BBBB',error:''},'pasted command');
eq(V.parse('--allow-server-ssh --mtu=1300','netbird').args,['--allow-server-ssh','--mtu=1300'],'options only');
for(const t of ['-k AAAA','-kAAAA','-k=AAAA','--setup-key=AAAA'])eq(V.parse(t,'netbird').setupKey,'AAAA',t);
eq(V.parse('--setup-key --allow-server-ssh','netbird').error!=='',true,'missing key');
for(const t of ['--preshared-key x','--auth-key=x','-F','rm -rf /'])eq(V.parse(t,'netbird').error!=='',true,'refused: '+t);
eq(V.parse('','netbird').args,[],'empty clears');
eq(V.words(V.join(['--hostname','my pc','--a'])),['--hostname','my pc','--a'],'round trip');
eq(V.upCommand('netbird',['--a; rm'],{admin:true,user:'u',keyFile:'/k',server:'https://x'}),['pkexec','env','SUDO_USER=u','netbird','up','--no-browser','--a; rm','--setup-key-file','/k','--management-url','https://x'],'as administrator');
eq(V.upCommand('tailscale',['--ssh'],{}),['tailscale','up','--ssh'],'tailscale');
console.log('vpn options ok');

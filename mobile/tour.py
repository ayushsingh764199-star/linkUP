import subprocess,re,time,os,sys
O='/tmp/shots'; os.makedirs(O,exist_ok=True); log=open(O+'/log.txt','w',buffering=1)
def adb(*a,t=40,raw=False):
    try:
        r=subprocess.run(['adb',*a],capture_output=True,timeout=t); return r.stdout if raw else (r.stdout+r.stderr).decode(errors='ignore')
    except subprocess.TimeoutExpired: log.write(f'TIMEOUT {a}\n'); return b'' if raw else ''
n=0
def shot(name):
    global n; n+=1; open(f'{O}/{n:02d}-{name}.png','wb').write(adb('exec-out','screencap','-p',raw=True)); print('shot',name,flush=True)
def nodes():
    adb('shell','uiautomator','dump','/sdcard/u.xml'); x=adb('shell','cat','/sdcard/u.xml'); out=[]
    for m in re.finditer(r'<node [^>]*>',x):
        s=m.group(0); d=(re.search(r'content-desc="([^"]*)"',s) or [0,''])[1] or (re.search(r' text="([^"]*)"',s) or [0,''])[1]; b=re.search(r'bounds="\[(-?\d+),(-?\d+)\]\[(-?\d+),(-?\d+)\]"',s)
        out.append((d,*map(int,b.groups()),'EditText' in s))
    return out
def tap(what,wait=3,edit=False):
    ns=nodes()
    for d,a,b,c,e,ed in ns:
        if (edit and ed) or (not edit and what.lower() in d.lower() and d):
            adb('shell','input','tap',str((a+c)//2),str((b+e)//2)); log.write(f'tap {what} -> {d[:60]!r}\n'); time.sleep(wait); return True
    log.write(f'NOT FOUND {what}: {[x[0][:40] for x in ns if x[0]][:40]}\n'); return False
def back(): adb('shell','input','keyevent','4'); time.sleep(2)
def up(): adb('shell','input','swipe','540','1800','540','700','400'); time.sleep(3)
print(adb('install','-r','/tmp/LinkUp.apk',t=240)); adb('logcat','-c')
adb('shell','monkey','-p','com.example.linkup','-c','android.intent.category.LAUNCHER','1'); time.sleep(12); shot('open')
tap('Skip') or tap("Let's go"); shot('login')
if not tap('Try the demo',7): up(); tap('Try the demo',7)
shot('home'); up(); shot('feed'); up(); shot('feed2')
tap('Squads'); shot('squads'); tap('Goa Gang',5); shot('chat')
tap('',2,edit=True); adb('shell','input','text','hey'); time.sleep(1); shot('typing'); tap('Send',5) or adb('shell','input','keyevent','66'); time.sleep(3); shot('reply'); adb('shell','input','keyevent','111'); time.sleep(1)
for t in('Plans','Money','Fun'): tap(t,4); shot(t.lower())
tap('Plans',3); tap('Beach day',4); shot('plan'); up(); shot('plan2'); back(); back()
adb('shell','am','force-stop','com.example.linkup'); adb('shell','monkey','-p','com.example.linkup','-c','android.intent.category.LAUNCHER','1'); time.sleep(10); shot('reopened')
open(O+'/crash.txt','w').write('\n'.join(l for l in adb('logcat','-d').splitlines() if re.search(r'FATAL|AndroidRuntime|E flutter|ANR in',l))[:6000])
log.write('pid '+adb('shell','pidof','com.example.linkup'))

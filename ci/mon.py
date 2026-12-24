import subprocess,time
from playwright.sync_api import sync_playwright
with sync_playwright() as p:
    b=p.chromium.launch(channel='chrome'); g=b.new_page(viewport={'width':1180,'height':720},device_scale_factor=2)
    def shot(n): g.wait_for_timeout(1800); g.screenshot(path=f'shots/{n}.png'); print('shot',n)
    g.goto('http://localhost:9090/query?g0.expr=probe_success&g0.tab=0&g0.range_input=5m'); shot('prom-up')
    g.goto('http://localhost:3000/login'); g.fill('input[name=user]','admin'); g.fill('input[name=password]','admin'); shot('grafana-login'); g.keyboard.press('Enter'); g.wait_for_timeout(4000)
    r=g.request.post('http://localhost:3000/api/datasources',headers={'Authorization':'Basic YWRtaW46YWRtaW4='},data={'name':'prometheus','type':'prometheus','url':'http://prometheus:9090','access':'proxy','isDefault':True}); print(r.status)
    uid=r.json()['datasource']['uid']
    g.goto('http://localhost:3000/connections/datasources/edit/'+uid); g.wait_for_timeout(4000); shot('grafana-source')
    pan=lambda i,t,e,x,y,w,u,k='timeseries':{'id':i,'type':k,'title':t,'gridPos':{'x':x,'y':y,'w':w,'h':8},'datasource':{'type':'prometheus','uid':uid},'fieldConfig':{'defaults':{'unit':u},'overrides':[]},'targets':[{'refId':'A','expr':e,'legendFormat':' '}]}
    d={'dashboard':{'title':'LinkUp','time':{'from':'now-5m','to':'now'},'panels':[pan(1,'Is LinkUp up? (1 = yes)','probe_success',0,0,8,'none','stat'),pan(2,'Time to answer','probe_duration_seconds',8,0,16,'s'),pan(3,'CPU used','100-avg(rate(node_cpu_seconds_total{mode="idle"}[1m]))*100',0,8,12,'percent'),pan(4,'Memory used','100*(1-node_memory_MemAvailable_bytes/node_memory_MemTotal_bytes)',12,8,12,'percent')]},'overwrite':True}
    u=g.request.post('http://localhost:3000/api/dashboards/db',headers={'Authorization':'Basic YWRtaW46YWRtaW4='},data=d).json()['url']; time.sleep(45)
    g.goto('http://localhost:3000'+u+'?from=now-5m&to=now&kiosk'); g.wait_for_timeout(5000); shot('grafana-dash')
    subprocess.run('docker stop api',shell=True); time.sleep(60); g.goto('http://localhost:9090/alerts'); g.wait_for_timeout(2500)
    try: g.get_by_text('LinkUpDown').first.click(); 
    except Exception as e: print(e)
    shot('prom-alert')

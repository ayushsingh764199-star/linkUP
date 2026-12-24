import subprocess,time,sys
from playwright.sync_api import sync_playwright
sh=lambda c:subprocess.run(c,shell=True,capture_output=True,text=True).stdout.strip()
J='http://localhost:8080'
with sync_playwright() as p:
    b=p.chromium.launch(channel='chrome'); g=b.new_page(viewport={'width':1180,'height':760},device_scale_factor=2)
    def shot(n,**k): g.wait_for_timeout(1200); g.screenshot(path=f'shots/{n}.png',**k); print('shot',n,g.url)
    for _ in range(60):
        try:
            g.goto(J); 
            if g.locator('#security-token').count(): break
        except Exception: pass
        time.sleep(3)
    shot('jenkins-unlock')
    g.fill('#security-token',sh('docker compose -f labs/jenkins/compose.yml exec -T jenkins cat /var/jenkins_home/secrets/initialAdminPassword'))
    g.click('.btn-primary'); g.wait_for_selector('.install-recommended',timeout=60000); shot('jenkins-plugins')
    g.click('.install-recommended'); g.wait_for_timeout(9000); shot('jenkins-installing')
    fr=None
    for _ in range(150):
        for f in g.frames:
            if f.locator('input[name=username]').count(): fr=f
        if fr: break
        time.sleep(3)
    for k,v in dict(username='ayush',password1='lab-only-Pass1',password2='lab-only-Pass1',fullname='Ayush',email='ayush@example.com').items():
        if fr.locator(f'input[name={k}]').count(): fr.fill(f'input[name={k}]',v)
    shot('jenkins-admin'); g.click('.save-first-user'); g.wait_for_timeout(4000)
    if g.locator('.save-configure-instance').count(): g.click('.save-configure-instance'); g.wait_for_timeout(4000)
    if g.locator('.install-done').count(): g.click('.install-done')
    g.wait_for_timeout(4000); g.goto(J); shot('jenkins-home')
    def script(s):
        c=g.request.get(J+'/crumbIssuer/api/json').json()
        r=g.request.post(J+'/scriptText',form={'script':s},headers={c['crumbRequestField']:c['crumb']}); print('script',r.status,r.text()[:300])
    g.goto(J+'/view/all/newJob'); g.fill('#name','linkup')
    g.wait_for_timeout(2500)
    try: g.get_by_text('Pipeline',exact=True).first.click(timeout=5000)
    except Exception as e: print(str(e)[:200])
    shot('jenkins-newitem')
    mk=lambda url,cred:f'''import org.jenkinsci.plugins.workflow.job.*; import org.jenkinsci.plugins.workflow.cps.*; import hudson.plugins.git.*
hudson.plugins.git.GitSCM.ALLOW_LOCAL_CHECKOUT=true
def j=jenkins.model.Jenkins.get(); def p=j.getItem('linkup') ?: j.createProject(WorkflowJob,'linkup')
p.setDefinition(new CpsScmFlowDefinition(new GitSCM([new UserRemoteConfig('{url}',null,null,{cred})],[new BranchSpec('*/labs')],null,null,[]),'labs/jenkins/Jenkinsfile')); p.save()'''
    script('''import com.cloudbees.plugins.credentials.*; import com.cloudbees.plugins.credentials.impl.*; import com.cloudbees.plugins.credentials.domains.*
SystemCredentialsProvider.getInstance().getStore().addCredentials(Domain.global(), new UsernamePasswordCredentialsImpl(CredentialsScope.GLOBAL,'github-linkup','GitHub token for LinkUp','your-github-name','not-a-real-token'))''')
    script(mk('https://github.com/ayushsingh764199-star/linkUP.git',"'github-linkup'"))
    g.set_viewport_size({'width':1180,'height':900})
    g.goto(J+'/job/linkup/configure'); g.wait_for_timeout(3000)
    g.get_by_text('Pipeline',exact=True).last.scroll_into_view_if_needed(); g.locator('#side-panel >> text=Pipeline').first.click(); g.wait_for_timeout(2500); shot('jenkins-scm')
    g.mouse.move(700,500); g.mouse.wheel(0,560); shot('jenkins-scm2'); g.mouse.wheel(0,5000); shot('jenkins-scm3')
    for n,u in (('cred1','/manage/credentials/'),('cred2','/manage/credentials/store/system/'),('cred3','/manage/credentials/store/system/domain/_/')):
        g.goto(J+u); g.wait_for_timeout(2000); shot(n)
        for a in g.locator('a,button').all():
            t=(a.inner_text() or '').strip()
            if 'redential' in t: print(n,t[:60],a.get_attribute('href'))
    try:
        g.get_by_text('Add Credentials').first.click(timeout=6000); g.wait_for_timeout(2500); shot('cred4')
        g.get_by_text('Username with password').first.click(timeout=6000); g.wait_for_timeout(1500); shot('cred5')
        g.get_by_role('button',name='Next').click(timeout=5000); g.wait_for_timeout(2500); shot('cred6')
    except Exception as e: print(str(e)[:300]); shot('cred7')

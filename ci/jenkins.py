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
    g.goto(J+'/manage/credentials/store/system/domain/_/newCredentials'); g.wait_for_timeout(1500); shot('jenkins-credentials')
    mk=lambda url,cred:f'''import org.jenkinsci.plugins.workflow.job.*; import org.jenkinsci.plugins.workflow.cps.*; import hudson.plugins.git.*
hudson.plugins.git.GitSCM.ALLOW_LOCAL_CHECKOUT=true
def j=jenkins.model.Jenkins.get(); def p=j.getItem('linkup') ?: j.createProject(WorkflowJob,'linkup')
p.setDefinition(new CpsScmFlowDefinition(new GitSCM([new UserRemoteConfig('{url}',null,null,{cred})],[new BranchSpec('*/labs')],null,null,[]),'labs/jenkins/Jenkinsfile')); p.save()'''
    script('''import com.cloudbees.plugins.credentials.*; import com.cloudbees.plugins.credentials.impl.*; import com.cloudbees.plugins.credentials.domains.*
SystemCredentialsProvider.getInstance().getStore().addCredentials(Domain.global(), new UsernamePasswordCredentialsImpl(CredentialsScope.GLOBAL,'github-linkup','GitHub token for LinkUp','your-github-name','not-a-real-token'))''')
    script(mk('https://github.com/ayushsingh764199-star/linkUP.git',"'github-linkup'"))
    g.goto(J+'/job/linkup/configure'); g.wait_for_timeout(2500)
    h=g.get_by_text('Pipeline script from SCM').first; 
    try: h.scroll_into_view_if_needed(timeout=5000)
    except Exception as e: print(str(e)[:200])
     g.mouse.move(700,400); g.mouse.wheel(0,250); shot('jenkins-scm')
    script(mk('/srv/repo.git','null')+"\np.scheduleBuild2(0)")
    for _ in range(100):
        r=g.request.get(J+'/job/linkup/1/api/json')
        if r.ok and not r.json().get('building') and r.json().get('result'): print(r.json()['result']); break
        time.sleep(5)
    g.goto(J+'/job/linkup/'); shot('jenkins-job'); g.goto(J+'/job/linkup/1/'); shot('jenkins-build')
    for path,n in (('stages/','jenkins-stages'),('pipeline-overview/','jenkins-stages2'),('testReport/','jenkins-tests'),('console','jenkins-console')):
        g.goto(J+'/job/linkup/1/'+path); g.wait_for_timeout(2500)
        if n=='jenkins-console': g.mouse.move(600,500); g.mouse.wheel(0,99999)
        shot(n)
    # a red build
    subprocess.run("""rm -rf /tmp/w && git clone -q -b labs /tmp/repo.git /tmp/w && cd /tmp/w && git config user.email a@b.c && git config user.name x && printf '\\n\\ndef test_broken_on_purpose():\\n    assert 2 + 2 == 5\\n' >> backend/tests/test_features.py && git commit -qam 'Break a test on purpose' && git push -q origin labs && cd ~ && docker cp /tmp/repo.git $(docker compose -f $GITHUB_WORKSPACE/labs/jenkins/compose.yml ps -q jenkins):/srv/new.git && docker compose -f $GITHUB_WORKSPACE/labs/jenkins/compose.yml exec -T -u root jenkins sh -c 'rm -rf /srv/repo.git && mv /srv/new.git /srv/repo.git && chown -R jenkins /srv/repo.git'""",shell=True)
    script("jenkins.model.Jenkins.get().getItem('linkup').scheduleBuild2(0)")
    for _ in range(60):
        r=g.request.get(J+'/job/linkup/2/api/json')
        if r.ok and not r.json().get('building') and r.json().get('result'): print(r.json()['result']); break
        time.sleep(5)
    for path,n in (('stages/','red-stages'),('testReport/','red-tests')): g.goto(J+'/job/linkup/2/'+path); g.wait_for_timeout(2500); shot(n)

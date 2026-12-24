import subprocess,sys
from playwright.sync_api import sync_playwright
pw=subprocess.run("kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d",shell=True,capture_output=True,text=True).stdout
with sync_playwright() as p:
    b=p.chromium.launch(channel='chrome'); g=b.new_context(ignore_https_errors=True,viewport={'width':1180,'height':720},device_scale_factor=2).new_page()
    g.goto('https://localhost:8443'); g.wait_for_timeout(3000); g.fill('input[name=username]','admin'); g.fill('input[name=password]',pw); g.keyboard.press('Enter'); g.wait_for_timeout(4000)
    g.goto('https://localhost:8443/applications/argocd/guestbook?view=tree&resource='); g.wait_for_timeout(6000); g.screenshot(path='shots/argo.png')

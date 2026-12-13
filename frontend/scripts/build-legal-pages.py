#!/usr/bin/env python3
"""Generate public policy pages from the same privacy content bundled in Flutter."""
import html,json
from pathlib import Path
root=Path(__file__).resolve().parents[1]
data=json.loads((root/'assets/legal/privacy.json').read_text())
def page(title,content):
    return '<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1"><title>'+html.escape(title)+'</title><style>body{margin:0;background:#e6fff5;color:#032019;font:18px/1.65 system-ui,sans-serif}main{max-width:800px;margin:40px auto;padding:32px;background:white;border-radius:20px}h1,h2{font-family:Georgia,serif;line-height:1.2}h2{margin-top:36px;font-size:25px}a{color:#2c5847;text-underline-offset:4px}nav{display:flex;gap:24px;flex-wrap:wrap}.button{display:inline-block;padding:12px 22px;background:#2c5847;color:white;border-radius:12px;text-decoration:none}footer{margin-top:40px;font-size:15px;border-top:1px solid #d8e6dd;padding-top:20px}@media(max-width:600px){main{margin:0;border-radius:0;padding:24px}}</style><main><nav><a href="/">FitTribe</a><a href="/privacy.html">Privacy policy</a><a href="/delete-account.html">Delete account</a></nav><h1>'+html.escape(title)+'</h1>'+content+'<footer>Indra Co · <a href="mailto:contact.to.indra@gmail.com">contact.to.indra@gmail.com</a></footer></main></html>'
content='<p>Updated '+html.escape(data['updated'])+'</p>'
for section in data['sections']:content+='<h2>'+html.escape(section['title'])+'</h2><p>'+html.escape(section['body'])+'</p>'
(root/'web/privacy.html').write_text(page(data['title'],content))
body='''<p>You can delete your FitTribe account and associated records without installing the Android app.</p>
<h2>Delete your account online</h2><ol><li>Open the FitTribe web app and sign in with your phone number and password.</li><li>Open <strong>Profile &amp; settings → Delete account</strong>.</li><li>Enter your current password, type <strong>DELETE</strong> and choose <strong>Delete permanently</strong>.</li></ol>
<p><a class="button" href="/">Open FitTribe web app</a></p>
<h2>Cannot sign in?</h2><p>Email <a href="mailto:contact.to.indra@gmail.com?subject=FitTribe%20account%20deletion">contact.to.indra@gmail.com</a> with the subject “FitTribe account deletion” and the phone number registered to your account. Do not send your password. We will verify account ownership before handling your request. Sending an email does not itself delete the account; support will confirm the outcome.</p>
<h2>What is deleted?</h2><p>Your profile and sign-in account, habits and logs, reminders, workout sessions and sets, tracked exercises, weight measurements, saved and preview summaries, peer links and sharing records, blocks, reports involving your account and related personal audit entries are removed from the live database. Other users' independent accounts and the shared exercise library remain.</p>
<h2>What happens next?</h2><p>Successful self-service deletion is permanent and invalidates your sessions. The device you use clears its app-held personal cache and credentials. Other devices may retain offline cache until they reconnect, log out or have app data removed. Hosting-provider backups and infrastructure logs, if present, follow their configured retention; contact us for details applicable to your request. See our <a href="/privacy.html">privacy policy</a>.</p>'''
(root/'web/delete-account.html').write_text(page('Delete your FitTribe account',body))
print('Generated public privacy and account-deletion pages.')

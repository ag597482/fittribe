#!/usr/bin/env python3
"""Run real HTTP/PostgreSQL flows against the local development API; no secret output."""
import json, os, secrets, time, uuid, urllib.request, urllib.error
from pathlib import Path
from datetime import datetime,timedelta,timezone
root=Path(__file__).resolve().parents[1]
base=os.environ.get('IN_HEALTH_BASE_URL','http://127.0.0.1:18081/api/v1').rstrip('/')
checks=[]
def request(method,path,body=None,token=None,want=200,origin=None):
 headers={'Content-Type':'application/json'}
 if token:headers['Authorization']='Bearer '+token
 if origin:headers['Origin']=origin
 req=urllib.request.Request(base+path,data=json.dumps(body).encode() if body is not None else None,headers=headers,method=method)
 try:
  with urllib.request.urlopen(req,timeout=20) as res: code=res.status;raw=res.read()
 except urllib.error.HTTPError as e: code=e.code;raw=e.read()
 payload=json.loads(raw) if raw else {}
 if code!=want:raise AssertionError(f'{method} {path.split("?")[0]}: expected {want}, got {code}; '+str(payload.get('error',{}).get('code','')))
 return payload
def mark(label):checks.append(label);print('PASS '+label)
now=datetime.now(timezone(timedelta(hours=5,minutes=30)));today=now.date();monday=today-timedelta(days=today.weekday())
request('GET','/health/ready');mark('readiness')
password='QA-'+secrets.token_urlsafe(18);suffix=secrets.randbelow(9999)
phone_a='98765'+str(suffix).zfill(5);phone_b='98765'+str(suffix+1).zfill(5)
a=request('POST','/auth/signup',{'phone':phone_a,'password':password,'display_name':'QA Member'},want=201);b=request('POST','/auth/signup',{'phone':phone_b,'password':password,'display_name':'QA Peer'},want=201);token=a['token'];other=b['token'];uid=a['user']['id'];peerid=b['user']['id']
assert request('GET','/auth/status',token=token)['timezone']=='Asia/Kolkata';mark('signup and persistent authentication')
h=request('POST','/habits',{'name':'QA hydration','kind':'count','unit':'mL','target_value':2000,'weekdays':list(range(7)),'start_date':today.isoformat()},token,want=201)
log=request('PUT',f'/habits/{h["id"]}/logs/{today}',{'value':2000,'expected_version':0},token)
request('GET',f'/habits/{h["id"]}',token=other,want=404)
r=request('POST','/reminders',{'habit_id':h['id'],'local_time':'09:00:00','enabled':True},token,want=201);mark('habit, reminder and ownership isolation')
admin_password=os.environ.get('IN_HEALTH_ADMIN_PASSWORD') or (root/'data/admin-initial-password').read_text().strip()
admin=request('POST','/admin/auth/login',{'admin_id':os.environ.get('IN_HEALTH_ADMIN_ID','admin'),'password':admin_password})['token']
request('GET','/admin/reports',token=admin,origin='http://127.0.0.1:18082',want=403)
ex=request('POST','/admin/exercises',{'name':'QA bodyweight squat','instructions':'Stand comfortably, bend your knees within a comfortable range, and return to standing.','difficulty':'beginner','tracking_type':'reps_only','muscle_codes':['legs'],'equipment_codes':['bodyweight']},admin,want=201)
request('POST',f'/admin/exercises/{ex["id"]}/publish',{'expected_version':1},admin)
request('PUT',f'/me/tracked-exercises/{ex["id"]}',{},token)
wid=str(uuid.uuid4());start=(now-timedelta(minutes=10)).isoformat();finish=(now-timedelta(minutes=1)).isoformat()
request('PUT','/workouts/'+wid,{'expected_version':0,'started_at':start,'exercises':[{'exercise_id':ex['id'],'sets':[{'reps':10}]}]},token)
done=request('POST',f'/workouts/{wid}/complete',{'expected_version':1,'finished_at':finish},token)
again=request('POST',f'/workouts/{wid}/complete',{'expected_version':1,'finished_at':finish},token);assert done['version']==again['version'];mark('catalog, typed workout and idempotent completion')
summary=request('POST','/summaries/preview',{'request_id':str(uuid.uuid4()),'week_start':monday.isoformat()},token,want=201)
saved=request('POST',f'/summaries/{summary["id"]}/save',{},token)
request('PATCH',f'/habits/{h["id"]}',{'expected_version':1,'target_value':3000},token)
assert request('GET',f'/summaries/{summary["id"]}',token=token)['payload']==saved['payload'];mark('saved summary survives changes to live data')
invite=request('POST','/peer-invites',{},token,want=201)
connection=request('POST','/peer-invites/redeem',{'token':invite['token']},other,want=201)
request('POST',f'/peer-connections/{connection["id"]}/accept',{},token)
assert request('GET',f'/peers/{uid}/progress?week_start={monday}',token=other)['metrics']=={}
request('PUT',f'/peer-connections/{connection["id"]}/sharing',{'share_habit_rate':True,'share_workout_count':True,'share_active_days':False},token)
assert set(request('GET',f'/peers/{uid}/progress?week_start={monday}',token=other)['metrics'])=={'habit_completion_rate','workout_count'}
request('PUT','/blocks/'+peerid,{},token);request('GET',f'/peers/{uid}/progress?week_start={monday}',token=other,want=404);mark('invite, consent projection and block revocation')
request('POST',f'/admin/exercises/{ex["id"]}/image-generations',{'request_id':str(uuid.uuid4()),'expected_version':2,'prompt':'Neutral squat illustration'},admin,want=503);mark('unconfigured image provider fails explicitly')
current=request('GET','/admin/users?phone='+phone_a,token=admin);temporary='Reset-'+secrets.token_urlsafe(18)
request('POST',f'/admin/users/{uid}/password-reset',{'admin_password':admin_password,'temporary_password':temporary,'expected_credential_version':current['credential_version'],'reason':'Local integration verification','request_id':str(uuid.uuid4())},admin)
request('GET','/me',token=token,want=401)
restricted=request('POST','/auth/login',{'phone':phone_a,'password':temporary})['token'];request('GET','/habits',token=restricted,want=403)
request('POST','/auth/change-password',{'current_password':temporary,'new_password':password},restricted);mark('admin reset, forced change and old-token revocation')
credentials={'phone':phone_a,'password':password,'peer_phone':phone_b,'admin_id':'admin','base_url':base}
credential_file=root/'data/qa-credentials.json';credential_file.write_text(json.dumps(credentials));credential_file.chmod(0o600)
qa=root.parent/'assets/qa/backend';qa.mkdir(parents=True,exist_ok=True)
(qa/'smoke-report.json').write_text(json.dumps({'time':datetime.now(timezone(timedelta(hours=5,minutes=30))).isoformat(),'base_url':base,'passed':checks},indent=2)+'\n')
print(f'Completed {len(checks)} live checks. Test credentials saved privately under backend/data/.')

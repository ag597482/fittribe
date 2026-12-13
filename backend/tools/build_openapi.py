"""Build the checked-in OpenAPI contract from route registrations plus explicit schemas."""
from pathlib import Path
import json,re
root=Path(__file__).resolve().parents[1]
ref=lambda n:{'$ref':'#/components/schemas/'+n}
text={'type':'string'}; uuid={'type':'string','format':'uuid'}; date={'type':'string','format':'date'}
time={'type':'string','format':'date-time','pattern':r'\+05:30$'}; integer={'type':'integer'}; number={'type':'number'}; boolean={'type':'boolean'}
nullable=lambda s:{'anyOf':[s,{'type':'null'}]}
array=lambda s:{'type':'array','items':s}
def obj(p,required=()):return {'type':'object','properties':p,'required':list(required),'additionalProperties':False}
schemas={
'Error':obj({'error':obj({'code':text,'message':text,'request_id':uuid},['code','message','request_id'])},['error']),
'Version':obj({'expected_version':{'type':'integer','minimum':1}},['expected_version']),
'User':obj(dict(id=uuid,display_name=text,phone_e164=text,status={'enum':['active','suspended']},must_change_password=boolean,credential_version=integer,timezone={'const':'Asia/Kolkata'},unit_system={'const':'metric'},notification_enabled=boolean,created_at=time,updated_at=time),['id','display_name','phone_e164','status','must_change_password','credential_version','timezone','unit_system','notification_enabled','created_at','updated_at']),
'Auth':obj({'user':{'type':'object'},'token':text,'must_change_password':boolean},['user','must_change_password']),
'Signup':obj({'phone':text,'password':{'type':'string','minLength':10,'maxLength':128},'display_name':{'type':'string','minLength':1,'maxLength':100}},['phone','password','display_name']),
'Login':obj({'phone':text,'password':text},['phone','password']),
'AdminLogin':obj({'admin_id':text,'password':text},['admin_id','password']),
'PasswordChange':obj({'current_password':text,'new_password':{'type':'string','minLength':10,'maxLength':128}},['current_password','new_password']),
'PasswordReset':obj({'admin_password':text,'temporary_password':text,'expected_credential_version':integer,'reason':text,'request_id':uuid},['admin_password','temporary_password','expected_credential_version','reason','request_id']),
'ProfilePatch':obj({'display_name':text,'notification_enabled':boolean}),
'HabitInput':obj({'name':text,'kind':{'enum':['binary','count']},'unit':text,'weekdays':{'type':'array','minItems':1,'maxItems':7,'uniqueItems':True,'items':{'type':'integer','minimum':0,'maximum':6}},'target_value':number,'start_date':date},['name','kind','target_value','weekdays','start_date']),
'HabitPatch':obj({'name':text,'weekdays':array(integer),'target_value':number,'expected_version':integer},['expected_version']),
'DailyValue':obj({'value':number,'expected_version':{'type':'integer','minimum':0}},['value','expected_version']),
'ReminderInput':obj({'habit_id':uuid,'local_time':{'type':'string','pattern':r'^\d{2}:\d{2}:\d{2}$'},'enabled':boolean,'timezone':{'const':'Asia/Kolkata'}},['habit_id','local_time']),
'ReminderPatch':obj({'local_time':text,'enabled':boolean,'expected_version':integer},['expected_version']),
'ExerciseInput':obj({'name':text,'instructions':text,'difficulty':{'enum':['beginner','intermediate','advanced']},'tracking_type':{'enum':['reps_load','reps_only','duration']},'muscle_codes':array(text),'equipment_codes':array(text)},['name','instructions','difficulty','tracking_type']),
'WorkoutSet':obj({'reps':{'type':'integer','minimum':1,'maximum':100000},'load_kg':{'type':'number','minimum':0,'maximum':10000},'duration_seconds':{'type':'integer','minimum':1,'maximum':86400}}),
'WorkoutExercise':obj({'exercise_id':uuid,'sets':{'type':'array','maxItems':100,'items':ref('WorkoutSet')}},['exercise_id','sets']),
'WorkoutInput':obj({'expected_version':integer,'started_at':time,'finished_at':time,'exercises':{'type':'array','maxItems':50,'items':ref('WorkoutExercise')}},['expected_version','started_at','exercises']),
'WorkoutComplete':obj({'expected_version':integer,'finished_at':time},['expected_version','finished_at']),
'HabitAggregate':obj({'scheduled':integer,'completed':integer,'completion_rate':nullable(number)},['scheduled','completed','completion_rate']),
'WorkoutAggregate':obj({'completed':integer,'duration_seconds':integer},['completed','duration_seconds']),
'Progress':obj({'habits':ref('HabitAggregate'),'workouts':ref('WorkoutAggregate'),'active_days':integer,'from':date,'to':date,'timezone':{'const':'Asia/Kolkata'}},['habits','workouts','active_days','from','to','timezone']),
'ExercisePoint':obj({'session_id':uuid,'local_date':date,'finished_at':time,'tracking_type':text,'best_set_load_kg':nullable(number),'total_reps':integer,'duration_seconds':integer,'volume_kg_reps':number,'reps_at_best_load':nullable(integer)},['session_id','local_date','finished_at','tracking_type','best_set_load_kg','total_reps','duration_seconds','volume_kg_reps','reps_at_best_load']),
'ExerciseSeries':obj({'exercise_id':uuid,'name':text,'tracking_type':text,'status':text,'metric':{'enum':['total_reps','best_set_load_kg','duration_seconds']},'series':{'type':'array','maxItems':1000,'items':ref('ExercisePoint')}},['exercise_id','name','tracking_type','status','metric','series']),
'Comparison':obj({'habit_rate_percentage_points':nullable(number),'workout_count_delta':integer,'active_days_delta':integer},['habit_rate_percentage_points','workout_count_delta','active_days_delta']),
'SummaryRequest':obj({'request_id':uuid,'week_start':date},['request_id','week_start']),
'Sharing':obj({'share_habit_rate':boolean,'share_workout_count':boolean,'share_active_days':boolean},['share_habit_rate','share_workout_count','share_active_days']),
'InviteRedeem':obj({'token':{'type':'string','minLength':64,'maxLength':64}},['token']),
'ReportInput':obj({'reported_user_id':uuid,'reason_code':text,'details':{'type':'string','maxLength':2000}},['reported_user_id','reason_code','details']),
'MediaUpload':obj({'mime_type':{'enum':['image/png','image/jpeg']},'bytes':{'type':'integer','minimum':1,'maximum':5242880},'checksum':{'type':'string','pattern':'^[0-9a-f]{64}$'}},['mime_type','bytes','checksum']),
'ImageRequest':obj({'request_id':uuid,'expected_version':integer,'prompt':{'type':'string','minLength':1,'maxLength':4000},'style':{'type':'string','maxLength':200}},['request_id','expected_version','prompt']),
'ImageApproval':obj({'candidate_asset_id':uuid,'expected_version':integer},['candidate_asset_id','expected_version']),
}
schemas['WorkoutCorrection']=obj(schemas['WorkoutInput']['properties'],['expected_version','started_at','finished_at','exercises'])
schemas['ExercisePatch']=obj(dict(schemas['ExerciseInput']['properties'],expected_version=integer),['expected_version'])
schemas['SummaryPayload']=obj(dict(schemas['Progress']['properties'],is_partial=boolean,habit_policy={'const':'current_schedule_and_target'},previous_period=ref('Progress'),comparison=ref('Comparison'),tracked_exercises={'type':'array','maxItems':100,'items':ref('ExerciseSeries')}),list(schemas['Progress']['properties'])+['is_partial','habit_policy','previous_period','comparison','tracked_exercises'])
schemas['Summary']=obj({'id':uuid,'week_start':date,'period_end_exclusive':date,'timezone':{'const':'Asia/Kolkata'},'generated_at':time,'source_as_of':time,'saved_at':nullable(time),'expires_at':nullable(time),'status':{'enum':['preview','saved','expired']},'calculation_version':integer,'payload':ref('SummaryPayload')},['id','week_start','period_end_exclusive','timezone','generated_at','source_as_of','saved_at','expires_at','status','calculation_version','payload'])
request_map={('POST','/auth/signup'):'Signup',('POST','/auth/login'):'Login',('POST','/admin/auth/login'):'AdminLogin',('POST','/auth/change-password'):'PasswordChange',('PATCH','/me'):'ProfilePatch',('POST','/admin/users/{id}/password-reset'):'PasswordReset',('POST','/habits'):'HabitInput',('PATCH','/habits/{id}'):'HabitPatch',('PUT','/habits/{id}/logs/{date}'):'DailyValue',('PUT','/measurements/weight_kg/{date}'):'DailyValue',('POST','/reminders'):'ReminderInput',('PATCH','/reminders/{id}'):'ReminderPatch',('POST','/admin/exercises'):'ExerciseInput',('PATCH','/admin/exercises/{id}'):'ExercisePatch',('PUT','/workouts/{id}'):'WorkoutInput',('PUT','/workouts/{id}/correction'):'WorkoutCorrection',('POST','/workouts/{id}/complete'):'WorkoutComplete',('POST','/summaries/preview'):'SummaryRequest',('PUT','/peer-connections/{id}/sharing'):'Sharing',('POST','/peer-invites/redeem'):'InviteRedeem',('POST','/reports'):'ReportInput',('POST','/admin/exercises/{id}/media-upload'):'MediaUpload',('POST','/admin/exercises/{id}/image-generations'):'ImageRequest',('POST','/admin/image-generations/{id}/approve'):'ImageApproval'}
paths={}
for file in sorted((root/'internal/httpserver').glob('*.go')):
 if file.name.endswith('_test.go'):continue
 for group,method,path in re.findall(r'\b(u|a|v|admin)\.(GET|POST|PUT|PATCH|DELETE)\(\s*"([^"]+)"',file.read_text()):
  if group=='admin' or (group=='a' and file.name!='server.go'):path='/admin'+path
  path=re.sub(r':([a-z_]+)',r'{\1}',path)
  public=path in ['/auth/signup','/auth/login','/admin/auth/login'] or path.startswith('/health/') or (path.startswith('/media/') and path.endswith(('/upload','/content')))
  op={'operationId':method.lower()+'_'+re.sub(r'[^a-zA-Z0-9]+','_',path).strip('_'),'summary':method+' '+path,'security':[] if public else [{'bearerAuth':[]},{'adminCookie' if path.startswith('/admin/') else 'userCookie':[]}],'parameters':[]}
  for name in re.findall(r'{(.*?)}',path):op['parameters'].append({'name':name,'in':'path','required':True,'schema':date if name=='date' else uuid})
  response={'type':'object','additionalProperties':True};status='200'
  if method=='POST' and path in ['/auth/signup','/habits','/reminders','/admin/exercises','/summaries/preview','/peer-invites','/peer-invites/redeem','/reports']:status='201'
  if path.endswith('/media-upload') and method=='POST':status='201'
  if path.endswith('/image-generations') and method=='POST':status='202'
  if method=='DELETE' and path.startswith(('/habits/','/reminders/','/workouts/','/measurements/','/me/tracked-exercises/','/admin/media/')):status='204'
  if path in ['/auth/signup','/auth/login','/admin/auth/login','/auth/change-password']:response=ref('Auth')
  if path in ['/me','/auth/status']:response=ref('User')
  if path=='/progress':response=ref('Progress')
  if path.startswith('/progress/exercises/'):response=ref('ExerciseSeries')
  if path.startswith('/summaries/') and method in ['GET','POST']:response=ref('Summary')
  if method=='GET' and path=='/summaries':response=obj({'items':array(ref('Summary')),'next_cursor':text},['items','next_cursor'])
  op['responses']={status:{'description':'Success'},'default':{'description':'Structured API error','content':{'application/json':{'schema':ref('Error')}}}}
  if status!='204':op['responses'][status]['content']={'application/json':{'schema':response}}
  if method in ['POST','PUT','PATCH','DELETE']:
   schema=ref(request_map[(method,path)]) if (method,path) in request_map else obj({})
   if (path.endswith(('/archive','/publish','/discard','/finalize')) or (method=='DELETE' and path.startswith(('/habits/','/reminders/','/workouts/','/measurements/')))) and not path.startswith('/admin/image-generations'):schema=ref('Version')
   if path.endswith('/revoke-access') or path.endswith('/suspend'):schema=obj({'reason':text,'expected_credential_version':integer},['reason']+(['expected_credential_version'] if path.endswith('/revoke-access') else []))
   if path.startswith('/admin/reports/') and method=='PATCH':schema=obj({'status':{'enum':['resolved','dismissed']}},['status'])
   op['requestBody']={'required':True,'content':{'application/json':{'schema':schema}}}
  if path.startswith('/media/'):
   op['parameters'] += [{'name':n,'in':'query','required':True,'schema':text} for n in ['scope','expires','signature']]
   if method=='PUT':op['requestBody']={'required':True,'content':{x:{'schema':{'type':'string','format':'binary'}} for x in ['image/png','image/jpeg']}}
   else:op['responses']['200']['content']={x:{'schema':{'type':'string','format':'binary'}} for x in ['image/png','image/jpeg']}
  if method=='GET' and path in ['/progress','/progress/exercises/{id}','/workouts','/measurements','/habits/{id}/logs']:
   op['parameters'] += [{'name':n,'in':'query','schema':date,'description':'IST date; from inclusive, to exclusive; max366 days'} for n in ['from','to']]
  if method=='GET' and path=='/admin/users':op['parameters'].append({'name':'phone','in':'query','required':True,'schema':text})
  if path=='/peers/{id}/progress':op['parameters'].append({'name':'week_start','in':'query','required':True,'schema':date})
  if method=='GET' and path in ['/habits','/exercises','/admin/exercises','/workouts','/reminders','/summaries','/measurements','/peer-connections','/admin/reports','/admin/image-generations','/me/tracked-exercises','/habits/{id}/logs']:
   op['parameters'] += [{'name':'limit','in':'query','schema':{'type':'integer','minimum':1,'maximum':100,'default':20}},{'name':'cursor','in':'query','schema':uuid}]
  paths.setdefault(path,{})[method.lower()]=op
spec={'openapi':'3.1.0','info':{'title':'FitTribe API','version':'1.0.0','description':'Current records, 21 domain tables, persistent credentials and IST timestamps. See companion Markdown for state transitions, conditional set validation and exact operational limits.'},'servers':[{'url':'http://127.0.0.1:18081/api/v1'}],'paths':paths,'components':{'securitySchemes':{'bearerAuth':{'type':'http','scheme':'bearer','bearerFormat':'JWT'},'userCookie':{'type':'apiKey','in':'cookie','name':'in_health_user'},'adminCookie':{'type':'apiKey','in':'cookie','name':'in_health_admin'}},'schemas':schemas}}
(root/'api/openapi.json').write_text(json.dumps(spec,indent=2)+'\n')
print(f'Generated {sum(len(v) for v in paths.values())} operations, {len(schemas)} schemas')

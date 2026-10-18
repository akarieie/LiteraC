import json, os, re
from pathlib import Path
if not all(os.environ.get(k) for k in ['SERVICE_ACCOUNT','FIREBASE_CONFIG','TESTER_GROUPS']):
    raise SystemExit('Missing pilot delivery configuration. See docs/CI_CD.md.')
config=json.loads(os.environ['FIREBASE_CONFIG'])
credentials=json.loads(os.environ['SERVICE_ACCOUNT'])
project=config['FIREBASE_PROJECT_ID']
if credentials.get('type') != 'service_account' or credentials.get('project_id') != project:
    raise SystemExit('Use service account credentials belonging to the selected pilot project.')
if not re.fullmatch(r'[a-z][a-z0-9-]{4,28}[a-z0-9]',project):
    raise SystemExit('Invalid project ID.')
if not re.fullmatch(r'[a-zA-Z0-9_,\-]+',os.environ['TESTER_GROUPS']):
    raise SystemExit('Use comma-separated tester group aliases.')
path=Path(os.environ['RUNNER_TEMP'])/'reading-circle-service-account.json'
path.write_text(json.dumps(credentials)); path.chmod(0o600)
Path('pilot-target.json').write_text(json.dumps({'project':project,'app':config['FIREBASE_APP_ID'],'groups':os.environ['TESTER_GROUPS']}))

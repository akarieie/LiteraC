import base64, json, os
from pathlib import Path
required=['FIREBASE_CONFIG','KEYSTORE_B64','STORE_PASSWORD','KEY_PASSWORD','KEY_ALIAS']
if any(not os.environ.get(k) for k in required):
    raise SystemExit('Missing pilot environment configuration or signing secrets. See docs/CI_CD.md.')
config=json.loads(os.environ['FIREBASE_CONFIG'])
for k in ['FIREBASE_API_KEY','FIREBASE_APP_ID','FIREBASE_SENDER_ID','FIREBASE_PROJECT_ID']:
    if not isinstance(config.get(k),str) or not config[k]:
        raise SystemExit('Missing Firebase config field: '+k)
# The workflow sets demo mode explicitly; do not let a config file override it.
if 'DEMO_MODE' in config: raise SystemExit('Remove DEMO_MODE from the config JSON.')
Path('pilot-config.json').write_text(json.dumps(config))
Path('android/app/upload-keystore.jks').write_bytes(base64.b64decode(os.environ['KEYSTORE_B64'],validate=True))
def escape(v):
    return v.replace('\\','\\\\').replace('\n','\\n').replace('\r','\\r').replace('=','\\=').replace(':','\\:').replace(' ','\\ ')
values={'storeFile':'upload-keystore.jks','storePassword':os.environ['STORE_PASSWORD'],'keyPassword':os.environ['KEY_PASSWORD'],'keyAlias':os.environ['KEY_ALIAS']}
Path('android/key.properties').write_text('\n'.join(k+'='+escape(v) for k,v in values.items())+'\n')

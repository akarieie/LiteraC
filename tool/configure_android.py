"""Apply LiteraC native configuration to both new and existing scaffolds."""
from pathlib import Path
import re
import shutil

p = Path('android/app/src/main/AndroidManifest.xml')
s = p.read_text()
for permission in ('INTERNET', 'RECORD_AUDIO'):
    name = f'android.permission.{permission}'
    if name not in s:
        s = s.replace('<application', f'<uses-permission android:name="{name}"/>\n    <application', 1)
for name in ('allowBackup', 'fullBackupContent'):
    pattern = rf'android:{name}="[^"]*"'
    if re.search(pattern, s):
        s = re.sub(pattern, f'android:{name}="false"', s)
    else:
        s = s.replace('<application', f'<application android:{name}="false"', 1)
s = s.replace('android:label="reading_practice"', 'android:label="LiteraC"')
p.write_text(s)

p = Path('android/app/build.gradle.kts')
s = p.read_text()
for line in ('import java.util.Properties', 'import java.io.FileInputStream'):
    if line not in s:
        s = line + '\n' + s
if 'val releaseProperties = Properties()' not in s:
    s = s.replace('android {', '''val releaseProperties = Properties()
val releasePropertiesFile = rootProject.file("key.properties")
if (releasePropertiesFile.exists()) {
    releaseProperties.load(FileInputStream(releasePropertiesFile))
}
android {''', 1)
if 'create("release")' not in s:
    s = s.replace('    buildTypes {', '''    signingConfigs {
        if (releasePropertiesFile.exists()) {
            create("release") {
                keyAlias = releaseProperties.getProperty("keyAlias")
                keyPassword = releaseProperties.getProperty("keyPassword")
                storeFile = file(releaseProperties.getProperty("storeFile"))
                storePassword = releaseProperties.getProperty("storePassword")
            }
        }
    }
    buildTypes {''', 1)
s = s.replace('signingConfig = signingConfigs.getByName("debug")', 'signingConfig = if (releasePropertiesFile.exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")')
p.write_text(s)

for icon in Path('assets/branding/android').glob('mipmap-*/ic_launcher.png'):
    destination = Path('android/app/src/main/res') / icon.parent.name / icon.name
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(icon, destination)

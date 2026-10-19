from pathlib import Path
p=Path('android/app/src/main/AndroidManifest.xml')
s=p.read_text().replace('<application', '<uses-permission android:name="android.permission.INTERNET"/>\n    <application',1)
s=s.replace('<application', '<application android:allowBackup="false" android:fullBackupContent="false"',1)
s=s.replace('android:label="reading_practice"','android:label="Reading Circle"')
p.write_text(s)
p=Path('android/app/build.gradle.kts')
s=p.read_text()
s='import java.util.Properties\nimport java.io.FileInputStream\n'+s
s=s.replace('android {', '''val releaseProperties = Properties()
val releasePropertiesFile = rootProject.file("key.properties")
if (releasePropertiesFile.exists()) {
    releaseProperties.load(FileInputStream(releasePropertiesFile))
}
android {''',1)
s=s.replace('    buildTypes {','''    signingConfigs {
        if (releasePropertiesFile.exists()) {
            create("release") {
                keyAlias = releaseProperties.getProperty("keyAlias")
                keyPassword = releaseProperties.getProperty("keyPassword")
                storeFile = file(releaseProperties.getProperty("storeFile"))
                storePassword = releaseProperties.getProperty("storePassword")
            }
        }
    }
    buildTypes {''',1)
s=s.replace('signingConfig = signingConfigs.getByName("debug")', '''signingConfig = if (releasePropertiesFile.exists()) signingConfigs.getByName("release") else signingConfigs.getByName("debug")''')
p.write_text(s)

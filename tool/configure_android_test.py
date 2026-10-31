import runpy
import tempfile
import unittest
from pathlib import Path


class ConfigureAndroidTest(unittest.TestCase):
    def test_existing_scaffold_is_idempotent_and_retains_signing(self):
        script = Path(__file__).with_name('configure_android.py').resolve()
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            manifest = root / 'android/app/src/main/AndroidManifest.xml'
            manifest.parent.mkdir(parents=True)
            manifest.write_text('<manifest><application android:label="reading_practice"></application></manifest>')
            gradle = root / 'android/app/build.gradle.kts'
            gradle.write_text('android {\n    buildTypes {\n signingConfig = signingConfigs.getByName("debug")\n}\n}')
            import os
            previous = Path.cwd()
            try:
                os.chdir(root)
                runpy.run_path(str(script))
                first = (manifest.read_text(), gradle.read_text())
                runpy.run_path(str(script))
                self.assertEqual(first, (manifest.read_text(), gradle.read_text()))
                self.assertEqual(manifest.read_text().count('android.permission.RECORD_AUDIO'), 1)
                self.assertIn('android:allowBackup="false"', first[0])
                self.assertIn('android:label="LiteraC"', first[0])
                self.assertIn('signingConfigs.getByName("release")', first[1])
            finally:
                os.chdir(previous)


if __name__ == '__main__':
    unittest.main()

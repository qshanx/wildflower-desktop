import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]/'scripts/release'))
from plan import plan
import promote

class ReleaseTests(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root=Path(tmp.name)
        self.windows('x64','0.1.18')
        self.windows('arm64','0.1.18')
        (self.root/'mac-appcast.xml').write_text("""
        <rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle"><channel><item>
        <sparkle:version>208</sparkle:version>
        <sparkle:shortVersionString>0.1.19</sparkle:shortVersionString>
        </item></channel></rss>""")

    def windows(self,arch,value):
        data={'Assets':[{'Type':kind,'Version':value} for kind in ['Full','Delta']]}
        (self.root/f'releases.win-{arch}.json').write_text(json.dumps(data))

    def test_common_patch(self):
        self.assertEqual(plan(self.root),dict(previous='0.1.18',mac='0.1.19',oldbuild=208,version='0.1.20',build=209))
        for arch in ('x64','arm64'):
            self.windows(arch,'0.2.9')
        self.assertEqual(plan(self.root)['version'],'0.2.10')

    def test_inconsistent_baselines_stop_release(self):
        self.windows('x64','0.1.20')
        with self.assertRaises(ValueError):
            plan(self.root)

    def test_failed_runner_blocked(self):
        with patch.dict('os.environ',RUN_ID='123',GITHUB_REPOSITORY=promote.REPO), \
             patch.object(promote,'api',return_value={'path':'.github/workflows/paired.yml','conclusion':'failure'}), \
             patch.object(promote,'gh') as cli:
            with self.assertRaises(ValueError):
                promote.main()
            cli.assert_not_called()

    def test_incorrect_asset_rejected(self):
        with patch.object(promote,'api',return_value={'assets':[{'name':'mac-appcast.xml','digest':'sha256:bad'}]}):
            with self.assertRaises(ValueError):
                promote.verify('example',[self.root/'mac-appcast.xml'])

if __name__=='__main__':
    unittest.main()

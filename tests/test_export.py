"""跨平臺匯出回歸測試。執行 python -m unittest discover -s tests。"""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from export_rime import ROOT, export


class ExportTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.dest = Path(temp.name) / 'rime'

    def test_auto(self):
        subprocess.run([sys.executable, str(ROOT / 'export_rime.py'), str(self.dest)], check=True)
        self.assertEqual((self.dest / 'xuma_l_symbols.yaml').exists(), sys.platform == 'win32')
        self.assertFalse((self.dest / 'xuma_qshare.custom.yaml').exists())
        for name in ('user.yaml', 'installation.yaml', 'build', 'sync', '.git'):
            self.assertFalse((self.dest / name).exists())

    def test_windows(self):
        export(self.dest, 'windows', qs=True)
        schema = (self.dest / 'xuma_L.schema.yaml').read_text('utf8')
        self.assertIn('Control+Shift+F', schema)
        self.assertIn('xuma_l_user/menu_proc', schema)
        self.assertIn('xuma_qshare', (self.dest / 'default.custom.yaml').read_text('utf8'))
        self.assertTrue((self.dest / 'xuma_qshare.custom.yaml').is_file())
        self.assertFalse((self.dest / 'tools').exists())
        for token in ('mode_hint', 'add_word', 'Super+f'):
            self.assertNotIn(token, schema)
        self.assertNotIn('mode_hint', (self.dest / 'luna_pinyin.custom.yaml').read_text('utf8'))
        self.assertFalse(list(self.dest.rglob('add_*.lua')))
        self.assertFalse(list(self.dest.rglob('mode_hint.lua')))

    def test_linux(self):
        export(self.dest, 'linux')
        for path in [ROOT / 'xuma_L.schema.yaml', ROOT / 'symbols.yaml', ROOT / 'xuma_L.dict.yaml',
                     *(ROOT / 'lua').rglob('*.lua')]:
            self.assertEqual((self.dest / path.relative_to(ROOT)).read_bytes(), path.read_bytes())
        self.assertIn('mode_hint', (self.dest / 'luna_pinyin.custom.yaml').read_text('utf8'))
        self.assertTrue((self.dest / 'tools/handpick_commit.sh').is_file())
        self.assertTrue((self.dest / 'tools/dict_pipeline/log').is_dir())
        self.assertFalse(list(self.dest.rglob('spool_pending*')))
        self.assertFalse(list(self.dest.rglob('*.log')))

    def test_refuse_existing_and_wrong_platform(self):
        with self.assertRaises(ValueError):
            export(self.dest, 'linux', qs=True)
        self.assertFalse(self.dest.exists())
        self.dest.mkdir()
        with self.assertRaises(FileExistsError):
            export(self.dest, 'windows')
        self.assertEqual(list(self.dest.iterdir()), [])

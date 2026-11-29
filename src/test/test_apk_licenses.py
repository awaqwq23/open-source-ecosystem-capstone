import gzip
import io
import unittest
from pathlib import Path
from zipfile import ZipFile

from check_plugin_apk import check_licenses

ROOT = Path(__file__).resolve().parents[2]
APP = ROOT / 'src/Luotopia-app'


class ApkLicenseTests(unittest.TestCase):
    def test_source_notices_preserved(self):
        notice = (APP / 'LICENSE').read_text(encoding='utf-8')
        normalize = lambda s: ' '.join(s.split())
        for path in [ROOT / 'LICENSE', APP / 'assets/qweather_icons/LICENSE']:
            self.assertIn(normalize(path.read_text(encoding='utf-8')), normalize(notice))
        for path in (ROOT / 'src/plugin/flutter_qjs_next/cxx/quickjs').glob('*'):
            if path.suffix not in ('.c', '.h'):
                continue
            header = path.read_text(encoding='utf-8').split('*/', 1)[0]
            if 'Permission is hereby granted' in header:
                text = '\n'.join(line.removeprefix(' * ').removeprefix(' *').strip()
                                 for line in header.splitlines()[1:])
                self.assertIn(normalize(text), normalize(notice), str(path))

    def test_apk_rejects_missing_and_truncated_notices(self):
        text = (APP / 'LICENSE').read_text(encoding='utf-8')
        for contents, valid in [(text, True), ('', False), (text[:200], False)]:
            with self.subTest(valid=valid):
                stream = io.BytesIO()
                with ZipFile(stream, 'w') as archive:
                    archive.writestr('assets/flutter_assets/NOTICES.Z', gzip.compress(contents.encode()))
                with ZipFile(stream) as archive:
                    if valid:
                        check_licenses(archive)
                    else:
                        with self.assertRaises(ValueError):
                            check_licenses(archive)

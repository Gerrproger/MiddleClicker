import importlib.util
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location('middleclicker_build', Path(__file__).resolve().parents[1] / 'scripts/build.py')
build = importlib.util.module_from_spec(spec)
spec.loader.exec_module(build)


class InstallAppTests(unittest.TestCase):
    def test_failed_install_keeps_previous_app(self):
        with tempfile.TemporaryDirectory() as directory:
            dist = Path(directory)
            app = dist / 'MiddleClicker.app'
            app.mkdir()
            (app / 'previous').write_text('previous')
            with patch.object(build, 'DIST', dist), patch.object(build, 'APP', app):
                with self.assertRaises(OSError):
                    build.install_app(dist / 'missing.app')
            self.assertEqual((app / 'previous').read_text(), 'previous')
            self.assertEqual(list(dist.iterdir()), [app])

    def test_successful_install_replaces_previous_app(self):
        with tempfile.TemporaryDirectory() as directory:
            dist = Path(directory)
            app = dist / 'MiddleClicker.app'
            staged = dist / 'staged.app'
            app.mkdir()
            staged.mkdir()
            (app / 'previous').write_text('previous')
            (staged / 'new').write_text('new')
            with patch.object(build, 'DIST', dist), patch.object(build, 'APP', app):
                build.install_app(staged)
            self.assertEqual((app / 'new').read_text(), 'new')
            self.assertFalse((app / 'previous').exists())
            self.assertEqual(list(dist.iterdir()), [app])


if __name__ == '__main__':
    unittest.main()

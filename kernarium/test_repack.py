# SPDX-License-Identifier: GPL-2.0-or-later
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
import zipfile


APP = "Payload/Andarium.app/"


class RepackTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.original, self.small, self.output = [
            Path(tmp.name) / name for name in ("base.ipa", "small.zip", "output.ipa")
        ]
        with zipfile.ZipFile(self.original, "w") as z:
            z.writestr(APP + "Frameworks/lib", b"framework")
            z.writestr(APP + "andarium-system/guest/system.img", b"disk")
        with zipfile.ZipFile(self.small, "w") as z:
            z.writestr(APP + "app", b"app")
        self.output.write_bytes(b"previous release")

    def repack(self, path):
        return subprocess.run([sys.executable, Path(__file__).with_name("repack.py"),
                               self.original, self.small, path], capture_output=True)

    def test_rejected_small_zip_preserves_previous_release(self):
        with zipfile.ZipFile(self.small, "a") as z:
            z.writestr(APP + "Frameworks/unexpected", b"extra")
        self.assertNotEqual(self.repack(self.output).returncode, 0)
        self.assertEqual(self.output.read_bytes(), b"previous release")

    def test_destination_cannot_replace_either_input(self):
        for path in (self.original, self.small):
            with self.subTest(path=path):
                before = path.read_bytes()
                self.assertNotEqual(self.repack(path).returncode, 0)
                self.assertEqual(path.read_bytes(), before)

    def test_publish_only_selected_entries(self):
        self.assertEqual(self.repack(self.output).returncode, 0)
        with zipfile.ZipFile(self.output) as z:
            self.assertEqual(z.namelist(), [APP + "app", APP + "Frameworks/lib"])
            self.assertIsNone(z.testzip())


if __name__ == "__main__":
    unittest.main()

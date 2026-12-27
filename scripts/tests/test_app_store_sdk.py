from pathlib import Path
import plistlib
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/ios/app-store-sdk.py"


class AppStoreSdkTest(unittest.TestCase):
    def check(self, entries, fmt=plistlib.FMT_BINARY):
        with TemporaryDirectory() as tmp:
            ipa_path = Path(tmp) / "Exported app.ipa"
            with ZipFile(ipa_path, "w") as ipa:
                for bundle, plist in entries.items():
                    ipa.writestr(f"Payload/{bundle}/Info.plist", plistlib.dumps(plist, fmt=fmt))
            return self.run_guard(ipa_path)

    def run_guard(self, path):
        return subprocess.run([sys.executable, "-I", SCRIPT, "ipa", path], capture_output=True, text=True)

    def test_refuses_an_outdated_sdk_and_accepts_ios_27(self):
        for fmt in [plistlib.FMT_XML, plistlib.FMT_BINARY]:
            for sdk, code in [("iphoneos26.5", 1), ("iphoneos26.99", 1), ("iphoneos27.0", 0), ("iphoneos27.2.1", 0), ("iphoneos28", 0)]:
                with self.subTest(sdk=sdk, fmt=fmt):
                    result = self.check({"LogYourBody.app": {"DTSDKName": sdk}}, fmt)
                    self.assertEqual(result.returncode, code, result)
                    if code:
                        self.assertIn(f"{sdk} is below iOS 27", result.stderr)

    def test_reads_the_app_and_not_an_extension(self):
        result = self.check({
            "LogYourBody.app": {"DTSDKName": "iphoneos26.5"},
            "LogYourBody.app/PlugIns/Widget.appex": {"DTSDKName": "iphoneos27.2"},
        })
        self.assertEqual(result.returncode, 1, result)
        self.assertIn("iphoneos26.5 is below iOS 27", result.stderr)

    def test_a_missing_or_unreadable_sdk_is_refused(self):
        for entries, expected in [
            ({}, "found 0"),
            ({"Main.app": {}}, "missing DTSDKName"),
            ({"Main.app": {"DTSDKName": "iphonesimulator27.2"}}, "device SDK"),
            ({"Main.app": {"DTSDKName": "iphoneos27.2beta"}}, "device SDK"),
            ({"Main.app": {"DTSDKName": "iphoneos27.2"}, "Other.app": {}}, "found 2"),
        ]:
            with self.subTest(expected=expected):
                result = self.check(entries)
                self.assertEqual(result.returncode, 1, result)
                self.assertIn(expected, result.stderr)

    def test_a_missing_or_corrupt_ipa_is_refused(self):
        with TemporaryDirectory() as tmp:
            corrupt = Path(tmp) / "corrupt.ipa"
            corrupt.write_bytes(b"not a zip")
            for path in [corrupt, Path(tmp) / "absent.ipa"]:
                with self.subTest(path=path.name):
                    result = self.run_guard(path)
                    self.assertEqual(result.returncode, 1, result)
                    self.assertIn("::error", result.stderr)


if __name__ == "__main__":
    unittest.main()

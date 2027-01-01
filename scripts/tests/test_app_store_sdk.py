import contextlib
import hashlib
import io
import os
from pathlib import Path
import plistlib
import runpy
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/ios/app-store-sdk.py"
sdk_guard = runpy.run_path(SCRIPT)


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

    def test_xcode_setup_checks_self_hosted_version_and_sdk_before_exporting(self):
        select_xcode = sdk_guard["select_xcode"]
        pin = (ROOT / ".xcode-version").read_text().strip()
        for xcode, sdk, error in [
            (pin, pin, None),
            ("26.6", "26.5", f"Install or select Xcode {pin}"),
            (pin, "26.5", "below iOS 27"),
        ]:
            with self.subTest(xcode=xcode, sdk=sdk), TemporaryDirectory() as tmp:
                environment = Path(tmp) / "github-env"
                developer = Path(tmp) / "Xcode.app/Contents/Developer"
                developer.mkdir(parents=True)

                def check_output(args, env, text):
                    if args[0] == "xcode-select":
                        self.assertNotIn("DEVELOPER_DIR", env)
                        return str(developer)
                    self.assertEqual(env["DEVELOPER_DIR"], str(developer))
                    if args == ("xcodebuild", "-version"):
                        return f"Xcode {xcode}\nBuild version 27B52"
                    self.assertEqual(args, ("xcrun", "--sdk", "iphoneos", "--show-sdk-version"))
                    return sdk

                with patch.dict(os.environ, RUNNER_ENVIRONMENT="self-hosted",
                                GITHUB_ENV=str(environment), DEVELOPER_DIR="/wrong/toolchain"), \
                        patch.object(Path, "is_dir", lambda candidate: candidate == developer), \
                        patch.object(subprocess, "check_output", side_effect=check_output), \
                        contextlib.redirect_stdout(io.StringIO()):
                    if error:
                        with self.assertRaisesRegex(ValueError, error):
                            select_xcode()
                        self.assertFalse(environment.exists())
                    else:
                        select_xcode()
                        self.assertEqual(environment.read_text(), f"DEVELOPER_DIR={developer}\n")

    def test_diagnostics_only_executes_reviewed_pin_and_guard(self):
        source = (ROOT / ".github/workflows/ios-ui-diagnostics.yml").read_text()
        for path in [ROOT / ".xcode-version", SCRIPT]:
            digest = hashlib.sha256(path.read_bytes()).hexdigest()
            self.assertIn(f"'{path.relative_to(ROOT)}': '{digest}'", source)
        self.assertLess(source.index("Validate reviewed composed tooling"), source.index("app-store-sdk.py setup"))


if __name__ == "__main__":
    unittest.main()

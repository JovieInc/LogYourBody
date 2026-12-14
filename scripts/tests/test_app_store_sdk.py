import contextlib
from datetime import date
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
check_sdk = sdk_guard["check_sdk"]
CUTOFF = date(2027, 4, 1)


class AppStoreSdkTest(unittest.TestCase):
    def test_current_sdk_minimum_starts_on_april_28(self):
        output = io.StringIO()
        with contextlib.redirect_stdout(output):
            check_sdk("iphoneos25.9", date(2026, 4, 27))
        self.assertIn("::warning", output.getvalue())
        with self.assertRaisesRegex(ValueError, "below iOS 26"):
            check_sdk("iphoneos25.99", date(2026, 4, 28))

    def test_next_sdk_warns_at_sixty_days_and_blocks_at_cutoff(self):
        for today, warns in [(date(2027, 1, 30), False), (date(2027, 1, 31), True), (date(2027, 3, 31), True)]:
            with self.subTest(today=today), contextlib.redirect_stdout(io.StringIO()) as output:
                check_sdk("iphoneos26.99", today)
                self.assertEqual("::warning" in output.getvalue(), warns)
        with self.assertRaisesRegex(ValueError, "below iOS 27"):
            check_sdk("iphoneos26.99", CUTOFF)

    def test_current_future_and_invalid_sdk_names(self):
        with contextlib.redirect_stdout(io.StringIO()) as output:
            for sdk in ["iphoneos27.0", "iphoneos27.2.1", "iphoneos28"]:
                check_sdk(sdk, CUTOFF)
            self.assertNotIn("::warning", output.getvalue())
        for sdk in ["", "iphonesimulator27.2", "iphoneos27.2beta", "iphoneos027", "27.2"]:
            with self.subTest(sdk=sdk), self.assertRaisesRegex(ValueError, "device SDK"):
                check_sdk(sdk, CUTOFF)

    def test_exported_ipa_uses_the_top_level_app_plist(self):
        for fmt in [plistlib.FMT_XML, plistlib.FMT_BINARY]:
            with self.subTest(fmt=fmt), TemporaryDirectory() as tmp:
                ipa_path = Path(tmp) / "Exported app.ipa"
                with ZipFile(ipa_path, "w") as ipa:
                    ipa.writestr("Payload/LogYourBody.app/Info.plist", plistlib.dumps({"DTSDKName": "iphoneos26.99"}, fmt=fmt))
                    ipa.writestr("Payload/LogYourBody.app/PlugIns/Widget.appex/Info.plist", plistlib.dumps({"DTSDKName": "iphoneos27.2"}))
                with self.assertRaisesRegex(ValueError, "iphoneos26.99 is below iOS 27"):
                    check_sdk(sdk_guard["read_ipa_sdk"](ipa_path), CUTOFF)

    def test_missing_or_ambiguous_ipa_metadata_fails_closed(self):
        for entries, expected in [
            ([], "found 0"),
            ([("Main", {})], "missing DTSDKName"),
            ([("Main", {"DTSDKName": "iphoneos27.2"}), ("Other", {})], "found 2"),
        ]:
            with self.subTest(expected=expected), TemporaryDirectory() as tmp:
                ipa_path = Path(tmp) / "Fixture.ipa"
                with ZipFile(ipa_path, "w") as ipa:
                    for app, plist in entries:
                        ipa.writestr(f"Payload/{app}.app/Info.plist", plistlib.dumps(plist))
                result = subprocess.run([sys.executable, "-I", SCRIPT, "ipa", ipa_path], capture_output=True, text=True)
                self.assertEqual(result.returncode, 1, result)
                self.assertIn(expected, result.stderr)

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
                            select_xcode(CUTOFF)
                        self.assertFalse(environment.exists())
                    else:
                        select_xcode(CUTOFF)
                        self.assertEqual(environment.read_text(), f"DEVELOPER_DIR={developer}\n")

    def test_diagnostics_only_executes_reviewed_pin_and_guard(self):
        source = (ROOT / ".github/workflows/ios-ui-diagnostics.yml").read_text()
        for path in [ROOT / ".xcode-version", SCRIPT]:
            digest = hashlib.sha256(path.read_bytes()).hexdigest()
            self.assertIn(f"'{path.relative_to(ROOT)}': '{digest}'", source)
        self.assertLess(source.index("Validate reviewed composed tooling"), source.index("app-store-sdk.py setup"))


if __name__ == "__main__":
    unittest.main()

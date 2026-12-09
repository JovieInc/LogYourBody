"""Fixtures for the launch-quality fingerprint contract."""

from __future__ import annotations

import importlib.util
import json
import os
from pathlib import Path
import subprocess
import tempfile
import textwrap
import unittest
from unittest.mock import patch


ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location(
    "launch_quality_inputs", ROOT / ".github/scripts/launch-quality-inputs.py"
)
inputs = importlib.util.module_from_spec(SPEC)
assert SPEC and SPEC.loader
SPEC.loader.exec_module(inputs)


def git(root: Path, *args: str) -> str:
    return subprocess.check_output(["git", *args], cwd=root, text=True).strip()


class LaunchQualityInputsTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.root = Path(self.temp.name)
        git(self.root, "init", "-b", "main")
        git(self.root, "config", "user.name", "Fixture")
        git(self.root, "config", "user.email", "fixture@example.invalid")
        all_paths = set(inputs.REQUIRED_PATHS)
        all_paths.update(inputs.FILE_INPUTS)
        for path in inputs.TREE_INPUTS:
            all_paths.add(path + "/fixture.txt")
        for path in all_paths:
            target = self.root / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(b"fixture:" + path.encode())
        (self.root / inputs.BASELINE_PATH).write_bytes(b'{"coverage":1}\n')
        git(self.root, "add", "-A")
        git(self.root, "commit", "-m", "fixture")
        self.head = git(self.root, "rev-parse", "HEAD")
        git(self.root, "update-ref", "refs/remotes/origin/main", self.head)

    def tearDown(self):
        self.temp.cleanup()

    @staticmethod
    def probe(_root, *args):
        if args == ("xcodebuild", "-version"):
            return b"Xcode 26.2\nBuild version 17C52\n"
        if args == ("sw_vers", "-productVersion"):
            return b"26.2\n"
        if args == ("sw_vers", "-buildVersion"):
            return b"25C56\n"
        if args == ("xcrun", "simctl", "list", "--json"):
            return json.dumps({
                "runtimes": [{
                    "identifier": "com.apple.CoreSimulator.SimRuntime.iOS-26-2",
                    "version": "26.2", "buildversion": "23C52",
                    "isAvailable": True, "path": "/unstable/path",
                }],
                "devicetypes": [
                    {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-17"},
                    {"identifier": "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5"},
                    {"identifier": "com.apple.CoreSimulator.SimDeviceType.Apple-Watch-Series-11"},
                ],
                "devices": {"com.apple.CoreSimulator.SimRuntime.iOS-26-2": [
                    {"name": "iPhone 17", "isAvailable": True, "udid": "unstable-uuid", "state": "Booted",
                     "deviceTypeIdentifier": "com.apple.CoreSimulator.SimDeviceType.iPhone-17"}
                ]},
            }).encode()
        raise AssertionError(args)

    def test_non_ios_commit_and_new_base_with_identical_coverage_do_not_change_fingerprint(self):
        with patch.dict(os.environ, {"BASE_SHA": self.head}):
            first = inputs.fingerprint(self.root, self.probe)
        (self.root / "web.txt").write_text("unrelated")
        git(self.root, "add", "web.txt")
        git(self.root, "commit", "-m", "web-only")
        with patch.dict(os.environ, {"BASE_SHA": git(self.root, "rev-parse", "HEAD")}):
            second = inputs.fingerprint(self.root, self.probe)
        self.assertRegex(first, r"^[0-9a-f]{64}$")
        self.assertEqual(first, second)

    def test_toolchain_build_identifier_changes_fingerprint(self):
        def other_xcode(_root, *args):
            if args == ("xcodebuild", "-version"):
                return b"Xcode 26.2\nBuild version 17C53\n"
            return self.probe(_root, *args)

        with patch.dict(os.environ, {"BASE_SHA": self.head}):
            original = inputs.fingerprint(self.root, self.probe)
            changed = inputs.fingerprint(self.root, other_xcode)
        self.assertNotEqual(original, changed)

    def test_each_declared_file_class_changes_fingerprint(self):
        paths = (
            "apps/ios/LogYourBody/App.swift",
            "apps/ios/LogYourBody.xcodeproj/project.pbxproj",
            "apps/ios/LogYourBody.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved",
            "scripts/ios/launch-quality-audit.sh",
            "scripts/ios/launch_quality_helper.py",
            ".github/actions/setup-ios-build/action.yml",
            ".github/workflows/ios-quality.yml",
            ".github/scripts/launch-quality-receipt.py",
            "scripts/download-release-asset.sh",
        )
        with patch.dict(os.environ, {"BASE_SHA": self.head}):
            previous = inputs.fingerprint(self.root, self.probe)
            for path in paths:
                target = self.root / path
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text("modified")
                git(self.root, "add", path)
                git(self.root, "commit", "-m", f"change {path}")
                changed = inputs.fingerprint(self.root, self.probe)
                self.assertNotEqual(previous, changed, path)
                previous = changed

    def test_coverage_base_content_changes_fingerprint_even_when_head_is_unchanged(self):
        (self.root / inputs.BASELINE_PATH).write_bytes(b'{"coverage":2}\n')
        git(self.root, "add", inputs.BASELINE_PATH)
        git(self.root, "commit", "-m", "advance baseline")
        with patch.dict(os.environ, {"BASE_SHA": self.head}):
            original = inputs.fingerprint(self.root, self.probe)
        with patch.dict(os.environ, {"BASE_SHA": git(self.root, "rev-parse", "HEAD")}):
            self.assertNotEqual(original, inputs.fingerprint(self.root, self.probe))

    def test_rename_mode_change_and_deletion_change_fingerprint(self):
        old = "apps/ios/fixture.txt"
        new = "apps/ios/new fixture.txt"
        with patch.dict(os.environ, {"BASE_SHA": self.head}):
            original = inputs.fingerprint(self.root, self.probe)
            git(self.root, "mv", old, new)
            git(self.root, "commit", "-m", "rename file")
            renamed = inputs.fingerprint(self.root, self.probe)
            (self.root / new).chmod(0o755)
            git(self.root, "add", new)
            git(self.root, "commit", "-m", "change executable mode")
            executable = inputs.fingerprint(self.root, self.probe)
            git(self.root, "rm", new)
            git(self.root, "commit", "-m", "remove file")
            removed = inputs.fingerprint(self.root, self.probe)
        self.assertEqual(4, len({original, renamed, executable, removed}))

    def assert_pr_routing(self, base, expected):
        output = self.root / "output"
        output.write_text("")
        subprocess.run(
            ["bash", ROOT / ".github/scripts/detect-changes.sh"],
            cwd=self.root, check=True,
            env={**os.environ, "BASE_SHA": base, "HEAD_SHA": git(self.root, "rev-parse", "HEAD"),
                 "GITHUB_EVENT_NAME": "pull_request", "GITHUB_OUTPUT": str(output), "PR_DRAFT": "false"},
        )
        self.assertIn(f"ios_quality={expected}", output.read_text().splitlines())

    def test_pr_router_selects_receipt_contract_changes_but_not_web_only_changes(self):
        for path, expected in (
            ("apps/web/index.ts", "false"),
            (".gitattributes", "true"),
            (".github/scripts/launch-quality-inputs.py", "true"),
            (".github/scripts/launch-quality-receipt.py", "true"),
            ("scripts/download-release-asset.sh", "true"),
        ):
            with self.subTest(path=path):
                base = git(self.root, "rev-parse", "HEAD")
                target = self.root / path
                target.parent.mkdir(parents=True, exist_ok=True)
                target.write_text("changed")
                git(self.root, "add", path)
                git(self.root, "commit", "-m", f"change {path}")
                self.assert_pr_routing(base, expected)

    def test_moving_non_ascii_source_out_of_native_scope_still_selects_the_gate(self):
        path = "apps/ios/Résumé.swift"
        (self.root / path).write_text("source")
        git(self.root, "add", path)
        git(self.root, "commit", "-m", "add native source")
        base = git(self.root, "rev-parse", "HEAD")
        git(self.root, "mv", path, "Résumé.swift")
        git(self.root, "commit", "-m", "move source outside the iOS tree")
        self.assert_pr_routing(base, "true")

    def test_simulator_facts_use_stable_identifiers_not_transient_device_data(self):
        facts = inputs.xcode_facts(self.root, self.probe)
        self.assertEqual(
            facts["iOSSimulator"]["deviceTypes"],
            [
                "com.apple.CoreSimulator.SimDeviceType.iPad-Pro-13-inch-M5",
                "com.apple.CoreSimulator.SimDeviceType.iPhone-17",
            ],
        )
        serialized = json.dumps(facts)
        self.assertNotIn("/unstable/path", serialized)
        self.assertNotIn("unstable-uuid", serialized)
        self.assertNotIn("Booted", serialized)

    def probe_with_inventory(self, mutate):
        def probe(root, *args):
            result = self.probe(root, *args)
            if args == ("xcrun", "simctl", "list", "--json"):
                inventory = json.loads(result)
                mutate(inventory)
                return json.dumps(inventory).encode()
            return result

        return probe

    def test_simulator_identity_must_include_runtime_build_and_device_type(self):
        runtime = "com.apple.CoreSimulator.SimRuntime.iOS-26-2"
        for mutate in (
            lambda inventory: inventory["runtimes"][0].pop("buildversion"),
            lambda inventory: inventory["devices"][runtime][0].update(deviceTypeIdentifier=""),
            lambda inventory: inventory["devices"][runtime].clear(),
        ):
            with self.assertRaisesRegex(ValueError, "available|destination"):
                inputs.xcode_facts(self.root, self.probe_with_inventory(mutate))

    def test_same_inventory_with_a_different_selected_iphone_has_a_different_key(self):
        def add_device(inventory, state):
            device_type = "com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro"
            inventory["devicetypes"].append({"identifier": device_type})
            inventory["devices"]["com.apple.CoreSimulator.SimRuntime.iOS-26-2"].append(
                {"name": "iPhone 17 Pro", "isAvailable": True, "udid": "1", "state": state,
                 "deviceTypeIdentifier": device_type}
            )
            inventory["devices"]["com.apple.CoreSimulator.SimRuntime.iOS-26-2"][0]["state"] = "Shutdown"
            if state == "Shutdown":
                inventory["devices"]["com.apple.CoreSimulator.SimRuntime.iOS-26-2"][0]["state"] = "Booted"

        with patch.dict(os.environ, {"BASE_SHA": self.head}):
            first = inputs.fingerprint(
                self.root, self.probe_with_inventory(lambda inv: add_device(inv, "Shutdown")),
            )
            second = inputs.fingerprint(
                self.root, self.probe_with_inventory(lambda inv: add_device(inv, "Booted")),
            )
        self.assertNotEqual(first, second)

    def test_declared_dirty_and_untracked_inputs_fail_closed(self):
        with patch.dict(os.environ, {"BASE_SHA": self.head}):
            (self.root / "apps/ios/fixture.txt").write_text("changed")
            with self.assertRaisesRegex(ValueError, "dirty"):
                inputs.fingerprint(self.root, self.probe)
            (self.root / "apps/ios/fixture.txt").write_bytes(b"fixture:apps/ios/fixture.txt")
            (self.root / "scripts/ios/unexpected.py").write_text("pass")
            with self.assertRaisesRegex(ValueError, "dirty"):
                inputs.fingerprint(self.root, self.probe)

    def test_missing_comparison_baseline_is_not_reused(self):
        git(self.root, "checkout", "--orphan", "prior")
        git(self.root, "rm", "-rf", ".")
        (self.root / "prior.txt").write_text("no baseline")
        git(self.root, "add", "prior.txt")
        git(self.root, "commit", "-m", "prior without baseline")
        base = git(self.root, "rev-parse", "HEAD")
        git(self.root, "checkout", "main")
        with patch.dict(os.environ, {"BASE_SHA": base}):
            with self.assertRaisesRegex(ValueError, "comparison coverage baseline is missing"):
                inputs.fingerprint(self.root, self.probe)

    def test_missing_dependency_lock_fails_closed_even_after_a_commit(self):
        lock = next(path for path in inputs.REQUIRED_PATHS if path.endswith("/Package.resolved"))
        git(self.root, "rm", lock)
        git(self.root, "commit", "-m", "drop dependency lock")
        with patch.dict(os.environ, {"BASE_SHA": self.head}):
            with self.assertRaisesRegex(ValueError, "required launch-quality inputs missing"):
                inputs.fingerprint(self.root, self.probe)

    def test_audit_that_rewrites_dependency_inputs_cannot_publish_a_receipt(self):
        quality = (ROOT / ".github/workflows/ios-quality.yml").read_text()
        step = quality.split("id: receipt-source", 1)[1].split("run: |\n", 1)[1].split("\n\n", 1)[0]
        output = self.root / "receipt-output"
        env = {**os.environ, "GITHUB_SHA": self.head, "GITHUB_OUTPUT": str(output)}
        subprocess.run(["bash", "-c", textwrap.dedent(step)], cwd=self.root, env=env, check=True)
        self.assertEqual("unchanged=true\n", output.read_text())
        output.write_text("")
        lock = next(path for path in inputs.REQUIRED_PATHS if path.endswith("/Package.resolved"))
        (self.root / lock).write_text("Xcode updated package resolution")
        subprocess.run(["bash", "-c", textwrap.dedent(step)], cwd=self.root, env=env, check=True)
        self.assertEqual("", output.read_text())


if __name__ == "__main__":
    unittest.main()

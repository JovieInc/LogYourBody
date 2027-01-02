import unittest
from pathlib import Path
import runpy

ROOT = Path(__file__).resolve().parents[2]
GUARD = runpy.run_path(str(ROOT / "scripts/ios/purchases_ios_pin.py"))


LOCK = """
{
  "pins": [
    {
      "identity": "purchases-ios",
      "state": { "revision": "deadbeef", "version": "%s" }
    }
  ],
  "version": 3
}
"""

PROJECT = """
		AD050C472EC061040082A313 /* XCRemoteSwiftPackageReference "purchases-ios" */ = {
			isa = XCRemoteSwiftPackageReference;
			repositoryURL = "https://github.com/RevenueCat/purchases-ios";
			requirement = {
				kind = upToNextMajorVersion;
				minimumVersion = %s;
			};
		};
		AD050C4E2EC135360082A313 /* RevenueCat */ = {
			isa = XCSwiftPackageProductDependency;
			package = AD050C472EC061040082A313 /* XCRemoteSwiftPackageReference "purchases-ios" */;
			productName = RevenueCat;
		};
%s
"""

UI_PRODUCT = """
		AD050C502EC135360082A313 /* RevenueCatUI */ = {
			isa = XCSwiftPackageProductDependency;
			package = AD050C472EC061040082A313 /* XCRemoteSwiftPackageReference "purchases-ios" */;
			productName = RevenueCatUI;
		};
"""


class PurchasesIosPinTest(unittest.TestCase):
    def check(self, version, minimum, ui=False, imported=None):
        return GUARD["check"](
            LOCK % version,
            PROJECT % (minimum, UI_PRODUCT if ui else ""),
            set(imported or ["RevenueCat"]),
        )

    def test_current_tree_compiles_without_revenuecatui(self):
        errors = GUARD["check"](
            GUARD["LOCK"].read_text(),
            GUARD["PROJECT"].read_text(),
            GUARD["imported_modules"](GUARD["APP_SWIFT"]),
        )
        self.assertEqual(errors, [])
        self.assertGreaterEqual(GUARD["parse_version"](GUARD["lock_version"](GUARD["LOCK"].read_text())), GUARD["MINIMUM"])
        self.assertNotIn("RevenueCatUI", GUARD["linked_products"](GUARD["PROJECT"].read_text()))

    def test_swift_64_floor_rejects_547(self):
        errors = self.check("5.47.0", "5.47.0")
        self.assertTrue(any("5.47.0" in error and "Swift 6.4" in error for error in errors), errors)

    def test_5780_with_unused_ui_is_the_launch_quality_failure(self):
        errors = self.check("5.78.0", "5.78.0", ui=True)
        self.assertTrue(any("localizedPricePerPeriod" in error for error in errors), errors)
        self.assertTrue(any("never imported" in error for error in errors), errors)

    def test_5780_without_ui_is_accepted(self):
        self.assertEqual(self.check("5.78.0", "5.78.0"), [])

    def test_workflows_do_not_float_xcode(self):
        forbidden = ("latest-stable", "xcode-version: '16.1'", "xcode-version: '15.4'", "xcode-version: latest-stable")
        for path in (ROOT / ".github").rglob("*.yml"):
            text = path.read_text()
            for needle in forbidden:
                self.assertNotIn(needle, text, path)

    def test_xcode_pin_is_exact_27(self):
        pin = (ROOT / ".xcode-version").read_text().strip()
        self.assertRegex(pin, r"^27\.[0-9]+(?:\.[0-9]+)?$")


if __name__ == "__main__":
    unittest.main()

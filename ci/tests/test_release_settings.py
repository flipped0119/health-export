import json
import os
from pathlib import Path
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[2]
DEV_SH = ROOT / "ci/dev.sh"

FAKE_XCODEBUILD = """#!{python}
import json, os, sys

log_path = os.environ["FAKE_XCODEBUILD_LOG"]
with open(log_path, "a", encoding="utf-8") as handle:
    handle.write(json.dumps(sys.argv[1:]) + "\\n")

with open(os.environ["FAKE_XCODEBUILD_RESPONSES"], encoding="utf-8") as handle:
    responses = json.load(handle)

target = None
for index, arg in enumerate(sys.argv[1:]):
    if arg == "-target" and index + 2 < len(sys.argv):
        target = sys.argv[index + 2]

entry = responses.get(target, responses.get("*", {{"exit": 1, "stdout": ""}}))
sys.stdout.write(entry.get("stdout", ""))
sys.exit(entry.get("exit", 0))
"""


class ReleaseSettingsTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        (self.root / "ci").mkdir()
        shutil.copy2(DEV_SH, self.root / "ci/dev.sh")
        (self.root / "project.yml").write_text("name: HealthExport\n", encoding="utf-8")
        pbxproj = self.root / "HealthExport.xcodeproj/project.pbxproj"
        pbxproj.parent.mkdir()
        pbxproj.write_text("// stub\n", encoding="utf-8")
        os.utime(self.root / "project.yml", (1_000_000, 1_000_000))
        os.utime(pbxproj, (2_000_000, 2_000_000))

        self.bin_dir = self.root / "bin"
        self.bin_dir.mkdir()
        fake = self.bin_dir / "xcodebuild"
        fake.write_text(FAKE_XCODEBUILD.format(python=sys.executable), encoding="utf-8")
        fake.chmod(fake.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)

        self.log_path = self.root / "xcodebuild.log"
        self.responses_path = self.root / "responses.json"

    def run_verify(self, responses, *targets):
        self.log_path.write_text("", encoding="utf-8")
        self.responses_path.write_text(json.dumps(responses), encoding="utf-8")
        env = os.environ.copy()
        env["PATH"] = f"{self.bin_dir}:{env.get('PATH', '')}"
        env["FAKE_XCODEBUILD_LOG"] = str(self.log_path)
        env["FAKE_XCODEBUILD_RESPONSES"] = str(self.responses_path)
        result = subprocess.run(
            ["bash", str(self.root / "ci/dev.sh"), "verify-release-settings", *targets],
            cwd=self.root,
            env=env,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
        )
        calls = [
            json.loads(line)
            for line in self.log_path.read_text(encoding="utf-8").splitlines()
            if line.strip()
        ]
        return result, calls

    def test_default_targets_pass_when_release_has_no_debug(self):
        settings = (
            "Build settings for action build and target Example:\n"
            "    CONFIGURATION = Release\n"
            "    SWIFT_ACTIVE_COMPILATION_CONDITIONS = RELEASE DEBUG_LOGS\n"
            "    OTHER_SWIFT_FLAGS = -suppress-warnings -DDEBUG_LOGS -DMY_DEBUG -D RELEASE -Xcc -DDEBUG\n"
        )
        result, calls = self.run_verify({"*": {"exit": 0, "stdout": settings}})
        self.assertEqual(result.returncode, 0, result.stdout)
        expected_targets = ["HealthExportMac", "HealthExportIOS", "HealthExportWatch"]
        for target in expected_targets:
            self.assertIn(f"OK: {target} Release compilation conditions verified", result.stdout)
        self.assertEqual(len(calls), 3)
        for call, target in zip(calls, expected_targets):
            self.assertIn("-showBuildSettings", call)
            self.assertIn("-configuration", call)
            self.assertIn("Release", call)
            self.assertIn(target, call)

    def test_omitted_optional_swift_settings_pass(self):
        settings = "    CONFIGURATION = Release\n"
        result, _ = self.run_verify({"*": {"exit": 0, "stdout": settings}}, "HealthExportIOS")
        self.assertEqual(result.returncode, 0, result.stdout)

    def test_missing_or_wrong_configuration_fails(self):
        for settings in (
            "",
            "    CONFIGURATION = Debug\n",
            "    CONFIGURATION = Release\n    CONFIGURATION = Debug\n",
        ):
            with self.subTest(settings=settings):
                result, _ = self.run_verify({"*": {"exit": 0, "stdout": settings}}, "HealthExportIOS")
                self.assertEqual(result.returncode, 1, result.stdout)
                self.assertIn("missing CONFIGURATION = Release", result.stdout)

    def test_swift_active_compilation_conditions_debug_fails(self):
        for value in ("DEBUG", "$(inherited) DEBUG", 'FOO "DEBUG" BAR'):
            with self.subTest(value=value):
                settings = (
                    "    CONFIGURATION = Release\n"
                    f"    SWIFT_ACTIVE_COMPILATION_CONDITIONS = {value}\n"
                )
                result, _ = self.run_verify({"*": {"exit": 0, "stdout": settings}}, "HealthExportIOS")
                self.assertEqual(result.returncode, 1, result.stdout)
                self.assertIn("SWIFT_ACTIVE_COMPILATION_CONDITIONS contains DEBUG", result.stdout)

    def test_other_swift_flags_defining_debug_fails(self):
        cases = [
            "$(inherited) -DDEBUG",
            "$(inherited) -D DEBUG",
            '"-DDEBUG"',
            '"-D" "DEBUG"',
            '-D"DEBUG"',
            "'-D' 'DEBUG'",
            "-Xfrontend -DDEBUG",
            "-Xfrontend -D -Xfrontend DEBUG",
            "-Xfrontend -D -O -Xfrontend DEBUG",
            "-D -Xcc -DDEBUG",
            "-emit-objc-header-path=foo.h -DDEBUG",
        ]
        for value in cases:
            with self.subTest(value=value):
                settings = (
                    "    CONFIGURATION = Release\n"
                    f"    OTHER_SWIFT_FLAGS = {value}\n"
                )
                result, _ = self.run_verify({"*": {"exit": 0, "stdout": settings}}, "HealthExportIOS")
                self.assertEqual(result.returncode, 1, result.stdout)
                self.assertIn("OTHER_SWIFT_FLAGS defines DEBUG", result.stdout)

    def test_malformed_quotes_fail_closed(self):
        for key in ("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "OTHER_SWIFT_FLAGS"):
            with self.subTest(key=key):
                settings = f'    CONFIGURATION = Release\n    {key} = "-DDEBUG\n'
                result, _ = self.run_verify({"*": {"exit": 0, "stdout": settings}}, "HealthExportIOS")
                self.assertEqual(result.returncode, 1, result.stdout)
                self.assertIn(f"invalid {key}", result.stdout)

    def test_xcodebuild_failure_and_partial_target_failure(self):
        result, _ = self.run_verify({"*": {"exit": 65, "stdout": ""}}, "HealthExportIOS")
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("cannot read Release settings for HealthExportIOS", result.stdout)

        responses = {
            "HealthExportMac": {"exit": 0, "stdout": "    CONFIGURATION = Release\n"},
            "HealthExportIOS": {
                "exit": 0,
                "stdout": "    CONFIGURATION = Release\n    OTHER_SWIFT_FLAGS = $(inherited) -DDEBUG\n",
            },
            "HealthExportWatch": {"exit": 0, "stdout": "    CONFIGURATION = Release\n"},
        }
        result, _ = self.run_verify(responses)
        self.assertEqual(result.returncode, 1, result.stdout)
        self.assertIn("ERROR: HealthExportIOS: OTHER_SWIFT_FLAGS defines DEBUG", result.stdout)


if __name__ == "__main__":
    unittest.main()

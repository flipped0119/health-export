from contextlib import redirect_stderr, redirect_stdout
import io
import os
from pathlib import Path
import plistlib
import runpy
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
PYTHON = [sys.executable, str(ROOT / "ci/engineering_guards.py")]
SHELL = ["bash", str(ROOT / "ci/check_engineering_guards.sh")]
CORE = "Packages/HealthExportCore/Sources"
UI = "Packages/HealthExportUI/Sources"
APPS = ("Apps/iOS/Sources", "Apps/watchOS/Sources", "Apps/macOS/Sources")
EXEMPT = CORE + "/HealthExportCore/Destinations/RESTWebhookDestination.swift"
KEY = "NSHealthShareUsageDescription"


class GuardTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        for directory in (*APPS, CORE, UI):
            self.write(directory + "/Example.swift", "import Foundation\n")
        for app in ("iOS", "watchOS"):
            (self.root / "Apps" / app / "Info.plist").write_bytes(plistlib.dumps({KEY: "Read health data"}))

    def write(self, name, source):
        path = self.root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(source, encoding="utf-8")
        return path

    def check(self, *expected, fails=False, command=PYTHON, real=False):
        result = subprocess.run(
            command + ([] if real else ["--root", str(self.root)]),
            cwd=self.root, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
        )
        output = result.stdout
        self.assertEqual(result.returncode, int(fails), output)
        self.assertRegex(output, r"summary: scanned=\d+ Swift files, rules=\d+, warnings=\d+, failures=\d+")
        for message in expected:
            self.assertIn(message, output)
        return output

    def test_missing_and_empty_directory(self):
        path = self.root / APPS[2]
        (path / "Example.swift").unlink()
        self.check(APPS[2], "no .swift", fails=True)
        path.rmdir()
        self.check(APPS[2], "missing", fails=True, command=SHELL)

    def test_new_production_directories(self):
        client = "Packages/NewModule/Sources/Client.swift"
        app = "Apps/tvOS/Sources/App.swift"
        self.write(client, 'URLSession.shared\nfatalError("boom")')
        self.write(app, "try! work()" + "\n" * 601)
        self.check(f"{client}:1: forbidden URLSession", f"{client}:2: forbidden fatalError",
                   f"{app}:1: forbidden try!", "scanned=7 ", "warnings=1, failures=3", fails=True)

    def test_symlinked_subdirectory_beside_valid_source(self):
        with tempfile.TemporaryDirectory() as external:
            (Path(external) / "Hidden.swift").write_text("import HealthKit", encoding="utf-8")
            (self.root / CORE / "Shared").symlink_to(external, target_is_directory=True)
            self.check(f"{CORE}/Shared: symlinked directory", "scanned=5 ", "failures=1", fails=True)

    def test_symlinked_sources_and_module(self):
        base = self.root / CORE
        target = self.root / "Elsewhere"
        base.rename(target)
        base.symlink_to(target, target_is_directory=True)
        self.check(f"{CORE}: symlinked directory", "scanned=4 ", fails=True)
        base.unlink()
        base.parent.rmdir()
        base.parent.symlink_to(self.root / "Packages/HealthExportUI", target_is_directory=True)
        self.check("Packages/HealthExportCore: symlinked directory", "scanned=4 ", fails=True)

    def test_source_listing_errors(self):
        scan = runpy.run_path(PYTHON[1])["Scan"]()
        output = io.StringIO()
        with patch("os.listdir", side_effect=PermissionError("denied")), redirect_stderr(output):
            directories = scan.source_directories(self.root)
        self.assertEqual(directories, sorted((*APPS, CORE, UI)))
        self.assertEqual(scan.failures, 2)
        for parent in ("Apps", "Packages"):
            self.assertIn(f"cannot list {parent}", output.getvalue())

    def test_partial_traversal_error(self):
        main = runpy.run_path(PYTHON[1])["main"]
        walk = os.walk

        def partial_walk(base, onerror):
            yield from walk(base, onerror=onerror)
            if base == self.root / CORE:
                onerror(PermissionError("cannot traverse subdirectory"))

        output = io.StringIO()
        with patch("os.walk", partial_walk), patch.object(sys, "argv", PYTHON[1:] + ["--root", str(self.root)]):
            with redirect_stdout(output), redirect_stderr(output):
                self.assertEqual(main(), 1)
        self.assertIn("cannot traverse subdirectory", output.getvalue())
        self.assertIn("scanned=5", output.getvalue())

    def test_invalid_utf8_and_read_error(self):
        path = self.root / CORE / "Bad.swift"
        path.write_bytes(b"\xff")
        self.check("Bad.swift", "utf-8", fails=True)
        path.unlink()
        path.symlink_to("missing")
        self.check("Bad.swift", "Errno", fails=True)

    def test_plists(self):
        path = self.root / "Apps/watchOS/Info.plist"
        for value in ({}, {KEY: ""}, {KEY: " \t\n"}, {KEY: 1}, []):
            with self.subTest(value=value):
                path.write_bytes(plistlib.dumps(value))
                self.check("watchOS/Info.plist", KEY if isinstance(value, dict) else "dictionary", fails=True)
        path.write_bytes(b"<plist><dict>")
        self.check("watchOS/Info.plist", "parse plist", fails=True)
        (self.root / "Apps/iOS/Info.plist").unlink()
        self.check("iOS/Info.plist", "failures=2", fails=True)

    def test_direct_import_variants(self):
        cases = [
            "   import HealthKit",
            "#if canImport(HealthKit)\n  import HealthKit\n#elseif OTHER\nimport HealthKit\n#else\nimport HealthKit\n#endif",
            "@_spi(Testing) @_exported\n@preconcurrency\npublic import HealthKit",
            "@_spi(Testing) import HealthKit",
            "@testable import HealthKit",
            "@_implementationOnly import HealthKit",
            "import Foundation; import HealthKit",
            "let x = 1; import HealthKit",
            "import/* note */HealthKit",
            "import /* note */ class /* note */ HealthKit.HKHealthStore",
            "import HealthKit.HKObject",
            "import `HealthKit`",
            "import`HealthKit`",
            "public import`HealthKit`",
            "import class`HealthKit`.HKHealthStore",
            'let value = "hello"\nimport HealthKit',
            'let multi = """\nhi\n"""\nimport HealthKit',
            '#if flag == "x"\nimport HealthKit\n#endif',
        ]
        cases.extend(f"{access} import HealthKit" for access in "public internal package fileprivate private".split())
        cases.extend(f"import {kind} HealthKit.Symbol" for kind in
                     "class struct enum protocol func var let typealias actor".split())
        lines = "\n".join(cases).splitlines()
        for module in (CORE, UI):
            with self.subTest(module=module):
                name = module + "/Imports.swift"
                path = self.write(name, "\n".join(lines))
                output = self.check(fails=True)
                for number, line in enumerate(lines, 1):
                    if "import" in line:
                        self.assertIn(f"{name}:{number}: forbidden import HealthKit", output)
                path.unlink()

    def test_specific_allowlists(self):
        self.write(CORE + "/Escaped.swift", "import`Foundation`")
        self.write(CORE + "/Allowed.swift", "import FoundationNetworking; import Foundation.NSDate")
        self.write(UI + "/Allowed.swift", "import SwiftUI; import Observation; import HealthExportCore")
        self.check()
        self.write(CORE + "/Denied.swift", "import SwiftUI; import Observation; import HealthExportCore")
        self.write(UI + "/Denied.swift", "import FoundationNetworking; import UnknownKit")
        self.check("failures=5", fails=True)

    def test_comments_literals_and_non_import_keywords(self):
        self.write(CORE + "/Literals.swift", r'''
// import HealthKit
/* /* nested */ import HealthKit */
let a = "import HealthKit"
let b = ##" "import HealthKit" "##
let c = """
import HealthKit
"""
let d = #"""
"import HealthKit"
"""#
let e = "\(f("import HealthKit"))"
foo.import
foo./* note */import HealthKit
func f(import: Int) {}
func load(import path: String) {}
''')
        self.check()

    def test_regex_quotes_and_division_preserve_imports(self):
        for expression in ('#/"/#', '/"/', "x / y", "x/y"):
            with self.subTest(expression=expression):
                self.write(CORE + "/Regex.swift", f"let a = {expression}\nimport HealthKit\nlet b = {expression}")
                self.check("Regex.swift:2: forbidden import HealthKit", fails=True)

    def test_regex_literal_contents_are_masked(self):
        self.write(CORE + "/Regex.swift", r'''
let a = #/import HealthKit/#
let b = #/
import HealthKit
/#
let c = ##/foo /# import HealthKit/##
let d = /foo import HealthKit/
let e = /foo\/ import HealthKit/
return /[a/b] import HealthKit/
''')
        self.check()

    def test_unterminated_extended_regex(self):
        self.write(CORE + "/Regex.swift", "let a = ##/missing/#")
        self.check("Regex.swift: unterminated regex literal", fails=True)

    def test_session_scope_and_exact_exemption(self):
        self.write(EXEMPT, "URLSession.shared")
        self.write(UI + "/Transport.swift", "URLSessionHTTPTransport()\n/// URLSession.shared")
        self.check()
        for directory, expression in zip((*APPS, CORE, UI), (
            "URLSession.shared", "session: URLSession = .shared", "URLSession(configuration: config)",
            "Foundation.URLSession.shared", "URLSession.shared",
        )):
            self.write(directory + "/Other/RESTWebhookDestination.swift", expression)
        output = self.check("failures=5", fails=True)
        for directory in (*APPS, CORE, UI):
            self.assertIn(directory + "/Other/RESTWebhookDestination.swift:1: forbidden URLSession", output)

    def test_dictionary_generic_stops_at_assignments_and_quotes(self):
        self.write(CORE + "/Separate.swift", '''let a = Dictionary<String, Int>()
let b = Other<String, Int>(uniqueKeysWithValues: x)
print(Dictionary<String, Int>(), "Other<String, Int>(uniqueKeysWithValues: x)")
''')
        self.check()

    def test_crash_patterns_and_line_numbers(self):
        comments = "  // try! as! fatalError(\n\t/// preconditionFailure( Dictionary(uniqueKeysWithValues:\n"
        self.write(APPS[0] + "/Comments.swift", comments)
        self.check()
        source = r'''Dictionary(
 uniqueKeysWithValues: pairs)
Dictionary<String, Int>(
 uniqueKeysWithValues: pairs)
fatalError
 // keep line numbers
 ("oops")
preconditionFailure
 ()
"\(try! x)"
x as! T
'''
        for directory in (*APPS, CORE, UI):
            self.write(directory + "/Unsafe.swift", source)
        output = self.check("failures=30", fails=True)
        for directory in (*APPS, CORE, UI):
            for line, label in [(1, "Dictionary"), (3, "Dictionary"), (5, "fatalError"),
                                (8, "preconditionFailure"), (10, "try!"), (11, "as!")]:
                self.assertIn(f"{directory}/Unsafe.swift:{line}: forbidden {label}", output)

    def test_line_limit_is_advisory(self):
        self.write(UI + "/Limit.swift", "\n" * 600)
        self.write(CORE + "/Large.swift", "\n" * 600 + "// last line")
        self.check("WARN:", "Large.swift has 601 lines", "warnings=1", "failures=0")

    def test_real_repository(self):
        for command in (PYTHON, SHELL):
            with self.subTest(command=command):
                self.check("failures=0", command=command, real=True)


if __name__ == "__main__":
    unittest.main()

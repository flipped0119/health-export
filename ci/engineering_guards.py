#!/usr/bin/env python3
"""Check production Swift sources and HealthKit usage descriptions."""

import argparse
import os
from pathlib import Path
import plistlib
import re
import stat
import sys

# These allowlists constrain direct imports. SwiftPM compilation boundaries
# and unit tests enforce transitive dependency isolation.
IMPORTS = {
    "Packages/HealthExportCore/Sources": {"Foundation", "FoundationNetworking"},
    "Packages/HealthExportUI/Sources": {"Foundation", "SwiftUI", "Observation", "HealthExportCore"},
}
REQUIRED_SOURCES = ("Apps/iOS/Sources", "Apps/macOS/Sources", "Apps/watchOS/Sources", *IMPORTS)
PLISTS = ("Apps/iOS/Info.plist", "Apps/watchOS/Info.plist")
USAGE_KEY = "NSHealthShareUsageDescription"

# Once #17 extracts URLSessionHTTPTransport.swift, narrow this to that file.
ALLOWED_URLSESSION_FILES = {
    "Packages/HealthExportCore/Sources/HealthExportCore/Destinations/RESTWebhookDestination.swift"
}
PATTERNS = {
    "try!": r"\btry!",
    "as!": r"\bas!",
    "fatalError": r"\bfatalError\s*\(",
    "preconditionFailure": r"\bpreconditionFailure\s*\(",
    "Dictionary(uniqueKeysWithValues:)": r'\bDictionary\s*(?:<[^;{}="]*?>\s*)?\(\s*uniqueKeysWithValues\s*:',
    "URLSession": r"\bURLSession\b",
}
# One source coverage rule, one TCC rule and one file length rule.
RULE_COUNT = len(PATTERNS) + len(IMPORTS) + 3

STRING_START = re.compile(r'(#*)("""|")')
COMMENT_EDGE = re.compile(r"/\*|\*/")
IMPORT = re.compile(
    r"(?<![.\w`])import(?=(`[^`\n]+`)|\s+"
    r"(?:(?:class|struct|enum|protocol|func|var|let|typealias|actor)(?:\s+|(?=`)))?"
    r"(`[^`\n]+`|[^\W\d]\w*))"
)


def skip_comment(source, pos):
    if source.startswith("//", pos):
        end = source.find("\n", pos)
        return len(source) if end < 0 else end
    depth = 1
    for edge in COMMENT_EDGE.finditer(source, pos + 2):
        depth += 1 if edge.group() == "/*" else -1
        if not depth:
            return edge.end()
    raise ValueError("unterminated block comment")


def skip_string(source, start):
    hashes, quotes = start.groups()
    end = quotes + hashes
    escape = "\\" + hashes
    pos = start.end()
    while pos < len(source):
        if source.startswith(end, pos):
            return pos + len(end)
        if source.startswith(escape, pos):
            pos += len(escape)
            if source.startswith("(", pos):
                pos = skip_interpolation(source, pos + 1)
            else:
                pos += 1
        else:
            pos += 1
    raise ValueError("unterminated string literal")


def skip_interpolation(source, pos):
    # Interpolated expressions can themselves contain quoted strings.
    depth = 1
    while pos < len(source):
        if source.startswith(("//", "/*"), pos):
            pos = skip_comment(source, pos)
        elif (start := STRING_START.match(source, pos)):
            pos = skip_string(source, start)
        else:
            if source[pos] == "(":
                depth += 1
            elif source[pos] == ")":
                depth -= 1
                if not depth:
                    return pos + 1
            pos += 1
    raise ValueError("unterminated interpolation")


def bare_regex_end(source, pos, previous):
    # A slash after a value is division. Prefix keywords can introduce a regex.
    if pos + 1 == len(source) or source[pos + 1] in "/* \t\r\n":
        return None
    if previous and previous[-1] in ")]}!?.`":
        return None
    word = re.search(r"\b\w+$", previous)
    if word and word.group() not in {"return", "case", "try", "await", "throw", "in", "where"}:
        return None

    escaped = in_class = False
    for index in range(pos + 1, len(source)):
        char = source[index]
        if char in "\r\n":
            break
        if escaped:
            escaped = False
        elif char == "\\":
            escaped = True
        elif char == "[":
            in_class = True
        elif char == "]":
            in_class = False
        elif char == "/" and not in_class:
            return index + 1
    return None


def direct_imports(source):
    # Mask comments and literals without changing offsets. Searching for the
    # keyword itself handles attributes, modifiers and conditional branches.
    chunks = []
    cursor = 0
    previous = ""
    opening = re.compile(r'(#+)/|//|/\*|/|#*"')
    while (token := opening.search(source, cursor)):
        pos = token.start()
        prefix = source[cursor:pos]
        previous = prefix.rstrip() or previous
        # A literal ends an expression, while a comment acts as whitespace.
        mask = "0"
        if token[1]:
            closing = "/" + token[1]
            close = source.find(closing, token.end())
            if close < 0:
                raise ValueError("unterminated regex literal")
            end = close + len(closing)
        elif token.group() == "/":
            end = bare_regex_end(source, pos, previous)
            if end is None:
                end = pos + 1
                mask = "/"
        elif token.group() in ("//", "/*"):
            end = skip_comment(source, pos)
            mask = ""
        else:
            end = skip_string(source, STRING_START.match(source, pos))
        chunks.extend((prefix, mask.ljust(end - pos)))
        previous = mask or previous
        cursor = end
    chunks.append(source[cursor:])
    code = "".join(chunks)
    for match in IMPORT.finditer(code):
        if not code[:match.start()].rstrip().endswith((".", "(", ",", ":", "=")):
            yield match.start(), (match[1] or match[2]).strip("`")


class Scan:
    def __init__(self):
        self.files = self.warnings = self.failures = 0

    def fail(self, message):
        self.failures += 1
        print(f"FAIL: {message}", file=sys.stderr)

    def swift(self, relative, source, allowed):
        self.files += 1
        lines = source.split("\n")
        count = len(lines) - int(lines[-1] == "")
        if count > 600:
            self.warnings += 1
            print(f"WARN: {relative} has {count} lines (> 600)", file=sys.stderr)

        def report(offset, label, text):
            line = text.count("\n", 0, offset) + 1
            self.fail(f"{relative}:{line}: forbidden {label}")

        if allowed is not None:
            for offset, module in direct_imports(source):
                if module not in allowed:
                    report(offset, f"import {module}", source)

        # Keep interpolation visible and preserve line numbers. Inline comments,
        # block comments and plain string literals can intentionally match too.
        text = "\n".join("" if line.lstrip().startswith("//") else line for line in lines)
        for name, pattern in PATTERNS.items():
            if name == "URLSession" and relative in ALLOWED_URLSESSION_FILES:
                continue
            for match in re.finditer(pattern, text):
                report(match.start(), name, text)

    def reject_symlink(self, root, path):
        if not path.is_symlink():
            return False
        self.fail(f"{path.relative_to(root).as_posix()}: symlinked directory is not allowed")
        return True

    def source_directories(self, root):
        directories = set(REQUIRED_SOURCES)
        for parent in ("Apps", "Packages"):
            try:
                names = os.listdir(root / parent)
            except OSError as error:
                self.fail(f"cannot list {parent}: {error}")
                continue
            for name in names:
                relative = f"{parent}/{name}/Sources"
                try:
                    base = root / relative
                    if self.reject_symlink(root, base.parent) or self.reject_symlink(root, base):
                        directories.discard(relative)
                        continue
                    if stat.S_ISDIR(base.stat().st_mode):
                        directories.add(relative)
                except (FileNotFoundError, NotADirectoryError):
                    continue
                except OSError as error:
                    self.fail(f"cannot inspect {relative}: {error}")
        return sorted(directories)

    def sources(self, root, directory):
        base = root / directory
        if self.reject_symlink(root, base.parent) or self.reject_symlink(root, base):
            return
        if not base.is_dir():
            self.fail(f"{directory}: missing or inaccessible production directory")
            return
        found = False
        for folder, dirs, files in os.walk(base, onerror=self.fail):
            dirs.sort()
            for name in list(dirs):
                if self.reject_symlink(root, Path(folder) / name):
                    dirs.remove(name)
            for name in sorted(files):
                if not name.endswith(".swift"):
                    continue
                found = True
                path = Path(folder) / name
                relative = path.relative_to(root).as_posix()
                try:
                    self.swift(relative, path.read_text(encoding="utf-8"), IMPORTS.get(directory))
                except (OSError, ValueError) as error:
                    self.fail(f"{relative}: {error}")
        if not found and directory in REQUIRED_SOURCES:
            self.fail(f"{directory}: no .swift files")

    def plist(self, root, relative):
        try:
            data = plistlib.loads((root / relative).read_bytes())
        except Exception as error:  # plistlib can also propagate XML and binary decoder errors.
            self.fail(f"{relative}: cannot read or parse plist: {error}")
            return
        if not isinstance(data, dict):
            self.fail(f"{relative}: expected a plist dictionary")
            return
        value = data.get(USAGE_KEY)
        if not isinstance(value, str) or not value.strip():
            self.fail(f"{relative}: expected non-empty string for {USAGE_KEY}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--root", type=Path, default=Path(__file__).resolve().parents[1])
    root = parser.parse_args().root
    scan = Scan()
    for directory in scan.source_directories(root):
        scan.sources(root, directory)
    for relative in PLISTS:
        scan.plist(root, relative)
    print(f"Engineering guards summary: scanned={scan.files} Swift files, rules={RULE_COUNT}, "
          f"warnings={scan.warnings}, failures={scan.failures}")
    return int(scan.failures != 0)


if __name__ == "__main__":
    sys.exit(main())

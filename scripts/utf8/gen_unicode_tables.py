#!/usr/bin/env python3
"""Generate the Unicode property tables of StringiFor from the Unicode Character Database (issue #51, step 0.4).

Usage: gen_unicode_tables.py [--version V] [--cache DIR] [-o FILE]   write the Fortran module
       gen_unicode_tables.py --check                                 fail if the committed module is not what the
                                                                     pinned UCD gives (byte-identical)
       gen_unicode_tables.py --check-driver PROGRAM                  run the check_tables driver and compare every
                                                                     codepoint 0..10FFFF with an independent parse

       gen_unicode_tables.py --check-properties PROGRAM              run the check_properties driver, the \\p{...} of the
                                                                     regular expressions, and compare the members
                                                                     of every property with an independent parse

The UCD files are downloaded once into the cache (default build/utf8/ucd-VERSION, git-ignored) and verified against
the SHA-256 pinned below: a file that differs stops the generation. To move to another Unicode version, add its hashes
to PINNED (first download, then review the diff of the generated module) and change DEFAULT_VERSION.

Tables (sorted, disjoint, non-adjacent ranges of codepoints):
  WIDE_RANGES         East_Asian_Width W or F (EastAsianWidth.txt): two display columns
  ZERO_WIDTH_RANGES   General_Category Mn, Me or Cf except U+00AD (extracted/DerivedGeneralCategory.txt), plus the
                      Hangul jamo medial vowels and final consonants U+1160..U+11FF and U+D7B0..U+D7FF: no column
  WHITE_SPACE_RANGES  White_Space (PropList.txt)
  PUNCT_SYMBOL_RANGES General_Category P or S (Pc, Pd, Ps, Pe, Pi, Pf, Po, Sm, Sc, Sk, So; DerivedGeneralCategory.txt):
                      punctuation and symbols, the Unicode punctuation of CommonMark

Case folding (CaseFolding.txt), full (statuses C and F) by `case_fold` and simple (C and S) by `simple_case_fold`:
  CASE_FOLD_RUNS      the simple foldings (status C, one codepoint to one), as runs [first, last, stride, delta]:
                      the codepoints first, first+stride, ..., last fold to themselves plus delta
  CASE_FOLD_FULL      the foldings to 2 or 3 codepoints (status F), one column [codepoint, to1, to2, to3] each, 0 for
                      no codepoint; C and F never share a codepoint
"""

from __future__ import annotations

import argparse
import hashlib
import re
import subprocess
import sys
import tempfile
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MODULE = ROOT / "src" / "lib" / "stringifor_unicode_tables.F90"
DEFAULT_VERSION = "17.0.0"
FILES = (
    "EastAsianWidth.txt",
    "extracted/DerivedGeneralCategory.txt",
    "PropList.txt",
    "CaseFolding.txt",
    "PropertyValueAliases.txt",
    "PropertyAliases.txt",
    "DerivedCoreProperties.txt",
    "Scripts.txt",
    "ScriptExtensions.txt",
)
PINNED = {  # version -> file -> SHA-256 (recorded at the first download, 2026-10-30)
    "17.0.0": {
        "EastAsianWidth.txt": "ea7ce50f3444a050333448dffef1cadd9325af55cbb764b4a2280faf52170a33",
        "extracted/DerivedGeneralCategory.txt": "d62e5bab70ca74f099343f71224fa051cb1fdd61a1ab45c0488c44cfc0b6102e",
        "PropList.txt": "130dcddcaadaf071008bdfce1e7743e04fdfbc910886f017d9f9ac931d8c64dd",
        # recorded at the first download, 2026-11-27 (issue #55)
        "CaseFolding.txt": "ff8d8fefbf123574205085d6714c36149eb946d717a0c585c27f0f4ef58c4183",
        # recorded at the first download, 2027-01-01 (issue #56)
        "PropertyValueAliases.txt": "64e9a5f76f7a1e8b5a47d6a1f9a26522a251208f5276bdfa1559dac7cf2e827a",
        "PropertyAliases.txt": "4441f573caf952ffece1d7c892e7715bd7136dfc26f96eb6f268bf1e474715fb",
        "DerivedCoreProperties.txt": "24c7fed1195c482faaefd5c1e7eb821c5ee1fb6de07ecdbaa64b56a99da22c08",
        "Scripts.txt": "9f5e50d3abaee7d6ce09480f325c706f485ae3240912527e651954d2d6b035bf",
        "ScriptExtensions.txt": "ec2107e58825a1586acee8e0911ce18260394ac8b87e535ca325f1ccbeb06bc6",
    },
}
HANGUL_JAMO_MEDIAL_FINAL = [(0x1160, 0x11FF), (0xD7B0, 0xD7FF)]
SOFT_HYPHEN = 0x00AD
PUNCT_SYMBOL_CATEGORIES = frozenset(
    ("Pc", "Pd", "Ps", "Pe", "Pi", "Pf", "Po", "Sm", "Sc", "Sk", "So")
)
TABLES = (
    "WIDE_RANGES",
    "ZERO_WIDTH_RANGES",
    "WHITE_SPACE_RANGES",
    "PUNCT_SYMBOL_RANGES",
)
FOLD_TABLES = ("CASE_FOLD_RUNS", "CASE_FOLD_FULL", "CASE_FOLD_SIMPLE")
FOLD_STATUSES = ("C", "F", "S")  # C and F: full case folding, C and S: simple one; T (Turkic) is not used
MAX_FOLD_GROWTH = 3  # bytes of a folding over bytes of its codepoint, at most: casefold allocates 3 times the input


GC_RADIX = 32  # a run of GENERAL_CATEGORY_RUNS is its first codepoint * GC_RADIX + the number of its category
SCRIPT_RADIX = 256  # as GC_RADIX, for SCRIPT_RUNS
BINARY_TABLES = {  # table -> property of DerivedCoreProperties.txt; White_Space has its own table
    "ALPHABETIC_RANGES": "Alphabetic",
    "ID_CONTINUE_RANGES": "ID_Continue",
    "ID_START_RANGES": "ID_Start",
    "LOWERCASE_RANGES": "Lowercase",
    "UPPERCASE_RANGES": "Uppercase",
}
MAX_LINES = 200  # lines of a statement: the standard allowed 255 continuation lines until Fortran 2023


class UcdError(Exception):
    """A UCD file is missing, unreadable or differs from its pinned hash."""


def fetch(version: str, cache: Path) -> dict[str, str]:
    """Return the text of the UCD files, downloading them into the cache if needed and checking their hashes."""
    if version not in PINNED:
        raise UcdError(f"no pinned hashes for UCD {version}: add them to PINNED")
    texts = {}
    for name in FILES:
        path = cache / name
        if not path.exists():
            path.parent.mkdir(parents=True, exist_ok=True)
            url = f"https://www.unicode.org/Public/{version}/ucd/{name}"
            with urllib.request.urlopen(url, timeout=60) as response:  # noqa: S310 (fixed https URL)
                path.write_bytes(response.read())
        data = path.read_bytes()
        digest = hashlib.sha256(data).hexdigest()
        if digest != PINNED[version][name]:
            raise UcdError(
                f"{path}: SHA-256 {digest} differs from the pinned {PINNED[version][name]}"
            )
        texts[name] = data.decode("utf-8")
    return texts


def records(text: str) -> list[tuple[int, int, str]]:
    """Parse "FIRST[..LAST] ; VALUE # comment" lines into (first, last, value)."""
    result = []
    for line in text.splitlines():
        data = line.split("#", 1)[0].strip()
        if not data:
            continue
        span, value = (field.strip() for field in data.split(";", 1))
        first, _, last = span.partition("..")
        result.append((int(first, 16), int(last or first, 16), value))
    return result


def merge(ranges: list[tuple[int, int]]) -> list[tuple[int, int]]:
    """Sort ranges and merge the overlapping or adjacent ones."""
    merged: list[tuple[int, int]] = []
    for first, last in sorted(ranges):
        if merged and first <= merged[-1][1] + 1:
            merged[-1] = (merged[-1][0], max(merged[-1][1], last))
        else:
            merged.append((first, last))
    return merged


def subtract(ranges: list[tuple[int, int]], codepoint: int) -> list[tuple[int, int]]:
    """Remove one codepoint from merged ranges."""
    result = []
    for first, last in ranges:
        if first <= codepoint <= last:
            result.extend(
                r
                for r in ((first, codepoint - 1), (codepoint + 1, last))
                if r[0] <= r[1]
            )
        else:
            result.append((first, last))
    return result


def tables(texts: dict[str, str]) -> dict[str, list[tuple[int, int]]]:
    """Build the tables from the UCD texts."""
    wide = [
        (f, la) for f, la, v in records(texts["EastAsianWidth.txt"]) if v in ("W", "F")
    ]
    marks = [
        (f, la)
        for f, la, v in records(texts["extracted/DerivedGeneralCategory.txt"])
        if v in ("Mn", "Me", "Cf")
    ]
    zero = subtract(merge(marks + HANGUL_JAMO_MEDIAL_FINAL), SOFT_HYPHEN)
    space = [
        (f, la) for f, la, v in records(texts["PropList.txt"]) if v == "White_Space"
    ]
    punct = [
        (f, la)
        for f, la, v in records(texts["extracted/DerivedGeneralCategory.txt"])
        if v in PUNCT_SYMBOL_CATEGORIES
    ]
    return {
        "WIDE_RANGES": merge(wide),
        "ZERO_WIDTH_RANGES": merge(zero),
        "WHITE_SPACE_RANGES": merge(space),
        "PUNCT_SYMBOL_RANGES": merge(punct),
    }


def foldings(
    text: str,
) -> tuple[list[tuple[int, int]], list[tuple[int, list[int]]], list[tuple[int, int]]]:
    """Parse CaseFolding.txt: the mappings C (codepoint, target), F (codepoint, targets) and S (as C), sorted."""
    simple, full, only_simple = [], [], []
    for line in text.splitlines():
        data = line.split("#", 1)[0].strip()
        if not data:
            continue
        code, status, mapping = (field.strip() for field in data.split(";")[:3])
        targets = [int(target, 16) for target in mapping.split()]
        if status == "C":
            simple.append((int(code, 16), targets[0]))
        elif status == "F":
            full.append((int(code, 16), targets))
        elif status == "S":
            only_simple.append((int(code, 16), targets[0]))
    return sorted(simple), sorted(full), sorted(only_simple)


def fold_runs(simple: list[tuple[int, int]]) -> list[tuple[int, int, int, int]]:
    """Group the simple foldings into runs (first, last, stride, delta) of consecutive mappings with the same delta."""
    runs: list[list[int]] = []
    count = 0  # mappings in the last run
    for code, target in simple:
        delta = target - code
        if (
            runs
            and runs[-1][3] == delta
            and (count == 1 or code - runs[-1][1] == runs[-1][2])
        ):
            if count == 1:
                runs[-1][2] = code - runs[-1][1]
            runs[-1][1] = code
            count += 1
        else:
            runs.append([code, code, 1, delta])
            count = 1
    return [(first, last, stride, delta) for first, last, stride, delta in runs]


def fold_tables(text: str) -> dict[str, list[tuple[int, ...]]]:
    """Build CASE_FOLD_RUNS, CASE_FOLD_FULL and CASE_FOLD_SIMPLE from the text of CaseFolding.txt."""
    simple, full, only_simple = foldings(text)
    return {
        "CASE_FOLD_RUNS": fold_runs(simple),
        "CASE_FOLD_FULL": [
            (code, *targets, *([0] * (3 - len(targets)))) for code, targets in full
        ],
        "CASE_FOLD_SIMPLE": fold_runs(only_simple),
    }


def utf8_len(code: int) -> int:
    """Length in bytes of the UTF-8 encoding of a scalar value."""
    return 1 if code < 0x80 else 2 if code < 0x800 else 3 if code < 0x10000 else 4


def fortran_table(name: str, ranges: list[tuple[int, ...]], purpose: str) -> str:
    """Return the declaration of a table as a Fortran parameter, a range (or record) per column."""
    numbers = [str(value) for pair in ranges for value in pair]
    lines, line = [], "  "
    for i, number in enumerate(numbers):
        item = number + ("," if i < len(numbers) - 1 else "")
        if len(line) + len(item) + 1 > 112:
            lines.append(line.rstrip() + " &")
            line = "  "
        line += item + " "
    rows = len(ranges[0])
    lines.append(line.rstrip() + f"], [{rows}, " + str(len(ranges)) + "])")
    head = f"integer(I4P), parameter :: {name}(1:{rows}, 1:{len(ranges)}) = reshape([ &"
    return "\n".join([f"! {purpose}", head, *lines])


def chunked_table(name: str, values: list[int], purpose: str) -> str:
    """Return the declaration of a list of integers, in pieces of at most MAX_LINES lines joined by a last parameter."""
    lines, line = [], "  "
    for value in values:
        item = f"{value}, "
        if len(line) + len(item) > 112:
            lines.append(line.rstrip())
            line = "  "
        line += item
    lines.append(line.rstrip())
    parts, names, first = [f"! {purpose}"], [], 0
    for start in range(0, len(lines), MAX_LINES):
        piece = lines[start : start + MAX_LINES]
        count = sum(text.count(",") for text in piece)
        names.append(f"{name}_{len(names) + 1}")
        body = " &\n".join(piece).removesuffix(",")
        parts.append(f"integer(I4P), parameter :: {names[-1]}(1:{count}) = [ &\n{body}]")
        first += count
    joined = ", ".join(names)
    parts.append(f"integer(I4P), parameter :: {name}(1:{first}) = [{joined}]")
    return "\n".join(parts)


def names_table(name: str, names: list[str], purpose: str) -> str:
    """Return the declaration of a list of names, padded to the longest."""
    width = max(map(len, names))
    lines, line = [], "  "
    for item in (f"'{text:{width}s}', " for text in names):
        if len(line) + len(item) > 112:
            lines.append(line.rstrip())
            line = "  "
        line += item
    lines.append(line.rstrip().removesuffix(","))
    body = " &\n".join(lines)
    return f"! {purpose}\ncharacter(len={width}), parameter :: {name}(1:{len(names)}) = [ &\n{body}]"


def aliases(text: str, prop: str) -> list[list[str]]:
    """The names of each value of a property in PropertyValueAliases.txt, the short one first."""
    found = []
    for line in text.splitlines():
        fields = [field.strip() for field in line.split("#", 1)[0].split(";")]
        if fields[0] == prop:
            found.append(list(dict.fromkeys(fields[1:])))
    return found


def category_tables(texts: dict[str, str]) -> dict[str, list]:
    """General_Category: the runs of the whole codespace, and the names with the categories each one stands for.

    GENERAL_CATEGORY_RUNS has a value per run of codepoints of the same category, first * GC_RADIX + number; a run ends
    where the next one starts, the last one at U+10FFFF. A mask has the bit `number` set for each category.
    """
    groups = aliases(texts["PropertyValueAliases.txt"], "gc")
    single = sorted(names[0] for names in groups if len(names[0]) == 2 and names[0] != "LC")
    number = {category: k for k, category in enumerate(single)}
    runs: list[tuple[int, int]] = []
    following = 0
    for first, last, category in sorted(records(texts["extracted/DerivedGeneralCategory.txt"])):
        if first != following:
            raise UcdError(f"U+{following:04X} has no category")
        following = last + 1
        if not runs or runs[-1][1] != number[category]:
            runs.append((first, number[category]))
    if following != 0x110000:
        raise UcdError("the categories do not cover the codespace")
    names, masks = [], []
    for group in groups:
        short = group[0]
        members = ["Ll", "Lt", "Lu"] if short == "LC" else [c for c in single if c.startswith(short)]
        names.extend(group)
        masks.extend([sum(1 << number[c] for c in members)] * len(group))
    return {
        "GENERAL_CATEGORY_RUNS": [first * GC_RADIX + k for first, k in runs],
        "GENERAL_CATEGORY_NAMES": names,
        "GENERAL_CATEGORY_MASKS": masks,
    }


def script_tables(texts: dict[str, str]) -> dict[str, list]:
    """Script and Script_Extensions, and the binary properties of BINARY_TABLES.

    SCRIPT_RUNS is as GENERAL_CATEGORY_RUNS, first * SCRIPT_RADIX + number of the script. The Script_Extensions of a
    codepoint are its script, unless the codepoint is in SCRIPT_EXTENSION_RANGES: then they are those of its columns
    [first, last, number] in SCRIPT_EXTENSIONS.
    """
    used = {script for _, _, script in records(texts["Scripts.txt"])} | {"Unknown"}
    groups = sorted(
        group  # without Hrkt, that no codepoint has: ECMAScript engines reject it
        for group in aliases(texts["PropertyValueAliases.txt"], "sc")
        if used & set(group)
    )
    number = {name: k for k, group in enumerate(groups) for name in group}
    unknown = number["Zzzz"]
    runs: list[tuple[int, int]] = []
    following = 0
    for first, last, script in sorted(records(texts["Scripts.txt"])):
        if first > following:
            runs.append((following, unknown))
        if first < following:
            raise UcdError(f"U+{first:04X} has two scripts")
        if not runs or runs[-1][1] != number[script]:
            runs.append((first, number[script]))
        following = last + 1
    if following < 0x110000:
        runs.append((following, unknown))
    extended = sorted(records(texts["ScriptExtensions.txt"]))
    extensions: dict[int, list[tuple[int, int]]] = {}
    for first, last, scripts in extended:
        for script in scripts.split():
            extensions.setdefault(number[script], []).append((first, last))
    derived = records(texts["DerivedCoreProperties.txt"])
    return {
        "SCRIPT_RUNS": [first * SCRIPT_RADIX + k for first, k in runs],
        "SCRIPT_NAMES": [name for group in groups for name in group],
        "SCRIPT_NUMBERS": [k for k, group in enumerate(groups) for _ in group],
        "SCRIPT_EXTENSION_RANGES": merge([(first, last) for first, last, _ in extended]),
        "SCRIPT_EXTENSIONS": [
            (*pair, k) for k in sorted(extensions) for pair in merge(extensions[k])
        ],
        **{
            table: merge([(first, last) for first, last, value in derived if value == name])
            for table, name in BINARY_TABLES.items()
        },
    }


def module_text(version: str, built: dict[str, list[tuple[int, ...]]]) -> str:
    """Return the Fortran module."""
    purposes = {
        "WIDE_RANGES": "East_Asian_Width W or F: two display columns.",
        "ZERO_WIDTH_RANGES": "Mn, Me, Cf (not U+00AD), Hangul jamo medial/final: no display column.",
        "WHITE_SPACE_RANGES": "White_Space property.",
        "PUNCT_SYMBOL_RANGES": "General_Category P (Pc, Pd, Ps, Pe, Pi, Pf, Po) or S (Sm, Sc, Sk, So).",
        "CASE_FOLD_RUNS": "Case folding C, one codepoint to one: runs [first, last, stride, delta], first..last by stride.",
        "CASE_FOLD_FULL": "Case folding F, one codepoint to 2 or 3: [codepoint, to1, to2, to3], 0 for no codepoint.",
        "CASE_FOLD_SIMPLE": "Case folding S, the simple folding of some codepoints of CASE_FOLD_FULL: runs as CASE_FOLD_RUNS.",
    }
    parts = [
        "!< Unicode property tables of StringiFor, generated: do not edit.",
        "!<",
        f"!< Generated by scripts/utf8/gen_unicode_tables.py from the Unicode Character Database {version}",
        "!< (EastAsianWidth.txt, extracted/DerivedGeneralCategory.txt, PropList.txt, CaseFolding.txt,",
        "!< PropertyValueAliases.txt, DerivedCoreProperties.txt, Scripts.txt, ScriptExtensions.txt). Each property",
        "!< table is a sorted list of disjoint, non-adjacent ranges of codepoints, one column [first, last] per range;",
        "!< `in_ranges` searches one. The case folding is three tables, looked up by `case_fold` (full, statuses C and F)",
        "!< and `simple_case_fold` (statuses C and S).",
        "module stringifor_unicode_tables",
        "!< Unicode property tables of StringiFor, generated: do not edit.",
        "use penf, only : I4P",
        "",
        "implicit none",
        "private",
        "public :: UCD_VERSION",
        *(f"public :: {name}" for name in TABLES),
        "public :: CASE_FOLD_RUNS",
        "public :: CASE_FOLD_FULL",
        "public :: CASE_FOLD_SIMPLE",
        "public :: GC_RADIX",
        "public :: GENERAL_CATEGORY_RUNS",
        "public :: GENERAL_CATEGORY_NAMES",
        "public :: GENERAL_CATEGORY_MASKS",
        "public :: SCRIPT_RADIX",
        "public :: SCRIPT_RUNS",
        "public :: SCRIPT_NAMES",
        "public :: SCRIPT_NUMBERS",
        "public :: SCRIPT_EXTENSION_RANGES",
        "public :: SCRIPT_EXTENSIONS",
        *(f"public :: {name}" for name in BINARY_TABLES),
        "public :: case_fold",
        "public :: in_ranges",
        "public :: simple_case_fold",
        "",
        f"character(len=*), parameter :: UCD_VERSION = '{version}' !< Version of the Unicode Character Database.",
        *(
            fortran_table(name, built[name], purposes[name])
            for name in (*TABLES, *FOLD_TABLES)
        ),
        f"integer(I4P), parameter :: GC_RADIX = {GC_RADIX} !< A run of categories is its first codepoint * GC_RADIX + k.",
        chunked_table(
            "GENERAL_CATEGORY_RUNS",
            built["GENERAL_CATEGORY_RUNS"],
            "General_Category: first codepoint * GC_RADIX + category of each run; a run ends where the next starts.",
        ),
        names_table(
            "GENERAL_CATEGORY_NAMES",
            built["GENERAL_CATEGORY_NAMES"],
            "Names of the categories and of their groups (PropertyValueAliases.txt, gc).",
        ),
        chunked_table(
            "GENERAL_CATEGORY_MASKS",
            built["GENERAL_CATEGORY_MASKS"],
            "Categories each name stands for: bit k for the category k.",
        ),
        f"integer(I4P), parameter :: SCRIPT_RADIX = {SCRIPT_RADIX} !< A run of scripts is its first codepoint * SCRIPT_RADIX + k.",
        chunked_table(
            "SCRIPT_RUNS",
            built["SCRIPT_RUNS"],
            "Script: first codepoint * SCRIPT_RADIX + script of each run; a run ends where the next starts.",
        ),
        names_table(
            "SCRIPT_NAMES",
            built["SCRIPT_NAMES"],
            "Names of the scripts (PropertyValueAliases.txt, sc).",
        ),
        chunked_table("SCRIPT_NUMBERS", built["SCRIPT_NUMBERS"], "Script of each name."),
        fortran_table(
            "SCRIPT_EXTENSION_RANGES",
            built["SCRIPT_EXTENSION_RANGES"],
            "Codepoints whose Script_Extensions are those of SCRIPT_EXTENSIONS, not their script.",
        ),
        fortran_table(
            "SCRIPT_EXTENSIONS",
            built["SCRIPT_EXTENSIONS"],
            "Script_Extensions of those codepoints: [first, last, script].",
        ),
        *(
            fortran_table(table, built[table], f"{name} (DerivedCoreProperties.txt).")
            for table, name in BINARY_TABLES.items()
        ),
        "",
        "contains",
        "   pure function in_ranges(codepoint, ranges) result(found)",
        "   !< Return true if the codepoint is in one of the ranges (binary search).",
        "   integer(I4P), intent(in) :: codepoint     !< Codepoint.",
        "   integer(I4P), intent(in) :: ranges(:,:)   !< Sorted disjoint ranges, one column [first, last] per range.",
        "   logical                  :: found         !< Result.",
        "   integer                  :: low           !< First candidate range.",
        "   integer                  :: high          !< Last candidate range.",
        "   integer                  :: middle        !< Range tested.",
        "",
        "   found = .false.",
        "   low = 1",
        "   high = size(ranges, dim=2)",
        "   do while (low <= high)",
        "      middle = (low + high) / 2",
        "      if (codepoint < ranges(1, middle)) then",
        "         high = middle - 1",
        "      elseif (codepoint > ranges(2, middle)) then",
        "         low = middle + 1",
        "      else",
        "         found = .true.",
        "         return",
        "      endif",
        "   enddo",
        "   endfunction in_ranges",
        "",
        "   pure subroutine case_fold(codepoint, folded, n)",
        "   !< Return the full case folding of a codepoint (CaseFolding.txt, statuses C and F): 1 to 3 codepoints, the",
        "   !< codepoint itself if it has no folding.",
        "   integer(I4P), intent(in)  :: codepoint  !< Codepoint.",
        "   integer(I4P), intent(out) :: folded(3)  !< The folding, folded(1:n).",
        "   integer,      intent(out) :: n          !< Number of codepoints of the folding.",
        "   integer                   :: low        !< First candidate.",
        "   integer                   :: high       !< Last candidate.",
        "   integer                   :: middle     !< Candidate tested.",
        "",
        "   folded = 0",
        "   folded(1) = codepoint",
        "   n = 1",
        "   if (codepoint < CASE_FOLD_RUNS(1, 1)) return",
        "   low = 1",
        "   high = size(CASE_FOLD_FULL, dim=2)",
        "   do while (low <= high)",
        "      middle = (low + high) / 2",
        "      if (codepoint < CASE_FOLD_FULL(1, middle)) then",
        "         high = middle - 1",
        "      elseif (codepoint > CASE_FOLD_FULL(1, middle)) then",
        "         low = middle + 1",
        "      else",
        "         folded = CASE_FOLD_FULL(2:4, middle)",
        "         n = count(folded > 0)",
        "         return",
        "      endif",
        "   enddo",
        "   folded(1) = fold_in_runs(codepoint, CASE_FOLD_RUNS)",
        "   endsubroutine case_fold",
        "",
        "   pure function simple_case_fold(codepoint) result(folded)",
        "   !< Return the simple case folding of a codepoint (CaseFolding.txt, statuses C and S), itself if it has none.",
        "   integer(I4P), intent(in) :: codepoint !< Codepoint.",
        "   integer(I4P)             :: folded    !< Its folding.",
        "",
        "   folded = fold_in_runs(codepoint, CASE_FOLD_RUNS)",
        "   if (folded == codepoint) folded = fold_in_runs(codepoint, CASE_FOLD_SIMPLE)",
        "   endfunction simple_case_fold",
        "",
        "   pure function fold_in_runs(codepoint, runs) result(folded)",
        "   !< Return the folding of a codepoint in a table of runs, the codepoint itself if it is in none.",
        "   integer(I4P), intent(in) :: codepoint !< Codepoint.",
        "   integer(I4P), intent(in) :: runs(:,:) !< Runs [first, last, stride, delta].",
        "   integer(I4P)             :: folded    !< Its folding.",
        "   integer                  :: low       !< First candidate.",
        "   integer                  :: high      !< Last candidate.",
        "   integer                  :: middle    !< Candidate tested.",
        "",
        "   folded = codepoint",
        "   low = 1",
        "   high = size(runs, dim=2)",
        "   do while (low <= high)",
        "      middle = (low + high) / 2",
        "      if (codepoint < runs(1, middle)) then",
        "         high = middle - 1",
        "      elseif (codepoint > runs(2, middle)) then",
        "         low = middle + 1",
        "      else",
        "         if (mod(codepoint - runs(1, middle), runs(3, middle)) == 0) folded = codepoint + runs(4, middle)",
        "         return",
        "      endif",
        "   enddo",
        "   endfunction fold_in_runs",
        "endmodule stringifor_unicode_tables",
    ]
    return "\n".join(parts) + "\n"


def naive_sets(texts: dict[str, str]) -> dict[str, set[int]]:
    """Codepoint sets of the tables by a separate, per-codepoint reading of the files (for --check-driver)."""
    pattern = re.compile(r"^([0-9A-F]{4,6})(?:\.\.([0-9A-F]{4,6}))?\s*;\s*(\w+)")

    def collect(text: str, values: set[str]) -> set[int]:
        found: set[int] = set()
        for line in text.splitlines():
            match = pattern.match(line)
            if match and match.group(3) in values:
                first = int(match.group(1), 16)
                found.update(
                    range(first, int(match.group(2) or match.group(1), 16) + 1)
                )
        return found

    zero = collect(texts["extracted/DerivedGeneralCategory.txt"], {"Mn", "Me", "Cf"})
    zero |= {
        cp for first, last in HANGUL_JAMO_MEDIAL_FINAL for cp in range(first, last + 1)
    }
    zero.discard(SOFT_HYPHEN)
    return {
        "WIDE_RANGES": collect(texts["EastAsianWidth.txt"], {"W", "F"}),
        "ZERO_WIDTH_RANGES": zero,
        "WHITE_SPACE_RANGES": collect(texts["PropList.txt"], {"White_Space"}),
        "PUNCT_SYMBOL_RANGES": collect(
            texts["extracted/DerivedGeneralCategory.txt"], set(PUNCT_SYMBOL_CATEGORIES)
        ),
    }


def declared_totals(text: str) -> dict[str, int]:
    """Return the "# Total code points: N" of each block of an extracted UCD file, keyed by the value of the block."""
    totals: dict[str, int] = {}
    value = None
    for line in text.splitlines():
        if line.startswith("# Total code points:"):
            if value is not None:
                totals[value] = totals.get(value, 0) + int(line.split(":")[1])
            value = None
        elif value is None and line and not line.startswith("#"):
            value = line.split("#", 1)[0].split(";")[1].strip()
    return totals


def counts_check(
    texts: dict[str, str], built: dict[str, list[tuple[int, ...]]]
) -> list[str]:
    """Compare the size of the tables with the totals the UCD files declare; return the failures and print the counts."""
    failures = []
    general = declared_totals(texts["extracted/DerivedGeneralCategory.txt"])
    found = sum(last - first + 1 for first, last in built["PUNCT_SYMBOL_RANGES"])
    declared = sum(
        general.get(category, 0) for category in sorted(PUNCT_SYMBOL_CATEGORIES)
    )
    print(
        f"gen_unicode_tables: PUNCT_SYMBOL_RANGES {found} codepoints in {len(built['PUNCT_SYMBOL_RANGES'])} ranges, "
        f"DerivedGeneralCategory.txt declares {declared} for P+S"
    )
    if found != declared:
        failures.append(
            f"PUNCT_SYMBOL_RANGES has {found} codepoints, the UCD declares {declared}"
        )
    lines = {
        status: texts["CaseFolding.txt"].count(f"; {status}; ")
        for status in FOLD_STATUSES
    }
    in_runs = sum(
        (last - first) // stride + 1
        for first, last, stride, _ in built["CASE_FOLD_RUNS"]
    )
    in_full = len(built["CASE_FOLD_FULL"])
    in_simple = sum(
        (last - first) // stride + 1
        for first, last, stride, _ in built["CASE_FOLD_SIMPLE"]
    )
    print(
        f"gen_unicode_tables: CASE_FOLD_RUNS {in_runs} C foldings in {len(built['CASE_FOLD_RUNS'])} runs, "
        f"CASE_FOLD_FULL {in_full} F foldings, CASE_FOLD_SIMPLE {in_simple} S foldings; CaseFolding.txt has "
        f"{lines['C']} C, {lines['F']} F and {lines['S']} S lines"
    )
    if (in_runs, in_full, in_simple) != (lines["C"], lines["F"], lines["S"]):
        failures.append(
            f"the folding tables hold {in_runs} C, {in_full} F and {in_simple} S, the file {lines}"
        )
    growth = max(
        sum(utf8_len(code) for code in targets if code) / utf8_len(row[0])
        for row in built["CASE_FOLD_FULL"]
        for targets in [row[1:]]
    )
    growth = max(
        growth,
        *(
            utf8_len(code + delta) / utf8_len(code)
            for first, last, stride, delta in built["CASE_FOLD_RUNS"]
            for code in range(first, last + 1, stride)
        ),
    )
    if growth > MAX_FOLD_GROWTH:
        failures.append(
            f"a folding grows {growth} times in UTF-8, more than {MAX_FOLD_GROWTH}"
        )
    return failures


def naive_folding(text: str, statuses: str = "CF") -> dict[int, tuple[int, ...]]:
    """The case folding of every codepoint that has one, full by default, by a separate reading of the file."""
    pattern = re.compile(rf"^([0-9A-F]{{4,6}}); ([{statuses}]); ([0-9A-F ]+);")
    found: dict[int, tuple[int, ...]] = {}
    for line in text.splitlines():
        match = pattern.match(line)
        if match:
            found[int(match.group(1), 16)] = tuple(
                int(code, 16) for code in match.group(3).split()
            )
    return found


def naive_properties(texts: dict[str, str]) -> dict[str, set[int]]:
    """Members of each property expression, \\p{EXPRESSION}, by a separate reading of the files."""
    pattern = re.compile(r"^([0-9A-F]{4,6})(?:\.\.([0-9A-F]{4,6}))?\s*;\s*(\w+)", re.MULTILINE)

    def members(name: str) -> dict[str, set[int]]:
        found: dict[str, set[int]] = {}
        for first, last, value in pattern.findall(texts[name]):
            found.setdefault(value, set()).update(range(int(first, 16), int(last or first, 16) + 1))
        return found

    everything = set(range(0x110000))
    category = members("extracted/DerivedGeneralCategory.txt")
    expected = {
        "Any": everything,
        "ASCII": set(range(128)),
        "Assigned": everything - category["Cn"],
    }
    derived = members("DerivedCoreProperties.txt")
    for name in ("Alphabetic", "Lowercase", "Uppercase", "ID_Start", "ID_Continue"):
        short = re.search(rf"^(\w+)\s*; {name}$", texts["PropertyAliases.txt"], re.MULTILINE)[1]
        expected[name] = expected[short] = derived[name]
    expected["White_Space"] = expected["space"] = members("PropList.txt")["White_Space"]

    scripts = members("Scripts.txt")
    extended: dict[str, set[int]] = {}
    for first, last, values in re.findall(
        r"^(\w+)(?:\.\.(\w+))?\s*; ([\w ]+?)\s*#", texts["ScriptExtensions.txt"], re.MULTILINE
    ):
        for value in values.split():
            extended.setdefault(value, set()).update(range(int(first, 16), int(last or first, 16) + 1))
    listed = set().union(*extended.values())
    for line in texts["PropertyValueAliases.txt"].splitlines():
        if line.startswith("sc ;"):
            names = [name.strip() for name in line.split("#")[0].split(";")[1:]]
            if names[0] == "Hrkt":
                continue
            value = scripts.get(names[1], set())
            if names[1] == "Unknown":
                value = everything - set().union(*scripts.values())
            for name in names:
                expected[f"sc={name}"] = expected[f"Script={name}"] = value
                wider = (value - listed) | extended.get(names[0], set())
                expected[f"scx={name}"] = expected[f"Script_Extensions={name}"] = wider
        if not line.startswith("gc ;"):
            continue
        data, _, comment = line.rpartition("#") if "#" in line else (line, "", "")
        names = [name.strip() for name in data.split(";")[1:]]
        parts = [part.strip() for part in comment.split("|")] if comment else names[:1]
        value = set().union(*(category[part] for part in parts))
        for name in names:
            for form in (name, f"gc={name}", f"General_Category={name}"):
                expected[form] = value
    return expected


def check_properties(driver: Path, texts: dict[str, str]) -> int:
    """Compare the members the regular expressions find for every property with the naive reading.

    The driver gets an expression per line and answers a line per run of codepoints, "FIRST LAST", then "end", or "E" if
    the expression does not compile. It searches a text of all the scalar values, so the surrogates are not compared.
    """
    expected = naive_properties(texts)
    wrong_names = ["Foo", "letter", "L=Lu", "gc=", "gc=Foo", "", "lu", "Lu ", "gc=Any", "sc=Foo", "IsL", "L&", "Greek", "sc=greek", "alphabetic",
                   "Alphabetic=Y", "WSpace", "sc=", "scx=",
                   "sc=Hrkt"]
    names = [*expected, *wrong_names]
    output = subprocess.run(
        [driver], input="".join(f"{name}|\n" for name in names), capture_output=True, text=True, check=True
    ).stdout.splitlines()
    surrogates = set(range(0xD800, 0xE000))
    lines = iter(output)
    failures = 0
    for name in names:
        found: set[int] | None = set()
        for line in lines:
            if line == "end":
                break
            if line == "E":
                found = None
                break
            first, last = map(int, line.split())
            found.update(range(first, last + 1))
        if name in expected:
            good = found is not None and found - surrogates == expected[name] - surrogates
        else:
            good = found is None
        if not good:
            failures += 1
            print(f"  \\p{{{name}}}: " + ("rejected" if found is None else f"{len(found)} codepoints") + "  MISMATCH")
    print(
        f"gen_unicode_tables: {len(expected)} property expressions over the 1112064 scalar values, "
        f"{len(wrong_names)} wrong ones, {failures} differ"
    )
    return 1 if failures + check_nocase(driver, texts) else 0


def check_nocase(driver: Path, texts: dict[str, str]) -> int:
    """Check what the flag i matches, for every codepoint with other cases: return the number of wrong answers.

    The driver gets "@CODE" and answers the codepoints that the character and the set that holds it alone match, in the
    text of all the codepoints with other cases. That the others fold to themselves is checked by --check-driver.
    """
    folding = {c: to[0] for c, to in naive_folding(texts["CaseFolding.txt"], "CS").items()}
    classes: dict[int, list[int]] = {}
    for code in folding.keys() | set(folding.values()):
        classes.setdefault(folding.get(code, code), []).append(code)
    codes = [code for members in classes.values() for code in members]
    output = subprocess.run(
        [driver], input="".join(f"@{code:X}|\n" for code in codes), capture_output=True, text=True, check=True
    ).stdout.splitlines()
    failures = 0
    for code, line in zip(codes, output, strict=True):
        members = sorted(classes[folding.get(code, code)])
        if list(map(int, line.split())) != members + members:
            failures += 1
            print(f"  U+{code:04X} with i: {line}, not twice {members}  MISMATCH")
    print(f"gen_unicode_tables: {len(codes)} codepoints with other cases, flag i: {failures} differ")
    return failures


def check_driver(driver: Path, texts: dict[str, str]) -> int:
    """Compare the ranges and the foldings the Fortran lookup finds over 0..10FFFF with the naive reading."""
    output = subprocess.run([driver], capture_output=True, text=True, check=True).stdout
    found: dict[str, set[int]] = {name: set() for name in TABLES}
    folded: dict[str, dict[int, tuple[int, ...]]] = {"CASE_FOLD": {}, "SIMPLE_CASE_FOLD": {}}
    for line in output.splitlines():
        name, *values = line.split()
        if name in folded:
            folded[name][int(values[0])] = tuple(int(code) for code in values[1:])
            continue
        first, last = values
        found[name].update(range(int(first), int(last) + 1))
    failures = 0
    for name, expected in naive_sets(texts).items():
        extra, missing = found[name] - expected, expected - found[name]
        status = "ok" if not extra and not missing else "MISMATCH"
        failures += status != "ok"
        print(
            f"{name:20s} {len(expected):7d} codepoints: {len(extra)} extra, {len(missing)} missing  {status}"
        )
    for name, statuses in (("CASE_FOLD", "CF"), ("SIMPLE_CASE_FOLD", "CS")):
        expected_fold = naive_folding(texts["CaseFolding.txt"], statuses)
        wrong = sorted(
            code
            for code in expected_fold.keys() | folded[name].keys()
            if expected_fold.get(code) != folded[name].get(code)
        )
        status = "ok" if not wrong else "MISMATCH"
        failures += status != "ok"
        print(
            f"{name:20s} {len(expected_fold):7d} codepoints fold: {len(wrong)} differ  {status}"
        )
        for code in wrong[:20]:
            print(
                f"  U+{code:04X}: UCD {expected_fold.get(code)}, lookup {folded[name].get(code)}"
            )
    return 1 if failures else 0


def main() -> int:
    """Command line entry point."""
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--version",
        default=DEFAULT_VERSION,
        help=f"UCD version (default {DEFAULT_VERSION})",
    )
    parser.add_argument(
        "--cache", type=Path, help="download cache (default build/utf8/ucd-VERSION)"
    )
    parser.add_argument(
        "-o", "--output", type=Path, default=MODULE, help="module file to write"
    )
    parser.add_argument(
        "--check", action="store_true", help="fail if the committed module differs"
    )
    parser.add_argument(
        "--check-driver", type=Path, help="check_tables program to verify"
    )
    parser.add_argument(
        "--check-properties", type=Path, help="check_properties program to verify"
    )
    args = parser.parse_args()
    cache = args.cache or ROOT / "build" / "utf8" / f"ucd-{args.version}"
    try:
        texts = fetch(args.version, cache)
    except (UcdError, OSError) as error:
        print(f"gen_unicode_tables: {error}", file=sys.stderr)
        return 1
    if args.check_driver:
        return check_driver(args.check_driver, texts)
    if args.check_properties:
        return check_properties(args.check_properties, texts)
    built = {
        **tables(texts),
        **fold_tables(texts["CaseFolding.txt"]),
        **category_tables(texts),
        **script_tables(texts),
    }
    failures = counts_check(texts, built)
    for failure in failures:
        print(f"gen_unicode_tables: {failure}", file=sys.stderr)
    if failures:
        return 1
    text = module_text(args.version, built)
    if args.check:
        same = MODULE.exists() and MODULE.read_text(encoding="ascii") == text
        if not same:
            with tempfile.NamedTemporaryFile(
                "w", suffix=".F90", delete=False, encoding="ascii"
            ) as tmp:
                tmp.write(text)
            print(
                f"gen_unicode_tables: {MODULE} differs from the generation (see {tmp.name})",
                file=sys.stderr,
            )
        else:
            print(f"gen_unicode_tables: {MODULE.name} matches UCD {args.version}")
        return 0 if same else 1
    args.output.write_text(text, encoding="ascii")
    print(f"gen_unicode_tables: wrote {args.output}")
    return 0


if __name__ == "__main__":
    sys.exit(main())

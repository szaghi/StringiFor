---
layout: home

hero:
  name: StringiFor
  text: A string type for Fortran, with the methods you miss from Python
  image:
    light: /logo.svg
    dark: /logo-dark.svg
    alt: StringiFor (Strings in Fortran), a brushstroke S cut on the diagonal with its two halves slid apart along the cut
  tagline: "Strings in Fortran: Split, join, replace, strip, slice and justify, regular expressions, casts to and from numbers, files read and written, UTF-8 aware: one type, one module, pure Fortran 2008."
  actions:
    - theme: brand
      text: Quick start
      link: /guide/
    - theme: alt
      text: Tutorial
      link: /manual/tutorial/01-first-string
    - theme: alt
      text: Cookbook
      link: /manual/cookbook
    - theme: alt
      text: Reference
      link: /guide/features
    - theme: alt
      text: API
      link: /api/
    - theme: alt
      text: View on GitHub
      link: https://github.com/szaghi/StringiFor

features:
  - icon:
      light: /icons/light/string-type.svg
      dark: /icons/dark/string-type.svg
      width: 44
      height: 44
    title: A real string type
    details: "One type holding a string of any length: arrays whose elements have different lengths, no trim() everywhere, no silent truncation. Assignment, //, the comparison operators and the intrinsics (trim, index, len_trim, repeat, ...) accept a string wherever a character goes."
    link: /manual/tutorial/01-first-string
    linkText: A first string
  - icon:
      light: /icons/light/split.svg
      dark: /icons/dark/split.svg
      width: 44
      height: 44
    title: Split, join, slice
    details: "split and partition into tokens (the empty CSV fields kept, if you want), join arrays back, slice with a stride, reverse characters or words, replace, strip, compact whitespace, squeeze repeats, transliterate sets of characters; start_with, end_with, count, the longest common prefix of many strings, version numbers compared field by field."
    link: /guide/string-manipulation
    linkText: String manipulation
  - icon:
      light: /icons/light/layout.svg
      dark: /icons/dark/layout.svg
      width: 44
      height: 44
    title: Case and layout
    details: "upper, lower, capitalize, camelCase, snake_case, Start Case; is_alpha, is_space, is_punct...; pad, center or justify to a width, expand tabs, wrap a paragraph in fully justified lines."
    link: /guide/string-manipulation#case-conversion
    linkText: Case conversion
  - icon:
      light: /icons/light/numbers.svg
      dark: /icons/dark/numbers.svg
      width: 44
      height: 44
    title: Numbers in, numbers out
    details: "Assign any integer or real kind to a string, cast back with to_number, or with read_number and an error status; ask is_number, is_integer, is_real; hexadecimal representation with hex."
    link: /guide/numbers
    linkText: Numbers
  - icon:
      light: /icons/light/files.svg
      dark: /icons/dark/files.svg
      width: 44
      height: 44
    title: Files, encodings, colours
    details: "Read a file into an array of lines or one string, write it back, read line by line; basedir, basename, extension, glob, wildcard match, temporary names; Base64 encode and decode, escape and unescape; ANSI colours and styles for the terminal."
    link: /guide/advanced
    linkText: Files and paths
  - icon:
      light: /icons/light/regex.svg
      dark: /icons/dark/regex.svg
      width: 44
      height: 44
    title: Regular expressions
    details: "regex: search, match, groups by number or name, findall, split, sub with templates. The results of Python's re, in time linear in the text whatever the pattern: no catastrophic backtracking."
    link: /guide/regex
    linkText: Regular expressions
  - icon:
      light: /icons/light/utf-8.svg
      dark: /icons/dark/utf-8.svg
      width: 44
      height: 44
    title: UTF-8 and Unicode
    details: "Methods that never cut a character in two; lengths and positions in characters or display columns with by=; check and repair UTF-8, C and XML escapes, Unicode whitespace, byte order marks, strsort."
    link: /guide/unicode
    linkText: Unicode and UTF-8
  - icon:
      light: /icons/light/elemental.svg
      dark: /icons/dark/elemental.svg
      width: 44
      height: 44
    title: Elemental by design
    details: "Almost every method is pure or elemental: apply it to a whole array of strings in one statement, use it in pure procedures."
    link: /manual/cookbook#a-method-on-every-element-of-an-array
    linkText: Arrays of strings
  - icon:
      light: /icons/light/doctest.svg
      dark: /icons/dark/doctest.svg
      width: 44
      height: 44
    title: Tested by its own documentation
    details: "Every method carries doctests in its source; every example of these pages is a program that is compiled and run to produce the output shown."
    link: /manual/
    linkText: The examples
  - icon:
      light: /icons/light/fortran.svg
      dark: /icons/dark/fortran.svg
      width: 44
      height: 44
    title: Standard Fortran, any build
    details: "Fortran 2008, built with FoBiS, fpm, CMake or Make. Three small dependencies, fetched for you."
    link: /guide/installation
    linkText: Installation
---

<script setup>
import { VPTeamMembers } from 'vitepress/theme-without-fonts'

const authors = [
  {
    avatar: 'https://github.com/szaghi.png',
    name: 'Stefano Zaghi',
    title: 'Chief Yak Shaver & Serial Library Resurrector',
    desc: 'Wanted split and upper in Fortran, and ended up writing a linear-time regex engine and the Unicode tables to go with them.',
    links: [{ icon: 'github', link: 'https://github.com/szaghi' }],
  },
]
</script>

## Quick start

Build it from the sources, install the latest release, or add it to the dependencies of your project:

::: code-group

```bash [From the sources]
git clone https://github.com/szaghi/StringiFor && cd StringiFor
fobis fetch                                                 # PENF, FACE and BeFoR64
fobis build --mode stringifor-static-gnu                    # lib/libstringifor.a
fobis build --mode tests-gnu && bash scripts/run_tests.sh   # the test programs, in exe/
```

```bash [One-line installer]
# the latest release into ~/.local, usable through pkg-config
curl -fsSL https://github.com/szaghi/StringiFor/releases/latest/download/install.sh | bash
```

```ini [FoBiS dependency]
[dependencies]
deps_dir   = src/third_party
PENF       = https://github.com/szaghi/PENF :: branch=master        # StringiFor's own dependencies:
FACE       = https://github.com/szaghi/FACE :: branch=master        # fobis fetch is not transitive
BeFoR64    = https://github.com/szaghi/BeFoR64 :: branch=master
StringiFor = https://github.com/szaghi/StringiFor :: branch=master
```

```toml [fpm dependency]
[dependencies]
StringiFor = { git = "https://github.com/szaghi/StringiFor", branch = "master" }
```

:::

One type, `string`, and its methods. A tiny command line tool, a `select case` on the command, one method for each
answer:

<<< @/examples/snippets/quickstart.f90

and a real session with it:

<p align="center"><img src="./examples/images/quickstart.svg" alt="a terminal session of a StringiFor program: upper case, snake case, reversed words, justified text, version comparison, hexadecimal, number detection"></p>

The [tutorial](/manual/tutorial/01-first-string) builds a complete program step by step; the
[cookbook](/manual/cookbook) has short recipes, one for each "how do I ...?"; the [reference](/guide/features) has every
method and every argument; the [installation](/guide/installation) page has every build system and option.

## Gallery

Real sessions of small programs, regenerated from their runs with this documentation.

<div class="sf-casts">
<figure>
<a href="./guide/regex"><img src="./examples/images/regex_cast.svg" alt="a terminal session of a small grep and sed built on regex: search with named groups, findall, sub, split, a pattern error, and (a*)*b on 100000 bytes"></a>
<figcaption><b>Regular expressions</b>: a grep and a sed in a few lines, and <code>(a*)*b</code> on 100000 bytes</figcaption>
</figure>
</div>
<div class="sf-casts">
<figure>
<a href="./guide/unicode"><img src="./examples/images/utf8_cast.svg" alt="a terminal session on UTF-8 text: bytes, characters and columns, reverse, alignment by each unit, codepoints, checking and repairing, Unicode whitespace, XML escaping"></a>
<figcaption><b>UTF-8</b>: bytes, characters and display columns; invalid text checked and repaired</figcaption>
</figure>
<figure>
<a href="./guide/numbers"><img src="./examples/images/numbers_cast.svg" alt="a terminal session on numbers: is_integer, is_real, is_number, to_number, read_number with its error, assigning numbers, hex, summing the numbers of a text"></a>
<figcaption><b>Numbers</b>: integers told from reals, casts both ways, a read with its error status</figcaption>
</figure>
</div>

## Grows with your program

The same methods take you from a line of text to a report read from a file, cleaned, computed and laid out: the output
of the program the [tutorial](/manual/tutorial/01-first-string) builds. Every example of these pages is a compiled
program in [`docs/examples/src`](https://github.com/szaghi/StringiFor/tree/master/docs/examples/src), shown with its
real output.

<p align="center"><img src="./examples/images/report_6.svg" alt="the report printed by the program of the tutorial"></p>

## Authors

<VPTeamMembers size="medium" :members="authors" />

Contributions are welcome: see the [Contributing](/guide/contributing) page.

## License

StringiFor is available under your choice of license:

| License | SPDX | File |
|---|---|---|
| GNU General Public License v3 | `GPL-3.0-or-later` | [LICENSE.gpl3.md](https://github.com/szaghi/StringiFor/blob/master/LICENSE.gpl3.md) |
| BSD 2-Clause | `BSD-2-Clause` | [LICENSE.bsd-2.md](https://github.com/szaghi/StringiFor/blob/master/LICENSE.bsd-2.md) |
| BSD 3-Clause | `BSD-3-Clause` | [LICENSE.bsd-3.md](https://github.com/szaghi/StringiFor/blob/master/LICENSE.bsd-3.md) |
| MIT | `MIT` | [LICENSE.mit.md](https://github.com/szaghi/StringiFor/blob/master/LICENSE.mit.md) |

The Unicode property tables, `src/lib/stringifor_unicode_tables.F90`, are generated from the Unicode Character
Database 17.0.0, © Unicode, Inc., under the Unicode License v3.

© [Stefano Zaghi](https://github.com/szaghi)

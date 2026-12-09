<div align="center">

<picture>
  <source media="(prefers-color-scheme: dark)"  srcset="docs/public/logo-dark.svg">
  <source media="(prefers-color-scheme: light)" srcset="docs/public/logo.svg">
  <img src="docs/public/logo.svg" alt="StringiFor, a brushstroke S cut on the diagonal with its two halves slid apart along the cut" width="320">
</picture>

#### *A string type for Fortran, with the methods you miss from Python*

### **String**s **i**n **For**tran

> Split, join, replace, strip, slice and justify, regular expressions, casts to and from numbers, files read and
> written, UTF-8 aware: one type, one module, pure Fortran 2008.

[![Version](https://img.shields.io/github/v/release/szaghi/StringiFor?label=version)](https://github.com/szaghi/StringiFor/releases)
[![CI](https://github.com/szaghi/StringiFor/actions/workflows/ci.yml/badge.svg)](https://github.com/szaghi/StringiFor/actions/workflows/ci.yml)
[![Matrix](https://github.com/szaghi/StringiFor/actions/workflows/matrix.yml/badge.svg)](https://github.com/szaghi/StringiFor/actions/workflows/matrix.yml)
[![Fortran](https://img.shields.io/badge/Fortran-modern-734f96?logo=fortran&logoColor=white)](https://fortran-lang.org/)
[![License: GPL v3](https://img.shields.io/badge/license-GPL%20v3-blue)](LICENSE.gpl3.md)
[![License: BSD-2](https://img.shields.io/badge/license-BSD--2--Clause-blue)](LICENSE.bsd-2.md)
[![License: BSD-3](https://img.shields.io/badge/license-BSD--3--Clause-blue)](LICENSE.bsd-3.md)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue)](LICENSE.mit.md)

<div>
<table>
<tr>
<td><b>🔤 A real string type</b><br><sub>One type holding a string of any length: arrays whose elements have different lengths, no <code>trim()</code> everywhere, no silent truncation. Assignment, <code>//</code>, the comparison operators and the intrinsics (<code>trim</code>, <code>index</code>, <code>len_trim</code>, <code>repeat</code>, ...) accept a string wherever a character goes. <a href="https://szaghi.github.io/StringiFor/manual/tutorial/01-first-string">A first string</a> · <a href="https://szaghi.github.io/StringiFor/guide/basic-io">Strings and I/O</a></sub></td>
<td><b>✂️ Split, join, slice</b><br><sub><code>split</code> and <code>partition</code> into tokens (the empty CSV fields kept, if you want), <code>join</code> arrays back, <code>slice</code> with a stride, reverse characters or words, <code>replace</code>, <code>strip</code>, <code>compact</code> whitespace, <code>squeeze</code> repeats, <code>transliterate</code> sets of characters; <code>start_with</code>, <code>end_with</code>, <code>count</code>, the longest common prefix of many strings, version numbers compared field by field. <a href="https://szaghi.github.io/StringiFor/guide/string-manipulation">String manipulation</a> · <a href="https://szaghi.github.io/StringiFor/guide/string-manipulation#comparing">Comparing</a></sub></td>
</tr>
<tr>
<td><b>🔠 Case and layout</b><br><sub><code>upper</code>, <code>lower</code>, <code>capitalize</code>, camelCase, snake_case, Start Case; <code>is_alpha</code>, <code>is_space</code>, <code>is_punct</code>...; pad, <code>center</code> or justify to a width, expand tabs, wrap a paragraph in fully justified lines. <a href="https://szaghi.github.io/StringiFor/guide/string-manipulation#case-conversion">Case conversion</a> · <a href="https://szaghi.github.io/StringiFor/guide/string-manipulation#padding-and-layout">Layout</a></sub></td>
<td><b>🔢 Numbers in, numbers out</b><br><sub>Assign any integer or real kind to a string, cast back with <code>to_number</code>, or with <code>read_number</code> and an error status; ask <code>is_number</code>, <code>is_integer</code>, <code>is_real</code>; hexadecimal representation with <code>hex</code>. <a href="https://szaghi.github.io/StringiFor/guide/numbers">Numbers</a></sub></td>
</tr>
<tr>
<td><b>📁 Files, encodings, colours</b><br><sub>Read a file into an array of lines or one string, write it back, read line by line; <code>basedir</code>, <code>basename</code>, <code>extension</code>, <code>glob</code>, wildcard <code>match</code>, temporary names; Base64 <code>encode</code> and <code>decode</code>, <code>escape</code> and <code>unescape</code>; ANSI colours and styles for the terminal. <a href="https://szaghi.github.io/StringiFor/guide/advanced">Files and paths</a> · <a href="https://szaghi.github.io/StringiFor/guide/advanced#encoding">Encoding</a> · <a href="https://szaghi.github.io/StringiFor/guide/advanced#colours-for-the-terminal">Colours</a></sub></td>
<td><b>🔍 Regular expressions</b><br><sub><code>regex</code>: <code>search</code>, <code>match</code>, groups by number or name, <code>findall</code>, <code>split</code>, <code>sub</code> with templates. The results of Python's <code>re</code>, in time linear in the text whatever the pattern: no catastrophic backtracking. <a href="https://szaghi.github.io/StringiFor/guide/regex">Regular expressions</a></sub></td>
</tr>
<tr>
<td><b>🌐 UTF-8 and Unicode</b><br><sub>Methods that never cut a character in two; lengths and positions in characters or display columns with <code>by=</code>; check and repair UTF-8, C and XML escapes, Unicode whitespace, byte order marks, <code>strsort</code>. <a href="https://szaghi.github.io/StringiFor/guide/unicode">Unicode and UTF-8</a></sub></td>
<td><b>⚡ Elemental by design</b><br><sub>Almost every method is <code>pure</code> or <code>elemental</code>: apply it to a whole array of strings in one statement, use it in pure procedures. <a href="https://szaghi.github.io/StringiFor/manual/cookbook#a-method-on-every-element-of-an-array">Arrays of strings</a></sub></td>
</tr>
<tr>
<td><b>🧪 Tested by its own documentation</b><br><sub>Every method carries doctests in its source; every example of the documentation is a program compiled and run to produce the output shown. <a href="https://szaghi.github.io/StringiFor/manual/">The examples</a></sub></td>
<td><b>🛠️ Standard Fortran, any build</b><br><sub>Fortran 2008, built with FoBiS, fpm, CMake or Make. Three small dependencies, fetched for you. <a href="https://szaghi.github.io/StringiFor/guide/installation">Installation</a></sub></td>
</tr>
</table>
</div>

<table>
<tr>
<td width="33%"><a href="https://szaghi.github.io/StringiFor/guide/regex"><img src="docs/examples/images/regex_cast.svg" alt="a terminal session of a small grep and sed built on regex: search with named groups, findall, sub, split, a pattern error, and (a*)*b on 100000 bytes"></a><br><sub><b>Regular expressions</b>: a grep and a sed in a few lines, and <code>(a*)*b</code> on 100000 bytes</sub></td>
<td width="33%"><a href="https://szaghi.github.io/StringiFor/guide/unicode"><img src="docs/examples/images/utf8_cast.svg" alt="a terminal session on UTF-8 text: bytes, characters and columns, reverse, alignment by each unit, codepoints, checking and repairing, Unicode whitespace, XML escaping"></a><br><sub><b>UTF-8</b>: bytes, characters and display columns; invalid text checked and repaired</sub></td>
<td width="33%"><a href="https://szaghi.github.io/StringiFor/guide/numbers"><img src="docs/examples/images/numbers_cast.svg" alt="a terminal session on numbers: is_integer, is_real, is_number, to_number, read_number with its error, assigning numbers, hex, summing the numbers of a text"></a><br><sub><b>Numbers</b>: integers told from reals, casts both ways, a read with its error status</sub></td>
</tr>
</table>

**[Full documentation](https://szaghi.github.io/StringiFor/)**: [start](https://szaghi.github.io/StringiFor/guide/) · [tutorial](https://szaghi.github.io/StringiFor/manual/tutorial/01-first-string) · [cookbook](https://szaghi.github.io/StringiFor/manual/cookbook) · [reference](https://szaghi.github.io/StringiFor/guide/features) · [API](https://szaghi.github.io/StringiFor/api/)

</div>

---

## Quick start

```bash
git clone https://github.com/szaghi/StringiFor && cd StringiFor
fobis fetch                                                 # PENF, FACE and BeFoR64
fobis build --mode stringifor-static-gnu                    # lib/libstringifor.a
fobis build --mode tests-gnu && bash scripts/run_tests.sh   # the test programs, in exe/
```

or download and build it in one line, with the latest release's installer (it installs into `~/.local`; the
[installation page](https://szaghi.github.io/StringiFor/guide/installation) has its options):

```bash
curl -fsSL https://github.com/szaghi/StringiFor/releases/latest/download/install.sh | bash
```

as a FoBiS dependency, in the `fobos` of your project (then `fobis fetch && fobis build`):

```ini
[dependencies]
deps_dir   = src/third_party
PENF       = https://github.com/szaghi/PENF :: branch=master        # StringiFor's own dependencies:
FACE       = https://github.com/szaghi/FACE :: branch=master        # fobis fetch is not transitive
BeFoR64    = https://github.com/szaghi/BeFoR64 :: branch=master
StringiFor = https://github.com/szaghi/StringiFor :: branch=master
```

or as an fpm dependency, in your `fpm.toml`:

```toml
[dependencies]
StringiFor = { git = "https://github.com/szaghi/StringiFor", branch = "master" }
```

One type, `string`, and its methods. A tiny command line tool, a `select case` on the command, one method for each
answer:

```fortran
program sf
!< Quick start: a tiny command line tool, one StringiFor method for each command.
use stringifor
implicit none
type(string)              :: command, text, other
type(string), allocatable :: lines(:)
integer                   :: l

command = argument(1)
text = argument(2)
select case(command%chars())
case('upper')
  call show(text%upper()//'')
case('snake')
  call show(text%snakecase()//'')
case('reverse')
  call show(text%reverse_words()//'')
case('justify')
  call text%justify(lines=lines, width=34)
  do l = 1, size(lines)
    call show('|'//lines(l)//'|')
  enddo
case('newer')
  other = argument(3)
  call show(merge(text, other, text%compare_version(other) > 0)//'')
case('hex')
  call show('0x'//text%hex())
case('number')
  if (text%is_integer()) then
    call show('an integer')
  elseif (text%is_real()) then
    call show('a real')
  else
    call show('not a number')
  endif
endselect

contains
  function argument(n) result(arg)
  !< The n-th command line argument, as a string.
  integer, intent(in)       :: n
  type(string)              :: arg
  character(:), allocatable :: buffer
  integer                   :: length

  call get_command_argument(n, length=length)
  allocate(character(length) :: buffer)
  call get_command_argument(n, value=buffer)
  arg = buffer
  endfunction argument

  subroutine show(answer)
  !< Print an answer, in colour.
  character(*), intent(in) :: answer
  type(string)             :: coloured

  coloured = answer
  print '(A)', coloured%colorize(color_fg='cyan', style='bold_on')
  endsubroutine show
endprogram sf
```

and a real session with it:

<p align="center"><img src="docs/examples/images/quickstart.svg" alt="a terminal session of a StringiFor program: upper case, snake case, reversed words, justified text, version comparison, hexadecimal, number detection" width="760"></p>

The [tutorial](https://szaghi.github.io/StringiFor/manual/tutorial/01-first-string) builds a complete program step by
step; the [cookbook](https://szaghi.github.io/StringiFor/manual/cookbook) has short recipes, one for each "how do I
...?"; the [reference](https://szaghi.github.io/StringiFor/guide/features) has every method and every argument.

## Grows with your program

The same methods take you from a line of text to a report read from a file, cleaned, computed and laid out: the output
of the program the [tutorial](https://szaghi.github.io/StringiFor/manual/tutorial/01-first-string) builds. Every example
of the documentation is a compiled program in [`docs/examples/src`](docs/examples/src), shown with its real output.

<p align="center"><img src="docs/examples/images/report_6.svg" alt="the report printed by the program of the tutorial" width="420"></p>

## Authors

**[Stefano Zaghi](https://github.com/szaghi)**
> *Chief Yak Shaver & Serial Library Resurrector* — wanted `split` and `upper` in Fortran, and ended up writing a
> linear-time regex engine and the Unicode tables to go with them

Contributions are welcome: see the [Contributing](https://szaghi.github.io/StringiFor/guide/contributing) page.

## License

StringiFor is available under your choice of license:

| License | SPDX | File |
|---|---|---|
| GNU General Public License v3 | `GPL-3.0-or-later` | [LICENSE.gpl3.md](LICENSE.gpl3.md) |
| BSD 2-Clause | `BSD-2-Clause` | [LICENSE.bsd-2.md](LICENSE.bsd-2.md) |
| BSD 3-Clause | `BSD-3-Clause` | [LICENSE.bsd-3.md](LICENSE.bsd-3.md) |
| MIT | `MIT` | [LICENSE.mit.md](LICENSE.mit.md) |

The Unicode property tables, `src/lib/stringifor_unicode_tables.F90`, are generated from the Unicode Character
Database 17.0.0, © Unicode, Inc., under the Unicode License v3.

© [Stefano Zaghi](https://github.com/szaghi)

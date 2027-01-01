# Comparison to Other Approaches

The lack of built-in string manipulation in Fortran has led to several different solutions over the years. This page compares StringiFor to the three main alternatives identified by Clive Page [[1]](#ref1).

## The Four Approaches

### 1. Standard `character` type

Fixed-length at compile time. Simple and universally supported, but severely limited:

```fortran
character(len=3) :: s
s = 'abcdefgh'   ! silently truncated to 'abc'
```

### 2. Deferred-length allocatable character

Introduced in Fortran 2003. Removes the fixed-length constraint but array elements must still all have the same length:

```fortran
character(len=:), allocatable :: s
character(len=:), allocatable :: arr(:)

s = 'Hello '
s = s // 'World'    ! no trim() needed, length adapts

allocate(character(len=99) :: arr(10))  ! all 10 elements are len=99
```

### 3. `aniso_varying_string` (Ian Harvey's ISO implementation)

A derived type wrapping a deferred-length allocatable character, implementing ISO/IEC 1539-2:2000. Solves the array-element problem but has I/O and slicing limitations:

```fortran
type(varying_string), allocatable :: arr(:)
allocate(arr(10))   ! elements can have different lengths
```

### 4. StringiFor

Shares the same philosophy as `aniso_varying_string` — a derived type wrapping a single `character(kind=CK, len=:), allocatable` member — but adds an extensive OOP API modelled after Python's string methods.

```fortran
type(string), allocatable :: arr(:)
allocate(arr(10))   ! elements can have different lengths
```

## Issue-by-Issue Comparison

| Issue | `character` | Deferred-length | `aniso_varying_string` | StringiFor |
|-------|:-----------:|:---------------:|:----------------------:|:----------:|
| Fixed length at compile time | ✗ | ✓ | ✓ | ✓ |
| Silent truncation on assignment | ✗ | ✓ | ✓ | ✓ |
| `trim()`-cluttered code | ✗ | ✓ | ✓ | ✓ |
| Significant trailing spaces | ✗ | ✓ | ✓ | ✓ |
| Single definition syntax | ✗ | ✗ | ✓ | ✓ |
| Array allocation (variable lengths) | ✗ | ✗ | ✓ | ✓ |
| Array initialization | ✗ | ✗ | ✓ | ✓ |
| I/O support | ✓ | ✓ | ~ | ~ |
| Substring (slice) notation | ✓ | ✓ | ~ | ~ |
| Fortran intrinsics as-is | ✓ | ✓ | ~ | ~ |

**✓** = good support · **~** = partial support · **✗** = bad or no support

### Notes on partial I/O support

Both `aniso_varying_string` and StringiFor support I/O through defined I/O type-bound procedures (`read(formatted)`, `write(formatted)`, etc.). The `DT` edit descriptor (defined I/O) is fully supported in gfortran ≥ 7.1. For simpler portability, the `//''` concatenation idiom converts a `string` to a `character` on the fly:

```fortran
print "(A)", my_string//''
```

### Notes on slice notation

Standard slice notation (`s(2:5)`) cannot be applied to a derived type. StringiFor provides the `slice` method as equivalent, while `chars()` returns the whole content as a standard `character`:

```fortran
! Standard character
print "(A)", s(2:5)

! StringiFor equivalent
print "(A)", my_string%slice(first=2, last=5)
```

## StringiFor's Distinctive Features

Beyond solving the same issues as `aniso_varying_string`, StringiFor adds:

- **Number casting** — assign any PENF integer or real directly to a `string`; cast back with `to_number(kind=...)`, or
  with `read_number` and an `iostat`/`iomsg` error status
- **Python-like text methods** — `split` (optionally keeping the empty fields), `join`, `partition`, `replace`, `strip`,
  `center`, `ljust`, `rjust`, `expand_tabs`, `compact`, `squeeze`, `transliterate`, `quote`/`unquote`
- **Character classes** — `is_alpha`, `is_alnum`, `is_digit`, `is_xdigit`, `is_punct`, `is_space`
- **File I/O** — `read_file`, `write_file`, `read_line` for common file-handling patterns
- **Path manipulation** — `basedir`, `basename`, `extension`
- **Case conversion** — `camelcase`, `snakecase`, `startcase`, `capitalize`, `swapcase`
- **Encoding** — Base64 `encode`/`decode` via BeFoR64
- **Color output** — ANSI terminal colorization via FACE
- **Wildcards** — `match` of `*`, `?`, `[...]` patterns on strings in memory; `glob` to list the matching files (Unix)
- **Regular expressions** — `regex`, written in Fortran, with the syntax and the results of Python's `re` or of
  ECMAScript (see [below](#regular-expressions-stringifor-or-pcre2))
- **Namespace safety** — all functionality is accessible through the single `string` type; no global namespace pollution unless the overloaded intrinsic interfaces are explicitly imported

## Regular Expressions: StringiFor or PCRE2

A Fortran program can also call [PCRE2](https://www.pcre.org/), the C library of Perl-compatible expressions. It knows
more syntax and is usually faster; `regex` needs no C library and cannot be made to hang by a pattern.

| | StringiFor `regex` | PCRE2 |
|---|---|---|
| Language, dependency | Fortran, none | C, a library to install and an interface to write |
| Time of a search | linear in the subject, whatever the pattern | exponential for some patterns, then an error at the match limit |
| Syntax and results | Python's `re` with `re.ASCII`, or ECMAScript with the flag `u` | Perl's |
| Lookahead | in the ECMAScript dialect, in linear time | yes |
| Lookbehind, backreferences, recursion | no | yes |
| Unicode properties `\p{...}` | in the ECMAScript dialect: categories, scripts, the main binary properties | yes, more of them |
| Largest count in `{m,n}` | 1000 | 65535 |

Times in microseconds of the two in the same program, a JSON Schema validator, which needs only a yes or no (gfortran 16.2
`-O2`, PCRE2 without its just-in-time compiler, best of 5 runs):

| | StringiFor | PCRE2 |
|---|---|---|
| compile a short pattern | 0.27 to 0.52 | 0.20 to 0.58 |
| compile `^([a-z]+):([0-9]+)$` | 1.10 | 0.57 |
| compile `^\p{L}+$`, a set of hundreds of ranges | 11.5 | 0.27 |
| search a short string | 0.05 to 0.18 | 0.10 to 0.13 |
| search `^[A-Za-z_][A-Za-z0-9_-]*$` in 17 bytes | 0.45 | 0.12 |
| search `foo`, at the end of 12 kB | 97 | 2.3 |

So: PCRE2 for long texts and trusted patterns, or for its syntax; `regex` for patterns that come from somebody else, for
validation, and when one dependency less matters.

## References

<a name="ref1"></a>[1] Clive Page, *[Improved String-handling in Fortran](https://fortran.bcs.org/2015/suggestion_string_handling.pdf)*, October 2015.

[2] Ian Harvey, *[aniso_varying_string](http://www.megms.com.au/aniso_varying_string.htm)*, 2016.

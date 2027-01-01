---
title: Regular Expressions
---

# Regular Expressions

`type(regex)` is a compiled regular expression. Compile it once, then search, match, iterate, split and replace with
it. The engine is a Pike VM, a simulation of the Thompson automaton that carries the groups. Its time is proportional to
the length of the subject times the size of the pattern, whatever the pattern: there is no backtracking, so no pattern
can take exponential time (no ReDoS). Among the matches that start at the leftmost position it picks the one Perl or
Python would find first, and on the syntax it supports it gives the same results as Python's `re` with `re.ASCII`.

<<< @/examples/snippets/regex_tour-search.f90

<<< @/examples/output/regex_tour.ansi{ansi}

<p align="center"><img src="../examples/images/regex_cast.svg" alt="a terminal session of a small grep and sed built on regex: search with named groups, findall, sub, split, a pattern error, and (a*)*b on 100000 bytes"></p>

## Compiling

`call re%compile(pattern[, flags][, iostat][, iomsg][, category][, dialect])` parses and compiles the pattern. `flags` holds letters:

| Flag | Meaning |
|---|---|
| `i` | letters match regardless of case: the ASCII ones, or all those of Unicode in the [ECMAScript dialect](#dialects) |
| `m` | multiline: `^` and `$` also match at the start and the end of every line |
| `s` | the dot also matches a line feed |

The flags can also start the pattern, as `(?im)`. A malformed pattern sets `iostat` to the byte position of the error
and `iomsg` to what is wrong, and leaves the regex not compiled (it then matches nothing); without `iostat` the program
stops with the message.

::: warning Backslashes with nvfortran
nvfortran reads backslash escapes in character literals by default, so `'\d+'` reaches the library as `'d+'`: the pattern
is valid, it just looks for the letter `d`, and no error tells you. Compile with `-Mbackslash`, or write the backslash as
`char(92)`. The same goes for the templates of `sub`. gfortran and ifx keep a backslash as it is, unless you pass
`-fbackslash` or `-assume bscc`.
:::

<<< @/examples/snippets/regex_tour-errors.f90

`category` says what kind of error it is, so that a program can react without reading the message:

| Constant | Meaning |
|---|---|
| `RE_OK` | no error |
| `RE_SYNTAX` | the pattern is malformed, or uses something that is not supported |
| `RE_LIMIT` | the pattern is well formed but above one of the limits below |

Limits, beyond which the pattern is a compile error and never a crash: groups nested 200 deep, counts `{m,n}` up to
1000, 1000 capturing groups, 100 lookaheads, a compiled program of 100000 instructions (`(a{1000}){1000}` is too large).

## Dialects

`dialect` chooses what the pattern means:

| Constant | Syntax and results |
|---|---|
| `RE_PYTHON` | those of Python's `re` with `re.ASCII`: the default, and what this page describes unless it says otherwise |
| `RE_ECMASCRIPT` | those of ECMAScript with the flag `u`, which JSON Schema prescribes for its `pattern` |

```fortran
call re%compile('^[a-z]+$', dialect=RE_ECMASCRIPT)
```

The differences from the Python dialect, whose syntax is the one of [Syntax](#syntax):

| | `RE_PYTHON` | `RE_ECMASCRIPT` |
|---|---|---|
| `$` | end of the subject, or before a line feed ending it | end of the subject only |
| `^`, `$` with `m` | lines end with a line feed | lines end with LF, CR, U+2028 or U+2029 |
| `.` | any character but LF | any character but LF, CR, U+2028 and U+2029 (any with `s`) |
| flag `i` | ASCII letters | Unicode simple case folding: `σ` matches `Σ` and `ς`, `k` the kelvin sign U+212A; in sets and properties too |
| `\s` | `[ \t\n\r\f\v]` | the same, U+00A0, U+FEFF, U+2028, U+2029 and the other Unicode spaces (category Zs) |
| `\B` in an empty subject | does not match | matches |
| a character by its code | `\uXXXX`, `\UXXXXXXXX` | `\uXXXX`, `\u{X...}`, a surrogate pair `\uD83D\uDE00` |
| `\xHH` from 80 up | the **byte** HH | the character U+00HH; the byte HH is `\uDCHH` |
| named group | `(?P<name>...)` | `(?<name>...)`; a name may hold `$` |
| `\cX`, `\0` | error | the control character of the letter X, NUL |
| `(?=...)`, `(?!...)` | error | a [lookahead](#lookahead) |
| `\p{...}`, `\P{...}` | error | a character with, or without, a [Unicode property](#unicode-properties) |
| `\a`, `\A`, `\z`, `\Z` | bell, start and end of the subject | error |
| `\` before a character that is not special | that character, unless a letter or a digit | error, except `\/` and, in a set, `\-` |
| a `{`, `}` or `]` alone | that character | error: write `\{`, `\}`, `\]` |
| `{,n}` | at most n times | error: write `{0,n}` |
| `[]`, `[^]` | a set starting with `]` | nothing, any character |
| `[\d-z]` | the digits, `-` and `z` | error |
| the groups in a repetition | keep the text of the last iteration that set them | cleared at each iteration |
| an empty iteration | ends the repetition | is refused (see [Matches and empty matches](#matches-and-empty-matches)) |

Two things are not as in ECMAScript: the flags can start the pattern, `(?i)`, because JSON Schema has no other place for
them; and backreferences and lookbehind are errors, as in the Python dialect (see [Syntax](#syntax)). The same name for two
groups, which ECMAScript 2025 allows in different alternatives, is an error too.

Its grammar, in EBNF:

```ebnf
pattern       = [ "(?" flag { flag } ")" ] alternation ;
alternation   = concatenation { "|" concatenation } ;
concatenation = { repeat } ;
repeat        = atom [ quantifier [ "?" ] ] ;
quantifier    = "*" | "+" | "?" | "{" count [ "," [ count ] ] "}" ;
atom          = "(" [ "?:" | "?<" name ">" | "?=" | "?!" ] alternation ")" | "[" [ "^" ] { item } "]"
              | "." | "^" | "$" | escape | character ;
item          = ( character | escape ) [ "-" ( character | escape ) ] | class-escape ;
class-escape  = "\" ( "d" | "D" | "w" | "W" | "s" | "S" | ( "p" | "P" ) "{" property "}" ) ;
escape        = "\" ( "t" | "n" | "v" | "f" | "r" | "0" | "c" letter | "x" 2 * hex | "u" 4 * hex
              | "u{" hex { hex } "}" | "^" | "$" | "\" | "." | "*" | "+" | "?" | "(" | ")" | "[" | "]" | "{"
              | "}" | "|" | "/" | "-" (* in a set *) | "b" (* in a set *) ) ;
flag          = "i" | "m" | "s" ;
```

The ECMAScript dialect is checked against Node.js on random patterns and subjects (`bash scripts/oracle.sh regex-ecma`):
30,000 random calls, 10,000 of them on patterns full of lookaheads, and about 3,700 fixed ones, every group compared, without a difference, and all the 69 cases of the
JSON Schema test suite that have a `pattern` and a string.
Only the meaning of the pattern changes: `finditer`, `findall`, `split` and `sub` go from a match to the next one, and
read their templates, in the same way in the two dialects. The module procedures `re_search` and friends compile the
Python dialect; pass them a compiled `regex` to use the other one.

### Unicode properties

In the ECMAScript dialect `\p{...}` is a character with a Unicode property and `\P{...}` one without it, alone or in a set:

<<< @/examples/snippets/regex_tour-properties.f90

| Expression | Characters |
|---|---|
| `\p{L}`, `\p{Letter}`, `\p{gc=L}`, `\p{General_Category=Letter}` | a general category, or a group of categories, by its short or long name |
| `\p{sc=Greek}`, `\p{Script=Grek}` | the script of the character, by its long or short name |
| `\p{scx=Greek}`, `\p{Script_Extensions=Grek}` | as `sc`, and the characters that the script shares with others |
| `\p{Alphabetic}`, `\p{Lowercase}`, `\p{Uppercase}`, `\p{White_Space}`, `\p{ID_Start}`, `\p{ID_Continue}` | a binary property, also as `Alpha`, `Lower`, `Upper`, `space`, `IDS`, `IDC`; the other ones of ECMAScript, such as `Emoji`, are errors |
| `\p{Any}`, `\p{ASCII}`, `\p{Assigned}` | every character, U+0000 to U+007F, every character with a category other than `Cn` |

A name alone is a category or a binary property: a script needs `sc=` or `scx=`. The categories are those of Unicode 17: `L` (letters: `Lu`, `Ll`, `Lt`, and the three together `LC`, `Lm`, `Lo`), `M`
(marks: `Mn`, `Mc`, `Me`), `N` (numbers: `Nd`, `Nl`, `No`), `P` (punctuation: `Pc`, `Pd`, `Ps`, `Pe`, `Pi`, `Pf`, `Po`),
`S` (symbols: `Sm`, `Sc`, `Sk`, `So`), `Z` (separators: `Zs`, `Zl`, `Zp`) and `C` (the rest: `Cc`, `Cf`, `Cs`, `Co`,
`Cn`). The long names are those of the Unicode Character Database, with the case they have there; an unknown name is an
error. An ill-formed byte has the category `Cs`, as a lone surrogate has in ECMAScript.

### Lookahead

In the ECMAScript dialect `(?=...)` matches nothing by itself, and holds where its content matches from there on;
`(?!...)` holds where it does not. Several of them at the start of a pattern are conditions that must all be true:

<<< @/examples/snippets/regex_tour-lookahead.f90

The groups in a `(?=...)` are set, by the first match of its content; those in a `(?!...)` never are. A lookahead
cannot be repeated by a quantifier, a group that holds one can. A pattern has at most 100 of them.

A backtracking engine tries the lookahead again at each position, which can take a time quadratic or worse. Here each
lookahead costs one pass over the subject, before the search: a run from the end to the start, with the content reversed,
marks all the positions where it holds. The search then reads the marks, as it reads `^` or `\b`. An example is
`a(?=b*c)`, where the second `a` is refused because no mark follows it:

<p align="center"><img src="../examples/images/regex_lookahead.svg" alt="the two passes on the subject abbcabbd: the first, from right to left, marks positions 2, 3 and 4, where b*c matches; the second, from left to right, matches the a at 1, followed by a mark, and not the one at 5"></p>

Lookaheads in a lookahead are marked first, from the innermost. The marks take one byte for each byte of the subject and
each lookahead, and `finditer`, `findall`, `split` and `sub` find them once for all the matches. The groups in a lookahead
are found after the match, with one more run from the position where it held. The method is that of A. Barrière and
C. Pit-Claudel, [Linear Matching of JavaScript Regular Expressions](https://doi.org/10.1145/3656431), PLDI 2024.

## Matching

| Method | Returns |
|---|---|
| `test(subject[, start])` | true if there is a match from the byte `start` (default 1), faster than `search` |
| `search(subject[, start])` | the leftmost match from the byte `start` (default 1) |
| `match(subject[, start])` | a match starting at `start` only |
| `fullmatch(subject[, start])` | a match from `start` to the end of the subject |
| `finditer(subject[, start])` | all the matches, left to right, as an array |
| `findall(subject[, group])` | the text of a group of every match (default: group 1 if there is exactly one, else 0) |
| `split(subject[, maxsplit])` | the pieces between the matches, with the texts of the groups between them |
| `sub(repl, subject[, count][, nsub][, iostat][, iomsg])` | the subject with the matches replaced by the template `repl` |

The subject is a `character` or a `string`. A match, `type(regex_match)`, has `found`, `span(group)` (the first and the
last byte, `[0, -1]` for a group that did not match, `[p, p-1]` for an empty one at `p`), `group(group)` (its text, a not
allocated string if the group did not match) and `groups()`; a group is a number (0 is the whole match) or a name.

When the answer is only yes or no, as in a validation, use `test`: it stops at the first match and does not track the
groups.

<<< @/examples/snippets/regex_tour-test.f90

<<< @/examples/snippets/regex_tour-all.f90

<<< @/examples/snippets/regex_tour-sub.f90

In the template of `sub`, `\1` to `\99`, `\g<n>` and `\g<name>` are the text of a group and `\g<0>` the whole match (a
group that did not match gives nothing); `\n \t \r \f \v \a \b \\` are escapes; a backslash before an ASCII letter
that is not one of these is an error, before anything else it stays. `nsub` returns the number of replacements (Python
`subn`), `count` limits it.

The module procedures `re_search`, `re_fullmatch`, `re_findall`, `re_split` and `re_sub` take the subject first and
the pattern, as a character (compiled at each call, a malformed one stops the program) or as a compiled `regex`; they
are not methods of `string` because `stringifor_regex` builds on the `string` type.

## Syntax

| Construct | Matches |
|---|---|
| a character | itself; a multibyte UTF-8 character is one unit |
| `.` | any character but a line feed (any with `s`) |
| `[abc]`, `[a-z]`, `[^...]` | a character in the set, in a range of codepoints, not in the set; `]` first and `-` first or last are literal |
| `\d \w \s` | ASCII digit, letter, digit or underscore, whitespace (`[ \t\n\r\f\v]`) |
| `\D \W \S` | anything else, including the non-ASCII characters |
| `\t \n \r \f \v \a` | the control characters; `\b` is backspace inside a set |
| `\xHH` | the character U+00HH below 80, **the byte HH** from 80 up |
| `\uXXXX`, `\UXXXXXXXX` | the character of that codepoint |
| `\` and any other character but an ASCII letter or a digit | that character |
| `^`, `$` | start of the subject; end of the subject or before a line feed ending it (with `m`: of any line) |
| `\A`, `\z` (`\Z`) | start, end of the subject |
| `\b`, `\B` | a boundary between an ASCII word character and anything else, and its opposite |
| `(...)`, `(?P<name>...)`, `(?:...)` | a group: numbered, named and numbered, not capturing |
| `x\|y` | `x` or else `y` |
| `* + ?` | 0 or more, 1 or more, 0 or 1 times |
| `{m}`, `{m,}`, `{,n}`, `{m,n}` | m times, at least m, at most n, m to n; a `{` that is not one of these is literal |
| a quantifier followed by `?` | lazy: as few times as possible |

The grammar, in EBNF:

```ebnf
pattern       = [ "(?" flag { flag } ")" ] alternation ;
alternation   = concatenation { "|" concatenation } ;
concatenation = { repeat } ;
repeat        = atom [ quantifier [ "?" ] ] ;
quantifier    = "*" | "+" | "?" | "{" [ count ] [ "," [ count ] ] "}" ;
atom          = "(" [ "?:" | "?P<" name ">" ] alternation ")" | "[" [ "^" ] item { item } "]"
              | "." | "^" | "$" | escape | character ;
item          = ( character | escape ) [ "-" ( character | escape ) ] | class-escape ;
flag          = "i" | "m" | "s" ;
```

Not supported (a compile error): backreferences `\1`, lookahead (but in the [ECMAScript dialect](#lookahead)) and lookbehind, possessive quantifiers, atomic groups,
recursion, conditionals, scoped flags `(?i:...)`, octal escapes.

## Characters, bytes and UTF-8

The regexes work on units, as the rest of the library: a well-formed UTF-8 sequence is one character, a byte that is
not part of one is one unit of its own. So `.` and `[^a]` match a whole `é` or `😀`, a range `[à-ÿ]` compares
codepoints, and an ill-formed byte is matched by `.`, by a negated set and by `\xHH`. Positions are always in bytes, so
`span` can slice `raw`. Case folding (`i`) and the classes `\d \w \s` are ASCII, as with Python's `re.ASCII`; in the
ECMAScript dialect `i` and `\s` know Unicode, `\d` and `\w` stay ASCII.

## Matches and empty matches

`finditer`, `findall`, `split` and `sub` follow Python: after a match the search goes on where it ended; an empty match
is allowed right after a non-empty one, but not right after another empty one at the same position. So `x*` in `axb`
matches empty at 1, `x` at 2, empty at 3 and empty at 4, and `re%sub('-', 'axb')` gives `-a--b-`.

A repetition whose body can match empty stops after an empty iteration and keeps the groups of that iteration, as
Python does: `(a|)*` on `aa` leaves group 1 empty at byte 3.

In the ECMAScript dialect such a repetition refuses the empty iteration instead, unless it is needed to reach the minimum
count, and every iteration starts with the groups of its body cleared. So `(a|)*` on `aa` leaves group 1 on the second
`a`, and `(?:(a)|b)*` on `ab` leaves it without a match, because the last iteration took `b`; in the Python dialect it
keeps the `a`.

## Differences from Python

On the supported syntax the results are those of Python's `re` with `re.ASCII`, on the subject decoded with
`surrogateescape`: this is checked on random patterns and subjects (`bash scripts/oracle.sh regex`). The differences:

- `\xHH` from 80 up is a byte, as in `unescape_c`; Python's is the character U+00HH (write `é` for `é`).
- The constructs listed above as not supported are rejected; `\u` of a surrogate is rejected.
- `findall` with two or more groups returns one group (`group=`, default the whole match), not tuples.
- Templates of `sub` reject the octal escapes (`\0`, `\123`).
- `$`, `\b` and the classes are ASCII only, as `re.ASCII`.
- `\B` does not match in an empty subject, as in Python up to 3.13; from 3.14 on it does.

## Performance

The time is linear in the subject: `scripts/utf8/src/regex_scaling.f90` searches patterns that are exponential for a
backtracking engine, as `(a*)*[bc]` and `(a|aa)*[bc]`, in both dialects, in up to 10⁵ bytes they do not match, and the time per byte stays
constant (30 to 90 ns per byte on a desktop CPU). A backtracking engine does not finish them. The patterns with lookaheads
are linear too, as `(?:a(?=.*b))*[cd]` (25 ns per byte); a short lookahead costs about 12 ns per byte of the subject.

Before it runs, a search looks for reasons to do less. A pattern that starts with `^` (without `m`) is tried at the start of the
subject only: a validation as `^[a-z]+$` ends at the first character that is wrong, however long the subject is. A pattern that
cannot match empty has a set of bytes that can start a match, `f` and `g` for `[fg]oo`: the search jumps from one of them to the
next, and the engine runs only there. Looking for a letter that is rare takes 0.05 ns per byte, for one of several 0.2 ns. And if every match contains a given ASCII character, as the
`b` of `(a*)*b`, a search in a text without it ends before the engine runs.

This is the time of one search. `finditer` and the methods built on it make a search for each match, and a search may
read up to the end of the subject before it knows its match, so with many matches the total can be quadratic.

The ranges of a set are sorted, merged and searched by bisection, so a set of 600 ranges costs at most twice as much per
byte as a set of 6 (the same program checks it). The general categories, `\p{L}`, are looked up in a table at each
character, without adding ranges to the set, but with the flag `i`. `test` takes about three quarters of the time of `search` on a pattern with a group.

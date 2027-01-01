!< StringiFor, regular expressions: a Pike VM, linear in the subject.
module stringifor_regex
!< StringiFor, regular expressions: a Pike VM, linear in the subject.
!<
!< A pattern is parsed into a syntax tree, compiled into a program of a small virtual machine and run by a Pike VM: a
!< simulation of the Thompson NFA that carries the capture positions with each thread. The time is O(n m), n the length
!< of the subject and m the size of the program, whatever the pattern: there is no backtracking. Among the matches
!< starting at the leftmost position the VM picks the one a backtracking engine (Perl, Python) would find first.
!<
!< Matching is by unit, as the rest of StringiFor: a well-formed UTF-8 sequence, or a single byte that is not part of one.
!< Internally a unit is a code: its codepoint, or U+DC00 + b for an ill-formed byte b, as Python's surrogateescape.
use, intrinsic :: iso_fortran_env, only : error_unit
use penf, only : I1P, I4P
use stringifor_string_t, only : CK, string
use stringifor_unicode_tables, only : ALPHABETIC_RANGES, CASE_FOLD_RUNS, CASE_FOLD_SIMPLE, GC_RADIX, &
                                      GENERAL_CATEGORY_MASKS, GENERAL_CATEGORY_NAMES, GENERAL_CATEGORY_RUNS, &
                                      ID_CONTINUE_RANGES, ID_START_RANGES, in_ranges, LOWERCASE_RANGES, &
                                      SCRIPT_EXTENSION_RANGES, SCRIPT_EXTENSIONS, SCRIPT_NAMES, SCRIPT_NUMBERS, &
                                      SCRIPT_RADIX, SCRIPT_RUNS, simple_case_fold, UPPERCASE_RANGES, WHITE_SPACE_RANGES
use stringifor_utf8, only : utf8_decode

implicit none
private
public :: regex
public :: regex_match
public :: string ! the type of the texts the regexes return
public :: RE_PYTHON, RE_ECMASCRIPT
public :: RE_OK, RE_SYNTAX, RE_LIMIT
public :: re_findall
public :: re_fullmatch
public :: re_search
public :: re_split
public :: re_sub

integer, parameter :: RE_PYTHON = 0     !< Dialect of compile: the syntax and the results of Python's re.ASCII (default).
integer, parameter :: RE_ECMASCRIPT = 1 !< Dialect of compile: ECMAScript with the flag u, as the patterns of JSON Schema.

integer, parameter :: RE_OK = 0     !< Category of compile: the pattern is compiled.
integer, parameter :: RE_SYNTAX = 1 !< Category of compile: the pattern is malformed, or uses what is not supported.
integer, parameter :: RE_LIMIT = 2  !< Category of compile: the pattern is above a limit of the engine.

integer, parameter :: MAX_PROGRAM = 100000 !< Largest program, in instructions.
integer, parameter :: MAX_DEPTH = 200      !< Deepest nesting of groups.
integer, parameter :: MAX_REPEAT = 1000    !< Largest count of a {m,n} quantifier.
integer, parameter :: MAX_GROUPS = 1000    !< Most capturing groups.
integer, parameter :: MAX_LOOKS = 100      !< Most lookaheads: each one takes a byte per byte of the subject.
integer, parameter :: MAX_RANGES = 2000000 !< Most ranges of all the classes.
integer, parameter :: MAX_CODE = 1114111   !< Largest code of a unit (U+10FFFF).
integer, parameter :: BYTE_BASE = 56320    !< Code of the ill-formed byte b: BYTE_BASE + b (U+DC00 + b).
character(len=1), parameter :: BACKSLASH = achar(92) !< Backslash (nvfortran reads backslash escapes in literals).

! instructions of the program
integer, parameter :: OP_CHAR = 1   !< Match the unit of code arg1.
integer, parameter :: OP_CHARI = 2  !< Match the unit of code arg1, ASCII case ignored (arg1 is lowercase).
integer, parameter :: OP_ANY = 3    !< Match any unit but LF.
integer, parameter :: OP_ANYNL = 4  !< Match any unit.
integer, parameter :: OP_CLASS = 5  !< Match a unit of the class arg1.
integer, parameter :: OP_SPLIT = 6  !< Continue at arg1 (preferred) and at arg2.
integer, parameter :: OP_JMP = 7    !< Continue at arg1.
integer, parameter :: OP_SAVE = 8   !< Save the position into the slot arg1.
integer, parameter :: OP_ASSERT = 9 !< Continue if the assertion arg1 holds at the position.
integer, parameter :: OP_MARK = 10  !< Save the position into the register arg1 (start of a loop iteration).
integer, parameter :: OP_CHECK = 11 !< Continue at arg2 if the iteration was empty (register arg1 = position), else at arg3.
integer, parameter :: OP_MATCH = 12 !< A match.
integer, parameter :: OP_ANYLT = 13 !< Match any unit but the line terminators of ECMAScript.
integer, parameter :: OP_RESET = 14 !< Clear the slots arg1 to arg2: the groups of a new iteration (ECMAScript).
integer, parameter :: OP_ENTER = 15 !< Start an iteration that may be empty: no progress so far (ECMAScript).
integer, parameter :: OP_LEAVE = 16 !< End that iteration: refuse it if it made no progress (ECMAScript).
integer, parameter :: OP_CHARU = 17 !< Match a unit whose simple case folding is arg1 (ECMAScript).
integer, parameter :: OP_LOOK = 18  !< Continue if the lookahead arg1 holds (arg2 = 1) or not (0), saving the position in arg3.

! assertions
integer, parameter :: AS_BOT = 1    !< \A, and ^ without m: start of the subject.
integer, parameter :: AS_EOT = 2    !< \z (\Z): end of the subject.
integer, parameter :: AS_MBOL = 3   !< ^ with m: start of a line.
integer, parameter :: AS_EOL = 4    !< $ without m: end of the subject, or before a LF ending it.
integer, parameter :: AS_MEOL = 5   !< $ with m: end of a line.
integer, parameter :: AS_WORDB = 6  !< \b: a word boundary (ASCII word characters).
integer, parameter :: AS_NWORDB = 7 !< \B: not a word boundary, false in an empty subject.
! of the ECMAScript dialect, whose line terminators are LF, CR, U+2028 and U+2029
integer, parameter :: AS_EMBOL = 8  !< ^ with m: start of a line.
integer, parameter :: AS_EMEOL = 9  !< $ with m: end of a line.
integer, parameter :: AS_ENWORDB = 10 !< \B: not a word boundary.
integer, parameter :: AS_IWORDB = 11  !< \b with i: U+017F and U+212A, which fold to s and k, are word characters too.
integer, parameter :: AS_INWORDB = 12 !< \B with i.

! nodes of the syntax tree
integer, parameter :: N_EMPTY = 1  !< Nothing.
integer, parameter :: N_LIT = 2    !< A unit, code val1.
integer, parameter :: N_ANY = 3    !< The dot.
integer, parameter :: N_CLASS = 4  !< A class, index val1.
integer, parameter :: N_ASSERT = 5 !< An assertion, kind val1.
integer, parameter :: N_GROUP = 6  !< A group, capturing if val1 > 0 (its number): one child.
integer, parameter :: N_CAT = 7    !< A concatenation of the children.
integer, parameter :: N_ALT = 8    !< An alternation of the children.
integer, parameter :: N_REPEAT = 9 !< The child repeated val1 to val2 times (val2 < 0: no limit), greedy if val3 = 1.
integer, parameter :: N_LOOK = 10  !< A lookahead, number val1, positive if val2 = 1: one child.

! rows of regex%look and parser%look, a column per lookahead: they are numbered in the order of the pattern
integer, parameter :: LOOK_BACK = 1  !< First instruction of the reversed body.
integer, parameter :: LOOK_AHEAD = 2 !< First instruction of the body, 0 if there is no group to find.
integer, parameter :: LOOK_G1 = 3    !< First group of the body.
integer, parameter :: LOOK_G2 = 4    !< Last group of the body.
integer, parameter :: LOOK_L2 = 5    !< Last lookahead of the body, itself if there is none.
integer, parameter :: LOOK_BODY = 6  !< Node of the body.

type :: regex
  !< A compiled regular expression.
  !<
  !< Compile it with [[regex:compile]], then match it with [[regex:search]], [[regex:match]] or [[regex:fullmatch]].
  private
  logical                   :: compiled = .false. !< True once compiled.
  integer                   :: ngroups = 0        !< Number of capturing groups.
  integer                   :: nregs = 0          !< Number of loop registers.
  integer                   :: nlooks = 0         !< Number of lookaheads.
  logical                   :: at_start = .false. !< True if a match can only start at the first byte of the subject.
  logical                   :: has_first = .false. !< True if first_byte is known: no match is empty.
  integer                   :: only_byte = -1     !< The only byte that can start a match, -1 if there are others.
  integer                   :: needed_byte = -1   !< An ASCII byte that every match contains, -1 if none is known.
  integer                   :: nstack = 0         !< Size of the stack [[add_thread]] needs.
  integer,      allocatable :: op(:)              !< Instructions.
  integer,      allocatable :: arg1(:)            !< First argument of the instructions.
  integer,      allocatable :: arg2(:)            !< Second argument of the instructions.
  integer,      allocatable :: arg3(:)            !< Third argument of the instructions.
  integer(I4P), allocatable :: ranges(:,:)        !< Ranges [first, last] of codes of all the classes.
  integer,      allocatable :: class_first(:)     !< First range of each class.
  integer,      allocatable :: class_last(:)      !< Last range of each class.
  logical,      allocatable :: class_negated(:)   !< True if the class is negated.
  integer(I4P), allocatable :: class_mask(:)      !< General categories in each class, besides its ranges: a bit for each.
  type(string), allocatable :: names(:)           !< Name of each group, null if unnamed.
  integer,      allocatable :: look(:,:)          !< Programs and contents of each lookahead, rows LOOK_*.
  logical                   :: first_byte(0:255) = .false. !< Bytes that can start a match; last, to keep the rest close.
  contains
    procedure, pass(self) :: compile     !< Compile a pattern.
    procedure, pass(self) :: is_compiled !< Return true if the regex is compiled.
    procedure, pass(self) :: group_count !< Return the number of capturing groups.
    procedure, pass(self) :: group_index !< Return the number of a named group, 0 if there is none.
    generic               :: test => test_character, test_string             !< Return true if there is a match.
    generic               :: search => search_character, search_string       !< Search the leftmost match.
    generic               :: match => match_character, match_string          !< Match at the start.
    generic               :: fullmatch => fullmatch_character, fullmatch_string !< Match the whole subject.
    generic               :: finditer => finditer_character, finditer_string !< Return all the matches.
    generic               :: findall => findall_character, findall_string    !< Return the text of a group of all the matches.
    generic               :: split => split_character, split_string          !< Split the subject at the matches.
    generic               :: sub => sub_character, sub_string                !< Replace the matches.
    procedure, pass(self), private :: test_character      !< Return true if there is a match in a character.
    procedure, pass(self), private :: test_string         !< Return true if there is a match in a string.
    procedure, pass(self), private :: search_character    !< Search the leftmost match in a character.
    procedure, pass(self), private :: search_string       !< Search the leftmost match in a string.
    procedure, pass(self), private :: match_character     !< Match at the start of a character.
    procedure, pass(self), private :: match_string        !< Match at the start of a string.
    procedure, pass(self), private :: fullmatch_character !< Match the whole character.
    procedure, pass(self), private :: fullmatch_string    !< Match the whole string.
    procedure, pass(self), private :: finditer_character  !< All the matches in a character.
    procedure, pass(self), private :: finditer_string     !< All the matches in a string.
    procedure, pass(self), private :: findall_character   !< Group texts of all the matches in a character.
    procedure, pass(self), private :: findall_string      !< Group texts of all the matches in a string.
    procedure, pass(self), private :: split_character     !< Split a character.
    procedure, pass(self), private :: split_string        !< Split a string.
    procedure, pass(self), private :: sub_character       !< Replace the matches in a character.
    procedure, pass(self), private :: sub_string          !< Replace the matches in a string.
endtype regex

type :: regex_match
  !< The result of a match: whether it was found, and the position and the text of each group.
  logical                   :: found = .false. !< True if there is a match.
  integer,      allocatable :: spans(:,:)      !< First and last byte of each group 0..n; [0, -1] if it did not match.
  type(string), allocatable :: texts(:)        !< Text of each group 0..n; not allocated if it did not match.
  type(string), allocatable :: names(:)        !< Name of each group 1..n, null if unnamed.
  contains
    generic               :: span => span_number, span_name   !< Return the first and last byte of a group.
    generic               :: group => group_number, group_name !< Return the text of a group.
    procedure, pass(self) :: groups                            !< Return the texts of the groups 1..n.
    procedure, pass(self), private :: span_number  !< Span of a group by number.
    procedure, pass(self), private :: span_name    !< Span of a group by name.
    procedure, pass(self), private :: group_number !< Text of a group by number.
    procedure, pass(self), private :: group_name   !< Text of a group by name.
endtype regex_match

interface re_search
  !< Overloading of re_search for character and string subjects, character and compiled patterns.
  module procedure re_search_cc, re_search_cr, re_search_sc, re_search_sr
endinterface re_search
interface re_fullmatch
  !< Overloading of re_fullmatch for character and string subjects, character and compiled patterns.
  module procedure re_fullmatch_cc, re_fullmatch_cr, re_fullmatch_sc, re_fullmatch_sr
endinterface re_fullmatch
interface re_findall
  !< Overloading of re_findall for character and string subjects, character and compiled patterns.
  module procedure re_findall_cc, re_findall_cr, re_findall_sc, re_findall_sr
endinterface re_findall
interface re_split
  !< Overloading of re_split for character and string subjects, character and compiled patterns.
  module procedure re_split_cc, re_split_cr, re_split_sc, re_split_sr
endinterface re_split
interface re_sub
  !< Overloading of re_sub for character and string subjects, character and compiled patterns.
  module procedure re_sub_cc, re_sub_cr, re_sub_sc, re_sub_sr
endinterface re_sub

type :: parser
  !< State of the parser and of the compiler of a pattern.
  character(kind=CK, len=:), allocatable :: pattern       !< The pattern.
  integer                                :: ip = 1        !< Position in the pattern.
  logical                                :: ecma = .false.      !< ECMAScript dialect.
  logical                                :: nocase = .false.    !< Flag i.
  logical                                :: multiline = .false. !< Flag m.
  logical                                :: dotall = .false.    !< Flag s.
  integer                                :: nnodes = 0    !< Number of nodes.
  integer,      allocatable              :: kind(:)       !< Kind of each node.
  integer,      allocatable              :: val1(:)       !< First value of each node.
  integer,      allocatable              :: val2(:)       !< Second value of each node.
  integer,      allocatable              :: val3(:)       !< Third value of each node.
  integer,      allocatable              :: child(:)      !< First child of each node.
  integer,      allocatable              :: sibling(:)    !< Next sibling of each node.
  integer                                :: nranges = 0   !< Number of ranges.
  integer(I4P), allocatable              :: ranges(:,:)   !< Ranges of the classes.
  integer                                :: nclasses = 0  !< Number of classes.
  integer,      allocatable              :: class_first(:)   !< First range of each class.
  integer,      allocatable              :: class_last(:)    !< Last range of each class.
  logical,      allocatable              :: class_negated(:) !< True if the class is negated.
  integer(I4P), allocatable              :: class_mask(:)    !< General categories in each class: a bit for each.
  integer                                :: ngroups = 0   !< Number of capturing groups.
  type(string), allocatable              :: names(:)      !< Names of the groups.
  integer                                :: nregs = 0     !< Number of loop registers.
  integer                                :: nlooks = 0    !< Number of lookaheads.
  integer                                :: look(6, MAX_LOOKS) = 0 !< Lookaheads, see regex%look.
  logical                                :: reversed = .false. !< Compile for a run from right to left, without groups.
  integer                                :: npc = 0       !< Size of the program.
  integer,      allocatable              :: op(:)         !< Instructions.
  integer,      allocatable              :: arg1(:)       !< First arguments.
  integer,      allocatable              :: arg2(:)       !< Second arguments.
  integer,      allocatable              :: arg3(:)       !< Third arguments.
  integer                                :: error = 0     !< Position of the first error, 0 if none.
  integer                                :: category = RE_OK !< Category of the first error.
  character(len=:), allocatable          :: message       !< Message of the first error.
endtype parser

contains
  ! public methods of regex
  subroutine compile(self, pattern, flags, iostat, iomsg, category, dialect)
  !< Compile a pattern.
  !<
  !< `flags` holds the letters of the flags: `i` (case ignored, ASCII only in the Python dialect), `m` (multiline: `^` and
  !< `$` at the line ends), `s`
  !< (the dot matches LF too); they can also start the pattern, as `(?im)`. On a malformed pattern `iostat` is the byte
  !< position of the error and `iomsg` says what it is, and the regex is left not compiled; without `iostat` the program
  !< stops with that message. `category` tells the malformed patterns (`RE_SYNTAX`) from those above a limit (`RE_LIMIT`)
  !< without reading the message; it is `RE_OK` if there is no error.
  !<
  !< `dialect` chooses the syntax and the meaning of the pattern: `RE_PYTHON` (default) or `RE_ECMASCRIPT`.
  !<
  !<```fortran
  !< type(regex) :: re
  !< integer     :: iostat
  !< character(len=99) :: iomsg
  !< logical     :: test_passed(6)
  !< call re%compile('(\d+)-(\d+)', iostat=iostat)
  !< test_passed(1) = iostat==0.and.re%group_count()==2
  !< call re%compile('a(b', iostat=iostat, iomsg=iomsg)
  !< test_passed(2) = iostat==4.and.trim(iomsg)=='missing ), unterminated group opened at byte 2'
  !< call re%compile('x{2,1}', iostat=iostat)
  !< test_passed(3) = iostat==2
  !< call re%compile('a{1001}', iostat=iostat, iomsg=iomsg)
  !< test_passed(4) = iostat==2.and.trim(iomsg)=='repeat count above 1000'
  !< call re%compile(repeat('(', 300)//repeat(')', 300), iostat=iostat, iomsg=iomsg)
  !< test_passed(5) = iostat==201.and.trim(iomsg)=='groups nested too deep'
  !< call re%compile('(a{1000}){1000}', iostat=iostat, iomsg=iomsg)
  !< test_passed(6) = iostat==1.and.index(iomsg, 'pattern too large')==1.and..not.re%is_compiled()
  !< print '(L1)', all(test_passed)
  !<```
  !=> T <<<
  !<
  !<```fortran
  !< type(regex) :: re
  !< integer     :: iostat
  !< integer     :: category
  !< logical     :: test_passed(9)
  !< call re%compile('a+', iostat=iostat, category=category)
  !< test_passed(1) = category==RE_OK
  !< call re%compile(repeat('(', 300)//repeat(')', 300), iostat=iostat, category=category)
  !< test_passed(2) = category==RE_LIMIT
  !< call re%compile('a{1001}', iostat=iostat, category=category)
  !< test_passed(3) = category==RE_LIMIT
  !< call re%compile('(a{1000}){1000}', iostat=iostat, category=category)
  !< test_passed(4) = category==RE_LIMIT
  !< call re%compile(repeat('()', 1001), iostat=iostat, category=category)
  !< test_passed(5) = category==RE_LIMIT
  !< call re%compile('(', iostat=iostat, category=category)
  !< test_passed(6) = category==RE_SYNTAX
  !< call re%compile('[', iostat=iostat, category=category)
  !< test_passed(7) = category==RE_SYNTAX
  !< call re%compile(char(92)//'q', iostat=iostat, category=category)
  !< test_passed(8) = category==RE_SYNTAX
  !< call re%compile('x{2,1}', iostat=iostat, category=category)
  !< test_passed(9) = category==RE_SYNTAX
  !< print '(L1)', all(test_passed)
  !<```
  !=> T <<<
  !<
  !<```fortran
  !< type(regex) :: re
  !< logical     :: test_passed(6)
  !< call re%compile('^abc$')
  !< test_passed(1) = re%test('abc'//new_line('a'))
  !< call re%compile('^abc$', dialect=RE_ECMASCRIPT)
  !< test_passed(2) = .not.re%test('abc'//new_line('a')).and.re%test('abc')
  !< call re%compile('^abc$', flags='m', dialect=RE_ECMASCRIPT)
  !< test_passed(3) = re%test('abc'//char(13)//new_line('a')) ! CR is a line terminator
  !< call re%compile('^.$', dialect=RE_ECMASCRIPT)
  !< test_passed(4) = .not.re%test(char(13)).and.re%test('x')
  !< call re%compile('^'//char(92)//'s$', dialect=RE_ECMASCRIPT)
  !< test_passed(5) = re%test(char(194)//char(160)) ! U+00A0, no-break space
  !< call re%compile('^'//char(92)//'s$')
  !< test_passed(6) = .not.re%test(char(194)//char(160))
  !< print '(L1)', all(test_passed)
  !<```
  !=> T <<<
  !<
  !<```fortran
  !< type(regex)       :: re
  !< type(regex_match) :: m
  !< integer           :: category
  !< integer           :: iostat
  !< logical           :: test_passed(12)
  !< call re%compile('(?:(a)|b)*')
  !< m = re%search('ab')
  !< test_passed(1) = all(m%span(1)==[1, 1])
  !< call re%compile('(?:(a)|b)*', dialect=RE_ECMASCRIPT)
  !< m = re%search('ab')
  !< test_passed(2) = all(m%span(0)==[1, 2]).and.all(m%span(1)==[0, -1]) ! cleared by the second iteration
  !< call re%compile('(?<word>'//char(92)//'u{61}+)', dialect=RE_ECMASCRIPT)
  !< m = re%search('baa')
  !< test_passed(3) = m%group('word')=='aa'
  !< call re%compile('a{', dialect=RE_ECMASCRIPT, iostat=iostat, category=category)
  !< test_passed(4) = iostat==2.and.category==RE_SYNTAX
  !< call re%compile('(?i)A', dialect=RE_ECMASCRIPT)
  !< test_passed(5) = re%test('a')
  !< call re%compile('[]', dialect=RE_ECMASCRIPT)
  !< test_passed(6) = .not.re%test('a')
  !< call re%compile('^'//char(92)//'p{Lu}'//char(92)//'P{Lu}$', dialect=RE_ECMASCRIPT)
  !< test_passed(7) = re%test(char(195)//char(137)//'1').and..not.re%test(char(195)//char(169)//'1') ! U+00C9, U+00E9
  !< call re%compile(char(92)//'p{letter}', dialect=RE_ECMASCRIPT, iostat=iostat, category=category)
  !< test_passed(8) = iostat==1.and.category==RE_SYNTAX
  !< call re%compile('^'//char(207)//char(131)//'$', flags='i', dialect=RE_ECMASCRIPT)
  !< test_passed(9) = re%test(char(206)//char(163)).and.re%test(char(207)//char(130)) ! U+03A3 and U+03C2 for U+03C3
  !< call re%compile('^'//char(207)//char(131)//'$', flags='i')
  !< test_passed(10) = .not.re%test(char(206)//char(163)) ! ASCII only in the Python dialect
  !< call re%compile('^'//char(92)//'p{sc=Greek}'//char(92)//'P{Alphabetic}$', dialect=RE_ECMASCRIPT)
  !< test_passed(11) = re%test(char(207)//char(131)//'1').and..not.re%test('a1')
  !< call re%compile('^(?=.*[0-9])(?!.* ).{4,}$', dialect=RE_ECMASCRIPT) ! a digit, no space, 4 characters or more
  !< test_passed(12) = re%test('abc1').and..not.re%test('abcd').and..not.re%test('ab 1')
  !< print '(L1)', all(test_passed)
  !<```
  !=> T <<<
  class(regex),     intent(in out)           :: self    !< The regex.
  character(len=*), intent(in)               :: pattern !< The pattern.
  character(len=*), intent(in),     optional :: flags   !< Flags: letters i, m, s.
  integer,          intent(out),    optional :: iostat  !< Byte position of the error, 0 if none.
  character(len=*), intent(inout),  optional :: iomsg   !< Message of the error.
  integer,          intent(out),    optional :: category !< Category of the error: RE_OK, RE_SYNTAX or RE_LIMIT.
  integer,          intent(in),     optional :: dialect !< Dialect: RE_PYTHON (default) or RE_ECMASCRIPT.
  type(parser)                               :: p       !< Parser.
  integer                                    :: root    !< Root of the tree.
  integer                                    :: i       !< Counter.

  self%compiled = .false.
  p%pattern = pattern
  p%message = ''
  if (present(dialect)) then
    p%ecma = dialect == RE_ECMASCRIPT
    if (dialect /= RE_PYTHON .and. dialect /= RE_ECMASCRIPT) call fail(p, 1, 'unknown dialect')
  endif
  allocate(p%kind(8), p%val1(8), p%val2(8), p%val3(8), p%child(8), p%sibling(8))
  allocate(p%ranges(2, 16), p%class_first(4), p%class_last(4), p%class_negated(4), p%class_mask(4), p%names(4))
  allocate(p%op(16), p%arg1(16), p%arg2(16), p%arg3(16))
  if (present(flags)) then
    do i = 1, len(flags)
      call set_flag(p, flags(i:i), 0)
    enddo
  endif
  if (p%error == 0) call parse_global_flags(p)
  if (p%error == 0) call parse_alternation(p, 0, root)
  if (p%error == 0 .and. p%ip <= len(p%pattern)) call fail(p, p%ip, 'unbalanced )') ! the only way the parser stops early
  if (p%error == 0) then
    call emit(p, OP_SAVE, 0)
    call compile_node(p, root)
    call emit(p, OP_SAVE, 1)
    call emit(p, OP_MATCH)
    do i = 1, p%nlooks
      call compile_look(p, i)
    enddo
  endif
  if (present(category)) category = p%category
  if (present(iostat)) then
    iostat = p%error
    if (present(iomsg) .and. p%error /= 0) iomsg = p%message
  elseif (p%error /= 0) then
    write(error_unit, '(a)') 'stringifor_regex: '//p%message
    error stop 'stringifor_regex: malformed pattern'
  endif
  if (p%error /= 0) return
  self%ngroups = p%ngroups
  self%nregs = p%nregs
  self%nlooks = p%nlooks
  self%nstack = 3 * p%npc + 3
  if (any(p%op(1:p%npc) == OP_ENTER)) self%nstack = 2 * self%nstack ! an instruction can be visited twice
  do i = 1, p%npc ! a reset saves all its slots, at each visit
    if (p%op(i) == OP_RESET) self%nstack = self%nstack + 2 * (p%arg2(i) - p%arg1(i) + 1)
  enddo
  self%op = p%op(1:p%npc)
  self%arg1 = p%arg1(1:p%npc)
  self%arg2 = p%arg2(1:p%npc)
  self%arg3 = p%arg3(1:p%npc)
  self%ranges = p%ranges(:, 1:p%nranges)
  self%class_first = p%class_first(1:p%nclasses)
  self%class_last = p%class_last(1:p%nclasses)
  self%class_negated = p%class_negated(1:p%nclasses)
  self%class_mask = p%class_mask(1:p%nclasses)
  if (allocated(self%look)) deallocate(self%look)
  if (p%nlooks > 0) self%look = p%look(:, 1:p%nlooks)
  if (allocated(self%names)) deallocate(self%names)
  allocate(self%names(p%ngroups))
  do i = 1, p%ngroups
    if (allocated(p%names(i)%raw)) self%names(i)%raw = p%names(i)%raw
  enddo
  call find_start(self)
  self%needed_byte = needed(p, root)
  if (self%needed_byte == self%only_byte) self%needed_byte = -1 ! the search looks for it anyway
  self%compiled = .true.
  endsubroutine compile

  elemental function is_compiled(self)
  !< Return true if the regex is compiled.
  class(regex), intent(in) :: self        !< The regex.
  logical                  :: is_compiled !< True if compiled.

  is_compiled = self%compiled
  endfunction is_compiled

  elemental function group_count(self) result(n)
  !< Return the number of capturing groups.
  class(regex), intent(in) :: self !< The regex.
  integer                  :: n    !< Number of capturing groups.

  n = self%ngroups
  endfunction group_count

  elemental function group_index(self, name) result(n)
  !< Return the number of the group named `name`, 0 if there is none.
  class(regex),     intent(in) :: self !< The regex.
  character(len=*), intent(in) :: name !< Name of a group.
  integer                      :: n    !< Number of the group.
  integer                      :: g    !< Counter.

  n = 0
  if (.not.allocated(self%names)) return
  do g = 1, size(self%names)
    if (allocated(self%names(g)%raw)) then
      if (self%names(g)%raw == name .and. len(self%names(g)%raw) == len(name)) then
        n = g
        return
      endif
    endif
  enddo
  endfunction group_index

  pure function test_character(self, subject, start) result(matched)
  !< Return true if the pattern matches somewhere in the subject, from the byte `start` (default 1).
  !<
  !< @note The same answer as `found` of [[regex:search_character]], faster: the search stops at the first match, wherever
  !< it ends, and does not track the groups.
  !<
  !<```fortran
  !< type(regex) :: re
  !< logical     :: test_passed(4)
  !< call re%compile('(\w+)@(\w+)')
  !< test_passed(1) = re%test('write to ann@example')
  !< test_passed(2) = .not.re%test('write to ann')
  !< test_passed(3) = .not.re%test('ann@example', start=5)
  !< call re%compile('(a|)*b')
  !< test_passed(4) = re%test('aab').and..not.re%test('aac')
  !< print '(L1)', all(test_passed)
  !<```
  !=> T <<<
  class(regex),     intent(in)           :: self    !< The regex.
  character(len=*), intent(in)           :: subject !< The subject.
  integer,          intent(in), optional :: start   !< First byte of the search, default 1.
  logical                                :: matched !< True if there is a match.
  integer                                :: none(0) !< No slot of the groups.
  integer(I1P)                           :: no_looks(1, 1) !< No lookahead.
  integer(I1P), allocatable              :: looks(:,:)     !< Where each lookahead holds.

  if (self%nlooks == 0) then
    no_looks = 0
    call run_vm(self, subject, start, anchored=.false., full=.false., advance=.false., captures=.false., matched=matched, &
                best=none, entry=1, nlook=1, looks=no_looks)
  else
    allocate(looks(len(subject) + 1, self%nlooks))
    call find_looks(self, subject, start, len(subject) + 1, looks)
    call run_vm(self, subject, start, anchored=.false., full=.false., advance=.false., captures=.false., matched=matched, &
                best=none, entry=1, nlook=len(subject) + 1, looks=looks)
  endif
  endfunction test_character

  pure function test_string(self, subject, start) result(matched)
  !< Return true if the pattern matches somewhere in the subject, from the byte `start`; see [[regex:test_character]].
  !<
  !< @note The doctest is not necessary, this being tested by [[regex:test_character]].
  class(regex),  intent(in)           :: self    !< The regex.
  type(string),  intent(in)           :: subject !< The subject.
  integer,       intent(in), optional :: start   !< First byte of the search, default 1.
  logical                             :: matched !< True if there is a match.

  if (allocated(subject%raw)) then
    matched = self%test_character(subject%raw, start)
  else
    matched = self%test_character('', start)
  endif
  endfunction test_string

  pure function search_character(self, subject, start) result(found)
  !< Search the leftmost match in the subject, from the byte `start` (default 1).
  !<
  !< @note As Python `pattern.search(subject, start)`: `^` and `\A` still mean the start of the subject, and `\b` looks at
  !< the byte before `start`.
  !<
  !<```fortran
  !< type(regex)       :: re
  !< type(regex_match) :: m
  !< logical           :: test_passed(4)
  !< call re%compile('(?P<key>\w+)\s*=\s*(?P<value>\w*)')
  !< m = re%search('# x = 1, y=two')
  !< test_passed(1) = m%found.and.all(m%span(0) == [3, 7])
  !< test_passed(2) = m%group('key')=='x'.and.m%group(2)=='1'
  !< m = re%search('# x = 1, y=two', start=8)
  !< test_passed(3) = m%group(0)=='y=two'
  !< m = re%search('nothing here')
  !< test_passed(4) = .not.m%found
  !< print '(L1)', all(test_passed)
  !<```
  !=> T <<<
  class(regex),     intent(in)           :: self    !< The regex.
  character(len=*), intent(in)           :: subject !< The subject.
  integer,          intent(in), optional :: start   !< First byte of the search, default 1.
  type(regex_match)                      :: found   !< The match.

  found = run(self, subject, start, anchored=.false., full=.false., advance=.false.)
  endfunction search_character

  pure function search_string(self, subject, start) result(found)
  !< Search the leftmost match in the subject, from the byte `start` (default 1); see [[regex:search_character]].
  !<
  !< @note The doctest is not necessary, this being tested by [[regex:search_character]].
  class(regex),  intent(in)           :: self    !< The regex.
  type(string),  intent(in)           :: subject !< The subject.
  integer,       intent(in), optional :: start   !< First byte of the search, default 1.
  type(regex_match)                   :: found   !< The match.

  if (allocated(subject%raw)) then
    found = run(self, subject%raw, start, anchored=.false., full=.false., advance=.false.)
  else
    found = run(self, '', start, anchored=.false., full=.false., advance=.false.)
  endif
  endfunction search_string

  pure function match_character(self, subject, start) result(found)
  !< Match at the byte `start` (default 1) of the subject only.
  !<
  !<```fortran
  !< type(regex)       :: re
  !< type(regex_match) :: m
  !< logical           :: test_passed(2)
  !< call re%compile('\d+')
  !< m = re%match('42 and 7')
  !< test_passed(1) = m%group(0)=='42'
  !< m = re%match('x42')
  !< test_passed(2) = .not.m%found
  !< print '(L1)', all(test_passed)
  !<```
  !=> T <<<
  class(regex),     intent(in)           :: self    !< The regex.
  character(len=*), intent(in)           :: subject !< The subject.
  integer,          intent(in), optional :: start   !< Byte where the match must start, default 1.
  type(regex_match)                      :: found   !< The match.

  found = run(self, subject, start, anchored=.true., full=.false., advance=.false.)
  endfunction match_character

  pure function match_string(self, subject, start) result(found)
  !< Match at the byte `start` (default 1) of the subject only; see [[regex:match_character]].
  !<
  !< @note The doctest is not necessary, this being tested by [[regex:match_character]].
  class(regex),  intent(in)           :: self    !< The regex.
  type(string),  intent(in)           :: subject !< The subject.
  integer,       intent(in), optional :: start   !< Byte where the match must start, default 1.
  type(regex_match)                   :: found   !< The match.

  if (allocated(subject%raw)) then
    found = run(self, subject%raw, start, anchored=.true., full=.false., advance=.false.)
  else
    found = run(self, '', start, anchored=.true., full=.false., advance=.false.)
  endif
  endfunction match_string

  pure function fullmatch_character(self, subject, start) result(found)
  !< Match the whole subject, from the byte `start` (default 1) to its end.
  !<
  !<```fortran
  !< type(regex)       :: re
  !< type(regex_match) :: m
  !< logical           :: test_passed(3)
  !< call re%compile('a|ab')
  !< m = re%fullmatch('ab')
  !< test_passed(1) = m%group(0)=='ab'
  !< m = re%search('ab')
  !< test_passed(2) = m%group(0)=='a'
  !< call re%compile('caf'//char(92)//'u00e9|tea', flags='i')
  !< m = re%fullmatch('CAF'//char(195)//char(169))
  !< test_passed(3) = m%found
  !< print '(L1)', all(test_passed)
  !<```
  !=> T <<<
  class(regex),     intent(in)           :: self    !< The regex.
  character(len=*), intent(in)           :: subject !< The subject.
  integer,          intent(in), optional :: start   !< Byte where the match must start, default 1.
  type(regex_match)                      :: found   !< The match.

  found = run(self, subject, start, anchored=.true., full=.true., advance=.false.)
  endfunction fullmatch_character

  pure function fullmatch_string(self, subject, start) result(found)
  !< Match the whole subject, from the byte `start` (default 1); see [[regex:fullmatch_character]].
  !<
  !< @note The doctest is not necessary, this being tested by [[regex:fullmatch_character]].
  class(regex),  intent(in)           :: self    !< The regex.
  type(string),  intent(in)           :: subject !< The subject.
  integer,       intent(in), optional :: start   !< Byte where the match must start, default 1.
  type(regex_match)                   :: found   !< The match.

  if (allocated(subject%raw)) then
    found = run(self, subject%raw, start, anchored=.true., full=.true., advance=.false.)
  else
    found = run(self, '', start, anchored=.true., full=.true., advance=.false.)
  endif
  endfunction fullmatch_string

  pure function finditer_character(self, subject, start) result(matches)
  !< Return all the matches, left to right and not overlapping, from the byte `start` (default 1).
  !<
  !< @note As Python `finditer`: after an empty match the next one may not be empty at the same position, and an empty
  !< match is allowed right after a non-empty one.
  !<
  !<```fortran
  !< type(regex)                    :: re
  !< type(regex_match), allocatable :: m(:)
  !< logical                        :: test_passed(4)
  !< call re%compile('\d+')
  !< m = re%finditer('a1 b22 c333')
  !< test_passed(1) = size(m)==3.and.m(3)%group(0)=='333'.and.all(m(2)%span(0)==[5, 6])
  !< call re%compile('x*')
  !< m = re%finditer('axb')
  !< test_passed(2) = size(m)==4 ! '' at 1, 'x' at 2, '' at 3 (after a non-empty match), '' at the end
  !< test_passed(3) = all(m(3)%span(0)==[3, 2]).and.all(m(4)%span(0)==[4, 3])
  !< call re%compile('[a-z]')
  !< m = re%finditer('abcdefghijklmnopqrstuvwxyz')
  !< test_passed(4) = m(1)%group(0)=='a'.and.m(8)%group(0)=='h'.and.m(26)%group(0)=='z'
  !< print '(L1)', all(test_passed)
  !<```
  !=> T <<<
  class(regex),     intent(in)           :: self       !< The regex.
  character(len=*), intent(in)           :: subject    !< The subject.
  integer,          intent(in), optional :: start      !< First byte of the search, default 1.
  type(regex_match), allocatable         :: matches(:) !< The matches.
  type(regex_match), allocatable         :: found(:)   !< The matches, with unused elements at the end.
  integer                                :: n          !< Number of matches.
  integer                                :: k          !< Counter.

  call all_matches(self, subject, start, 0, found, n)
  allocate(matches(n)) ! not matches = matches(1:n): with nvfortran 26.9 the texts of the groups are lost
  do k = 1, n
    matches(k) = found(k)
  enddo
  endfunction finditer_character

  pure function finditer_string(self, subject, start) result(matches)
  !< Return all the matches, left to right; see [[regex:finditer_character]].
  !<
  !< @note The doctest is not necessary, this being tested by [[regex:finditer_character]].
  class(regex),  intent(in)           :: self       !< The regex.
  type(string),  intent(in)           :: subject    !< The subject.
  integer,       intent(in), optional :: start      !< First byte of the search, default 1.
  type(regex_match), allocatable      :: matches(:) !< The matches.

  if (allocated(subject%raw)) then
    matches = self%finditer_character(subject%raw, start)
  else
    matches = self%finditer_character('', start)
  endif
  endfunction finditer_string

  pure function findall_character(self, subject, group) result(texts)
  !< Return the text of a group of every match, left to right (see [[regex:finditer_character]]).
  !<
  !< @note The group is by default 1 if the regex has exactly one capturing group, else 0 (the whole match), as Python
  !< `findall` for 0 or 1 group; with more groups Python returns tuples, here one group is chosen with `group`. A group
  !< that did not match gives an empty string.
  !<
  !<```fortran
  !< type(regex)               :: re
  !< type(string), allocatable :: t(:)
  !< logical                   :: test_passed(3)
  !< call re%compile('-?\d+(?:\.\d+)?')
  !< t = re%findall('x=1.5, y=-2, z=30')
  !< test_passed(1) = size(t)==3.and.t(2)=='-2'
  !< call re%compile('(\w+)=')
  !< t = re%findall('x=1.5, y=-2')
  !< test_passed(2) = size(t)==2.and.t(1)=='x'.and.t(2)=='y'
  !< t = re%findall('x=1.5, y=-2', group=0)
  !< test_passed(3) = t(2)=='y='
  !< print '(L1)', all(test_passed)
  !<```
  !=> T <<<
  class(regex),     intent(in)           :: self     !< The regex.
  character(len=*), intent(in)           :: subject  !< The subject.
  integer,          intent(in), optional :: group    !< Group, default 1 if there is one group, else 0.
  type(string), allocatable              :: texts(:) !< Texts of the group.
  type(regex_match), allocatable         :: matches(:) !< The matches.
  integer                                :: n        !< Number of matches.
  integer                                :: g        !< Group.
  integer                                :: k        !< Counter.

  g = merge(1, 0, self%ngroups == 1)
  if (present(group)) g = group
  call all_matches(self, subject, 1, 0, matches, n)
  allocate(texts(n))
  do k = 1, n
    texts(k) = matches(k)%group(g)
    if (.not.allocated(texts(k)%raw)) texts(k)%raw = ''
  enddo
  endfunction findall_character

  pure function findall_string(self, subject, group) result(texts)
  !< Return the text of a group of every match; see [[regex:findall_character]].
  !<
  !< @note The doctest is not necessary, this being tested by [[regex:findall_character]].
  class(regex),  intent(in)           :: self     !< The regex.
  type(string),  intent(in)           :: subject  !< The subject.
  integer,       intent(in), optional :: group    !< Group, default 1 if there is one group, else 0.
  type(string), allocatable           :: texts(:) !< Texts of the group.

  if (allocated(subject%raw)) then
    texts = self%findall_character(subject%raw, group)
  else
    texts = self%findall_character('', group)
  endif
  endfunction findall_string

  pure function split_character(self, subject, maxsplit) result(pieces)
  !< Return the subject split at the matches, at most `maxsplit` times (default, or 0: no limit).
  !<
  !< @note As Python `re.split`: the texts of the groups of each match are inserted between the pieces (a group that did
  !< not match is a not allocated string), and an empty match splits too.
  !<
  !<```fortran
  !< type(regex)               :: re
  !< type(string), allocatable :: p(:)
  !< logical                   :: test_passed(3)
  !< call re%compile('\s*[,;]\s*')
  !< p = re%split('a , b;c ;  d')
  !< test_passed(1) = size(p)==4.and.p(4)=='d'
  !< p = re%split('a , b;c ;  d', maxsplit=1)
  !< test_passed(2) = size(p)==2.and.p(2)=='b;c ;  d'
  !< call re%compile('([,;])')
  !< p = re%split('a,b;c')
  !< test_passed(3) = size(p)==5.and.p(2)==','.and.p(4)==';'
  !< print '(L1)', all(test_passed)
  !<```
  !=> T <<<
  class(regex),     intent(in)           :: self      !< The regex.
  character(len=*), intent(in)           :: subject   !< The subject.
  integer,          intent(in), optional :: maxsplit  !< Most splits, default 0: no limit.
  type(string), allocatable              :: pieces(:) !< The pieces.
  type(regex_match), allocatable         :: matches(:) !< The matches.
  integer                                :: n         !< Number of matches.
  integer                                :: k         !< Counter.
  integer                                :: g         !< Group counter.
  integer                                :: o         !< Pieces so far.
  integer                                :: last      !< First byte of the next piece.
  integer                                :: limit     !< Most splits, 0 if none.

  limit = 0 ; if (present(maxsplit)) limit = max(0, maxsplit)
  call all_matches(self, subject, 1, limit, matches, n)
  allocate(pieces(n * (self%ngroups + 1) + 1))
  o = 0
  last = 1
  do k = 1, n
    o = o + 1
    pieces(o)%raw = subject(last:matches(k)%spans(1, 0) - 1)
    do g = 1, self%ngroups
      o = o + 1
      if (allocated(matches(k)%texts(g)%raw)) pieces(o)%raw = matches(k)%texts(g)%raw
    enddo
    last = matches(k)%spans(2, 0) + 1
  enddo
  o = o + 1
  pieces(o)%raw = subject(last:)
  endfunction split_character

  pure function split_string(self, subject, maxsplit) result(pieces)
  !< Return the subject split at the matches; see [[regex:split_character]].
  !<
  !< @note The doctest is not necessary, this being tested by [[regex:split_character]].
  class(regex),  intent(in)           :: self      !< The regex.
  type(string),  intent(in)           :: subject   !< The subject.
  integer,       intent(in), optional :: maxsplit  !< Most splits, default 0: no limit.
  type(string), allocatable           :: pieces(:) !< The pieces.

  if (allocated(subject%raw)) then
    pieces = self%split_character(subject%raw, maxsplit)
  else
    pieces = self%split_character('', maxsplit)
  endif
  endfunction split_string

  function sub_character(self, repl, subject, count, nsub, iostat, iomsg) result(replaced)
  !< Return the subject with the matches replaced by the template `repl`, at most `count` of them (default, or 0: all).
  !<
  !< @note In the template `\1`..`\99` and `\g<n>` are the text of a group, `\g<name>` of a named group, `\g<0>` the
  !< whole match; a group that did not match gives an empty text. `\\ \n \t \r \f \v \a \b` are escapes, a backslash
  !< before any other character that is not an ASCII letter or a digit stays. `nsub` returns the number of replacements
  !< (Python `subn`). A malformed template (an unknown escape, a group that does not exist) sets `iostat` to the byte
  !< position of the error in `repl` and returns the subject unchanged; without `iostat` the program stops.
  !<
  !<```fortran
  !< type(regex)  :: re
  !< type(string) :: s
  !< integer      :: n
  !< logical      :: test_passed(3)
  !< call re%compile('(?P<y>\d{4})-(?P<m>\d\d)-(?P<d>\d\d)')
  !< s = re%sub('\g<d>/\g<m>/\g<y>', 'from 2026-10-30 to 2026-11-02', nsub=n)
  !< test_passed(1) = s=='from 30/10/2026 to 02/11/2026'.and.n==2
  !< call re%compile('\s+')
  !< s = re%sub(' ', '  too   many spaces ', count=2)
  !< test_passed(2) = s==' too many spaces '
  !< s = re%sub('\q', 'a b', iostat=n)
  !< test_passed(3) = n==1.and.s=='a b'
  !< print '(L1)', all(test_passed)
  !<```
  !=> T <<<
  class(regex),     intent(in)              :: self     !< The regex.
  character(len=*), intent(in)              :: repl     !< Template of the replacement.
  character(len=*), intent(in)              :: subject  !< The subject.
  integer,          intent(in),    optional :: count    !< Most replacements, default 0: all.
  integer,          intent(out),   optional :: nsub     !< Number of replacements.
  integer,          intent(out),   optional :: iostat   !< Byte position of an error in repl, 0 if none.
  character(len=*), intent(inout), optional :: iomsg    !< Message of the error.
  type(string)                              :: replaced !< The subject with the replacements.
  type(regex_match), allocatable            :: matches(:) !< The matches.
  integer,           allocatable            :: piece_group(:) !< Group of each piece of the template, -1 for a text.
  type(string),      allocatable            :: piece_text(:)  !< Text of each piece of the template.
  character(len=:),  allocatable            :: buffer   !< Result being built.
  character(len=:),  allocatable            :: message  !< Message of an error.
  integer                                   :: error    !< Position of an error.
  integer                                   :: n        !< Number of matches.
  integer                                   :: length   !< Length of the result so far.
  integer                                   :: last     !< First byte not yet copied.
  integer                                   :: k        !< Counter.
  integer                                   :: q        !< Piece counter.
  integer                                   :: limit    !< Most replacements, 0 if none.

  if (present(nsub)) nsub = 0
  call parse_template(self, repl, piece_group, piece_text, error, message)
  if (present(iostat)) then
    iostat = error
    if (present(iomsg) .and. error /= 0) iomsg = message
  elseif (error /= 0) then
    write(error_unit, '(a)') 'stringifor_regex: '//message
    error stop 'stringifor_regex: malformed template'
  endif
  replaced%raw = subject
  if (error /= 0) return
  limit = 0 ; if (present(count)) limit = max(0, count)
  call all_matches(self, subject, 1, limit, matches, n)
  if (present(nsub)) nsub = n
  if (n == 0) return
  allocate(character(len=max(16, len(subject))) :: buffer)
  length = 0
  last = 1
  do k = 1, n
    call append(subject(last:matches(k)%spans(1, 0) - 1))
    do q = 1, size(piece_group)
      if (piece_group(q) < 0) then
        call append(piece_text(q)%raw)
      elseif (allocated(matches(k)%texts(piece_group(q))%raw)) then
        call append(matches(k)%texts(piece_group(q))%raw)
      endif
    enddo
    last = matches(k)%spans(2, 0) + 1
  enddo
  call append(subject(last:))
  replaced%raw = buffer(1:length)
  contains
    subroutine append(piece)
    !< Append a piece to the result, doubling the buffer when it is full: the total time is linear.
    character(len=*), intent(in)  :: piece !< Piece.
    character(len=:), allocatable :: grown !< Buffer, grown.

    if (length + len(piece) > len(buffer)) then
      allocate(character(len=max(2 * len(buffer), length + len(piece))) :: grown)
      grown(1:length) = buffer(1:length)
      call move_alloc(from=grown, to=buffer)
    endif
    buffer(length+1:length+len(piece)) = piece
    length = length + len(piece)
    endsubroutine append
  endfunction sub_character

  function sub_string(self, repl, subject, count, nsub, iostat, iomsg) result(replaced)
  !< Return the subject with the matches replaced; see [[regex:sub_character]].
  !<
  !< @note The doctest is not necessary, this being tested by [[regex:sub_character]].
  class(regex),     intent(in)              :: self     !< The regex.
  character(len=*), intent(in)              :: repl     !< Template of the replacement.
  type(string),     intent(in)              :: subject  !< The subject.
  integer,          intent(in),    optional :: count    !< Most replacements, default 0: all.
  integer,          intent(out),   optional :: nsub     !< Number of replacements.
  integer,          intent(out),   optional :: iostat   !< Byte position of an error in repl, 0 if none.
  character(len=*), intent(inout), optional :: iomsg    !< Message of the error.
  type(string)                              :: replaced !< The subject with the replacements.

  if (allocated(subject%raw)) then
    replaced = self%sub_character(repl, subject%raw, count, nsub, iostat, iomsg)
  else
    replaced = self%sub_character(repl, '', count, nsub, iostat, iomsg)
  endif
  endfunction sub_string

  ! public methods of regex_match
  pure function span_number(self, group) result(span)
  !< Return the first and the last byte of a group (0: the whole match); [0, -1] if the group did not match.
  !<
  !< @note An empty group at byte p gives [p, p-1], so `subject(span(1):span(2))` is always its text.
  !<
  !<```fortran
  !< type(regex)       :: re
  !< type(regex_match) :: m
  !< logical           :: test_passed(3)
  !< call re%compile('(a)|(b)|(x*)')
  !< m = re%search('b')
  !< test_passed(1) = all(m%span(0) == [1, 1]).and.all(m%span(2) == [1, 1])
  !< test_passed(2) = all(m%span(1) == [0, -1])
  !< m = re%search('c')
  !< test_passed(3) = all(m%span(3) == [1, 0])
  !< print '(L1)', all(test_passed)
  !<```
  !=> T <<<
  class(regex_match), intent(in) :: self    !< The match.
  integer,            intent(in) :: group   !< Number of the group.
  integer                        :: span(2) !< First and last byte.

  span = [0, -1]
  if (.not.allocated(self%spans)) return
  if (group < 0 .or. group > ubound(self%spans, dim=2)) return
  span = self%spans(:, group)
  endfunction span_number

  pure function span_name(self, group) result(span)
  !< Return the first and the last byte of a named group; [0, -1] if it did not match or there is no such group.
  !<
  !< @note The doctest is not necessary, this being tested by [[regex:search_character]].
  class(regex_match), intent(in) :: self    !< The match.
  character(len=*),   intent(in) :: group   !< Name of the group.
  integer                        :: span(2) !< First and last byte.

  span = self%span_number(name_index(self, group))
  endfunction span_name

  pure function group_number(self, group) result(text)
  !< Return the text of a group (0: the whole match); a not allocated string if the group did not match.
  !<
  !<```fortran
  !< type(regex)       :: re
  !< type(regex_match) :: m
  !< type(string)      :: g
  !< logical           :: test_passed(2)
  !< call re%compile('(\d+)(?:\.(\d+))?')
  !< m = re%search('v12')
  !< test_passed(1) = m%group(1)=='12'
  !< g = m%group(2)
  !< test_passed(2) = .not.g%is_allocated()
  !< print '(L1)', all(test_passed)
  !<```
  !=> T <<<
  class(regex_match), intent(in) :: self  !< The match.
  integer,            intent(in) :: group !< Number of the group.
  type(string)                   :: text  !< Text of the group.

  if (.not.allocated(self%texts)) return
  if (group < 0 .or. group > ubound(self%texts, dim=1)) return
  if (allocated(self%texts(group)%raw)) text%raw = self%texts(group)%raw
  endfunction group_number

  pure function group_name(self, group) result(text)
  !< Return the text of a named group; a not allocated string if it did not match or there is no such group.
  !<
  !< @note The doctest is not necessary, this being tested by [[regex:search_character]].
  class(regex_match), intent(in) :: self  !< The match.
  character(len=*),   intent(in) :: group !< Name of the group.
  type(string)                   :: text  !< Text of the group.

  text = self%group_number(name_index(self, group))
  endfunction group_name

  pure function groups(self) result(texts)
  !< Return the texts of the groups 1..n; a group that did not match is a not allocated string.
  !<
  !<```fortran
  !< type(regex)               :: re
  !< type(regex_match)         :: m
  !< type(string), allocatable :: g(:)
  !< call re%compile('(\w+)@(\w+)\.(\w+)')
  !< m = re%search('mail: ann@example.org')
  !< g = m%groups()
  !< print '(L1)', size(g)==3.and.g(1)=='ann'.and.g(3)=='org'
  !<```
  !=> T <<<
  class(regex_match), intent(in) :: self     !< The match.
  type(string), allocatable      :: texts(:) !< Texts of the groups.

  if (allocated(self%texts)) then
    allocate(texts(ubound(self%texts, dim=1)))
    texts = self%texts(1:)
  else
    allocate(texts(0))
  endif
  endfunction groups

  ! private procedures
  pure subroutine find_start(self)
  !< Find what the program tells about the start of its matches, for [[run_vm]]: whether every path to an instruction that
  !< consumes a unit, or to the match, passes the assertion AS_BOT, and the bytes that can start a match.
  type(regex), intent(inout) :: self     !< The regex, its program set.
  logical                    :: seen(size(self%op)) !< Instructions visited.
  integer                    :: stack(2 * size(self%op) + 1) !< Instructions to visit.
  integer                    :: sp       !< Stack pointer.
  integer                    :: q        !< Instruction.
  integer                    :: after(size(self%op)) !< Instructions after an AS_BOT, to visit last.
  integer                    :: na       !< Number of them.
  logical                    :: first_pass !< No AS_BOT crossed so far.
  logical                    :: empty    !< A match can be empty.

  self%at_start = .true.
  self%first_byte = .false.
  empty = .false.
  first_pass = .true.
  seen = .false.
  na = 0
  stack(1) = 1
  sp = 1
  do
    if (sp == 0) then
      if (na == 0) exit
      first_pass = .false.
      sp = 1
      stack(1) = after(na)
      na = na - 1
    endif
    q = stack(sp)
    sp = sp - 1
    if (seen(q)) cycle
    seen(q) = .true.
    select case (self%op(q))
    case (OP_JMP)
      sp = sp + 1
      stack(sp) = self%arg1(q)
    case (OP_SPLIT)
      stack(sp+1) = self%arg1(q)
      stack(sp+2) = self%arg2(q)
      sp = sp + 2
    case (OP_CHECK)
      stack(sp+1) = self%arg2(q)
      stack(sp+2) = self%arg3(q)
      sp = sp + 2
    case (OP_ASSERT)
      if (self%arg1(q) == AS_BOT .and. first_pass) then
        na = na + 1
        after(na) = q + 1
        cycle
      endif
      sp = sp + 1
      stack(sp) = q + 1
    case (OP_SAVE, OP_MARK, OP_RESET, OP_ENTER, OP_LEAVE, OP_LOOK)
      sp = sp + 1
      stack(sp) = q + 1
    case (OP_MATCH)
      if (first_pass) self%at_start = .false.
      empty = .true.
    case default ! it consumes a unit
      if (first_pass) self%at_start = .false.
      call add_first_bytes(self, q)
    endselect
  enddo
  self%has_first = .not.empty .and. count(self%first_byte) < 254 ! with `.` there is nothing to skip
  self%only_byte = -1
  if (self%has_first .and. count(self%first_byte) == 1) self%only_byte = findloc(self%first_byte, .true., dim=1) - 1
  endsubroutine find_start

  pure subroutine add_first_bytes(self, pc)
  !< Add to first_byte the first bytes of the units that the instruction pc consumes.
  !<
  !< The bytes 80 to BF are also inside the characters, where a search must not stop. They are added only together with all
  !< those from 80 up: then a search that skips the other bytes meets the first byte of a character before the next ones.
  type(regex), intent(inout) :: self !< The regex.
  integer,     intent(in)    :: pc   !< Instruction.
  integer                    :: code !< Code of a unit.
  integer                    :: k    !< Class.
  integer                    :: r    !< Range.
  logical                    :: inside(0:127) !< ASCII characters in a class.
  logical                    :: above !< A character that is not ASCII can be consumed.

  code = self%arg1(pc)
  above = .false.
  select case (self%op(pc))
  case (OP_CHAR)
    if (code < 128) then
      self%first_byte(code) = .true.
    elseif (code < 2048) then
      self%first_byte(192 + code / 64) = .true.
    elseif (code >= 55296 .and. code <= 57343) then ! an ill-formed byte
      above = .true.
    elseif (code < 65536) then
      self%first_byte(224 + code / 4096) = .true.
    else
      self%first_byte(240 + code / 262144) = .true.
    endif
  case (OP_CHARI, OP_CHARU)
    if (code < 128) then
      self%first_byte(code) = .true.
      if (code >= 97 .and. code <= 122) self%first_byte(code - 32) = .true.
    endif
    above = self%op(pc) == OP_CHARU ! also for a letter: U+017F folds to s, U+212A to k
  case (OP_CLASS)
    k = code
    inside = .false.
    do r = self%class_first(k), self%class_last(k)
      if (self%ranges(2, r) > 127) above = .true.
      if (self%ranges(1, r) > 127) exit
      inside(self%ranges(1, r):min(127_I4P, self%ranges(2, r))) = .true.
    enddo
    if (self%class_mask(k) /= 0) then
      above = .true.
      do r = 1, size(GENERAL_CATEGORY_RUNS)
        if (GENERAL_CATEGORY_RUNS(r) / GC_RADIX > 127) exit
        if (btest(self%class_mask(k), mod(GENERAL_CATEGORY_RUNS(r), GC_RADIX))) &
          inside(GENERAL_CATEGORY_RUNS(r) / GC_RADIX:min(127_I4P, GENERAL_CATEGORY_RUNS(r+1) / GC_RADIX - 1)) = .true.
      enddo
    endif
    if (self%class_negated(k)) then
      inside = .not.inside
      above = .true.
    endif
    self%first_byte(0:127) = self%first_byte(0:127) .or. inside
  case default ! OP_ANY, OP_ANYNL, OP_ANYLT
    self%first_byte = .true.
  endselect
  if (above) self%first_byte(128:255) = .true.
  endsubroutine add_first_bytes

  pure function find_byte(subject, start, byte) result(pos)
  !< Return the position of the first byte `byte` of the subject from start on, len(subject) + 1 if there is none.
  !<
  !< In blocks, which compilers vectorize. Not with INDEX, which nvfortran 26.9 gets wrong when the byte is a NUL.
  character(len=*), intent(in) :: subject !< The subject.
  integer,          intent(in) :: start   !< First position.
  character(len=1), intent(in) :: byte    !< The byte.
  integer                      :: pos     !< Position.
  integer, parameter           :: BLOCK_SIZE = 64 !< Bytes of a block.
  integer                      :: hits    !< Bytes found in a block.
  integer                      :: k       !< Counter.

  pos = start
  do while (pos + BLOCK_SIZE - 1 <= len(subject))
    hits = 0
    do k = pos, pos + BLOCK_SIZE - 1
      hits = hits + merge(1, 0, subject(k:k) == byte)
    enddo
    if (hits > 0) exit
    pos = pos + BLOCK_SIZE
  enddo
  do while (pos <= len(subject))
    if (subject(pos:pos) == byte) return
    pos = pos + 1
  enddo
  endfunction find_byte

  pure function next_start(self, subject, start) result(pos)
  !< Return the first position from start on with a byte that can start a match, len(subject) + 1 if there is none.
  type(regex),      intent(in) :: self    !< The regex, with has_first.
  character(len=*), intent(in) :: subject !< The subject.
  integer,          intent(in) :: start   !< First position.
  integer                      :: pos     !< Position.

  if (self%only_byte >= 0) then
    pos = find_byte(subject, start, char(self%only_byte))
    return
  endif
  do pos = start, len(subject)
    if (self%first_byte(ichar(subject(pos:pos)))) return
  enddo
  pos = max(start, len(subject) + 1)
  endfunction next_start

  pure function name_index(self, name) result(n)
  !< Return the number of the group named `name` in a match, -1 if there is none.
  type(regex_match), intent(in) :: self !< The match.
  character(len=*),  intent(in) :: name !< Name of a group.
  integer                       :: n    !< Number of the group, -1 if none.
  integer                       :: g    !< Counter.

  n = -1
  if (.not.allocated(self%names)) return
  do g = 1, size(self%names)
    if (allocated(self%names(g)%raw)) then
      if (self%names(g)%raw == name .and. len(self%names(g)%raw) == len(name)) then
        n = g
        return
      endif
    endif
  enddo
  endfunction name_index

  pure function run(self, subject, start, anchored, full, advance, looks) result(found)
  !< Run the Pike VM on the subject from the byte `start` and return the match with its groups.
  !<
  !< `anchored`: the match must start at `start`; `full`: it must end at the end of the subject; `advance`: an empty match
  !< at `start` is not accepted (the search after an empty match, as Python's finditer, sub and split do); `looks`: the
  !< result of [[find_looks]], if there are lookaheads and it is known.
  type(regex),      intent(in)           :: self     !< The regex.
  character(len=*), intent(in)           :: subject  !< The subject.
  integer,          intent(in), optional :: start    !< First byte of the search, default 1.
  logical,          intent(in)           :: anchored !< The match must start at start.
  logical,          intent(in)           :: full     !< The match must end at the end of the subject.
  logical,          intent(in)           :: advance  !< No empty match at start.
  integer(I1P),     intent(in), optional :: looks(len(subject) + 1, self%nlooks) !< Where each lookahead holds.
  type(regex_match)                      :: found    !< The match.
  integer                                :: best(2 * (self%ngroups + 1) + self%nlooks + self%nregs) !< Slots of the match.
  integer(I1P)                           :: no_looks(1, 1) !< No lookahead.
  integer(I1P), allocatable              :: table(:,:)     !< Where each lookahead holds, found here.
  integer                                :: g        !< Group counter.

  if (self%nlooks == 0) then
    no_looks = 0
    call run_vm(self, subject, start, anchored, full, advance, captures=.true., matched=found%found, best=best, entry=1, &
                nlook=1, looks=no_looks)
  elseif (present(looks)) then
    call run_vm(self, subject, start, anchored, full, advance, captures=.true., matched=found%found, best=best, entry=1, &
                nlook=len(subject) + 1, looks=looks)
    if (found%found) call find_look_groups(self, subject, looks, best)
  else
    allocate(table(len(subject) + 1, self%nlooks))
    call find_looks(self, subject, start, len(subject) + 1, table)
    call run_vm(self, subject, start, anchored, full, advance, captures=.true., matched=found%found, best=best, entry=1, &
                nlook=len(subject) + 1, looks=table)
    if (found%found) call find_look_groups(self, subject, table, best)
  endif
  if (.not.found%found) return
  allocate(found%spans(2, 0:self%ngroups), found%texts(0:self%ngroups))
  do g = 0, self%ngroups
    if (best(2 * g + 1) > 0 .and. best(2 * g + 2) > 0) then
      found%spans(:, g) = [best(2 * g + 1), best(2 * g + 2) - 1]
      found%texts(g)%raw = subject(best(2 * g + 1):best(2 * g + 2) - 1)
    else
      found%spans(:, g) = [0, -1]
    endif
  enddo
  found%names = self%names
  endfunction run

  pure subroutine find_looks(self, subject, start, nlook, looks)
  !< Find the positions, from the byte `start` on, where each lookahead holds.
  !<
  !< `(?=B)` holds at a position if B matches from there to anywhere, that is if B reversed, read from right to left from
  !< anywhere, can end there. So one run over the subject from its end, a thread starting at each position, finds all the
  !< positions, in a time linear in the subject (Barriere and Pit-Claudel, Linear Matching of JavaScript Regular
  !< Expressions, PLDI 2024, https://doi.org/10.1145/3656431).
  !< The inner lookaheads, whose numbers are higher, are found first: the outer ones read them as assertions.
  type(regex),      intent(in)           :: self     !< The regex.
  character(len=*), intent(in)           :: subject  !< The subject.
  integer,          intent(in), optional :: start    !< First byte, default 1.
  integer,          intent(in)           :: nlook    !< Positions: len(subject) + 1.
  integer(I1P),     intent(inout)        :: looks(nlook, self%nlooks) !< 1 where the lookahead holds, else 0.
  integer,      allocatable              :: list_pc(:,:) !< Instructions of the threads of the two lists.
  integer                                :: caps(1)  !< A slot, not used.
  integer,      allocatable              :: list_cap(:) !< Slots of a list, not used.
  integer,      allocatable              :: mark(:)  !< Generation in which each instruction was added.
  integer,      allocatable              :: weak(:)  !< The same without progress, not used: there is no OP_ENTER.
  integer,      allocatable              :: stack(:,:) !< Stack of the thread addition.
  integer                                :: skipped  !< Capture slots: all left out.
  integer                                :: first    !< First position.
  integer                                :: m        !< Size of the program.
  integer                                :: l        !< Lookahead.
  integer                                :: cur      !< List of the current threads, 1 or 2.
  integer                                :: cn       !< Number of current threads.
  integer                                :: nn       !< Number of next threads.
  integer                                :: gen      !< Generation of the current list.
  integer                                :: i        !< Position.
  integer                                :: len_unit !< Length of the unit before i.
  integer(I4P)                           :: code     !< Code of the unit before i.
  integer                                :: t        !< Thread counter.
  integer                                :: pc       !< Instruction.

  looks = 0
  first = 1 ; if (present(start)) first = max(1, start)
  if (first > nlook) return
  m = size(self%op)
  skipped = 2 * (self%ngroups + 1) + self%nlooks
  allocate(list_pc(m, 2), list_cap(m), mark(m), weak(m), stack(2, self%nstack))
  mark = 0
  weak = 0
  caps = 0
  gen = 0
  cur = 1
  do l = self%nlooks, 1, -1
    gen = gen + 1
    cn = 0
    i = nlook
    do
      call add_thread(self, subject, 1, skipped, stack, mark, weak, caps, list_pc(:, cur), list_cap, cn, gen, &
                      self%look(LOOK_BACK, l), i, nlook, looks)
      if (i > first) call unit_before(subject, first, i, code, len_unit)
      nn = 0
      do t = 1, cn
        pc = list_pc(t, cur)
        if (self%op(pc) == OP_MATCH) then
          looks(i, l) = 1
        elseif (i > first) then
          if (takes(self, pc, code)) call add_thread(self, subject, 1, skipped, stack, mark, weak, caps, &
                                                     list_pc(:, 3 - cur), list_cap, nn, gen + 1, pc + 1, i - len_unit, &
                                                     nlook, looks)
        endif
      enddo
      if (i == first) exit
      cur = 3 - cur
      cn = nn
      gen = gen + 1
      i = i - len_unit
    enddo
  enddo
  endsubroutine find_looks

  pure subroutine find_look_groups(self, subject, looks, best)
  !< Set the groups in the positive lookaheads of a match: for each one it went through, from the outermost, run the body
  !< from the position saved in its slot. As in ECMAScript they are those of the first match of the body, whatever follows.
  type(regex),      intent(in)    :: self     !< The regex.
  character(len=*), intent(in)    :: subject  !< The subject.
  integer(I1P),     intent(in)    :: looks(len(subject) + 1, self%nlooks) !< Where each lookahead holds.
  integer,          intent(inout) :: best(:)  !< Slots of the match.
  integer                         :: inner(size(best)) !< Slots of the match of a body.
  logical                         :: matched  !< The body matches: always true.
  integer                         :: base     !< Slots before those of the lookaheads.
  integer                         :: l        !< Lookahead.
  integer                         :: last     !< Last lookahead of the body.
  integer                         :: lo       !< First slot of the groups of the body.
  integer                         :: hi       !< Last slot of the groups of the body.

  base = 2 * (self%ngroups + 1)
  do l = 1, self%nlooks
    if (self%look(LOOK_AHEAD, l) == 0) cycle
    if (best(base + l) == 0) cycle
    call run_vm(self, subject, best(base + l), anchored=.true., full=.false., advance=.false., captures=.true., &
                matched=matched, best=inner, entry=self%look(LOOK_AHEAD, l), nlook=len(subject) + 1, looks=looks)
    if (.not.matched) cycle
    lo = 2 * self%look(LOOK_G1, l) + 1
    hi = 2 * self%look(LOOK_G2, l) + 2
    best(lo:hi) = inner(lo:hi)
    last = self%look(LOOK_L2, l)
    best(base+l+1:base+last) = inner(base+l+1:base+last)
  enddo
  endsubroutine find_look_groups

  pure subroutine unit_before(subject, first, pos, code, len_unit)
  !< Return the unit that ends before the byte pos: the same units that are read from `first` on, because a byte that
  !< starts a well-formed sequence is never inside another one.
  character(len=*), intent(in)  :: subject  !< The subject.
  integer,          intent(in)  :: first    !< First byte that can be read.
  integer,          intent(in)  :: pos      !< Position after the unit, above first.
  integer(I4P),     intent(out) :: code     !< Code of the unit.
  integer,          intent(out) :: len_unit !< Length of the unit.
  integer                       :: l        !< Length tried.

  code = ichar(subject(pos-1:pos-1), I4P)
  len_unit = 1
  if (code < 128) return
  do l = 2, min(4, pos - first)
    call utf8_decode(subject, pos - l, code, len_unit)
    if (len_unit == l) return
  enddo
  code = BYTE_BASE + ichar(subject(pos-1:pos-1), I4P)
  len_unit = 1
  endsubroutine unit_before

  pure function takes(self, pc, code) result(ok)
  !< Return true if the instruction pc consumes the unit.
  type(regex),  intent(in) :: self !< The regex.
  integer,      intent(in) :: pc   !< Instruction.
  integer(I4P), intent(in) :: code !< Code of the unit.
  logical                  :: ok   !< True if so.

  select case (self%op(pc))
  case (OP_CHAR)
    ok = code == self%arg1(pc)
  case (OP_CHARI)
    ok = fold(code) == self%arg1(pc)
  case (OP_CHARU)
    if (code < 128) then
      ok = fold(code) == self%arg1(pc)
    else
      ok = simple_case_fold(code) == self%arg1(pc)
    endif
  case (OP_ANY)
    ok = code /= 10
  case (OP_ANYLT)
    ok = code /= 10 .and. code /= 13 .and. code /= 8232 .and. code /= 8233
  case (OP_ANYNL)
    ok = .true.
  case (OP_CLASS)
    ok = in_class(self, self%arg1(pc), code)
  case default
    ok = .false.
  endselect
  endfunction takes

  pure subroutine run_vm(self, subject, start, anchored, full, advance, captures, matched, best, entry, nlook, looks)
  !< Run the Pike VM on the subject from the byte `start` (see [[run]]).
  !<
  !< With `captures` false the threads carry only the loop registers, the VM stops as soon as a thread matches, whatever
  !< its priority, and `best` is not set; `advance`, which needs the start of the match, is then ignored.
  type(regex),      intent(in)           :: self     !< The regex.
  character(len=*), intent(in)           :: subject  !< The subject.
  integer,          intent(in), optional :: start    !< First byte of the search, default 1.
  logical,          intent(in)           :: anchored !< The match must start at start.
  logical,          intent(in)           :: full     !< The match must end at the end of the subject.
  logical,          intent(in)           :: advance  !< No empty match at start.
  logical,          intent(in)           :: captures !< Track the groups.
  logical,          intent(out)          :: matched  !< True if there is a match.
  integer,          intent(inout)        :: best(:)  !< Slots of the match.
  integer,          intent(in)           :: entry    !< First instruction: 1, or the body of a lookahead.
  integer,          intent(in)           :: nlook    !< Positions of looks: len(subject) + 1, 1 if there are no lookaheads.
  integer(I1P),     intent(in)           :: looks(nlook, *) !< 1 where each lookahead holds, see [[find_looks]].
  logical                                :: one_start !< Only the first position can start a match.
  logical                                :: skip     !< Skip the positions whose byte cannot start a match.
  integer                                :: first    !< First byte of the search.
  integer                                :: n        !< Length of the subject.
  integer                                :: m        !< Size of the program.
  integer                                :: nslots   !< Capture slots and loop registers of a thread.
  integer                                :: skipped  !< Capture slots left out of the threads.
  integer,      allocatable              :: list_pc(:,:) !< Instructions of the threads of the two lists.
  integer,      allocatable              :: list_cap(:,:,:) !< Slots of the threads of the two lists.
  integer                                :: cur      !< List of the current threads, 1 or 2.
  integer                                :: nxt      !< List of the next threads, the other one.
  integer,      allocatable              :: caps(:)  !< Slots of the thread being added.
  integer,      allocatable              :: mark(:)  !< Generation in which each instruction was added.
  integer,      allocatable              :: weak(:)  !< The same, for the visits without progress.
  integer,      allocatable              :: stack(:,:) !< Stack of the thread addition: (instruction or -slot, value).
  integer                                :: cn       !< Number of current threads.
  integer                                :: nn       !< Number of next threads.
  integer                                :: cgen     !< Generation of the current list.
  integer                                :: ngen     !< Generation of the next list.
  integer                                :: i        !< Position in the subject.
  integer                                :: len_unit !< Length of the unit at i.
  integer(I4P)                           :: code     !< Code of the unit at i.
  integer                                :: t        !< Thread counter.
  integer                                :: pc       !< Instruction.
  logical                                :: ok       !< The thread consumes the unit.

  matched = .false.
  if (.not.self%compiled) return ! a regex not compiled matches nothing
  n = len(subject)
  first = 1 ; if (present(start)) first = max(1, start)
  if (first > n + 1) return
  one_start = anchored
  if (.not.anchored .and. self%at_start) then
    if (first > 1) return
    one_start = .true.
  endif
  if (self%needed_byte >= 0 .and. .not.one_start) then ! not for a match at start only, which may not read so far
    if (find_byte(subject, first, char(self%needed_byte)) > n) return
  endif
  skip = self%has_first .and. entry == 1 ! then no match is empty, and advance has no effect
  if (skip) then
    if (.not.one_start) first = next_start(self, subject, first)
    if (first > n) return
    if (.not.self%first_byte(ichar(subject(first:first)))) return
    skip = .not.one_start
  endif
  m = size(self%op)
  nslots = 2 * (self%ngroups + 1) + self%nlooks
  skipped = merge(0, nslots, captures)
  nslots = nslots + self%nregs - skipped
  nslots = max(1, nslots) ! a slot not used, so that the first element of a list exists
  allocate(list_pc(m, 2), list_cap(nslots, m, 2), caps(nslots), mark(m), weak(m), stack(2, self%nstack))
  mark = 0
  weak = 0
  cgen = 1
  ngen = 1
  cn = 0
  cur = 1
  nxt = 2
  i = first
  do
    if (.not.matched .and. (.not.one_start .or. i == first)) then
      caps = 0
      call add_thread(self, subject, nslots, skipped, stack, mark, weak, caps, list_pc(:, cur), list_cap(:, :, cur), &
                      cn, cgen, entry, i, nlook, looks)
    endif
    len_unit = 1
    code = -1
    if (i <= n) then
      code = ichar(subject(i:i), I4P)
      if (code > 127) then
        call utf8_decode(subject, i, code, len_unit)
        if (code < 0) code = BYTE_BASE - code
      endif
    endif
    if (cn == 0) then ! no thread alive: stop, or try the next start
      if (matched .or. one_start .or. i > n) exit
      i = i + len_unit
      if (skip) i = next_start(self, subject, i)
      cgen = cgen + 1 ! a new list: the instructions marked at the previous position are free again
      cycle
    endif
    ngen = cgen + 1
    nn = 0
    do t = 1, cn
      pc = list_pc(t, cur)
      ok = .false.
      select case (self%op(pc))
      case (OP_MATCH)
        if (full .and. i /= n + 1) cycle
        if (.not.captures) then
          matched = .true.
          return
        endif
        if (advance .and. i == first .and. list_cap(1, t, cur) == first) cycle ! an empty match where the search starts
        matched = .true.
        best = list_cap(:, t, cur)
        exit ! the threads after this one have a lower priority
      case default
        ok = i <= n
        if (ok) ok = takes(self, pc, code)
      endselect
      if (ok) then
        if (nslots == 1) then
          caps(1) = list_cap(1, t, cur)
        else
          caps = list_cap(:, t, cur)
        endif
        call add_thread(self, subject, nslots, skipped, stack, mark, weak, caps, list_pc(:, nxt), &
                        list_cap(:, :, nxt), nn, ngen, pc + 1, i + len_unit, nlook, looks)
      endif
    enddo
    if (i > n) exit
    cur = nxt
    nxt = 3 - cur
    cn = nn
    cgen = ngen
    i = i + len_unit
    if (skip .and. cn == 0) then ! only with no thread alive: a test at each position costs more than it saves
      if (.not.matched) i = next_start(self, subject, i)
    endif
  enddo
  endsubroutine run_vm

  pure subroutine add_thread(self, subject, nslots, skipped, stack, mark, weak, caps, list_pc, list_cap, count, gen, pc0, &
                             pos, nlook, looks)
  !< Add to a list the threads reached from the instruction pc0 at the position pos, in priority order.
  !<
  !< The epsilon closure is followed with an explicit stack, so a long program never overflows the call stack. A
  !< negative entry restores a slot when the branch that set it is done.
  !<
  !< In ECMAScript an iteration that matches empty is refused (beyond the minimum count), so what a thread can do depends
  !< on whether it made progress, consuming a unit, since the innermost iteration it is in started. That bit, the second
  !< value of an instruction on the stack, is all there is to know: an inner iteration that made progress is progress of
  !< the outer ones too, and one that did not can only end by consuming a unit. Two threads at the same instruction with
  !< the same bit have the same future, so an instruction is visited at most twice, once for each value of the bit; one
  !< that consumes a unit gives progress whatever the bit was, so it is added once.
  type(regex),      intent(in)    :: self       !< The regex.
  character(len=*), intent(in)    :: subject    !< The subject.
  integer,          intent(in)    :: nslots     !< Slots of a thread.
  integer,          intent(in)    :: skipped    !< Capture slots left out of the threads: 0, or all of them.
  integer,          intent(inout) :: stack(2, *) !< Stack: (instruction or -slot, value).
  integer,          intent(inout) :: mark(*)    !< Generation in which each instruction was added.
  integer,          intent(inout) :: weak(*)    !< Generation in which each instruction was added without progress.
  integer,          intent(inout) :: caps(nslots) !< Slots of the thread being added, restored on exit.
  integer,          intent(inout) :: list_pc(*) !< Instructions of the list.
  integer,          intent(inout) :: list_cap(nslots, *) !< Slots of the list.
  integer,          intent(inout) :: count      !< Threads in the list.
  integer,          intent(in)    :: gen        !< Generation of the list.
  integer,          intent(in)    :: pc0        !< First instruction.
  integer,          intent(in)    :: pos        !< Position.
  integer,          intent(in)    :: nlook      !< Positions of looks.
  integer(I1P),     intent(in)    :: looks(nlook, *) !< 1 where each lookahead holds.
  integer                         :: sp         !< Stack pointer.
  integer                         :: q          !< Instruction.
  integer                         :: slot       !< Slot.
  integer                         :: progress   !< 1 if the thread consumed a unit in the innermost iteration, else 0.

  sp = 1
  stack(1, 1) = pc0
  stack(2, 1) = 1
  do while (sp > 0)
    q = stack(1, sp)
    progress = stack(2, sp)
    sp = sp - 1
    if (q < 0) then ! restore a slot
      caps(-q) = progress
      cycle
    endif
    do ! follow the instructions from q, leaving the other branches on the stack
      if (progress == 1) then
        if (mark(q) == gen) exit
        mark(q) = gen
      else
        if (weak(q) == gen) exit
        weak(q) = gen
      endif
      select case (self%op(q))
      case (OP_JMP)
        q = self%arg1(q)
      case (OP_SPLIT)
        sp = sp + 1
        stack(1, sp) = self%arg2(q)
        stack(2, sp) = progress
        q = self%arg1(q)
      case (OP_SAVE, OP_MARK)
        slot = self%arg1(q) + 1 - skipped
        if (slot > 0) then
          sp = sp + 1
          stack(1, sp) = -slot
          stack(2, sp) = caps(slot)
          caps(slot) = pos
        endif
        q = q + 1
      case (OP_CHECK)
        if (caps(self%arg1(q) + 1 - skipped) == pos) then
          q = self%arg2(q)
        else
          q = self%arg3(q)
        endif
      case (OP_ASSERT)
        if (.not.assertion(self%arg1(q), subject, pos)) exit
        q = q + 1
      case (OP_LOOK)
        if (looks(pos, self%arg1(q)) /= self%arg2(q)) exit
        slot = self%arg3(q)
        if (slot > 0 .and. skipped == 0) then
          sp = sp + 1
          stack(1, sp) = -slot
          stack(2, sp) = caps(slot)
          caps(slot) = pos
        endif
        q = q + 1
      case (OP_RESET)
        if (skipped == 0) then
          do slot = self%arg1(q) + 1, self%arg2(q) + 1
            if (caps(slot) == 0) cycle
            sp = sp + 1
            stack(1, sp) = -slot
            stack(2, sp) = caps(slot)
            caps(slot) = 0
          enddo
        endif
        q = q + 1
      case (OP_ENTER)
        progress = 0
        q = q + 1
      case (OP_LEAVE)
        if (progress == 0) exit
        q = q + 1
      case default ! an instruction that consumes a unit, or a match
        if (progress == 1) then
          if (weak(q) == gen) exit
        else
          if (mark(q) == gen) exit
        endif
        count = count + 1
        list_pc(count) = q
        if (nslots == 1) then ! of a search without captures: no loop
          list_cap(1, count) = caps(1)
        else
          list_cap(:, count) = caps
        endif
        exit
      endselect
    enddo
  enddo
  endsubroutine add_thread

  pure function assertion(kind, subject, pos) result(holds)
  !< Return true if the assertion holds at the position pos of the subject.
  integer,          intent(in) :: kind    !< Kind of assertion.
  character(len=*), intent(in) :: subject !< The subject.
  integer,          intent(in) :: pos     !< Position, 1 to len(subject) + 1.
  logical                      :: holds   !< True if the assertion holds.
  integer                      :: n       !< Length of the subject.

  n = len(subject)
  select case (kind)
  case (AS_BOT)
    holds = pos == 1
  case (AS_EOT)
    holds = pos == n + 1
  case (AS_MBOL)
    holds = pos == 1
    if (.not.holds) holds = subject(pos-1:pos-1) == achar(10)
  case (AS_EOL)
    holds = pos == n + 1
    if (.not.holds .and. pos == n) holds = subject(n:n) == achar(10)
  case (AS_MEOL)
    holds = pos == n + 1
    if (.not.holds) holds = subject(pos:pos) == achar(10)
  case (AS_WORDB, AS_NWORDB, AS_ENWORDB) ! \b and, in Python, \B do not hold in an empty subject
    holds = is_word(subject, pos - 1) .neqv. is_word(subject, pos)
    if (kind /= AS_WORDB) holds = .not.holds .and. (n > 0 .or. kind == AS_ENWORDB)
  case (AS_IWORDB, AS_INWORDB)
    holds = ((is_word(subject, pos - 1) .or. ends_word_sign(subject(1:pos-1))) .neqv. &
             (is_word(subject, pos) .or. starts_word_sign(subject(pos:)))) .eqv. kind == AS_IWORDB
  case (AS_EMBOL)
    holds = pos == 1
    if (.not.holds) holds = subject(pos-1:pos-1) == achar(10) .or. subject(pos-1:pos-1) == achar(13)
    if (.not.holds .and. pos > 3) holds = is_line_separator(subject(pos-3:pos-1))
  case (AS_EMEOL)
    holds = pos == n + 1
    if (.not.holds) holds = subject(pos:pos) == achar(10) .or. subject(pos:pos) == achar(13)
    if (.not.holds .and. pos < n - 1) holds = is_line_separator(subject(pos:pos+2))
  case default
    holds = .false.
  endselect
  endfunction assertion

  pure function is_line_separator(bytes) result(separator)
  !< Return true if the bytes are U+2028 or U+2029 (E2 80 A8, E2 80 A9).
  character(len=3), intent(in) :: bytes     !< Three bytes of the subject.
  logical                      :: separator !< True if a separator.

  separator = bytes(1:2) == char(226)//char(128) .and. (bytes(3:3) == char(168) .or. bytes(3:3) == char(169))
  endfunction is_line_separator

  pure function starts_word_sign(text) result(word)
  !< Return true if the text starts with U+017F (long s) or U+212A (kelvin sign), word characters when the case is ignored.
  character(len=*), intent(in) :: text !< Text.
  logical                      :: word !< True if so.

  word = .false.
  if (len(text) >= 2) word = text(1:2) == char(197)//char(191)
  if (.not.word .and. len(text) >= 3) word = text(1:3) == char(226)//char(132)//char(170)
  endfunction starts_word_sign

  pure function ends_word_sign(text) result(word)
  !< Return true if the text ends with U+017F or U+212A (see [[starts_word_sign]]).
  character(len=*), intent(in) :: text !< Text.
  logical                      :: word !< True if so.

  word = .false.
  if (len(text) >= 2) word = text(len(text)-1:) == char(197)//char(191)
  if (.not.word .and. len(text) >= 3) word = text(len(text)-2:) == char(226)//char(132)//char(170)
  endfunction ends_word_sign

  pure function is_word(subject, pos) result(word)
  !< Return true if the byte at pos is an ASCII word character, letter, digit or underscore (false outside).
  character(len=*), intent(in) :: subject !< The subject.
  integer,          intent(in) :: pos     !< Position.
  logical                      :: word    !< True if a word character.

  word = .false.
  if (pos < 1 .or. pos > len(subject)) return
  select case (subject(pos:pos))
  case ('a':'z', 'A':'Z', '0':'9', '_')
    word = .true.
  endselect
  endfunction is_word

  elemental function fold(code) result(folded)
  !< Return the code with the ASCII uppercase letters lowercased.
  integer(I4P), intent(in) :: code   !< Code of a unit.
  integer(I4P)             :: folded !< Folded code.

  folded = code
  if (code >= 65 .and. code <= 90) folded = code + 32
  endfunction fold

  pure function in_class(self, k, code) result(inside)
  !< Return true if the code belongs to the class k (bisection).
  type(regex),  intent(in) :: self   !< The regex.
  integer,      intent(in) :: k      !< Class.
  integer(I4P), intent(in) :: code   !< Code of a unit.
  logical                  :: inside !< True if inside.
  integer                  :: low    !< First candidate range.
  integer                  :: high   !< Last candidate range.
  integer                  :: middle !< Range tested.

  low = self%class_first(k)
  high = self%class_last(k)
  do while (low < high) ! the last range that starts at the code or before it: the ranges are sorted and disjoint
    middle = (low + high + 1) / 2
    if (self%ranges(1, middle) <= code) then
      low = middle
    else
      high = middle - 1
    endif
  enddo
  inside = .false.
  if (low == high) inside = code >= self%ranges(1, low) .and. code <= self%ranges(2, low)
  if (self%class_mask(k) /= 0 .and. .not.inside) inside = btest(self%class_mask(k), general_category(code))
  if (self%class_negated(k)) inside = .not.inside
  endfunction in_class

  pure function general_category(code) result(category)
  !< Return the number of the general category of a code, 0 to GC_RADIX - 1 (bisection).
  integer(I4P), intent(in) :: code     !< Code, 0 to MAX_CODE.
  integer                  :: category !< Number of the category.
  integer                  :: low      !< First candidate run.
  integer                  :: high     !< Last candidate run.
  integer                  :: middle   !< Run tested.
  integer(I4P)             :: key      !< Largest value of a run that starts at the code.

  key = code * GC_RADIX + GC_RADIX - 1
  low = 1
  high = min(size(GENERAL_CATEGORY_RUNS), int(code) + 1) ! the runs before a code are not more than the codes
  do while (low < high)
    middle = (low + high + 1) / 2
    if (GENERAL_CATEGORY_RUNS(middle) <= key) then
      low = middle
    else
      high = middle - 1
    endif
  enddo
  category = mod(GENERAL_CATEGORY_RUNS(low), GC_RADIX)
  endfunction general_category

  pure subroutine all_matches(self, subject, start, limit, matches, n)
  !< Find the matches left to right from the byte start, at most limit of them (0: no limit), as Python's finditer: the
  !< search goes on at the end of each match, and after an empty match the next one may not be empty at that position.
  type(regex),       intent(in)           :: self       !< The regex.
  character(len=*),  intent(in)           :: subject    !< The subject.
  integer,           intent(in), optional :: start      !< First byte, default 1.
  integer,           intent(in)           :: limit      !< Most matches, 0 if no limit.
  type(regex_match), intent(out), allocatable :: matches(:) !< The matches, the first n used.
  integer,           intent(out)          :: n          !< Number of matches.
  type(regex_match), allocatable          :: grown(:)   !< Matches, grown.
  type(regex_match)                       :: found      !< A match.
  integer                                 :: pos        !< Where the next search starts.
  integer                                 :: k          !< Counter.
  logical                                 :: advance    !< The previous match was empty.
  integer(I1P), allocatable               :: looks(:,:) !< Where each lookahead holds: found once for all the matches.

  if (self%nlooks > 0) then
    allocate(looks(len(subject) + 1, self%nlooks))
    call find_looks(self, subject, start, len(subject) + 1, looks)
  endif
  allocate(matches(8))
  n = 0
  pos = 1 ; if (present(start)) pos = max(1, start)
  advance = .false.
  do while (pos <= len(subject) + 1)
    if (limit > 0 .and. n >= limit) exit
    if (self%nlooks > 0) then
      found = run(self, subject, pos, anchored=.false., full=.false., advance=advance, looks=looks)
    else
      found = run(self, subject, pos, anchored=.false., full=.false., advance=advance)
    endif
    if (.not.found%found) exit
    if (n == size(matches)) then
      allocate(grown(2 * n))
      do k = 1, n ! not grown(1:n) = matches(1:n), see finditer_character
        grown(k) = matches(k)
      enddo
      call move_alloc(from=grown, to=matches)
    endif
    n = n + 1
    matches(n) = found
    advance = found%spans(2, 0) < found%spans(1, 0) ! an empty match
    pos = found%spans(2, 0) + 1
  enddo
  endsubroutine all_matches

  pure subroutine parse_template(self, repl, piece_group, piece_text, error, message)
  !< Parse a replacement template into pieces: a text (group -1) or the text of a group.
  type(regex),      intent(in)               :: self           !< The regex.
  character(len=*), intent(in)               :: repl           !< Template.
  integer,          intent(out), allocatable :: piece_group(:) !< Group of each piece, -1 for a text.
  type(string),     intent(out), allocatable :: piece_text(:)  !< Text of each piece.
  integer,          intent(out)              :: error          !< Position of the first error, 0 if none.
  character(len=:), intent(out), allocatable :: message        !< Message of the error.
  character(len=:), allocatable              :: text           !< Text being collected.
  integer                                    :: i              !< Position in the template.
  integer                                    :: close          !< End of a \g<...>.
  integer                                    :: g              !< Group.
  integer                                    :: digits         !< Digits of a \N reference.

  allocate(piece_group(0), piece_text(0))
  error = 0
  message = ''
  text = ''
  i = 1
  do while (i <= len(repl))
    if (repl(i:i) /= BACKSLASH) then
      text = text//repl(i:i)
      i = i + 1
      cycle
    endif
    if (i == len(repl)) then
      error = i
      message = 'bad escape (end of template)'
      return
    endif
    select case (repl(i+1:i+1))
    case ('g')
      if (repl(i+2:min(i+2, len(repl))) /= '<') then
        error = i
        message = 'missing < after '//BACKSLASH//'g'
        return
      endif
      close = index(repl(i+3:), '>')
      if (close == 0) then
        error = i
        message = 'missing >, unterminated name'
        return
      endif
      close = i + 2 + close
      if (verify(repl(i+3:close-1), '0123456789') == 0 .and. close > i + 3) then
        g = to_int(repl(i+3:close-1))
      elseif (is_identifier(repl(i+3:close-1), dollar=.true.)) then
        g = self%group_index(repl(i+3:close-1))
        if (g == 0) then
          error = i
          message = 'unknown group name '//repl(i+3:close-1)
          return
        endif
      else
        error = i
        message = 'bad character in group name'
        return
      endif
      if (g > self%ngroups) then
        error = i
        message = 'invalid group reference'
        return
      endif
      call add_piece(piece_group, piece_text, text, g)
      i = close + 1
    case ('0')
      error = i
      message = 'octal escapes are not supported'
      return
    case ('1':'9')
      digits = 1
      if (i + 2 <= len(repl)) then
        if (repl(i+2:i+2) >= '0' .and. repl(i+2:i+2) <= '9') digits = 2
      endif
      if (digits == 2 .and. i + 3 <= len(repl)) then
        if (index('01234567', repl(i+1:i+1)) > 0 .and. index('01234567', repl(i+2:i+2)) > 0 .and. &
            index('01234567', repl(i+3:i+3)) > 0) then
          error = i
          message = 'octal escapes are not supported'
          return
        endif
      endif
      g = to_int(repl(i+1:i+digits))
      if (g > self%ngroups) then
        error = i
        message = 'invalid group reference'
        return
      endif
      call add_piece(piece_group, piece_text, text, g)
      i = i + 1 + digits
    case ('n')
      text = text//achar(10)
      i = i + 2
    case ('t')
      text = text//achar(9)
      i = i + 2
    case ('r')
      text = text//achar(13)
      i = i + 2
    case ('f')
      text = text//achar(12)
      i = i + 2
    case ('v')
      text = text//achar(11)
      i = i + 2
    case ('a')
      text = text//achar(7)
      i = i + 2
    case ('b')
      text = text//achar(8)
      i = i + 2
    case (BACKSLASH)
      text = text//BACKSLASH
      i = i + 2
    case default
      if (verify(repl(i+1:i+1), 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ') == 0) then
        error = i
        message = 'bad escape '//repl(i:i+1)
        return
      endif
      text = text//repl(i:i+1) ! any other escape is kept as it is
      i = i + 2
    endselect
  enddo
  if (len(text) > 0) call add_piece(piece_group, piece_text, text, -1)
  endsubroutine parse_template

  pure subroutine add_piece(piece_group, piece_text, text, group)
  !< Close the text collected so far as a piece, if any, then add the group (if group >= 0) as a piece.
  integer,          intent(inout), allocatable :: piece_group(:) !< Group of each piece, -1 for a text.
  type(string),     intent(inout), allocatable :: piece_text(:)  !< Text of each piece.
  character(len=:), intent(inout), allocatable :: text           !< Text collected, emptied.
  integer,          intent(in)                 :: group          !< Group, -1 to close the text only.
  type(string)                                 :: piece          !< A piece.

  if (len(text) > 0) then
    piece%raw = text
    piece_group = [piece_group, -1]
    piece_text = [piece_text, piece]
    text = ''
  endif
  if (group < 0) return
  piece%raw = ''
  piece_group = [piece_group, group]
  piece_text = [piece_text, piece]
  endsubroutine add_piece

  pure function to_int(digits) result(value)
  !< Return the value of decimal digits, saturated above MAX_GROUPS + 1.
  character(len=*), intent(in) :: digits !< Digits.
  integer                      :: value  !< Value.
  integer                      :: j      !< Counter.

  value = 0
  do j = 1, len(digits)
    value = min(MAX_GROUPS + 1, value * 10 + (ichar(digits(j:j)) - ichar('0')))
  enddo
  endfunction to_int

  ! module procedures
  function re_search_cc(subject, pattern, flags, start) result(found)
  !< Search the leftmost match of a pattern in a subject (see [[regex:search_character]]).
  !<
  !< @note A character pattern is compiled at each call (a malformed one stops the program): compile it once with
  !< [[regex:compile]] and pass the regex to repeat the search.
  !<
  !<```fortran
  !< type(regex_match) :: m
  !< logical           :: test_passed(2)
  !< m = re_search('key = 42', '(\w+)\s*=\s*(\d+)')
  !< test_passed(1) = m%group(1)=='key'.and.m%group(2)=='42'
  !< m = re_search('KEY=1', 'key=(\d)', flags='i')
  !< test_passed(2) = m%group(1)=='1'
  !< print '(L1)', all(test_passed)
  !<```
  !=> T <<<
  character(len=*), intent(in)           :: subject !< The subject.
  character(len=*), intent(in)           :: pattern !< The pattern.
  character(len=*), intent(in), optional :: flags   !< Flags: letters i, m, s.
  integer,          intent(in), optional :: start !< First byte of the search, default 1.
  type(regex_match)                      :: found   !< The match.
  type(regex)                            :: re      !< The compiled pattern.

  call re%compile(pattern, flags)
  found = re%search(subject, start)
  endfunction re_search_cc

  function re_search_cr(subject, pattern, start) result(found)
  !< Search the leftmost match of a pattern in a subject (see [[regex:search_character]]).
  !<
  !< @note The doctest is not necessary, this being tested by [[re_search_cc]].
  character(len=*), intent(in)           :: subject !< The subject.
  type(regex),      intent(in)           :: pattern !< The compiled pattern.
  integer,          intent(in), optional :: start !< First byte of the search, default 1.
  type(regex_match)                      :: found   !< The match.

  found = pattern%search(subject, start)
  endfunction re_search_cr

  function re_search_sc(subject, pattern, flags, start) result(found)
  !< Search the leftmost match of a pattern in a subject (see [[regex:search_character]]).
  !<
  !< @note The doctest is not necessary, this being tested by [[re_search_cc]].
  type(string),     intent(in)           :: subject !< The subject.
  character(len=*), intent(in)           :: pattern !< The pattern.
  character(len=*), intent(in), optional :: flags   !< Flags: letters i, m, s.
  integer,          intent(in), optional :: start !< First byte of the search, default 1.
  type(regex_match)                      :: found   !< The match.
  type(regex)                            :: re      !< The compiled pattern.
  character(len=:), allocatable          :: chars   !< The subject, empty if not allocated.

  chars = ''
  if (allocated(subject%raw)) chars = subject%raw
  call re%compile(pattern, flags)
  found = re%search(chars, start)
  endfunction re_search_sc

  function re_search_sr(subject, pattern, start) result(found)
  !< Search the leftmost match of a pattern in a subject (see [[regex:search_character]]).
  !<
  !< @note The doctest is not necessary, this being tested by [[re_search_cc]].
  type(string),     intent(in)           :: subject !< The subject.
  type(regex),      intent(in)           :: pattern !< The compiled pattern.
  integer,          intent(in), optional :: start !< First byte of the search, default 1.
  type(regex_match)                      :: found   !< The match.
  character(len=:), allocatable          :: chars   !< The subject, empty if not allocated.

  chars = ''
  if (allocated(subject%raw)) chars = subject%raw
  found = pattern%search(chars, start)
  endfunction re_search_sr

  function re_fullmatch_cc(subject, pattern, flags) result(found)
  !< Match a pattern against a whole subject (see [[regex:fullmatch_character]]).
  !<
  !< @note A character pattern is compiled at each call (a malformed one stops the program): compile it once with
  !< [[regex:compile]] and pass the regex to repeat the search.
  !<
  !<```fortran
  !< logical :: test_passed(2)
  !< type(regex_match) :: m
  !< m = re_fullmatch('2026-10-30', '\d{4}-\d\d-\d\d')
  !< test_passed(1) = m%found
  !< m = re_fullmatch('2026-10-30 ', '\d{4}-\d\d-\d\d')
  !< test_passed(2) = .not.m%found
  !< print '(L1)', all(test_passed)
  !<```
  !=> T <<<
  character(len=*), intent(in)           :: subject !< The subject.
  character(len=*), intent(in)           :: pattern !< The pattern.
  character(len=*), intent(in), optional :: flags   !< Flags: letters i, m, s.
  type(regex_match)                      :: found   !< The match.
  type(regex)                            :: re      !< The compiled pattern.

  call re%compile(pattern, flags)
  found = re%fullmatch(subject)
  endfunction re_fullmatch_cc

  function re_fullmatch_cr(subject, pattern) result(found)
  !< Match a pattern against a whole subject (see [[regex:fullmatch_character]]).
  !<
  !< @note The doctest is not necessary, this being tested by [[re_fullmatch_cc]].
  character(len=*), intent(in)           :: subject !< The subject.
  type(regex),      intent(in)           :: pattern !< The compiled pattern.
  type(regex_match)                      :: found   !< The match.

  found = pattern%fullmatch(subject)
  endfunction re_fullmatch_cr

  function re_fullmatch_sc(subject, pattern, flags) result(found)
  !< Match a pattern against a whole subject (see [[regex:fullmatch_character]]).
  !<
  !< @note The doctest is not necessary, this being tested by [[re_fullmatch_cc]].
  type(string),     intent(in)           :: subject !< The subject.
  character(len=*), intent(in)           :: pattern !< The pattern.
  character(len=*), intent(in), optional :: flags   !< Flags: letters i, m, s.
  type(regex_match)                      :: found   !< The match.
  type(regex)                            :: re      !< The compiled pattern.
  character(len=:), allocatable          :: chars   !< The subject, empty if not allocated.

  chars = ''
  if (allocated(subject%raw)) chars = subject%raw
  call re%compile(pattern, flags)
  found = re%fullmatch(chars)
  endfunction re_fullmatch_sc

  function re_fullmatch_sr(subject, pattern) result(found)
  !< Match a pattern against a whole subject (see [[regex:fullmatch_character]]).
  !<
  !< @note The doctest is not necessary, this being tested by [[re_fullmatch_cc]].
  type(string),     intent(in)           :: subject !< The subject.
  type(regex),      intent(in)           :: pattern !< The compiled pattern.
  type(regex_match)                      :: found   !< The match.
  character(len=:), allocatable          :: chars   !< The subject, empty if not allocated.

  chars = ''
  if (allocated(subject%raw)) chars = subject%raw
  found = pattern%fullmatch(chars)
  endfunction re_fullmatch_sr

  function re_findall_cc(subject, pattern, flags, group) result(found)
  !< Return the text of a group of every match of a pattern in a subject (see [[regex:findall_character]]).
  !<
  !< @note A character pattern is compiled at each call (a malformed one stops the program): compile it once with
  !< [[regex:compile]] and pass the regex to repeat the search.
  !<
  !<```fortran
  !< type(string), allocatable :: words(:)
  !< words = re_findall('one, two;three', '\w+')
  !< print '(L1)', size(words)==3.and.words(3)=='three'
  !<```
  !=> T <<<
  character(len=*), intent(in)           :: subject !< The subject.
  character(len=*), intent(in)           :: pattern !< The pattern.
  character(len=*), intent(in), optional :: flags   !< Flags: letters i, m, s.
  integer,          intent(in), optional :: group !< Group, default 1 if there is one group, else 0.
  type(string), allocatable              :: found(:) !< Texts of the group.
  type(regex)                            :: re      !< The compiled pattern.

  call re%compile(pattern, flags)
  found = re%findall(subject, group)
  endfunction re_findall_cc

  function re_findall_cr(subject, pattern, group) result(found)
  !< Return the text of a group of every match of a pattern in a subject (see [[regex:findall_character]]).
  !<
  !< @note The doctest is not necessary, this being tested by [[re_findall_cc]].
  character(len=*), intent(in)           :: subject !< The subject.
  type(regex),      intent(in)           :: pattern !< The compiled pattern.
  integer,          intent(in), optional :: group !< Group, default 1 if there is one group, else 0.
  type(string), allocatable              :: found(:) !< Texts of the group.

  found = pattern%findall(subject, group)
  endfunction re_findall_cr

  function re_findall_sc(subject, pattern, flags, group) result(found)
  !< Return the text of a group of every match of a pattern in a subject (see [[regex:findall_character]]).
  !<
  !< @note The doctest is not necessary, this being tested by [[re_findall_cc]].
  type(string),     intent(in)           :: subject !< The subject.
  character(len=*), intent(in)           :: pattern !< The pattern.
  character(len=*), intent(in), optional :: flags   !< Flags: letters i, m, s.
  integer,          intent(in), optional :: group !< Group, default 1 if there is one group, else 0.
  type(string), allocatable              :: found(:) !< Texts of the group.
  type(regex)                            :: re      !< The compiled pattern.
  character(len=:), allocatable          :: chars   !< The subject, empty if not allocated.

  chars = ''
  if (allocated(subject%raw)) chars = subject%raw
  call re%compile(pattern, flags)
  found = re%findall(chars, group)
  endfunction re_findall_sc

  function re_findall_sr(subject, pattern, group) result(found)
  !< Return the text of a group of every match of a pattern in a subject (see [[regex:findall_character]]).
  !<
  !< @note The doctest is not necessary, this being tested by [[re_findall_cc]].
  type(string),     intent(in)           :: subject !< The subject.
  type(regex),      intent(in)           :: pattern !< The compiled pattern.
  integer,          intent(in), optional :: group !< Group, default 1 if there is one group, else 0.
  type(string), allocatable              :: found(:) !< Texts of the group.
  character(len=:), allocatable          :: chars   !< The subject, empty if not allocated.

  chars = ''
  if (allocated(subject%raw)) chars = subject%raw
  found = pattern%findall(chars, group)
  endfunction re_findall_sr

  function re_split_cc(subject, pattern, flags, maxsplit) result(found)
  !< Split a subject at the matches of a pattern (see [[regex:split_character]]).
  !<
  !< @note A character pattern is compiled at each call (a malformed one stops the program): compile it once with
  !< [[regex:compile]] and pass the regex to repeat the search.
  !<
  !<```fortran
  !< type(string), allocatable :: fields(:)
  !< fields = re_split('a1b22c', '\d+')
  !< print '(L1)', size(fields)==3.and.fields(2)=='b'
  !<```
  !=> T <<<
  character(len=*), intent(in)           :: subject !< The subject.
  character(len=*), intent(in)           :: pattern !< The pattern.
  character(len=*), intent(in), optional :: flags   !< Flags: letters i, m, s.
  integer,          intent(in), optional :: maxsplit !< Most splits, default 0: no limit.
  type(string), allocatable              :: found(:) !< The pieces.
  type(regex)                            :: re      !< The compiled pattern.

  call re%compile(pattern, flags)
  found = re%split(subject, maxsplit)
  endfunction re_split_cc

  function re_split_cr(subject, pattern, maxsplit) result(found)
  !< Split a subject at the matches of a pattern (see [[regex:split_character]]).
  !<
  !< @note The doctest is not necessary, this being tested by [[re_split_cc]].
  character(len=*), intent(in)           :: subject !< The subject.
  type(regex),      intent(in)           :: pattern !< The compiled pattern.
  integer,          intent(in), optional :: maxsplit !< Most splits, default 0: no limit.
  type(string), allocatable              :: found(:) !< The pieces.

  found = pattern%split(subject, maxsplit)
  endfunction re_split_cr

  function re_split_sc(subject, pattern, flags, maxsplit) result(found)
  !< Split a subject at the matches of a pattern (see [[regex:split_character]]).
  !<
  !< @note The doctest is not necessary, this being tested by [[re_split_cc]].
  type(string),     intent(in)           :: subject !< The subject.
  character(len=*), intent(in)           :: pattern !< The pattern.
  character(len=*), intent(in), optional :: flags   !< Flags: letters i, m, s.
  integer,          intent(in), optional :: maxsplit !< Most splits, default 0: no limit.
  type(string), allocatable              :: found(:) !< The pieces.
  type(regex)                            :: re      !< The compiled pattern.
  character(len=:), allocatable          :: chars   !< The subject, empty if not allocated.

  chars = ''
  if (allocated(subject%raw)) chars = subject%raw
  call re%compile(pattern, flags)
  found = re%split(chars, maxsplit)
  endfunction re_split_sc

  function re_split_sr(subject, pattern, maxsplit) result(found)
  !< Split a subject at the matches of a pattern (see [[regex:split_character]]).
  !<
  !< @note The doctest is not necessary, this being tested by [[re_split_cc]].
  type(string),     intent(in)           :: subject !< The subject.
  type(regex),      intent(in)           :: pattern !< The compiled pattern.
  integer,          intent(in), optional :: maxsplit !< Most splits, default 0: no limit.
  type(string), allocatable              :: found(:) !< The pieces.
  character(len=:), allocatable          :: chars   !< The subject, empty if not allocated.

  chars = ''
  if (allocated(subject%raw)) chars = subject%raw
  found = pattern%split(chars, maxsplit)
  endfunction re_split_sr

  function re_sub_cc(subject, pattern, repl, flags, count) result(found)
  !< Return a subject with the matches of a pattern replaced by a template (see [[regex:sub_character]]).
  !<
  !< @note A character pattern is compiled at each call (a malformed one stops the program): compile it once with
  !< [[regex:compile]] and pass the regex to repeat the search.
  !<
  !<```fortran
  !< type(string) :: s
  !< s = re_sub('x=1, y=22', '(\w)=(\d+)', '\2=\1')
  !< print '(L1)', s=='1=x, 22=y'
  !<```
  !=> T <<<
  character(len=*), intent(in)           :: subject !< The subject.
  character(len=*), intent(in)           :: pattern !< The pattern.
  character(len=*), intent(in)           :: repl !< Template of the replacement (see [[regex:sub_character]]).
  character(len=*), intent(in), optional :: flags   !< Flags: letters i, m, s.
  integer,          intent(in), optional :: count !< Most replacements, default 0: all.
  type(string)                           :: found   !< The subject with the replacements.
  type(regex)                            :: re      !< The compiled pattern.

  call re%compile(pattern, flags)
  found = re%sub(repl, subject, count)
  endfunction re_sub_cc

  function re_sub_cr(subject, pattern, repl, count) result(found)
  !< Return a subject with the matches of a pattern replaced by a template (see [[regex:sub_character]]).
  !<
  !< @note The doctest is not necessary, this being tested by [[re_sub_cc]].
  character(len=*), intent(in)           :: subject !< The subject.
  type(regex),      intent(in)           :: pattern !< The compiled pattern.
  character(len=*), intent(in)           :: repl !< Template of the replacement (see [[regex:sub_character]]).
  integer,          intent(in), optional :: count !< Most replacements, default 0: all.
  type(string)                           :: found   !< The subject with the replacements.

  found = pattern%sub(repl, subject, count)
  endfunction re_sub_cr

  function re_sub_sc(subject, pattern, repl, flags, count) result(found)
  !< Return a subject with the matches of a pattern replaced by a template (see [[regex:sub_character]]).
  !<
  !< @note The doctest is not necessary, this being tested by [[re_sub_cc]].
  type(string),     intent(in)           :: subject !< The subject.
  character(len=*), intent(in)           :: pattern !< The pattern.
  character(len=*), intent(in)           :: repl !< Template of the replacement (see [[regex:sub_character]]).
  character(len=*), intent(in), optional :: flags   !< Flags: letters i, m, s.
  integer,          intent(in), optional :: count !< Most replacements, default 0: all.
  type(string)                           :: found   !< The subject with the replacements.
  type(regex)                            :: re      !< The compiled pattern.
  character(len=:), allocatable          :: chars   !< The subject, empty if not allocated.

  chars = ''
  if (allocated(subject%raw)) chars = subject%raw
  call re%compile(pattern, flags)
  found = re%sub(repl, chars, count)
  endfunction re_sub_sc

  function re_sub_sr(subject, pattern, repl, count) result(found)
  !< Return a subject with the matches of a pattern replaced by a template (see [[regex:sub_character]]).
  !<
  !< @note The doctest is not necessary, this being tested by [[re_sub_cc]].
  type(string),     intent(in)           :: subject !< The subject.
  type(regex),      intent(in)           :: pattern !< The compiled pattern.
  character(len=*), intent(in)           :: repl !< Template of the replacement (see [[regex:sub_character]]).
  integer,          intent(in), optional :: count !< Most replacements, default 0: all.
  type(string)                           :: found   !< The subject with the replacements.
  character(len=:), allocatable          :: chars   !< The subject, empty if not allocated.

  chars = ''
  if (allocated(subject%raw)) chars = subject%raw
  found = pattern%sub(repl, chars, count)
  endfunction re_sub_sr


  ! parser
  pure subroutine fail(p, pos, message, category)
  !< Record the first error.
  type(parser),     intent(inout) :: p       !< Parser.
  integer,          intent(in)    :: pos     !< Byte position of the error.
  character(len=*), intent(in)    :: message !< What is wrong.
  integer,          intent(in), optional :: category !< Category, default RE_SYNTAX.

  if (p%error /= 0) return
  p%category = RE_SYNTAX
  if (present(category)) p%category = category
  p%error = max(1, pos)
  p%message = message
  endsubroutine fail

  pure subroutine set_flag(p, letter, pos)
  !< Set a flag from its letter.
  type(parser),     intent(inout) :: p      !< Parser.
  character(len=1), intent(in)    :: letter !< Letter of the flag.
  integer,          intent(in)    :: pos    !< Position of the letter in the pattern, 0 if in the flags argument.

  select case (letter)
  case ('i')
    p%nocase = .true.
  case ('m')
    p%multiline = .true.
  case ('s')
    p%dotall = .true.
  case ('a') ! ASCII classes and case: always the case in the Python dialect
    if (p%ecma) call fail(p, pos, 'unknown flag '//letter)
  case default
    call fail(p, pos, 'unknown flag '//letter)
  endselect
  endsubroutine set_flag

  pure subroutine parse_global_flags(p)
  !< Parse the flags `(?ims)` at the start of the pattern.
  type(parser), intent(inout) :: p !< Parser.
  integer                     :: j !< Position.

  if (len(p%pattern) < 3) return
  if (p%pattern(1:2) /= '(?') return
  j = 3
  do while (j <= len(p%pattern))
    if (index('imsa', p%pattern(j:j)) == 0) exit
    if (p%ecma .and. p%pattern(j:j) == 'a') exit
    j = j + 1
  enddo
  if (j == 3 .or. j > len(p%pattern)) return ! not a flag group: parsed (and rejected if need be) as a group
  if (p%pattern(j:j) /= ')') return
  do j = 3, j - 1
    call set_flag(p, p%pattern(j:j), j)
  enddo
  p%ip = j + 1
  endsubroutine parse_global_flags

  pure subroutine new_node(p, node, kind, val1, val2, val3)
  !< Add a node to the tree.
  type(parser), intent(inout)        :: p    !< Parser.
  integer,      intent(out)          :: node !< The node.
  integer,      intent(in)           :: kind !< Kind of node.
  integer,      intent(in), optional :: val1 !< First value.
  integer,      intent(in), optional :: val2 !< Second value.
  integer,      intent(in), optional :: val3 !< Third value.

  if (p%nnodes == size(p%kind)) then
    p%kind = [p%kind, p%kind]
    p%val1 = [p%val1, p%val1]
    p%val2 = [p%val2, p%val2]
    p%val3 = [p%val3, p%val3]
    p%child = [p%child, p%child]
    p%sibling = [p%sibling, p%sibling]
  endif
  p%nnodes = p%nnodes + 1
  node = p%nnodes
  p%kind(node) = kind
  p%val1(node) = 0 ; if (present(val1)) p%val1(node) = val1
  p%val2(node) = 0 ; if (present(val2)) p%val2(node) = val2
  p%val3(node) = 0 ; if (present(val3)) p%val3(node) = val3
  p%child(node) = 0
  p%sibling(node) = 0
  endsubroutine new_node

  pure subroutine add_child(p, parent, last, node)
  !< Append a child to a node; last is its last child so far (0 if none), updated.
  type(parser), intent(inout) :: p      !< Parser.
  integer,      intent(in)    :: parent !< Parent node.
  integer,      intent(inout) :: last   !< Last child.
  integer,      intent(in)    :: node   !< New child.

  if (last == 0) then
    p%child(parent) = node
  else
    p%sibling(last) = node
  endif
  last = node
  endsubroutine add_child

  pure recursive subroutine parse_alternation(p, depth, node)
  !< Parse `concatenation ( '|' concatenation )*`.
  type(parser), intent(inout) :: p     !< Parser.
  integer,      intent(in)    :: depth !< Nesting depth of the groups.
  integer,      intent(out)   :: node  !< The node.
  integer                     :: item  !< A concatenation.
  integer                     :: last  !< Last child.

  call parse_concatenation(p, depth, item)
  if (p%error /= 0) return
  if (p%ip > len(p%pattern)) then
    node = item
    return
  endif
  if (p%pattern(p%ip:p%ip) /= '|') then
    node = item
    return
  endif
  call new_node(p, node, N_ALT)
  last = 0
  call add_child(p, node, last, item)
  do while (p%ip <= len(p%pattern))
    if (p%pattern(p%ip:p%ip) /= '|') exit
    p%ip = p%ip + 1
    call parse_concatenation(p, depth, item)
    if (p%error /= 0) return
    call add_child(p, node, last, item)
  enddo
  endsubroutine parse_alternation

  pure recursive subroutine parse_concatenation(p, depth, node)
  !< Parse a sequence of repeated atoms, up to `|`, `)` or the end.
  type(parser), intent(inout) :: p     !< Parser.
  integer,      intent(in)    :: depth !< Nesting depth of the groups.
  integer,      intent(out)   :: node  !< The node.
  integer                     :: item  !< A repeated atom.
  integer                     :: last  !< Last child.

  call new_node(p, node, N_CAT)
  last = 0
  do while (p%ip <= len(p%pattern))
    if (p%pattern(p%ip:p%ip) == '|' .or. p%pattern(p%ip:p%ip) == ')') exit
    call parse_repeat(p, depth, item)
    if (p%error /= 0) return
    call add_child(p, node, last, item)
  enddo
  if (last == 0) p%kind(node) = N_EMPTY
  endsubroutine parse_concatenation

  pure recursive subroutine parse_repeat(p, depth, node)
  !< Parse an atom and its quantifier, if any: `*`, `+`, `?`, `{m}`, `{m,}`, `{,n}`, `{m,n}`, each followed by an
  !< optional `?` (lazy).
  type(parser), intent(inout) :: p      !< Parser.
  integer,      intent(in)    :: depth  !< Nesting depth of the groups.
  integer,      intent(out)   :: node   !< The node.
  integer                     :: atom   !< The atom.
  integer                     :: lo     !< Minimum count.
  integer                     :: hi     !< Maximum count, -1 if none.
  integer                     :: start  !< Position of the quantifier.
  integer                     :: after  !< Position after the quantifier.
  logical                     :: is_quantifier !< A quantifier follows.

  start = p%ip
  call quantifier(p, p%ip, is_quantifier, lo, hi, after)
  if (is_quantifier) then
    call fail(p, p%ip, 'nothing to repeat')
    node = 0
    return
  endif
  call parse_atom(p, depth, atom)
  node = atom
  if (p%error /= 0) return
  start = p%ip
  call quantifier(p, p%ip, is_quantifier, lo, hi, after)
  if (.not.is_quantifier) return
  if (p%kind(atom) == N_ASSERT .or. p%kind(atom) == N_EMPTY .or. p%kind(atom) == N_LOOK) then
    call fail(p, start, 'nothing to repeat')
    return
  endif
  if (hi >= 0 .and. lo > hi) then
    call fail(p, start, 'min repeat greater than max repeat')
    return
  endif
  if (lo > MAX_REPEAT .or. hi > MAX_REPEAT) then
    call fail(p, start, 'repeat count above 1000', RE_LIMIT)
    return
  endif
  p%ip = after
  call new_node(p, node, N_REPEAT, lo, hi, 1)
  p%child(node) = atom
  if (p%ip <= len(p%pattern)) then
    if (p%pattern(p%ip:p%ip) == '?') then
      p%val3(node) = 0
      p%ip = p%ip + 1
    endif
  endif
  call quantifier(p, p%ip, is_quantifier, lo, hi, after)
  if (is_quantifier) call fail(p, p%ip, 'multiple repeat')
  endsubroutine parse_repeat

  pure subroutine quantifier(p, pos, is_quantifier, lo, hi, after)
  !< Read the quantifier at pos, if any. A `{` that does not start `{m}`, `{m,}`, `{,n}`, `{m,n}` or `{,}` is not one.
  type(parser), intent(in)  :: p             !< Parser.
  integer,      intent(in)  :: pos           !< Position.
  logical,      intent(out) :: is_quantifier !< True if a quantifier is there.
  integer,      intent(out) :: lo            !< Minimum count.
  integer,      intent(out) :: hi            !< Maximum count, -1 if none.
  integer,      intent(out) :: after         !< Position after the quantifier.
  integer                   :: j             !< Position.
  logical                   :: has_lo        !< Digits before the comma.
  logical                   :: has_hi        !< Digits after the comma.

  is_quantifier = .false.
  lo = 0
  hi = -1
  after = pos
  if (pos > len(p%pattern)) return
  select case (p%pattern(pos:pos))
  case ('*')
    is_quantifier = .true.
  case ('+')
    is_quantifier = .true.
    lo = 1
  case ('?')
    is_quantifier = .true.
    hi = 1
  case ('{')
    j = pos + 1
    call read_count(p%pattern, j, lo, has_lo)
    if (p%ecma .and. .not.has_lo) return ! '{,n}' is not a quantifier
    if (j > len(p%pattern)) return
    if (p%pattern(j:j) == ',') then
      j = j + 1
      call read_count(p%pattern, j, hi, has_hi)
      if (.not.has_hi) hi = -1
    else
      if (.not.has_lo) return ! '{}' or '{x': a literal
      hi = lo
    endif
    if (j > len(p%pattern)) return
    if (p%pattern(j:j) /= '}') return
    if (.not.has_lo) lo = 0
    is_quantifier = .true.
    after = j + 1
    return
  case default
    return
  endselect
  after = pos + 1
  endsubroutine quantifier

  pure subroutine read_count(text, j, value, has_digits)
  !< Read decimal digits at j, saturated above MAX_REPEAT + 1; j moves after them.
  character(len=*), intent(in)    :: text       !< Text.
  integer,          intent(inout) :: j          !< Position.
  integer,          intent(out)   :: value      !< Value.
  logical,          intent(out)   :: has_digits !< True if there was at least one digit.

  value = 0
  has_digits = .false.
  do while (j <= len(text))
    if (text(j:j) < '0' .or. text(j:j) > '9') exit
    has_digits = .true.
    value = min(MAX_REPEAT + 1, value * 10 + (ichar(text(j:j)) - ichar('0')))
    j = j + 1
  enddo
  endsubroutine read_count

  pure recursive subroutine parse_atom(p, depth, node)
  !< Parse an atom: a group, a class, the dot, an anchor, an escape or a unit.
  type(parser), intent(inout) :: p     !< Parser.
  integer,      intent(in)    :: depth !< Nesting depth of the groups.
  integer,      intent(out)   :: node  !< The node.
  character(len=1)            :: c     !< Current byte.
  integer                     :: open  !< Position of the group opening.
  integer                     :: group !< Number of a capturing group, 0 if not capturing.
  integer                     :: inner !< Content of a group.
  integer                     :: look  !< Number of a lookahead, 0 if the group is not one.
  integer                     :: positive !< 1 for `(?=`, 0 for `(?!`.
  integer                     :: name  !< Start of a group name.
  integer                     :: close !< End of a group name.
  integer(I4P)                :: code  !< Code of a unit.
  integer                     :: n     !< Length of a unit.

  node = 0
  c = p%pattern(p%ip:p%ip)
  select case (c)
  case ('(')
    open = p%ip
    if (depth >= MAX_DEPTH) then
      call fail(p, open, 'groups nested too deep', RE_LIMIT)
      return
    endif
    group = -1
    look = 0
    positive = 0
    p%ip = p%ip + 1
    if (p%ip <= len(p%pattern)) then
      if (p%pattern(p%ip:p%ip) == '?') then
        if (p%ip + 1 <= len(p%pattern)) then
          if (p%pattern(p%ip+1:p%ip+1) == ':') then
            group = 0
            p%ip = p%ip + 2
          elseif (p%ecma .and. index('=!', p%pattern(p%ip+1:p%ip+1)) > 0) then
            if (p%nlooks == MAX_LOOKS) then
              call fail(p, open, 'more than 100 lookaheads', RE_LIMIT)
              return
            endif
            positive = merge(1, 0, p%pattern(p%ip+1:p%ip+1) == '=')
            p%nlooks = p%nlooks + 1
            look = p%nlooks
            p%look(LOOK_G1, look) = p%ngroups + 1
            group = 0
            p%ip = p%ip + 2
          elseif (is_named_group(p)) then
            name = p%ip + merge(2, 3, p%ecma) ! after '?<' or '?P<'
            close = index(p%pattern(name:), '>')
            if (close == 0) then
              call fail(p, name, 'missing >, unterminated name')
              return
            endif
            close = name - 1 + close
            if (.not.is_identifier(p%pattern(name:close-1), dollar=p%ecma)) then
              call fail(p, name, 'bad character in group name')
              return
            endif
            call new_group(p, p%pattern(name:close-1), name, group)
            p%ip = close + 1
          endif
        endif
        if (group < 0 .and. p%error == 0) then
          if (p%ecma) then
            call fail(p, p%ip, 'unsupported group: only (?:...), (?<name>...), (?=...), (?!...) and leading flags (?ims)')
          else
            call fail(p, p%ip, 'unsupported group: only (?:...), (?P<name>...) and leading flags (?ims)')
          endif
          return
        endif
      endif
    endif
    if (p%error /= 0) return
    if (group < 0) call new_group(p, '', open, group)
    if (p%error /= 0) return
    call parse_alternation(p, depth + 1, inner)
    if (p%error /= 0) return
    if (p%ip > len(p%pattern)) then
      call fail(p, len(p%pattern) + 1, 'missing ), unterminated group opened at byte '//itoa(open))
      return
    endif
    p%ip = p%ip + 1 ! the ')'
    if (look > 0) then
      call new_node(p, node, N_LOOK, look, positive)
      p%look(LOOK_G2, look) = p%ngroups
      p%look(LOOK_L2, look) = p%nlooks
      p%look(LOOK_BODY, look) = inner
      if (positive == 1 .and. p%ngroups >= p%look(LOOK_G1, look)) p%look(LOOK_AHEAD, look) = 1 ! set by compile_look
    else
      call new_node(p, node, N_GROUP, group)
    endif
    p%child(node) = inner
  case ('[')
    call parse_class(p, node)
  case ('.')
    call new_node(p, node, N_ANY)
    p%ip = p%ip + 1
  case ('^')
    call new_node(p, node, N_ASSERT, merge(merge(AS_EMBOL, AS_MBOL, p%ecma), AS_BOT, p%multiline))
    p%ip = p%ip + 1
  case ('$')
    if (p%ecma) then
      call new_node(p, node, N_ASSERT, merge(AS_EMEOL, AS_EOT, p%multiline))
    else
      call new_node(p, node, N_ASSERT, merge(AS_MEOL, AS_EOL, p%multiline))
    endif
    p%ip = p%ip + 1
  case (BACKSLASH)
    call parse_escape(p, node)
  case default
    if (p%ecma .and. index('{}]', c) > 0) then
      call fail(p, p%ip, 'lone '//c//', write '//BACKSLASH//c)
      return
    endif
    call utf8_decode(p%pattern, p%ip, code, n)
    if (code < 0) code = BYTE_BASE - code
    call new_node(p, node, N_LIT, int(code))
    p%ip = p%ip + n
  endselect
  endsubroutine parse_atom

  pure function is_named_group(p) result(named)
  !< Return true if the group whose `?` is at p%ip is a named one: `(?P<` in Python, `(?<` but not a lookbehind in
  !< ECMAScript.
  type(parser), intent(in) :: p     !< Parser.
  logical                  :: named !< True if a named group.
  integer                  :: n     !< Length of the pattern.

  n = len(p%pattern)
  if (p%ecma) then
    named = p%pattern(p%ip+1:min(p%ip+1, n)) == '<'
    if (named .and. p%ip + 2 <= n) named = p%pattern(p%ip+2:p%ip+2) /= '=' .and. p%pattern(p%ip+2:p%ip+2) /= '!'
  else
    named = p%pattern(p%ip+1:min(p%ip+2, n)) == 'P<'
  endif
  endfunction is_named_group

  pure subroutine new_group(p, name, pos, group)
  !< Number a new capturing group.
  type(parser),     intent(inout) :: p     !< Parser.
  character(len=*), intent(in)    :: name  !< Name, empty if unnamed.
  integer,          intent(in)    :: pos   !< Position, for the errors.
  integer,          intent(out)   :: group !< Number of the group.
  integer                         :: g     !< Counter.

  group = 0
  if (p%ngroups >= MAX_GROUPS) then
    call fail(p, pos, 'more than 1000 groups', RE_LIMIT)
    return
  endif
  if (len(name) > 0) then
    do g = 1, p%ngroups
      if (allocated(p%names(g)%raw)) then
        if (p%names(g)%raw == name .and. len(p%names(g)%raw) == len(name)) then
          call fail(p, pos, 'redefinition of group name '//name)
          return
        endif
      endif
    enddo
  endif
  if (p%ngroups == size(p%names)) call grow_names(p)
  p%ngroups = p%ngroups + 1
  group = p%ngroups
  if (len(name) > 0) p%names(group)%raw = name
  endsubroutine new_group

  pure subroutine grow_names(p)
  !< Double the room for the names of the groups; the new ones are not allocated (unnamed).
  type(parser), intent(inout) :: p     !< Parser.
  type(string), allocatable   :: grown(:) !< Names, grown.
  integer                     :: g     !< Counter.

  allocate(grown(2 * size(p%names)))
  do g = 1, size(p%names)
    if (allocated(p%names(g)%raw)) grown(g)%raw = p%names(g)%raw
  enddo
  call move_alloc(from=grown, to=p%names)
  endsubroutine grow_names

  pure function is_identifier(name, dollar) result(ok)
  !< Return true if the name is an ASCII identifier: a letter or underscore, then letters, digits, underscores.
  character(len=*), intent(in) :: name !< Name.
  logical,          intent(in) :: dollar !< The dollar is a letter, as in ECMAScript.
  logical                      :: ok   !< True if an identifier.
  integer                      :: j    !< Counter.

  ok = len(name) > 0
  do j = 1, len(name)
    select case (name(j:j))
    case ('a':'z', 'A':'Z', '_')
    case ('0':'9')
      if (j == 1) ok = .false.
    case ('$')
      if (.not.dollar) ok = .false.
    case default
      ok = .false.
    endselect
  enddo
  endfunction is_identifier

  pure subroutine parse_escape(p, node)
  !< Parse an escape outside a class.
  type(parser), intent(inout) :: p     !< Parser.
  integer,      intent(out)   :: node  !< The node.
  integer(I4P)                :: code  !< Code of a unit.
  integer                     :: set   !< Class of a class escape, 0 if not one.
  logical                     :: neg   !< The class escape is negated.
  integer                     :: start !< Position of the backslash.

  node = 0
  start = p%ip
  if (p%ip == len(p%pattern)) then
    call fail(p, start, 'bad escape (end of pattern)')
    return
  endif
  if (p%ecma .and. index('AzZ', p%pattern(p%ip+1:p%ip+1)) > 0) then
    call fail(p, start, 'bad escape '//BACKSLASH//p%pattern(p%ip+1:p%ip+1))
    return
  endif
  select case (p%pattern(p%ip+1:p%ip+1))
  case ('b')
    call new_node(p, node, N_ASSERT, merge(AS_IWORDB, AS_WORDB, p%ecma .and. p%nocase))
    p%ip = p%ip + 2
  case ('B')
    call new_node(p, node, N_ASSERT, merge(merge(AS_INWORDB, AS_ENWORDB, p%nocase), AS_NWORDB, p%ecma))
    p%ip = p%ip + 2
  case ('A')
    call new_node(p, node, N_ASSERT, AS_BOT)
    p%ip = p%ip + 2
  case ('z', 'Z')
    call new_node(p, node, N_ASSERT, AS_EOT)
    p%ip = p%ip + 2
  case ('p', 'P')
    if (.not.p%ecma) then
      call fail(p, start, 'bad escape '//BACKSLASH//p%pattern(p%ip+1:p%ip+1))
      return
    endif
    call new_class(p, set)
    call add_property(p, neg)
    if (p%error /= 0) return
    call negate_escape(p, set, neg)
    call close_class(p, set)
    call new_node(p, node, N_CLASS, set)
  case ('d', 'D', 'w', 'W', 's', 'S')
    call new_class(p, set)
    call add_escape_class(p, p%pattern(p%ip+1:p%ip+1), neg)
    call negate_escape(p, set, neg)
    call close_class(p, set)
    call new_node(p, node, N_CLASS, set)
    p%ip = p%ip + 2
  case default
    if (p%ecma) then
      call ecma_escape_code(p, in_set=.false., code=code)
    else
      call escape_code(p, code)
    endif
    if (p%error /= 0) return
    call new_node(p, node, N_LIT, int(code))
  endselect
  endsubroutine parse_escape

  pure subroutine negate_escape(p, set, negated)
  !< Negate, if asked, the class of an escape as `\W` outside brackets.
  !<
  !< In ECMAScript with flag i the complement is taken first and its other cases are added after: `\P{Lu}` matches A too,
  !< because it matches a.
  type(parser), intent(inout) :: p       !< Parser.
  integer,      intent(in)    :: set     !< The class.
  logical,      intent(in)    :: negated !< Negate it.

  if (.not.negated) return
  if (p%ecma .and. p%nocase) then
    call add_complement(p, p%class_first(set))
  else
    p%class_negated(set) = .true.
  endif
  endsubroutine negate_escape

  pure subroutine escape_code(p, code)
  !< Parse the escape of a single unit at p%ip (the backslash) and move after it.
  type(parser), intent(inout) :: p     !< Parser.
  integer(I4P), intent(out)   :: code  !< Code of the unit.
  integer                     :: start !< Position of the backslash.
  integer                     :: n     !< Length of a unit.
  integer                     :: digits !< Number of hexadecimal digits.

  start = p%ip
  code = 0
  if (p%ip == len(p%pattern)) then
    call fail(p, start, 'bad escape (end of pattern)')
    return
  endif
  digits = 0
  select case (p%pattern(p%ip+1:p%ip+1))
  case ('t')
    code = 9
  case ('n')
    code = 10
  case ('r')
    code = 13
  case ('f')
    code = 12
  case ('v')
    code = 11
  case ('a')
    code = 7
  case ('x')
    digits = 2
  case ('u')
    digits = 4
  case ('U')
    digits = 8
  case ('0':'9')
    call fail(p, start, 'backreferences and octal escapes are not supported')
    return
  case default ! an unknown ASCII letter is an error, any other unit stands for itself
    if (verify(p%pattern(p%ip+1:p%ip+1), 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ') == 0) then
      call fail(p, start, 'bad escape '//BACKSLASH//p%pattern(p%ip+1:p%ip+1))
      return
    endif
    call utf8_decode(p%pattern, p%ip + 1, code, n)
    if (code < 0) code = BYTE_BASE - code
    p%ip = p%ip + 1 + n
    return
  endselect
  if (digits == 0) then
    p%ip = p%ip + 2
    return
  endif
  code = hex_value(p%pattern, p%ip + 2, digits)
  if (code < 0) then
    call fail(p, start, 'incomplete escape '//BACKSLASH//p%pattern(p%ip+1:p%ip+1))
    return
  endif
  if (digits == 2 .and. code >= 128) then
    code = BYTE_BASE + code ! \xHH above 7F is the byte HH, an ill-formed unit
  elseif (digits > 2 .and. ((code >= 55296 .and. code <= 57343) .or. code > MAX_CODE)) then
    call fail(p, start, 'bad escape: a surrogate or a value above U+10FFFF')
    return
  endif
  p%ip = p%ip + 2 + digits
  endsubroutine escape_code

  pure subroutine ecma_escape_code(p, in_set, code)
  !< Parse the escape of a single unit of the ECMAScript dialect at p%ip (the backslash) and move after it.
  !<
  !< A surrogate is accepted, as in ECMAScript: U+DC80..U+DCFF is the ill-formed byte 80..FF, the others match nothing. A
  !< high and a low surrogate, each written with four digits, are one character.
  type(parser), intent(inout) :: p      !< Parser.
  logical,      intent(in)    :: in_set !< Inside a class.
  integer(I4P), intent(out)   :: code   !< Code of the unit.
  integer                     :: start  !< Position of the backslash.
  character(len=1)            :: c      !< Character after the backslash.
  integer                     :: close  !< Position of the closing brace.
  integer(I4P)                :: low    !< A low surrogate.
  logical                     :: ok     !< The escape is well formed.

  start = p%ip
  code = 0
  if (p%ip == len(p%pattern)) then
    call fail(p, start, 'bad escape (end of pattern)')
    return
  endif
  c = p%pattern(start+1:start+1)
  ok = .true.
  p%ip = start + 2
  select case (c)
  case ('t')
    code = 9
  case ('n')
    code = 10
  case ('v')
    code = 11
  case ('f')
    code = 12
  case ('r')
    code = 13
  case ('^', '$', BACKSLASH, '.', '*', '+', '?', '(', ')', '[', ']', '{', '}', '|', '/')
    code = ichar(c)
  case ('-')
    ok = in_set
    code = 45
  case ('0')
    if (start + 2 <= len(p%pattern)) ok = verify(p%pattern(start+2:start+2), '0123456789') > 0
  case ('1':'9', 'k')
    call fail(p, start, 'backreferences are not supported')
    return
  case ('c') ! a control character
    ok = start + 2 <= len(p%pattern)
    if (ok) ok = verify(p%pattern(start+2:start+2), 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ') == 0
    if (ok) code = mod(ichar(p%pattern(start+2:start+2)), 32)
    p%ip = start + 3
  case ('x')
    code = hex_value(p%pattern, start + 2, 2)
    ok = code >= 0
    p%ip = start + 4
  case ('u')
    if (p%pattern(start+2:min(start+2, len(p%pattern))) == '{') then
      close = index(p%pattern(start+3:), '}') + start + 2
      ok = close > start + 3
      if (ok) code = hex_value(p%pattern, start + 3, close - start - 3)
      ok = ok .and. code >= 0 .and. code <= MAX_CODE
      p%ip = close + 1
    else
      code = hex_value(p%pattern, start + 2, 4)
      ok = code >= 0
      p%ip = start + 6
      if (code >= 55296 .and. code <= 56319 .and. p%ip + 5 <= len(p%pattern)) then
        if (p%pattern(p%ip:p%ip+1) == BACKSLASH//'u') then
          low = hex_value(p%pattern, p%ip + 2, 4)
          if (low >= 56320 .and. low <= 57343) then
            code = 65536 + (code - 55296) * 1024 + (low - 56320)
            p%ip = p%ip + 6
          endif
        endif
      endif
    endif
  case default
    ok = .false.
  endselect
  if (.not.ok) call fail(p, start, 'bad escape '//BACKSLASH//c)
  endsubroutine ecma_escape_code

  pure function hex_value(text, first, digits) result(value)
  !< Return the value of exactly `digits` hexadecimal digits at first, -1 if they are not there.
  character(len=*), intent(in) :: text   !< Text.
  integer,          intent(in) :: first  !< Position of the first digit.
  integer,          intent(in) :: digits !< Number of digits.
  integer(I4P)                 :: value  !< Value.
  integer                      :: j      !< Counter.
  integer                      :: h      !< Digit value.

  value = -1
  if (first + digits - 1 > len(text)) return
  value = 0
  do j = first, first + digits - 1
    h = index('0123456789abcdef', text(j:j)) - 1
    if (h < 0) h = index('0123456789ABCDEF', text(j:j)) - 1
    if (h < 0) then
      value = -1
      return
    endif
    if (value > 134217727) then
      value = huge(value)
    else
      value = value * 16 + h
    endif
  enddo
  endfunction hex_value

  pure subroutine new_class(p, k)
  !< Open a new class.
  type(parser), intent(inout) :: p !< Parser.
  integer,      intent(out)   :: k !< The class.

  if (p%nclasses == size(p%class_first)) then
    p%class_first = [p%class_first, p%class_first]
    p%class_last = [p%class_last, p%class_last]
    p%class_negated = [p%class_negated, p%class_negated]
    p%class_mask = [p%class_mask, p%class_mask]
  endif
  p%nclasses = p%nclasses + 1
  k = p%nclasses
  p%class_first(k) = p%nranges + 1
  p%class_last(k) = p%nranges
  p%class_negated(k) = .false.
  p%class_mask(k) = 0
  endsubroutine new_class

  pure subroutine add_range(p, first, last)
  !< Add a range of codes to the class being built.
  type(parser), intent(inout) :: p     !< Parser.
  integer(I4P), intent(in)    :: first !< First code.
  integer(I4P), intent(in)    :: last  !< Last code.
  integer(I4P), allocatable   :: grown(:,:) !< Ranges, grown.

  if (p%nranges >= MAX_RANGES) then
    call fail(p, p%ip, 'pattern too large: more than 2000000 ranges in the character sets', RE_LIMIT)
    return
  endif
  if (p%nranges == size(p%ranges, dim=2)) then
    allocate(grown(2, 2 * size(p%ranges, dim=2)))
    grown(:, 1:p%nranges) = p%ranges(:, 1:p%nranges)
    call move_alloc(from=grown, to=p%ranges)
  endif
  p%nranges = p%nranges + 1
  p%ranges(:, p%nranges) = [first, last]
  p%class_last(p%nclasses) = p%nranges
  endsubroutine add_range

  pure subroutine add_escape_class(p, letter, negated)
  !< Add the ranges of `\d`, `\w`, `\s` to the class being built; for `\D`, `\W`, `\S` the complement if negated is not
  !< wanted by the caller (inside brackets), else the plain ranges with negated true.
  type(parser),     intent(inout) :: p       !< Parser.
  character(len=1), intent(in)    :: letter  !< d, D, w, W, s, S.
  logical,          intent(out)   :: negated !< True for D, W, S.

  negated = letter == 'D' .or. letter == 'W' .or. letter == 'S'
  select case (letter)
  case ('d', 'D')
    call add_range(p, 48_I4P, 57_I4P)
  case ('w', 'W')
    call add_range(p, 48_I4P, 57_I4P)
    call add_range(p, 65_I4P, 90_I4P)
    call add_range(p, 95_I4P, 95_I4P)
    call add_range(p, 97_I4P, 122_I4P)
    if (p%ecma .and. p%nocase) then ! they fold to s and k: in \w, and so not in \W
      call add_range(p, 383_I4P, 383_I4P)
      call add_range(p, 8490_I4P, 8490_I4P)
    endif
  case ('s', 'S')
    call add_range(p, 9_I4P, 13_I4P)
    call add_range(p, 32_I4P, 32_I4P)
    if (p%ecma) then ! the space separators (Zs), the line terminators and U+FEFF; not U+0085
      call add_range(p, 160_I4P, 160_I4P)
      call add_range(p, 5760_I4P, 5760_I4P)
      call add_range(p, 8192_I4P, 8202_I4P)
      call add_range(p, 8232_I4P, 8233_I4P)
      call add_range(p, 8239_I4P, 8239_I4P)
      call add_range(p, 8287_I4P, 8287_I4P)
      call add_range(p, 12288_I4P, 12288_I4P)
      call add_range(p, 65279_I4P, 65279_I4P)
    endif
  endselect
  endsubroutine add_escape_class

  pure subroutine add_property(p, negated)
  !< Parse `\p{...}` or `\P{...}` at p%ip (the backslash), move after it and add the sorted ranges of the property to the
  !< class being built.
  !<
  !< The names are those of ECMAScript, letter case included: a general category or a group of them, by its short or long
  !< name, alone or after `General_Category=` or `gc=`; a script after `Script=`, `sc=`, `Script_Extensions=` or `scx=`;
  !< `Any`, `ASCII`, `Assigned` and some binary properties.
  type(parser), intent(inout)   :: p       !< Parser.
  logical,      intent(out)     :: negated !< True for \P, if the caller must take the complement.
  integer                       :: start   !< Position of the backslash.
  integer                       :: close   !< Position of the closing brace.
  integer                       :: equal   !< Position of the equal sign in the expression, 0 if none.
  integer                       :: k       !< Index of a name.
  character(len=:), allocatable :: text    !< The expression between the braces.

  start = p%ip
  negated = p%pattern(start+1:start+1) == 'P'
  close = 0
  if (p%pattern(start+2:min(start+2, len(p%pattern))) == '{') close = index(p%pattern(start+3:), '}')
  if (close == 0) then
    call fail(p, start, 'incomplete escape '//p%pattern(start:start+1)//', write '//p%pattern(start:start+1)//'{...}')
    return
  endif
  close = start + 2 + close
  text = p%pattern(start+3:close-1)
  p%ip = close + 1
  equal = index(text, '=')
  select case (text(1:equal))
  case ('')
    select case (text)
    case ('Any')
      call add_range(p, 0_I4P, int(MAX_CODE, I4P))
      return
    case ('ASCII')
      call add_range(p, 0_I4P, 127_I4P)
      return
    case ('Assigned')
      call add_categories(p, not(GENERAL_CATEGORY_MASKS(name_position('Cn', GENERAL_CATEGORY_NAMES))), negated)
      return
    case ('Alphabetic', 'Alpha')
      call add_ranges(p, ALPHABETIC_RANGES)
      return
    case ('Lowercase', 'Lower')
      call add_ranges(p, LOWERCASE_RANGES)
      return
    case ('Uppercase', 'Upper')
      call add_ranges(p, UPPERCASE_RANGES)
      return
    case ('White_Space', 'space')
      call add_ranges(p, WHITE_SPACE_RANGES)
      return
    case ('ID_Start', 'IDS')
      call add_ranges(p, ID_START_RANGES)
      return
    case ('ID_Continue', 'IDC')
      call add_ranges(p, ID_CONTINUE_RANGES)
      return
    endselect
    k = name_position(text, GENERAL_CATEGORY_NAMES)
    if (k > 0) call add_categories(p, GENERAL_CATEGORY_MASKS(k), negated)
  case ('General_Category=', 'gc=')
    k = name_position(text(equal+1:), GENERAL_CATEGORY_NAMES)
    if (k > 0) call add_categories(p, GENERAL_CATEGORY_MASKS(k), negated)
  case ('Script=', 'sc=', 'Script_Extensions=', 'scx=')
    k = name_position(text(equal+1:), SCRIPT_NAMES)
    if (k > 0) call add_script(p, SCRIPT_NUMBERS(k), extensions=index(text(1:equal), 'x') > 0)
  case default
    k = 0
  endselect
  if (k == 0) call fail(p, start, 'unknown Unicode property '//text)
  endsubroutine add_property

  pure subroutine add_ranges(p, ranges)
  !< Add to the class being built the codepoints of a table of ranges.
  type(parser), intent(inout) :: p           !< Parser.
  integer(I4P), intent(in)    :: ranges(:,:) !< Ranges [first, last].
  integer(I4P), allocatable   :: grown(:,:)  !< Ranges, grown.
  integer                     :: n           !< Number of ranges.

  n = size(ranges, dim=2)
  if (p%nranges + n > MAX_RANGES) then
    call fail(p, p%ip, 'pattern too large: more than 2000000 ranges in the character sets', RE_LIMIT)
    return
  endif
  if (p%nranges + n > size(p%ranges, dim=2)) then
    allocate(grown(2, p%nranges + n + size(p%ranges, dim=2)))
    grown(:, 1:p%nranges) = p%ranges(:, 1:p%nranges)
    call move_alloc(from=grown, to=p%ranges)
  endif
  p%ranges(:, p%nranges+1:p%nranges+n) = ranges
  p%nranges = p%nranges + n
  p%class_last(p%nclasses) = p%nranges
  endsubroutine add_ranges

  pure subroutine add_script(p, script, extensions)
  !< Add to the class being built the codepoints of a script, or those that have it among their Script_Extensions: the
  !< codepoints of the script but those listed in SCRIPT_EXTENSION_RANGES, and the listed ones that have it.
  type(parser), intent(inout) :: p          !< Parser.
  integer(I4P), intent(in)    :: script     !< Number of the script.
  logical,      intent(in)    :: extensions !< Script_Extensions instead of Script.
  integer                     :: r          !< Counter.
  integer                     :: e          !< Counter.
  integer(I4P)                :: first      !< First codepoint of a run.
  integer(I4P)                :: last       !< Last codepoint of a run.

  do r = 1, size(SCRIPT_RUNS)
    if (mod(SCRIPT_RUNS(r), SCRIPT_RADIX) /= script) cycle
    first = SCRIPT_RUNS(r) / SCRIPT_RADIX
    last = MAX_CODE
    if (r < size(SCRIPT_RUNS)) last = SCRIPT_RUNS(r+1) / SCRIPT_RADIX - 1
    if (extensions) then
      do e = 1, size(SCRIPT_EXTENSION_RANGES, dim=2)
        if (SCRIPT_EXTENSION_RANGES(2, e) < first) cycle
        if (SCRIPT_EXTENSION_RANGES(1, e) > last) exit
        if (SCRIPT_EXTENSION_RANGES(1, e) > first) call add_range(p, first, SCRIPT_EXTENSION_RANGES(1, e) - 1)
        first = SCRIPT_EXTENSION_RANGES(2, e) + 1
      enddo
    endif
    if (first <= last) call add_range(p, first, last)
  enddo
  if (extensions) then
    do e = 1, size(SCRIPT_EXTENSIONS, dim=2)
      if (SCRIPT_EXTENSIONS(3, e) == script) call add_range(p, SCRIPT_EXTENSIONS(1, e), SCRIPT_EXTENSIONS(2, e))
    enddo
  endif
  endsubroutine add_script

  pure subroutine add_categories(p, mask, negated)
  !< Add to the class being built the codepoints of the general categories whose bit is set in the mask.
  !<
  !< The class keeps the mask, and [[in_class]] looks at the category of a character: they would be hundreds of ranges. The
  !< complement is that of the mask, because every code has a category. With flag i the other cases of the members must be
  !< added, and for that the ranges are needed.
  type(parser), intent(inout) :: p     !< Parser.
  integer(I4P), intent(in)    :: mask  !< Categories.
  logical,      intent(inout) :: negated !< The complement is wanted: false on exit if it was taken here.
  integer                     :: r     !< Counter.
  integer(I4P)                :: first !< First codepoint of a run.
  integer(I4P)                :: last  !< Last codepoint of a run.

  if (.not.p%nocase) then
    p%class_mask(p%nclasses) = ior(p%class_mask(p%nclasses), merge(not(mask), mask, negated))
    negated = .false.
    return
  endif
  do r = 1, size(GENERAL_CATEGORY_RUNS)
    if (.not.btest(mask, mod(GENERAL_CATEGORY_RUNS(r), GC_RADIX))) cycle
    first = GENERAL_CATEGORY_RUNS(r) / GC_RADIX
    last = MAX_CODE
    if (r < size(GENERAL_CATEGORY_RUNS)) last = GENERAL_CATEGORY_RUNS(r+1) / GC_RADIX - 1
    call add_range(p, first, last)
  enddo
  endsubroutine add_categories

  pure function name_position(name, names) result(k)
  !< Return the position of a name in a list of names padded with blanks, 0 if it is not there.
  character(len=*), intent(in) :: name     !< Name.
  character(len=*), intent(in) :: names(:) !< Names.
  integer                      :: k        !< Position.

  do k = 1, size(names)
    if (names(k) == name .and. len_trim(names(k)) == len(name)) return
  enddo
  k = 0
  endfunction name_position

  pure subroutine add_complement(p, first)
  !< Replace the ranges of the class from the range `first` on with their complement in [0, MAX_CODE].
  type(parser), intent(inout) :: p     !< Parser.
  integer,      intent(in)    :: first !< First range to complement.
  integer(I4P), allocatable   :: old(:,:) !< The ranges to complement.
  integer(I4P)                :: next  !< First code not yet covered.
  integer                     :: r     !< Counter.

  call normalize_ranges(p, first)
  old = p%ranges(:, first:p%nranges)
  p%nranges = first - 1
  p%class_last(p%nclasses) = p%nranges
  next = 0
  do r = 1, size(old, dim=2)
    if (old(1, r) > next) call add_range(p, next, old(1, r) - 1)
    next = old(2, r) + 1
  enddo
  if (next <= MAX_CODE) call add_range(p, next, int(MAX_CODE, I4P))
  endsubroutine add_complement

  pure subroutine close_class(p, k)
  !< Finish the class k: with flag i, add the other case of the letters it holds, ASCII only in the Python dialect; then
  !< sort and merge its ranges.
  type(parser), intent(inout) :: p !< Parser.
  integer,      intent(in)    :: k !< The class.
  integer                     :: r !< Counter.
  integer(I4P)                :: lo !< First code of an overlap.
  integer(I4P)                :: hi !< Last code of an overlap.

  if (p%nocase .and. p%ecma) then
    call add_foldings(p, k, from_source=.true.)
    call add_foldings(p, k, from_source=.false.)
  elseif (p%nocase) then
    do r = p%class_first(k), p%class_last(k)
      lo = max(p%ranges(1, r), 65_I4P)
      hi = min(p%ranges(2, r), 90_I4P)
      if (lo <= hi) call add_range(p, lo + 32, hi + 32)
      lo = max(p%ranges(1, r), 97_I4P)
      hi = min(p%ranges(2, r), 122_I4P)
      if (lo <= hi) call add_range(p, lo - 32, hi - 32)
    enddo
  endif
  call normalize_ranges(p, p%class_first(k))
  endsubroutine close_class

  pure subroutine add_foldings(p, k, from_source)
  !< Add to the class k the folding of each codepoint it holds (from_source), or each codepoint whose folding it holds:
  !< one pass of each, in this order, adds all the other cases, because a folding folds to itself.
  type(parser), intent(inout) :: p           !< Parser.
  integer,      intent(in)    :: k           !< The class.
  logical,      intent(in)    :: from_source !< Add the foldings of the members, else the members' sources.
  integer(I4P), allocatable   :: members(:,:) !< Ranges of the class, sorted and disjoint.

  call normalize_ranges(p, p%class_first(k))
  members = p%ranges(:, p%class_first(k):p%class_last(k))
  call add_run_foldings(p, members, CASE_FOLD_RUNS, from_source)
  call add_run_foldings(p, members, CASE_FOLD_SIMPLE, from_source)
  endsubroutine add_foldings

  pure subroutine add_run_foldings(p, members, runs, from_source)
  !< Add the foldings, or the sources, of a table of runs (see [[add_foldings]]).
  type(parser), intent(inout) :: p           !< Parser.
  integer(I4P), intent(in)    :: members(:,:) !< Ranges of the class, sorted and disjoint.
  integer(I4P), intent(in)    :: runs(:,:)   !< Simple foldings: runs [first, last, stride, delta].
  logical,      intent(in)    :: from_source !< Add the foldings of the members, else the members' sources.
  integer(I4P)                :: source      !< A codepoint with a folding.
  integer(I4P)                :: folded      !< Its folding.
  integer                     :: r           !< Counter.

  do r = 1, size(runs, dim=2)
    do source = runs(1, r), runs(2, r), runs(3, r)
      folded = source + runs(4, r)
      if (from_source) then
        if (in_ranges(source, members)) call add_range(p, folded, folded)
      else
        if (in_ranges(folded, members)) call add_range(p, source, source)
      endif
    enddo
  enddo
  endsubroutine add_run_foldings

  pure function has_cases(code) result(cased)
  !< Return true if other codepoints have the same simple case folding.
  integer(I4P), intent(in) :: code  !< Codepoint.
  logical                  :: cased !< True if so.
  integer                  :: r     !< Counter.

  cased = simple_case_fold(code) /= code
  do r = 1, size(CASE_FOLD_RUNS, dim=2)
    if (cased) return
    cased = code >= CASE_FOLD_RUNS(1, r) + CASE_FOLD_RUNS(4, r) .and. code <= CASE_FOLD_RUNS(2, r) + CASE_FOLD_RUNS(4, r)
    if (cased) cased = mod(code - CASE_FOLD_RUNS(1, r) - CASE_FOLD_RUNS(4, r), CASE_FOLD_RUNS(3, r)) == 0
  enddo
  do r = 1, size(CASE_FOLD_SIMPLE, dim=2)
    if (cased) return
    cased = code >= CASE_FOLD_SIMPLE(1, r) + CASE_FOLD_SIMPLE(4, r) .and. &
            code <= CASE_FOLD_SIMPLE(2, r) + CASE_FOLD_SIMPLE(4, r)
  enddo
  endfunction has_cases

  pure subroutine parse_class(p, node)
  !< Parse a class `[...]`: `^` negates it, a `]` first is a literal (in ECMAScript it closes an empty class), a `-` first
  !< or last is a literal, ranges `a-z`, escapes as outside plus `\b` (backspace), and the class escapes `\d \w \s \D \W
  !< \S`, `\p{...} \P{...}` in ECMAScript.
  type(parser), intent(inout) :: p      !< Parser.
  integer,      intent(out)   :: node   !< The node.
  integer                     :: k      !< The class.
  integer                     :: open   !< Position of the `[`.
  integer(I4P)                :: lo     !< First code of an item.
  integer(I4P)                :: hi     !< Last code of a range.
  logical                     :: is_set !< The item is a class escape.
  logical                     :: hi_set !< The end of a range is a class escape.
  logical                     :: first_item !< The next item is the first one.
  integer                     :: item_start !< Position of an item.

  node = 0
  open = p%ip
  p%ip = p%ip + 1
  call new_class(p, k)
  if (p%ip <= len(p%pattern)) then
    if (p%pattern(p%ip:p%ip) == '^') then
      p%class_negated(k) = .true.
      p%ip = p%ip + 1
    endif
  endif
  first_item = .true.
  do
    if (p%ip > len(p%pattern)) then
      call fail(p, open, 'unterminated character set')
      return
    endif
    if (p%pattern(p%ip:p%ip) == ']' .and. (p%ecma .or. .not.first_item)) exit
    first_item = .false.
    item_start = p%ip
    call class_item(p, lo, is_set)
    if (p%error /= 0) return
    if (is_set) then
      if (p%ecma .and. p%ip + 1 <= len(p%pattern)) then
        if (p%pattern(p%ip:p%ip) == '-' .and. p%pattern(p%ip+1:p%ip+1) /= ']') then
          call fail(p, item_start, 'bad character range')
          return
        endif
      endif
      cycle
    endif
    hi = lo
    if (p%ip + 1 <= len(p%pattern)) then
      if (p%pattern(p%ip:p%ip) == '-' .and. p%pattern(p%ip+1:p%ip+1) /= ']') then
        p%ip = p%ip + 1
        call class_item(p, hi, hi_set)
        if (p%error /= 0) return
        if (hi_set .or. hi < lo) then
          call fail(p, item_start, 'bad character range')
          return
        endif
      endif
    endif
    call add_range(p, lo, hi)
  enddo
  p%ip = p%ip + 1 ! the ']'
  call close_class(p, k)
  call new_node(p, node, N_CLASS, k)
  endsubroutine parse_class

  pure subroutine class_item(p, code, is_set)
  !< Parse an item of a class: a unit, an escape or a class escape (whose ranges are added at once).
  type(parser), intent(inout) :: p      !< Parser.
  integer(I4P), intent(out)   :: code   !< Code of the unit.
  logical,      intent(out)   :: is_set !< The item was a class escape.
  integer                     :: n      !< Length of a unit.
  integer                     :: first  !< First range of a negated class escape.
  logical                     :: neg    !< The class escape is negated.

  is_set = .false.
  code = 0
  if (p%pattern(p%ip:p%ip) /= BACKSLASH) then
    call utf8_decode(p%pattern, p%ip, code, n)
    if (code < 0) code = BYTE_BASE - code
    p%ip = p%ip + n
    return
  endif
  if (p%ip == len(p%pattern)) then
    call fail(p, p%ip, 'bad escape (end of pattern)')
    return
  endif
  select case (p%pattern(p%ip+1:p%ip+1))
  case ('d', 'D', 'w', 'W', 's', 'S')
    is_set = .true.
    first = p%nranges + 1
    call add_escape_class(p, p%pattern(p%ip+1:p%ip+1), neg)
    if (neg) call add_complement(p, first)
    p%ip = p%ip + 2
  case ('p', 'P')
    if (.not.p%ecma) then
      call fail(p, p%ip, 'bad escape '//BACKSLASH//p%pattern(p%ip+1:p%ip+1))
      return
    endif
    is_set = .true.
    first = p%nranges + 1
    call add_property(p, neg)
    if (neg .and. p%error == 0) call add_complement(p, first)
  case ('b')
    code = 8
    p%ip = p%ip + 2
  case ('A', 'B', 'z', 'Z')
    call fail(p, p%ip, 'bad escape '//BACKSLASH//p%pattern(p%ip+1:p%ip+1)//' in a character set')
  case default
    if (p%ecma) then
      call ecma_escape_code(p, in_set=.true., code=code)
    else
      call escape_code(p, code)
    endif
  endselect
  endsubroutine class_item

  pure subroutine normalize_ranges(p, first)
  !< Sort the ranges of the last class from the range `first` on, and merge the overlapping and the adjacent ones, as
  !< [[in_class]] needs: a bottom-up merge sort, O(n log n), skipped if they are already sorted.
  type(parser), intent(inout) :: p         !< Parser.
  integer,      intent(in)    :: first     !< First range to sort.
  integer(I4P), allocatable   :: from(:,:) !< Ranges being merged.
  integer(I4P), allocatable   :: to(:,:)   !< Ranges merged.
  integer                     :: n         !< Number of ranges.
  integer                     :: width     !< Length of the sorted runs.
  integer                     :: left      !< First range of a pair of runs.
  integer                     :: middle    !< First range of the second run.
  integer                     :: right     !< First range after the second run.
  integer                     :: i         !< Counter in the first run.
  integer                     :: j         !< Counter in the second run.
  integer                     :: o         !< Counter of the ranges written.
  logical                     :: take_left !< The next range comes from the first run.

  n = p%nranges - first + 1
  if (n < 2) return
  from = p%ranges(:, first:p%nranges)
  if (any(from(1, 2:n) < from(1, 1:n-1))) then
    allocate(to(2, n))
    width = 1
    do while (width < n)
      do left = 1, n, 2 * width
        middle = min(left + width, n + 1)
        right = min(left + 2 * width, n + 1)
        i = left
        j = middle
        do o = left, right - 1
          take_left = i < middle
          if (take_left .and. j < right) take_left = from(1, i) <= from(1, j)
          if (take_left) then
            to(:, o) = from(:, i)
            i = i + 1
          else
            to(:, o) = from(:, j)
            j = j + 1
          endif
        enddo
      enddo
      from = to
      width = 2 * width
    enddo
  endif
  o = 1
  do i = 2, n
    if (from(1, i) <= from(2, o) + 1) then
      from(2, o) = max(from(2, o), from(2, i))
    else
      o = o + 1
      from(:, o) = from(:, i)
    endif
  enddo
  p%ranges(:, first:first+o-1) = from(:, 1:o)
  p%nranges = first + o - 1
  p%class_last(p%nclasses) = p%nranges
  endsubroutine normalize_ranges

  ! compiler
  pure subroutine emit(p, op, a1, a2, a3)
  !< Append an instruction to the program.
  type(parser), intent(inout)        :: p  !< Parser.
  integer,      intent(in)           :: op !< Instruction.
  integer,      intent(in), optional :: a1 !< First argument.
  integer,      intent(in), optional :: a2 !< Second argument.
  integer,      intent(in), optional :: a3 !< Third argument.

  if (p%error /= 0) return
  if (p%npc >= MAX_PROGRAM) then
    call fail(p, 1, 'pattern too large: more than 100000 instructions', RE_LIMIT)
    return
  endif
  if (p%npc == size(p%op)) then
    p%op = [p%op, p%op]
    p%arg1 = [p%arg1, p%arg1]
    p%arg2 = [p%arg2, p%arg2]
    p%arg3 = [p%arg3, p%arg3]
  endif
  p%npc = p%npc + 1
  p%op(p%npc) = op
  p%arg1(p%npc) = 0 ; if (present(a1)) p%arg1(p%npc) = a1
  p%arg2(p%npc) = 0 ; if (present(a2)) p%arg2(p%npc) = a2
  p%arg3(p%npc) = 0 ; if (present(a3)) p%arg3(p%npc) = a3
  endsubroutine emit

  pure recursive function needed(p, node) result(byte)
  !< Return an ASCII byte that every match of the node contains, the last one of a concatenation, -1 if none is found.
  !<
  !< What is in a lookahead does not count: it is not in the match, so the searches of [[regex:finditer]] could each read
  !< the subject up to it again. A byte of the match is instead found before the match ends, and read once.
  type(parser), intent(in) :: p    !< Parser.
  integer,      intent(in) :: node !< The node.
  integer                  :: byte !< The byte, or -1.
  integer                  :: c    !< Child.
  integer                  :: last !< Byte of a child.

  byte = -1
  select case (p%kind(node))
  case (N_LIT)
    if (p%val1(node) > 127) return
    if (p%nocase .and. ior(p%val1(node), 32) >= 97 .and. ior(p%val1(node), 32) <= 122) return ! a letter has two cases
    byte = p%val1(node)
  case (N_GROUP)
    byte = needed(p, p%child(node))
  case (N_REPEAT)
    if (p%val1(node) > 0) byte = needed(p, p%child(node))
  case (N_CAT)
    c = p%child(node)
    do while (c /= 0)
      last = needed(p, c)
      if (last >= 0) byte = last
      c = p%sibling(c)
    enddo
  endselect
  endfunction needed

  pure recursive function nullable(p, node) result(empty)
  !< Return true if the node can match the empty string.
  type(parser), intent(in) :: p     !< Parser.
  integer,      intent(in) :: node  !< The node.
  logical                  :: empty !< True if it can match empty.
  integer                  :: c     !< Child.

  select case (p%kind(node))
  case (N_EMPTY, N_ASSERT, N_LOOK)
    empty = .true.
  case (N_LIT, N_ANY, N_CLASS)
    empty = .false.
  case (N_GROUP)
    empty = nullable(p, p%child(node))
  case (N_REPEAT)
    empty = p%val1(node) == 0
    if (.not.empty) empty = nullable(p, p%child(node))
  case (N_CAT)
    empty = .true.
    c = p%child(node)
    do while (c /= 0)
      if (.not.nullable(p, c)) then
        empty = .false.
        return
      endif
      c = p%sibling(c)
    enddo
  case (N_ALT)
    empty = .false.
    c = p%child(node)
    do while (c /= 0)
      if (nullable(p, c)) then
        empty = .true.
        return
      endif
      c = p%sibling(c)
    enddo
  case default
    empty = .true.
  endselect
  endfunction nullable

  pure subroutine compile_look(p, l)
  !< Compile the programs of a lookahead: the body reversed, for [[find_looks]], and the body, for [[find_look_groups]].
  type(parser), intent(inout) :: p !< Parser.
  integer,      intent(in)    :: l !< The lookahead.

  p%look(LOOK_BACK, l) = p%npc + 1
  p%reversed = .true.
  call compile_node(p, p%look(LOOK_BODY, l))
  call emit(p, OP_MATCH)
  p%reversed = .false.
  if (p%look(LOOK_AHEAD, l) == 0) return
  p%look(LOOK_AHEAD, l) = p%npc + 1
  call compile_node(p, p%look(LOOK_BODY, l))
  call emit(p, OP_MATCH)
  endsubroutine compile_look

  pure recursive subroutine compile_node(p, node)
  !< Compile a node into the program.
  type(parser), intent(inout) :: p      !< Parser.
  integer,      intent(in)    :: node   !< The node.
  integer                     :: c      !< Child.
  integer                     :: k      !< Counter.
  integer, allocatable        :: jumps(:) !< Jumps to the end of an alternation.
  integer, allocatable        :: children(:) !< Children of a concatenation to reverse.
  integer                     :: split  !< A split to patch.
  integer                     :: head   !< Head of a loop.
  integer                     :: reg    !< Register of a loop.
  integer                     :: check  !< Check at the end of the first copy of a loop body.
  integer                     :: head2  !< Head of the second copy of a loop body.
  integer                     :: nopt   !< Optional copies of a bounded repeat.
  integer, allocatable        :: exits(:) !< Splits to patch to the end of a bounded repeat.

  if (p%error /= 0) return
  select case (p%kind(node))
  case (N_EMPTY)
  case (N_LIT)
    if (p%ecma .and. p%nocase) then
      if (has_cases(int(p%val1(node), I4P))) then
        call emit(p, OP_CHARU, int(simple_case_fold(int(p%val1(node), I4P))))
      else
        call emit(p, OP_CHAR, p%val1(node))
      endif
    elseif (p%nocase .and. ((p%val1(node) >= 65 .and. p%val1(node) <= 90) .or. (p%val1(node) >= 97 .and. p%val1(node) <= 122))) &
      then
      call emit(p, OP_CHARI, int(fold(int(p%val1(node), I4P))))
    else
      call emit(p, OP_CHAR, p%val1(node))
    endif
  case (N_ANY)
    call emit(p, merge(OP_ANYNL, merge(OP_ANYLT, OP_ANY, p%ecma), p%dotall))
  case (N_CLASS)
    call emit(p, OP_CLASS, p%val1(node))
  case (N_ASSERT)
    call emit(p, OP_ASSERT, p%val1(node))
  case (N_LOOK)
    k = 0
    if (p%look(LOOK_AHEAD, p%val1(node)) > 0) k = 2 * (p%ngroups + 1) + p%val1(node)
    call emit(p, OP_LOOK, p%val1(node), p%val2(node), k)
  case (N_GROUP)
    if (p%val1(node) > 0 .and. .not.p%reversed) call emit(p, OP_SAVE, 2 * p%val1(node))
    call compile_node(p, p%child(node))
    if (p%val1(node) > 0 .and. .not.p%reversed) call emit(p, OP_SAVE, 2 * p%val1(node) + 1)
  case (N_CAT)
    allocate(children(0))
    c = p%child(node)
    do while (c /= 0)
      if (p%reversed) then
        children = [children, c]
      else
        call compile_node(p, c)
      endif
      c = p%sibling(c)
    enddo
    do k = size(children), 1, -1
      call compile_node(p, children(k))
    enddo
  case (N_ALT)
    allocate(jumps(0))
    c = p%child(node)
    do while (c /= 0)
      if (p%sibling(c) /= 0) then
        call emit(p, OP_SPLIT)
        split = p%npc
        call compile_node(p, c)
        call emit(p, OP_JMP)
        jumps = [jumps, p%npc]
        if (p%error /= 0) return
        p%arg1(split) = split + 1
        p%arg2(split) = p%npc + 1
      else
        call compile_node(p, c)
      endif
      c = p%sibling(c)
    enddo
    if (p%error /= 0) return
    do k = 1, size(jumps)
      p%arg1(jumps(k)) = p%npc + 1
    enddo
  case (N_REPEAT)
    if (p%ecma) then
      call compile_ecma_repeat(p, node)
      return
    endif
    c = p%child(node)
    do k = 1, p%val1(node)
      call compile_node(p, c)
    enddo
    if (p%val2(node) < 0 .and. .not.nullable(p, c)) then ! a loop: head: split body, exit; body; jmp head
      call emit(p, OP_SPLIT)
      head = p%npc
      call compile_node(p, c)
      call emit(p, OP_JMP, head)
      if (p%error /= 0) return
      call set_split(p, head, head + 1, p%npc + 1, p%val3(node) == 1)
    elseif (p%val2(node) < 0) then
      ! a loop whose body can match empty: an empty iteration ends it, keeping its captures, as Python does. The body is
      ! compiled twice and the iterations alternate between the copies: the end of an iteration and the end of the empty
      ! one after it, at the same position, are then different instructions, so the VM does not merge them
      reg = 2 * (p%ngroups + 1) + p%nregs
      p%nregs = p%nregs + 1
      call emit(p, OP_SPLIT)
      head = p%npc
      call emit(p, OP_MARK, reg)
      call compile_node(p, c)
      call emit(p, OP_CHECK, reg)
      check = p%npc
      call emit(p, OP_SPLIT)
      head2 = p%npc
      call emit(p, OP_MARK, reg)
      call compile_node(p, c)
      call emit(p, OP_CHECK, reg, 0, head)
      if (p%error /= 0) return
      p%arg2(check) = p%npc + 1
      p%arg3(check) = head2
      p%arg2(p%npc) = p%npc + 1
      call set_split(p, head, head + 1, p%npc + 1, p%val3(node) == 1)
      call set_split(p, head2, head2 + 1, p%npc + 1, p%val3(node) == 1)
    else ! (max - min) nested optional copies, all exiting to the end
      nopt = p%val2(node) - p%val1(node)
      allocate(exits(nopt))
      do k = 1, nopt
        call emit(p, OP_SPLIT)
        exits(k) = p%npc
        call compile_node(p, c)
      enddo
      if (p%error /= 0) return
      do k = 1, nopt
        call set_split(p, exits(k), exits(k) + 1, p%npc + 1, p%val3(node) == 1)
      enddo
    endif
  endselect
  endsubroutine compile_node

  pure recursive subroutine compile_ecma_repeat(p, node)
  !< Compile a repetition of the ECMAScript dialect: the groups of the body are cleared at each iteration, and an iteration
  !< beyond the minimum that matches empty is refused (see [[add_thread]]).
  type(parser), intent(inout) :: p        !< Parser.
  integer,      intent(in)    :: node     !< The node.
  integer                     :: c        !< Child.
  integer                     :: k        !< Counter.
  integer                     :: first    !< First group of the body.
  integer                     :: last     !< Last group of the body.
  integer                     :: look1    !< First lookahead of the body.
  integer                     :: look2    !< Last lookahead of the body.
  integer                     :: nopt     !< Copies of the body after the minimum ones.
  integer, allocatable        :: exits(:) !< Splits to patch to the end.
  logical                     :: empty    !< The body can match empty.
  logical                     :: loop     !< There is no maximum.

  c = p%child(node)
  empty = nullable(p, c) .and. .not.p%reversed ! only what matches counts there, not in how many iterations
  first = MAX_GROUPS + 1
  last = 0
  look1 = MAX_LOOKS + 1
  look2 = 0
  if (.not.p%reversed) then
    call number_range(p, c, N_GROUP, first, last)
    if (last >= first) call number_range(p, c, N_LOOK, look1, look2)
  endif
  do k = 1, p%val1(node)
    if (k > 1) call reset_groups(p, first, last, look1, look2)
    call compile_node(p, c)
  enddo
  loop = p%val2(node) < 0
  nopt = 1
  if (.not.loop) nopt = p%val2(node) - p%val1(node)
  allocate(exits(nopt))
  do k = 1, nopt
    call emit(p, OP_SPLIT)
    exits(k) = p%npc
    if (empty) call emit(p, OP_ENTER)
    call reset_groups(p, first, last, look1, look2)
    call compile_node(p, c)
    if (empty) call emit(p, OP_LEAVE)
  enddo
  if (loop) call emit(p, OP_JMP, exits(1))
  if (p%error /= 0) return
  do k = 1, nopt
    call set_split(p, exits(k), exits(k) + 1, p%npc + 1, p%val3(node) == 1)
  enddo
  endsubroutine compile_ecma_repeat

  pure subroutine reset_groups(p, first, last, look1, look2)
  !< Clear the slots of the groups of an iteration, and of its lookaheads: a group in one not reached is cleared too.
  type(parser), intent(inout) :: p     !< Parser.
  integer,      intent(in)    :: first !< First group.
  integer,      intent(in)    :: last  !< Last group, less than first if there is none.
  integer,      intent(in)    :: look1 !< First lookahead.
  integer,      intent(in)    :: look2 !< Last lookahead, less than the first if there is none.

  if (last >= first) call emit(p, OP_RESET, 2 * first, 2 * last + 1)
  if (look2 >= look1) call emit(p, OP_RESET, 2 * (p%ngroups + 1) + look1 - 1, 2 * (p%ngroups + 1) + look2 - 1)
  endsubroutine reset_groups

  pure recursive subroutine number_range(p, node, kind, first, last)
  !< Extend the range first..last to the capturing groups, or to the lookaheads, in a node: both are numbered in the order
  !< of the pattern.
  type(parser), intent(in)    :: p     !< Parser.
  integer,      intent(in)    :: node  !< The node.
  integer,      intent(in)    :: kind  !< N_GROUP or N_LOOK.
  integer,      intent(inout) :: first !< First number.
  integer,      intent(inout) :: last  !< Last number.
  integer                     :: c     !< Child.

  if (p%kind(node) == kind .and. p%val1(node) > 0) then
    first = min(first, p%val1(node))
    last = max(last, p%val1(node))
  endif
  c = p%child(node)
  do while (c /= 0)
    call number_range(p, c, kind, first, last)
    c = p%sibling(c)
  enddo
  endsubroutine number_range

  pure subroutine set_split(p, pc, body, out, greedy)
  !< Set the targets of a split: the body first if greedy, the exit first if lazy.
  type(parser), intent(inout) :: p      !< Parser.
  integer,      intent(in)    :: pc     !< The split.
  integer,      intent(in)    :: body   !< The body.
  integer,      intent(in)    :: out    !< The exit.
  logical,      intent(in)    :: greedy !< Greedy.

  if (greedy) then
    p%arg1(pc) = body
    p%arg2(pc) = out
  else
    p%arg1(pc) = out
    p%arg2(pc) = body
  endif
  endsubroutine set_split

  pure function itoa(n) result(text)
  !< Return an integer as text.
  integer, intent(in)           :: n    !< Integer.
  character(len=:), allocatable :: text !< Text.
  character(len=12)             :: buffer !< Buffer.

  write(buffer, '(i0)') n
  text = trim(buffer)
  endfunction itoa
endmodule stringifor_regex

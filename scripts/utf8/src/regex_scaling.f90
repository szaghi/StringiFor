!< ReDoS and scaling check of the regular expressions (issue #51, step 10.9), built by scripts/utf8/build.sh.
!<
!< Times patterns that take exponential time in a backtracking engine, on subjects of n = 10**3 .. 10**5 bytes that
!< they do not match, and prints the time per byte. The Pike VM is linear in the subject: the time per byte stays about
!< constant. Exits with status 1 if, for some pattern, the largest time per byte is more than 4 times the smallest, or
!< if one search of 10**5 bytes takes more than 2 seconds. Then compares a class of 600 disjoint ranges with one of 6
!< (issue #56, step 1.1): the ranges are searched by bisection, so it may cost at most 2 times as much per byte.
!< The patterns with lookaheads are of step 5.1: each lookahead costs one more pass over the subject.
!< The patterns end with a set, not with a letter: a search without the letter that every match needs would not run the VM.
!< Then the start optimisations (issue #57), on 10**5 bytes that do not match, each with its largest time.
!< Last, `test`, which does not track the groups, must be faster than `search` (step 1.2).
program regex_scaling
use, intrinsic :: iso_fortran_env, only : int64, output_unit, real64
use stringifor, only : from_codepoints, RE_ECMASCRIPT, regex, regex_match, string
implicit none
character(len=1),  parameter :: BS = achar(92) !< Backslash (nvfortran reads backslash escapes in literals).
character(len=16), parameter :: PATTERNS(5) = [character(len=16) :: '(a*)*[bc]', '(a|aa)*[bc]', '(a+a+)+[bc]', '(a|a)*[bc]', &
                                                '('//BS//'w+'//BS//'s?)*[!][xy]'] !< Exponential for a backtracking engine.
character(len=24), parameter :: ECMA_PATTERNS(10) = [character(len=24) :: '(a*)*[bc]', '(?:(a)|b)*[cd]', '(a|)*[bc]', &
                                                      '(a?)*?[bc]', &
                                                      '(?:a|())*[bc]', '(((a*)*)*)*[bc]', '^(?=.*b)(?=.*c)(a*)*$', &
                                                      '(?:a(?=.*b))*[cd]', '(?=(a*)*b)', &
                                                      '(?:a(?=.*!(?!b)))*[cd]'] !< For ECMAScript.
character(len=16), parameter :: START_PATTERNS(6) = [character(len=16) :: '^[b-z]+$', '^(?:a|b)$|^c$', 'foo', &
                                                      '[fg][op]', '(a*)*b', '[a-z]+x'] !< Start optimisations.
real(real64),      parameter :: START_LIMITS(6) = [1._real64, 1._real64, 50._real64, 100._real64, &
                                                50._real64, 50._real64] !< Largest times (us).
integer,           parameter :: SIZES(3) = [1000, 10000, 100000]
real(real64)                 :: per_byte(3) !< Time per byte (ns) for each size.
real(real64)                 :: seconds     !< Time of one search.
integer                      :: k           !< Pattern counter.
integer                      :: s           !< Size counter.
integer                      :: status      !< Exit status.
real(real64)                 :: few         !< Time per byte (ns) of a class of 6 ranges.
real(real64)                 :: yes_no      !< Time per byte (ns) of a search by test, which does not track the groups.
real(real64)                 :: searched    !< Time per byte (ns) of the same search by search.
real(real64)                 :: many        !< Time per byte (ns) of a class of 600 ranges.

status = 0
write(output_unit, '(a)') 'pattern,bytes,ns_per_byte'
do k = 1, size(PATTERNS)
  do s = 1, size(SIZES)
    seconds = best_time(trim(PATTERNS(k)), SIZES(s))
    per_byte(s) = seconds / SIZES(s) * 1.e9_real64
    write(output_unit, '(a,",",i0,",",f10.3)') trim(PATTERNS(k)), SIZES(s), per_byte(s)
  enddo
  if (maxval(per_byte) > 4 * minval(per_byte) .or. seconds > 2._real64) then
    write(output_unit, '(a)') 'regex_scaling: '//trim(PATTERNS(k))//' is not linear in the subject'
    status = 1
  endif
enddo
do k = 1, size(ECMA_PATTERNS)
  do s = 1, size(SIZES)
    seconds = best_time(trim(ECMA_PATTERNS(k)), SIZES(s), dialect=RE_ECMASCRIPT)
    per_byte(s) = seconds / SIZES(s) * 1.e9_real64
    write(output_unit, '(a,",",i0,",",f10.3)') trim(ECMA_PATTERNS(k))//' ecma', SIZES(s), per_byte(s)
  enddo
  if (maxval(per_byte) > 4 * minval(per_byte) .or. seconds > 2._real64) then
    write(output_unit, '(a)') 'regex_scaling: '//trim(ECMA_PATTERNS(k))//' is not linear in the subject'
    status = 1
  endif
enddo
few = best_time(ranges_class(6), SIZES(3)) / SIZES(3) * 1.e9_real64
many = best_time(ranges_class(600), SIZES(3)) / SIZES(3) * 1.e9_real64
write(output_unit, '(a,",",i0,",",f10.3)') 'class of 6 ranges', SIZES(3), few
write(output_unit, '(a,",",i0,",",f10.3)') 'class of 600 ranges', SIZES(3), many
if (many > 2 * few) then
  write(output_unit, '(a)') 'regex_scaling: the time to test a class grows too fast with its ranges'
  status = 1
endif
yes_no = best_time(trim(PATTERNS(5)), SIZES(3), by_test=.true.) / SIZES(3) * 1.e9_real64
searched = best_time(trim(PATTERNS(5)), SIZES(3)) / SIZES(3) * 1.e9_real64
write(output_unit, '(a,",",i0,",",f10.3)') trim(PATTERNS(5))//' by test', SIZES(3), yes_no
if (yes_no >= searched) then
  write(output_unit, '(a)') 'regex_scaling: test is not faster than search'
  status = 1
endif
do k = 1, size(START_PATTERNS)
  searched = best_time(trim(START_PATTERNS(k)), SIZES(3), by_test=.true.) * 1.e6_real64
  write(output_unit, '(a,",",i0,",",f10.3)') trim(START_PATTERNS(k))//' (us)', SIZES(3), searched
  if (searched > START_LIMITS(k)) then
    write(output_unit, '(a)') 'regex_scaling: '//trim(START_PATTERNS(k))//' reads more than it needs'
    status = 1
  endif
enddo
do s = 2, 3 ! the byte that every match needs is looked for at each search: the time stays linear
  per_byte(s) = all_time('a.*?b', SIZES(s)) / SIZES(s) * 1.e9_real64
  write(output_unit, '(a,",",i0,",",f10.3)') 'a.*?b by finditer', SIZES(s), per_byte(s)
enddo
if (per_byte(3) > 2 * per_byte(2)) then
  write(output_unit, '(a)') 'regex_scaling: finditer is not linear in the subject'
  status = 1
endif
if (status /= 0) error stop 1

contains
  function ranges_class(n) result(pattern)
  !< Return the pattern `[...]+[bc]`, a class of n disjoint ranges: the letter a, then every other ideograph from U+4E00.
  integer, intent(in)           :: n       !< Ranges.
  character(len=:), allocatable :: pattern !< Pattern.
  integer                       :: i       !< Counter.
  type(string)                  :: unit    !< A character.

  pattern = '[a'
  do i = 1, n - 1
    unit = from_codepoints([19968 + 2 * i])
    pattern = pattern//unit%chars()
  enddo
  pattern = pattern//']+[bc]'
  endfunction ranges_class

  function all_time(pattern, n) result(best)
  !< Best of 3 times of finding all the matches of the pattern in n bytes 'abab...' (s).
  character(len=*), intent(in)   :: pattern !< Pattern.
  integer,          intent(in)   :: n       !< Bytes.
  real(real64)                   :: best    !< Time (s).
  type(regex)                    :: re      !< The regex.
  type(regex_match), allocatable :: m(:)    !< Matches.
  integer(int64)                 :: t0      !< Start.
  integer(int64)                 :: t1      !< End.
  integer(int64)                 :: rate    !< Clock rate.
  integer                        :: r       !< Repetition.

  call re%compile(pattern)
  best = huge(1._real64)
  do r = 1, 3
    call system_clock(t0, rate)
    m = re%finditer(repeat('ab', n / 2))
    call system_clock(t1)
    best = min(best, real(t1 - t0, real64) / real(rate, real64))
  enddo
  if (size(m) /= n / 2) error stop 'regex_scaling: wrong number of matches'
  endfunction all_time

  function best_time(pattern, n, by_test, dialect) result(best)
  !< Best of 3 times of searching the pattern in n bytes 'a...a!', which it does not match (s).
  character(len=*), intent(in) :: pattern !< Pattern.
  integer,          intent(in) :: n       !< Bytes.
  logical,          intent(in), optional :: by_test !< Search with test instead of search.
  integer,          intent(in), optional :: dialect !< Dialect.
  real(real64)                 :: best    !< Time (s).
  type(regex)                  :: re      !< The regex.
  type(regex_match)            :: found   !< The match.
  character(len=:), allocatable :: subject !< Subject.
  integer(int64)               :: t0      !< Start.
  integer(int64)               :: t1      !< End.
  integer(int64)               :: rate    !< Clock rate.
  integer                      :: r       !< Repetition.

  call re%compile(pattern, dialect=dialect)
  subject = repeat('a', n - 1)//'!'
  call system_clock(count_rate=rate)
  best = huge(1._real64)
  do r = 1, 3
    call system_clock(t0)
    if (present(by_test)) then
      found%found = re%test(subject)
    else
      found = re%search(subject)
    endif
    call system_clock(t1)
    best = min(best, real(t1 - t0, real64) / real(rate, real64))
  enddo
  if (found%found) error stop 'regex_scaling: unexpected match'
  endfunction best_time
endprogram regex_scaling

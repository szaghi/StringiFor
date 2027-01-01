!< Times of the regular expressions on the cases of scripts/utf8/pcre2_times.c (issue #57, step 1.5).
!<
!< Usage: regex_pcre2 LABEL     prints LABEL,case,microseconds: the best of 9 runs for each case
program regex_pcre2
use, intrinsic :: iso_fortran_env, only : int64, output_unit, real64
use stringifor, only : RE_ECMASCRIPT, regex
implicit none
character(len=1), parameter   :: BS = achar(92) !< Backslash (nvfortran reads backslash escapes in literals).
character(len=:), allocatable :: text  !< A text of 12 kB.
character(len=80)             :: label !< First column.
integer                       :: k     !< Counter.

call get_command_argument(1, label)
text = repeat('lorem ipsum ', 1000)//'foo'
call search('long-foo', 'foo', text, 100)
call search('long-set', '[fg]oo', text, 100)
call search('long-anchored', '^'//BS//'p{L}+$', text, 100)
call search('long-needed', '(a*)*b', text, 100)
call search('long-engine', '[a-z]+[0-9]', text, 100)
call search('short-foo', 'foo', 'xfoox', 20000)
call search('short-name', '^[A-Za-z_][A-Za-z0-9_-]*$', 'time_step-size_01', 20000)
call search('short-groups', '^([a-z]+):([0-9]+)$', 'abc:123', 20000)
call compile('compile-foo', 'foo')
call compile('compile-groups', '^([a-z]+):([0-9]+)$')
call compile('compile-property', '^'//BS//'p{L}+$')

contains
  subroutine search(name, pattern, subject, n)
  !< Time `test`.
  character(len=*), intent(in) :: name    !< Case.
  character(len=*), intent(in) :: pattern !< Pattern.
  character(len=*), intent(in) :: subject !< Subject.
  integer,          intent(in) :: n       !< Searches in a run.
  type(regex)                  :: re      !< The regex.
  integer                      :: hits    !< Searches with a match.
  integer                      :: r       !< Run.
  integer(int64)               :: t0      !< Start.
  integer(int64)               :: t1      !< End.
  integer(int64)               :: rate    !< Clock rate.
  real(real64)                 :: best    !< Time of a search (us).

  call re%compile(pattern, dialect=RE_ECMASCRIPT)
  best = huge(best)
  hits = 0
  do r = 1, 9
    call system_clock(t0, rate)
    do k = 1, n
      if (re%test(subject)) hits = hits + 1
    enddo
    call system_clock(t1)
    best = min(best, real(t1 - t0, real64) / real(rate, real64) / n * 1.e6_real64)
  enddo
  if (hits /= 0 .and. hits /= 9 * n) error stop 'regex_pcre2: wrong result'
  write(output_unit, '(3a,f0.3)') trim(label), ','//name, ',', best
  endsubroutine search

  subroutine compile(name, pattern)
  !< Time `compile`.
  character(len=*), intent(in) :: name    !< Case.
  character(len=*), intent(in) :: pattern !< Pattern.
  type(regex)                  :: re      !< The regex.
  integer                      :: r       !< Run.
  integer(int64)               :: t0      !< Start.
  integer(int64)               :: t1      !< End.
  integer(int64)               :: rate    !< Clock rate.
  real(real64)                 :: best    !< Time of a compilation (us).

  best = huge(best)
  do r = 1, 9
    call system_clock(t0, rate)
    do k = 1, 1000
      call re%compile(pattern, dialect=RE_ECMASCRIPT)
    enddo
    call system_clock(t1)
    best = min(best, real(t1 - t0, real64) / real(rate, real64) / 1000 * 1.e6_real64)
  enddo
  write(output_unit, '(3a,f0.3)') trim(label), ','//name, ',', best
  endsubroutine compile
endprogram regex_pcre2

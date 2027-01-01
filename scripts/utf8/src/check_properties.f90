!< Checker of the Unicode properties of the regular expressions (issue #56), run by
!< scripts/utf8/gen_unicode_tables.py --check-properties.
!<
!< Reads an expression per line, closed by a bar, and searches `\p{EXPRESSION}+` in a text that holds every Unicode scalar
!< value once, in order: prints the runs of codepoints found, "FIRST LAST" (decimal), then "end"; "E" if the pattern does
!< not compile. A line "@CODE|" (hexadecimal) asks for the flag i instead: prints the codepoints that `\u{CODE}`, then
!< `[\u{CODE}]`, match with it in the text of all the codepoints with other cases.
program check_properties
use penf, only : I4P
use stringifor, only : from_codepoints, RE_ECMASCRIPT, regex, regex_match, string
use stringifor_unicode_tables, only : simple_case_fold
implicit none
type(regex)                    :: re         !< The regex.
type(regex_match), allocatable :: found(:)   !< The matches.
type(string)                   :: text       !< All the scalar values.
integer(I4P)                   :: code       !< Codepoint.
character(len=99)              :: line       !< An expression.
integer                        :: iostat     !< I/O status, status of a compilation.
integer                        :: k          !< Counter.
type(string)                   :: cased      !< The codepoints with other cases.
type(string)                   :: hit        !< A character found.
logical                        :: other(0:1114111) !< The codepoint has other cases.

text = from_codepoints([(code, code=0, 55295), (code, code=57344, 1114111)])
other = .false.
do code = 0, 1114111
  if (simple_case_fold(code) == code) cycle
  other(code) = .true.
  other(simple_case_fold(code)) = .true.
enddo
cased = from_codepoints(pack([(code, code=0, 1114111)], other))
do
  read(*, '(a)', iostat=iostat) line
  if (iostat /= 0) exit
  if (line(1:1) == '@') then
    call re%compile(achar(92)//'u{'//line(2:index(line, '|')-1)//'}', flags='i', dialect=RE_ECMASCRIPT)
    found = re%finditer(cased)
    call re%compile('['//achar(92)//'u{'//line(2:index(line, '|')-1)//'}]', flags='i', dialect=RE_ECMASCRIPT)
    found = [found, re%finditer(cased)]
    do k = 1, size(found)
      hit = found(k)%group(0)
      write(*, '(i0,1x)', advance='no') hit%codepoints()
    enddo
    write(*, '(a)') ''
    cycle
  endif
  call re%compile(achar(92)//'p{'//line(1:index(line, '|')-1)//'}+', iostat=iostat, dialect=RE_ECMASCRIPT)
  if (iostat /= 0) then
    write(*, '(a)') 'E'
    cycle
  endif
  found = re%finditer(text)
  do k = 1, size(found)
    write(*, '(i0,1x,i0)') codepoint_at(found(k)%spans(1, 0)), codepoint_at(found(k)%spans(2, 0) + 1) - 1
  enddo
  write(*, '(a)') 'end'
enddo

contains
  pure function codepoint_at(byte) result(codepoint)
  !< Return the codepoint that starts at a byte of the text, U+110000 at its end (an end in the surrogates is U+E000).
  integer, intent(in) :: byte      !< Byte.
  integer             :: codepoint !< Codepoint.

  if (byte <= 128) then
    codepoint = byte - 1
  elseif (byte <= 128 + 2 * 1920) then
    codepoint = 128 + (byte - 129) / 2
  elseif (byte <= 3968 + 3 * 61440) then
    codepoint = 2048 + (byte - 3969) / 3
    if (codepoint >= 55296) codepoint = codepoint + 2048
  else
    codepoint = 65536 + (byte - 188289) / 4
  endif
  endfunction codepoint_at
endprogram check_properties

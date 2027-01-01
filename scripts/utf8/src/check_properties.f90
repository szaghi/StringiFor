!< Checker of the Unicode properties of the regular expressions (issue #56), run by
!< scripts/utf8/gen_unicode_tables.py --check-properties.
!<
!< Reads an expression per line, closed by a bar, and searches `\p{EXPRESSION}+` in a text that holds every Unicode scalar
!< value once, in order: prints the runs of codepoints found, "FIRST LAST" (decimal), then "end"; "E" if the pattern does
!< not compile.
program check_properties
use penf, only : I4P
use stringifor, only : from_codepoints, RE_ECMASCRIPT, regex, regex_match, string
implicit none
type(regex)                    :: re         !< The regex.
type(regex_match), allocatable :: found(:)   !< The matches.
type(string)                   :: text       !< All the scalar values.
integer(I4P)                   :: code       !< Codepoint.
character(len=99)              :: line       !< An expression.
integer                        :: iostat     !< I/O status, status of a compilation.
integer                        :: k          !< Counter.

text = from_codepoints([(code, code=0, 55295), (code, code=57344, 1114111)])
do
  read(*, '(a)', iostat=iostat) line
  if (iostat /= 0) exit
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

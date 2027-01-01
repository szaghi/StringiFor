!run regex_emoji regex_emoji
program regex_emoji
!< Find the emoticons of a text with the codepoint escapes of the ECMAScript dialect.
use stringifor
implicit none
type(regex)               :: re
type(string), allocatable :: found(:)
integer                   :: i

call re%compile('[\u{1F600}-\u{1F64F}]', dialect=RE_ECMASCRIPT)
found = re%findall('done 😀, then broken 😱, then fixed 🙏')
do i = 1, size(found)
  print '(A,1X,Z5)', found(i)%chars(), found(i)%codepoints()
enddo
endprogram regex_emoji

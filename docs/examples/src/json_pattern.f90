!run json_pattern json_pattern
program json_pattern
!< Check some strings with the `pattern` of a JSON Schema, {"type": "string", "pattern": "^\\p{Lu}[\\p{L}\\d_-]*$"}.
use stringifor
implicit none
type(regex)                 :: re
character(len=9), parameter :: names(4) = [character(len=9) :: 'Nozzle_2', 'Élan', 'nozzle', 'Nozzle 2']
character(len=80)           :: message
integer                     :: iostat, category, i

call re%compile('^\p{Lu}[\p{L}\d_-]*$', dialect=RE_ECMASCRIPT)
do i = 1, size(names)
  print '(A,2X,A)', merge('valid  ', 'invalid', re%test(trim(names(i)))), trim(names(i))
enddo

call re%compile('^(\w+', dialect=RE_ECMASCRIPT, iostat=iostat, iomsg=message, category=category)
if (category == RE_SYNTAX) print '(A)', 'not a pattern: '//trim(message)
call re%compile('\w{5000}', dialect=RE_ECMASCRIPT, iostat=iostat, iomsg=message, category=category)
if (category == RE_LIMIT) print '(A)', 'not supported: '//trim(message)
endprogram json_pattern

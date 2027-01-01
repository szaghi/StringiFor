!run regex_lookahead regex_lookahead
!image regex_lookahead
program regex_lookahead
!< The two passes of a regex with a lookahead, on a short subject.
use stringifor
implicit none
character(len=*), parameter :: subject = 'abbcabbd'
type(regex)                 :: body    !< The expression in the lookahead.
type(regex)                 :: re      !< The regex.
type(regex_match)           :: m       !< A match.
type(string)                :: marks   !< Where the lookahead holds.
type(string)                :: matched !< The match.
type(string)                :: cell    !< A column.
integer                     :: p       !< Position.

call body%compile('b*c', dialect=RE_ECMASCRIPT)
call re%compile('a(?=b*c)', dialect=RE_ECMASCRIPT)
marks = ''
matched = ''
do p = 1, len(subject)
  cell = '.'
  m = body%match(subject, start=p)
  if (m%found) cell = '^'
  marks = marks//' '//cell%colorize(color_fg=merge('yellow', 'blue  ', m%found))
  m = re%match(subject, start=p)
  cell = '.'
  if (m%found) cell = subject(p:p)
  matched = matched//' '//cell%colorize(color_fg=merge('green', 'blue ', m%found))
enddo
print '(A)', 'pattern                   a(?=b*c)'
print '(A,*(1X,A))', 'subject                  ', (subject(p:p), p=1, len(subject))
print '(A)', '1. <-- where b*c matches '//marks
print '(A)', '2. --> a, if marked after'//matched
endprogram regex_lookahead

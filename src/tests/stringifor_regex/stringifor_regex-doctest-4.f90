program volatile_doctest
use stringifor_regex
 type(regex)       :: re
 type(regex_match) :: m
 integer           :: category
 integer           :: iostat
 logical           :: test_passed(6)
 call re%compile('(?:(a)|b)*')
 m = re%search('ab')
 test_passed(1) = all(m%span(1)==[1, 1])
 call re%compile('(?:(a)|b)*', dialect=RE_ECMASCRIPT)
 m = re%search('ab')
 test_passed(2) = all(m%span(0)==[1, 2]).and.all(m%span(1)==[0, -1]) ! cleared by the second iteration
 call re%compile('(?<word>'//char(92)//'u{61}+)', dialect=RE_ECMASCRIPT)
 m = re%search('baa')
 test_passed(3) = m%group('word')=='aa'
 call re%compile('a{', dialect=RE_ECMASCRIPT, iostat=iostat, category=category)
 test_passed(4) = iostat==2.and.category==RE_SYNTAX
 call re%compile('(?i)A', dialect=RE_ECMASCRIPT)
 test_passed(5) = re%test('a')
 call re%compile('[]', dialect=RE_ECMASCRIPT)
 test_passed(6) = .not.re%test('a')
 print '(L1)', all(test_passed)
endprogram volatile_doctest
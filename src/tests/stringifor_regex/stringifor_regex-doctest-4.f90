program volatile_doctest
use stringifor_regex
 type(regex)       :: re
 type(regex_match) :: m
 integer           :: category
 integer           :: iostat
 logical           :: test_passed(12)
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
 call re%compile('^'//char(92)//'p{Lu}'//char(92)//'P{Lu}$', dialect=RE_ECMASCRIPT)
 test_passed(7) = re%test(char(195)//char(137)//'1').and..not.re%test(char(195)//char(169)//'1') ! U+00C9, U+00E9
 call re%compile(char(92)//'p{letter}', dialect=RE_ECMASCRIPT, iostat=iostat, category=category)
 test_passed(8) = iostat==1.and.category==RE_SYNTAX
 call re%compile('^'//char(207)//char(131)//'$', flags='i', dialect=RE_ECMASCRIPT)
 test_passed(9) = re%test(char(206)//char(163)).and.re%test(char(207)//char(130)) ! U+03A3 and U+03C2 for U+03C3
 call re%compile('^'//char(207)//char(131)//'$', flags='i')
 test_passed(10) = .not.re%test(char(206)//char(163)) ! ASCII only in the Python dialect
 call re%compile('^'//char(92)//'p{sc=Greek}'//char(92)//'P{Alphabetic}$', dialect=RE_ECMASCRIPT)
 test_passed(11) = re%test(char(207)//char(131)//'1').and..not.re%test('a1')
 call re%compile('^(?=.*[0-9])(?!.* ).{4,}$', dialect=RE_ECMASCRIPT) ! a digit, no space, 4 characters or more
 test_passed(12) = re%test('abc1').and..not.re%test('abcd').and..not.re%test('ab 1')
 print '(L1)', all(test_passed)
endprogram volatile_doctest
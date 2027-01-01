program volatile_doctest
use stringifor_regex
 type(regex) :: re
 logical     :: test_passed(6)
 call re%compile('^abc$')
 test_passed(1) = re%test('abc'//new_line('a'))
 call re%compile('^abc$', dialect=RE_ECMASCRIPT)
 test_passed(2) = .not.re%test('abc'//new_line('a')).and.re%test('abc')
 call re%compile('^abc$', flags='m', dialect=RE_ECMASCRIPT)
 test_passed(3) = re%test('abc'//char(13)//new_line('a')) ! CR is a line terminator
 call re%compile('^.$', dialect=RE_ECMASCRIPT)
 test_passed(4) = .not.re%test(char(13)).and.re%test('x')
 call re%compile('^'//char(92)//'s$', dialect=RE_ECMASCRIPT)
 test_passed(5) = re%test(char(194)//char(160)) ! U+00A0, no-break space
 call re%compile('^'//char(92)//'s$')
 test_passed(6) = .not.re%test(char(194)//char(160))
 print '(L1)', all(test_passed)
endprogram volatile_doctest
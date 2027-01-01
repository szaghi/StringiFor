program volatile_doctest
use stringifor_regex
 type(regex) :: re
 integer     :: iostat
 integer     :: category
 logical     :: test_passed(9)
 call re%compile('a+', iostat=iostat, category=category)
 test_passed(1) = category==RE_OK
 call re%compile(repeat('(', 300)//repeat(')', 300), iostat=iostat, category=category)
 test_passed(2) = category==RE_LIMIT
 call re%compile('a{1001}', iostat=iostat, category=category)
 test_passed(3) = category==RE_LIMIT
 call re%compile('(a{1000}){1000}', iostat=iostat, category=category)
 test_passed(4) = category==RE_LIMIT
 call re%compile(repeat('()', 1001), iostat=iostat, category=category)
 test_passed(5) = category==RE_LIMIT
 call re%compile('(', iostat=iostat, category=category)
 test_passed(6) = category==RE_SYNTAX
 call re%compile('[', iostat=iostat, category=category)
 test_passed(7) = category==RE_SYNTAX
 call re%compile(char(92)//'q', iostat=iostat, category=category)
 test_passed(8) = category==RE_SYNTAX
 call re%compile('x{2,1}', iostat=iostat, category=category)
 test_passed(9) = category==RE_SYNTAX
 print '(L1)', all(test_passed)
endprogram volatile_doctest
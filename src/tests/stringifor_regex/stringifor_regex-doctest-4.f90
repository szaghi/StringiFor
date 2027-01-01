program volatile_doctest
use stringifor_regex
 type(regex) :: re
 logical     :: test_passed(4)
 call re%compile('(\w+)@(\w+)')
 test_passed(1) = re%test('write to ann@example')
 test_passed(2) = .not.re%test('write to ann')
 test_passed(3) = .not.re%test('ann@example', start=5)
 call re%compile('(a|)*b')
 test_passed(4) = re%test('aab').and..not.re%test('aac')
 print '(L1)', all(test_passed)
endprogram volatile_doctest
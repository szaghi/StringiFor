call re%compile('\B(?=(?:\d{3})+$)', dialect=RE_ECMASCRIPT) ! before each group of three digits, counted from the end
line = re%sub(',', '1234567')
print '(A)', line%chars()
call re%compile('^(?=.*\d)(?=.*[a-z])(?!.*\s).{8,}$', dialect=RE_ECMASCRIPT) ! a digit, a letter, no space, 8 or more
print '(2L2)', re%test('abcdefg1'), re%test('abcdefgh')

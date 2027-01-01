call re%compile('\p{Lu}\p{L}*', dialect=RE_ECMASCRIPT)
parts = re%findall('Évora, Łódź and Αθήνα')
print '(3(A,"|"))', (parts(i)%chars(), i=1, size(parts))

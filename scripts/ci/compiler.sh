#!/usr/bin/env bash
# Check the library with a compiler the FoBiS modes do not cover (issue #56, step 4.1): build it, run every test of
# src/tests, and the oracle suites of the regular expressions.
#
# Usage: FC=gfortran-15 bash scripts/ci/compiler.sh        run `fobis fetch` first
#        FC=flang bash scripts/ci/compiler.sh              FFLAGS and DEFINES as in scripts/utf8/build.sh
#        FC=lfortran FFLAGS='--cpp --realloc-lhs-arrays' DEFINES=-DPENF_R16P bash scripts/ci/compiler.sh
# JOBS is the number of tests compiled at the same time (default: the processors), SUITES the oracle suites (default
# "regex regex-ecma", the second needs Node.js; empty for none). Exit status 0 if everything passes.
set -uo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
export FC=${FC:-gfortran}
export FFLAGS=${FFLAGS:-}
suites=${SUITES-regex regex-ecma}
name=$(basename "$FC")
export modflag=-J
case "$name" in nvfortran*|ifx*|ifort*) modflag=-module ;; esac
# stringifor_test_differential compiled by flang 22 needs about 9 MB of stack, more than the usual limit
ulimit -s unlimited 2> /dev/null || ulimit -s "$(ulimit -H -s)"

"$FC" --version | head -n 1
FFLAGS="-O2 $FFLAGS" bash "$root/scripts/utf8/build.sh" || exit 1

export build=$root/build/utf8/$name
work=$build/tests
rm -rf -- "$work"
mkdir -p "$work/exe" "$work/log" "$work/mod"
cd "$work" || exit 1
ln -s "$root/src" src # a test reads its data from src/tests/
compile() {
  local test
  test=$(basename "$1" .f90)
  mkdir -p "mod/$test"
  # shellcheck disable=SC2086
  "$FC" -O1 $FFLAGS -I"$build/mod" $modflag "mod/$test" -o "exe/$test" "$1" "$build"/obj/*.o > "log/$test.log" 2>&1 ||
    { echo "compiler.sh: $test does not compile"; cat "log/$test.log"; return 1; }
}
export -f compile
status=0
find "$root/src/tests" -name '*.f90' -print0 | xargs -0 -P "${JOBS:-$(nproc)}" -I{} bash -c 'compile "$1"' _ {} || status=1
find "$root/src/tests" -name '*.result' -exec cp -t . {} +
bash "$root/scripts/run_tests.sh" > tests.log || status=1
grep -v PASS tests.log
for suite in $suites; do
  python3 -I "$root/scripts/utf8/oracle.py" "$suite" --driver "$build/bin/oracle_driver" --compiler "$name" \
    --work "$build/oracle-$suite" || status=1
done
exit $status

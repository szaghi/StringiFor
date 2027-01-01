/* Times of PCRE2 on the cases of scripts/utf8/src/regex_pcre2.f90 (issue #57, step 1.5).
 *
 *   cc -O2 scripts/utf8/pcre2_times.c -o build/utf8/pcre2_times -lpcre2-8
 *   build/utf8/pcre2_times            prints LABEL,case,microseconds: the best of 9 runs for each case
 *
 * The label is pcre2 for a text already known to be valid UTF-8, pcre2-utf when PCRE2 validates it at each search (its
 * default). Without the just-in-time compiler. */
#define PCRE2_CODE_UNIT_WIDTH 8
#include <pcre2.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static double now(void) {
  struct timespec t;
  clock_gettime(CLOCK_MONOTONIC, &t);
  return t.tv_sec * 1e6 + t.tv_nsec * 1e-3;
}

static pcre2_code *compiled(const char *pattern) {
  int error;
  size_t offset;
  pcre2_code *code = pcre2_compile((PCRE2_SPTR)pattern, PCRE2_ZERO_TERMINATED,
                                   PCRE2_UTF | PCRE2_UCP | PCRE2_DOLLAR_ENDONLY, &error, &offset, NULL);
  if (code == NULL) exit(1);
  return code;
}

static void search(const char *name, const char *pattern, const char *subject, int n) {
  const char *labels[2] = {"pcre2", "pcre2-utf"};
  const uint32_t options[2] = {PCRE2_NO_JIT | PCRE2_NO_UTF_CHECK, PCRE2_NO_JIT};
  pcre2_code *code = compiled(pattern);
  pcre2_match_data *data = pcre2_match_data_create(1, NULL);
  size_t length = strlen(subject);
  for (int v = 0; v < 2; v++) {
    double best = 1e9;
    for (int r = 0; r < 9; r++) {
      double t = now();
      for (int k = 0; k < n; k++)
        if (pcre2_match(code, (PCRE2_SPTR)subject, length, 0, options[v], data, NULL) < -1) exit(1);
      t = (now() - t) / n;
      if (t < best) best = t;
    }
    printf("%s,%s,%.3f\n", labels[v], name, best);
  }
  pcre2_match_data_free(data);
  pcre2_code_free(code);
}

static void compile(const char *name, const char *pattern) {
  double best = 1e9;
  for (int r = 0; r < 9; r++) {
    double t = now();
    for (int k = 0; k < 1000; k++) pcre2_code_free(compiled(pattern));
    t = (now() - t) / 1000;
    if (t < best) best = t;
  }
  printf("pcre2,%s,%.3f\n", name, best);
}

int main(void) {
  static char text[12004];
  for (int i = 0; i < 1000; i++) memcpy(text + 12 * i, "lorem ipsum ", 12);
  memcpy(text + 12000, "foo", 3);
  search("long-foo", "foo", text, 100);
  search("long-set", "[fg]oo", text, 100);
  search("long-anchored", "^\\p{L}+$", text, 100);
  search("long-needed", "(a*)*b", text, 100);
  search("long-engine", "[a-z]+[0-9]", text, 100);
  search("short-foo", "foo", "xfoox", 20000);
  search("short-name", "^[A-Za-z_][A-Za-z0-9_-]*$", "time_step-size_01", 20000);
  search("short-groups", "^([a-z]+):([0-9]+)$", "abc:123", 20000);
  compile("compile-foo", "foo");
  compile("compile-groups", "^([a-z]+):([0-9]+)$");
  compile("compile-property", "^\\p{L}+$");
  return 0;
}

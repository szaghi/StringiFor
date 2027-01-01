# Installation

## Prerequisites

A Fortran 2008+ compliant compiler is required. These are tested:

| Compiler | Library and tests | Oracle of the regular expressions | Where |
|---|---|---|---|
| GNU gfortran 16.2 | pass | pass | CI: tests, coverage, documentation examples, UTF-8 harness |
| GNU gfortran 15 | pass | pass | CI, `gfortran=15` of conda-forge |
| GNU gfortran 14 | pass | not run | CI, on macOS |
| Intel ifx 2026.1, 2026.2 | pass | pass | CI for the tests, by hand for the oracle |
| LLVM flang 22 | pass | pass | CI, `flang=22` of conda-forge |
| NVIDIA nvfortran 26.9 | 194 of 198, with `-Mbackslash -D_NVF` | pass | by hand |
| LFortran 0.71 | 197 of 198 | pass | CI, with the failures listed in `scripts/ci/lfortran-known-failures.txt` |
| NAG nagfor | not tested | not tested | |

The oracle compares the regular expressions with Python and Node.js on about 57,000 calls. To check another compiler run
`fobis fetch`, then `FC=<compiler> bash scripts/ci/compiler.sh`: it builds the library, runs the tests and the oracle.
LFortran needs `FFLAGS='--cpp --realloc-lhs-arrays' DEFINES=-DPENF_R16P`. A program built with flang 22 can need a
larger stack than the usual 8 MB (`ulimit -s unlimited`): one of the tests does.

::: warning gfortran 14.3 or newer for reading strings
gfortran 13.3 and 14.2 (the versions tested) end a list-directed read into a `string` with an error:
`read *, first, second` on the input `"two words" three` stops with `End of file`. gfortran 14.3 and 16.2 read it. The
bug is in the compiler; StringiFor does not work around it. Ubuntu 24.04 ships gfortran 13.3 as `gfortran` and 14.2 as
`gfortran-14`: use a newer compiler to read strings this way.
:::

## One-line install

```bash
curl -fsSL https://github.com/szaghi/StringiFor/releases/latest/download/install.sh | bash
```

It installs the latest release into `~/.local` with the build system you choose among those StringiFor ships
(`--build fobis|fpm|cmake|make`: a menu asks when you do not say), the compiler you name (`--fc`, `--gnu`, `--intel`),
one install per compiler (`lib/stringifor/<compiler>-<version>/`, `include/stringifor/<compiler>-<version>/`), and
makes it usable through pkg-config (`pkg-config --cflags --libs stringifor`, with
`PKG_CONFIG_PATH=$HOME/.local/lib/pkgconfig`). The release carries StringiFor's dependencies (BeFoR64, FACE, PENF), so
CMake and make need no network. Pass options after `bash -s --`, e.g. `... | bash -s -- --build cmake --prefix
/opt/stringifor`; `--help` lists them all, `--uninstall` removes the install. The installer is FoBiS's
([One-line installer](https://szaghi.github.io/FoBiS/cookbook/installer)).

## Download

Clone the repository:

```bash
git clone https://github.com/szaghi/StringiFor
cd StringiFor
```

Dependencies are declared in the `fobos` file and fetched automatically by FoBiS into `src/third_party/`:

```bash
fobis fetch           # fetch and build all dependencies
fobis fetch --update  # re-fetch and rebuild
```

### Third-Party Dependencies

Dependencies are fetched into `src/third_party/`:

| Library | Purpose |
|---------|---------|
| [PENF](https://github.com/szaghi/PENF) | Portable numeric kind parameters (`I1P`–`I8P`, `R4P`–`R16P`) and number-to-string conversion |
| [FACE](https://github.com/szaghi/FACE) | ANSI terminal color/style support (used by `string%colorize`) |
| [BeFoR64](https://github.com/szaghi/BeFoR64) | Base64 encode/decode (used by `string%encode`/`string%decode`) |

## Build with fpm (recommended for new projects)

[Fortran Package Manager](https://fpm.fortran-lang.org) resolves dependencies automatically. Add to your project's `fpm.toml`:

```toml
[dependencies]
StringiFor.git = "https://github.com/szaghi/StringiFor"
```

To build StringiFor itself:

```bash
fpm build
```

::: info
The test suite is not wired into fpm: run it with FoBiS, as described below.
:::

## Build with FoBiS (primary development tool)

[FoBiS](https://github.com/szaghi/FoBiS) is the officially supported build system for development.

```bash
pip install FoBiS.py
```

### Build all tests

```bash
fobis build
```

Compiled test executables are placed in `./exe/`.

### Build the library

```bash
# Static library (GNU gfortran)
fobis build --mode stringifor-static-gnu

# Shared library (GNU gfortran)
fobis build --mode stringifor-shared-gnu

# Static library (Intel Fortran)
fobis build --mode stringifor-static-intel

# Shared library (Intel Fortran)
fobis build --mode stringifor-shared-intel
```

The library is placed in `./lib/` (`libstringifor.a` or `libstringifor.so`).

### Debug builds

```bash
fobis build --mode tests-gnu-debug
fobis build --mode tests-intel-debug
```

### List all modes

```bash
fobis build --lmodes
```

### Install in one command

FoBiS can clone, build and install the library without a manual checkout:

```bash
fobis install szaghi/StringiFor --mode stringifor-static-gnu
fobis install szaghi/StringiFor --mode stringifor-static-gnu --prefix /path/to/prefix
```

### Use as a dependency of your FoBiS project

Declare StringiFor in the `fobos` file of your project and run `fobis fetch`:

```ini
[dependencies]
deps_dir   = src/third_party
StringiFor = https://github.com/szaghi/StringiFor
```

## Build with CMake

```bash
cmake -B build
cmake --build build
```

When StringiFor is the top-level project the tests are built too; disable them with `-DBUILD_TESTING=OFF`.

## Build with GNU Make

A `makefile` is provided for static library builds:

```bash
# Build static library with GNU gfortran (./lib/libstringifor.a)
make

# Build the tests suite
make TESTS=yes

# Use Intel Fortran instead
make COMPILER=intel
make COMPILER=intel TESTS=yes
```

## Running the Test Suite

After a FoBiS or Make build that includes tests:

```bash
bash scripts/run_tests.sh
```

Each executable in `./exe/` is run and its output checked for pass/fail.

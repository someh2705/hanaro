# ziglet R7RS-small compatibility gate

`r7rs-small.scm` is the build-integrated compatibility suite for the current
ziglet implementation. It is intentionally executable by ziglet itself through
`src/ziglet/testing/suite_runner.zig`.

Run it directly:

```powershell
zig build ziglet-suite
```

Run it with the rest of the project gates:

```powershell
zig build test
```

Run the RISC-V emulator-backed JIT smoke test directly:

```powershell
zig build ziglet-jit-smoke
```

Run the RISC-V emulator-backed REPL protocol smoke test directly:

```powershell
zig build ziglet-riscv-repl-smoke
```

Run the fetched Chibi Scheme R7RS suite report directly:

```powershell
zig build ziglet-r7rs-external
```

The external suite is fetched as the `chibi_scheme` package in `build.zig.zon`
and reads `tests/r7rs-tests.scm` from that package. The runner reports total
discovered tests, attempted tests, passed, failed, unsupported, and pass
percentage. Unsupported tests are still counted in the denominator so the report
does not overstate R7RS-small coverage. The external step is a hard conformance
gate: any failed or unsupported test fails the build after printing the full
summary.

The suite currently covers a focused subset of R7RS-small:

- datum reader basics: lists, dotted lists, quote, quasiquote, vectors,
  booleans, characters, line comments, block comments, datum comments, string
  escapes, reader case directives, and basic shared/cyclic datum labels
- core evaluation: `if`, `begin`, `define`, `set!`, `lambda`, `case-lambda`,
  `let`, `let*`, `letrec`, `letrec*`, named `let`, `and`, `or`, `cond`,
  `case`, `when`, `unless`, `guard`, `define-record-type`, `eval`, and
  environment procedures
- records: distinct record values and record types, constructor field subsets,
  predicates, accessors, mutators, and non-vector representation
- library forms: standard library import sets, `import`, `define-library`,
  `export`, `only`, `except`, `rename`, `prefix`, and import-backed
  `environment` construction, plus `cond-expand`, `include`, `include-ci`, and
  `include-library-declarations`
- exact integer and inexact real arithmetic, including a focused subset of
  exact rational arithmetic, complex numbers, and transcendental functions
- pairs/lists, list traversal, association lookup, `map`, `for-each`, `apply`
- symbols, codepoint-indexed strings, characters, vectors, bytevectors,
  promises, parameters, exception objects, and basic continuations
- textual and binary string/bytevector ports, textual and binary filesystem
  input/output ports, EOF objects, basic read/write, display, and output capture
- shared/cyclic pair and vector datum reading, plus general `write-shared`
  labeling for repeated and cyclic pair/vector structure
- file loading through `load`, including explicit target environments
- a small RISC-V-emulator-backed JIT path for simple integer arithmetic forms
- a small RISC-V-emulator-backed REPL protocol path where guest code sends
  Scheme source strings through `ecall`, receives integer results in `a0`, and
  stores them back in guest memory after resuming

Latest observed external Chibi R7RS report:

- suite groups: 21
- discovered tests: 1225
- attempted tests: 1225
- passed: 1225
- failed: 0
- unsupported: 0
- pass percent: 100.00%

Latest observed local compatibility gate:

- assertions: 411
- passed: 411
- failed: 0

This is not yet a full R7RS-small conformance suite. Major missing areas include
Unicode edge cases beyond the compact built-in tables and a self-contained
Scheme system image that boots entirely inside the RISC-V emulator.

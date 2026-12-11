# IPLisp `run.sh` silently produces no output

Reproduction for a first-run failure in
[jeffshrager/ExecutableArchaeology](https://github.com/jeffshrager/ExecutableArchaeology)
at commit `ee49eb39b63bf2f0d5ebc882f7b7e0938f3f4dca`
(the commit that added `IPLisp/IPLisp_guide.md`, and `main` HEAD
when this was found, 2026-12-11).

## The bug

On a fresh checkout with a stock SBCL and no cached fasl, the
guide's own quick-start example

```sh
cd IPLisp
echo "(CONS 'A '(B C))" | ./run.sh
```

exits **0** and prints **no transcript** — zero bytes on stdout
(the only stderr is an unrelated `mkdeck:` line when the deck is
rebuilt). Expected: a transcript ending in `(A B C)` and
`*** HALT (J7)`, with the cycle count on stderr.

## Reproduce

Requires `git`, `sbcl`, and `python3`.

```sh
./repro.sh              # sparse-clones upstream at the pinned
                        # commit, runs the example with a fresh
                        # TMPDIR so no fasl is cached
./repro.sh --workaround # same, through an sbcl shim that adds
                        # --dynamic-space-size 3072
```

Observed here (SBCL 2.6.11, conda-forge, Linux x86-64):

```
$ ./repro.sh
...
run.sh exit status: 0
stdout: 0 bytes
fasl: 163840 bytes
REPRODUCED: exit 0, no transcript on stdout

$ ./repro.sh --workaround
...
* (CONS (QUOTE A) (QUOTE (B C)))
(A B C)
*** HALT (J7)
WORKAROUND OK: transcript produced
```

## Root cause

1. `IPLisp/runipl.sh` compiles `../IPL-V/iplv.lisp` with a stock
   `sbcl` invocation. Compiling that file exhausts SBCL's default
   1 GB dynamic space (heap exhausted in `SB-REGALLOC::PACK-TN`,
   98.9% of 1073741824 bytes allocated), leaving a truncated
   163,840-byte `iplisp-iplv.fasl`.
2. Loading the truncated fasl fails with `END-OF-FILE`, but the
   load runs with output redirected to a broadcast stream, the
   compile step's output is sent to `/dev/null`, and `run.sh`
   invokes `runipl.sh` with `|| true` — so every trace of the
   failure is suppressed and the exit status is success.

`--dynamic-space-size 2048` is enough to compile `iplv.lisp`;
3072 also leaves room for longer IPLisp runs, which retain every
cell they allocate (the guide documents that there is no garbage
collector).

## Suggested fix

- Pass `--dynamic-space-size` (2048 or 3072) to both `sbcl`
  invocations in `IPLisp/runipl.sh`.
- Let a failed compile or fasl load fail loudly — non-zero exit,
  error visible — instead of empty output with a success status.

## Context

This surfaced while running `queens.lsp` (included), an N-queens
solver written for IPLisp. With the workaround it runs clean:
first 8-queens solution `(1 5 8 6 3 7 2 4)`, solution counts
2 (n=4) and 4 (n=6), 7,455,344 IPL-V cycles. Counting all 92
solutions for n=8 with that list-board version exhausts even a
3 GB heap; that part is the documented no-garbage-collector
behaviour, not this bug. A bitmask version that conses nothing
in the search, `queens-bits.lsp` (transcript in
`queens-bits.out`), does count all 92: 12,000,916 cycles under
the same `--dynamic-space-size 3072` workaround.

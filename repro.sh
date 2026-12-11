#!/bin/sh
# Reproduce: IPLisp run.sh silently produces no output (exit 0)
# when compiling IPL-V/iplv.lisp exhausts SBCL's default heap.
#
# Usage:
#   ./repro.sh              # expect REPRODUCED on an affected SBCL
#   ./repro.sh --workaround # same run through a --dynamic-space-size
#                           # 3072 sbcl shim; expect WORKAROUND OK
#
# Exit status is 0 when the expected outcome for the mode is
# observed, 1 otherwise. Requires: git, sbcl, python3.
set -u

PIN=ee49eb39b63bf2f0d5ebc882f7b7e0938f3f4dca
URL=https://github.com/jeffshrager/ExecutableArchaeology.git
DIR=$(cd "$(dirname "$0")" && pwd)
UP="$DIR/upstream"
MODE=${1:-repro}

command -v sbcl >/dev/null 2>&1 || { echo "sbcl not found in PATH"; exit 1; }
echo "sbcl: $(command -v sbcl)"
sbcl --version

# Sparse-clone only IPLisp/ and IPL-V/ at the pinned commit.
if [ ! -d "$UP/.git" ]; then
  git clone --filter=blob:none --no-checkout "$URL" "$UP" || exit 1
  git -C "$UP" sparse-checkout init --cone
  git -C "$UP" sparse-checkout set IPLisp IPL-V
fi
git -C "$UP" checkout --quiet "$PIN" || exit 1
echo "upstream: $(git -C "$UP" rev-parse HEAD)"

# A fresh TMPDIR guarantees no cached iplisp-iplv.fasl: runipl.sh
# puts the fasl in ${TMPDIR:-/tmp}, and the bug only bites on the
# first run, when iplv.lisp must be compiled.
TMPDIR=$(mktemp -d)
export TMPDIR
trap 'rm -rf "$TMPDIR"' EXIT

if [ "$MODE" = "--workaround" ]; then
  REAL_SBCL=$(command -v sbcl)
  mkdir -p "$TMPDIR/bin"
  printf '#!/bin/sh\nexec "%s" --dynamic-space-size 3072 "$@"\n' \
    "$REAL_SBCL" > "$TMPDIR/bin/sbcl"
  chmod +x "$TMPDIR/bin/sbcl"
  PATH="$TMPDIR/bin:$PATH"
  export PATH
  echo "mode: workaround (sbcl --dynamic-space-size 3072)"
else
  echo "mode: repro (stock sbcl, default dynamic space)"
fi

cd "$UP/IPLisp" || exit 1
echo "(CONS 'A '(B C))" | ./run.sh > "$TMPDIR/out.txt" 2> "$TMPDIR/err.txt"
STATUS=$?

OUT_BYTES=$(wc -c < "$TMPDIR/out.txt" | tr -d ' ')
ERR_BYTES=$(wc -c < "$TMPDIR/err.txt" | tr -d ' ')
echo "run.sh exit status: $STATUS"
echo "stdout: $OUT_BYTES bytes"
echo "stderr: $ERR_BYTES bytes"
if [ -f "$TMPDIR/iplisp-iplv.fasl" ]; then
  echo "fasl: $(wc -c < "$TMPDIR/iplisp-iplv.fasl" | tr -d ' ') bytes"
fi
echo "--- stdout ---"
cat "$TMPDIR/out.txt"
echo "--- stderr ---"
cat "$TMPDIR/err.txt"
echo "--------------"

if [ "$MODE" = "--workaround" ]; then
  if grep -q '(A B C)' "$TMPDIR/out.txt"; then
    echo "WORKAROUND OK: transcript produced"
    exit 0
  fi
  echo "WORKAROUND FAILED: no (A B C) in output"
  exit 1
fi

if [ "$STATUS" -eq 0 ] && [ "$OUT_BYTES" -eq 0 ]; then
  echo "REPRODUCED: exit 0, no transcript on stdout"
  exit 0
fi
echo "NOT REPRODUCED: run.sh produced output or failed loudly"
echo "(a larger default heap, a cached fasl, or a fix upstream"
echo " would all explain this)"
exit 1

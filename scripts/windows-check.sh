#!/bin/bash
# The checks .mercurius/integrate.json runs: build, web, unit. Apollo builds only on Windows, so each runs on the
# Windows build machine through Mercurius (`mercurius-agent machine run <machine> --local`), in a clone there
# that gets the commit under test as a git bundle, with MSYS2 UCRT64 (build caches stay between runs).
#   scripts/windows-check.sh build   the Apollo executable (sunshine.exe)
#   scripts/windows-check.sh web     the web UI (npm install + npm run build, the CMake web-ui target)
#   scripts/windows-check.sh unit    every test of test_sunshine, or only $APOLLO_TESTS (comma-separated gtest
#                                    names; a name without '.' is a test file under tests/ and means its suites)
# The machine comes from the environment or .mercurius/local.env in the main checkout (not in git):
#   APOLLO_BUILD_MACHINE=<machine>   APOLLO_REMOTE_DIR=/c/AI/Apollo/integrate (default)
# Under integrate the unit check honours $INTEGRATE_FIRST, $INTEGRATE_SKIP, $INTEGRATE_FAILED and $INTEGRATE_PASSED.
set -euo pipefail
cd "$(dirname "$0")/.."
for f in "${INTEGRATE_SOURCE:-.}/.mercurius/local.env" .mercurius/local.env; do
  [ -f "$f" ] && { set -a; . "$f"; set +a; break; }
done
what=${1:-}
case "$what" in build|web|unit) ;; *) echo "usage: scripts/windows-check.sh build|web|unit" >&2; exit 2 ;; esac
machine=${APOLLO_BUILD_MACHINE:?set APOLLO_BUILD_MACHINE (or .mercurius/local.env)}
t=${APOLLO_CHECK_TIMEOUT:-60}

if [ -z "${MERCURIUS_MACHINE_HOST:-}" ]; then
  # Every run uses the one clone there: runs of this repo take turns on its own line.
  exec mercurius-agent turn run "danielzn-apollo-$machine" --reason "Apollo: $what check" --timeout $((t + 15)) -- \
    mercurius-agent machine run "$machine" --local --timeout "$t" --reason "Apollo: $what check" -- "$0" "$what"
fi

host=$MERCURIUS_MACHINE_HOST
remote_dir=${APOLLO_REMOTE_DIR:-/c/AI/Apollo/integrate}
ssh=(ssh -o BatchMode=yes -o ConnectTimeout=15 -o ServerAliveInterval=30 "$host")
bash_exe='set MSYSTEM=UCRT64&& set CHERE_INVOKING=1&& C:\msys64\usr\bin\bash.exe'
head=$(git rev-parse HEAD)
base=${INTEGRATE_BASE:-$(git rev-parse origin/main)}
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT

# The commits GitHub doesn't have yet go over as a bundle (none when the code under test is main itself).
if [ "$(git rev-list --count "$base..$head")" -gt 0 ]; then
  git bundle create -q "$tmp/check.bundle" HEAD "^$base"
else
  : > "$tmp/check.bundle"
fi
"${ssh[@]}" "$bash_exe -lc \"mkdir -p '$remote_dir' && cat > '$remote_dir.bundle'\"" < "$tmp/check.bundle"

# unit: the gtest filter, built from the chosen tests and the ones integrate says passed before on this code.
filter='*'; first=''; skip=''
file_suites() {  # the suites a test file declares, as gtest patterns
  local file; file=$(find tests -name "$1.cpp" | head -1)
  [ -n "$file" ] || { echo "no test file tests/**/$1.cpp" >&2; return 1; }
  grep -oE '^[[:space:]]*TEST(_F|_P)?\([[:space:]]*[A-Za-z0-9_]+' "$file" | sed -E 's/.*\([[:space:]]*//' | sort -u | sed 's/.*/&.*:*\/&.*/' | paste -sd: -
}
to_patterns() {  # comma-separated names -> colon-separated gtest patterns
  local out='' n p
  IFS=, read -ra names <<< "$1"
  for n in "${names[@]}"; do
    [ -n "$n" ] || continue
    if [[ $n == *.* ]]; then p=$n; else p=$(file_suites "$n"); fi
    out=${out:+$out:}$p
  done
  echo "$out"
}
if [ "$what" = unit ]; then
  [ -n "${APOLLO_TESTS:-}" ] && filter=$(to_patterns "$APOLLO_TESTS")
  [ -n "${INTEGRATE_FIRST:-}" ] && first=$(to_patterns "$INTEGRATE_FIRST")
  [ -n "${INTEGRATE_SKIP:-}" ] && [ -s "$INTEGRATE_SKIP" ] && skip=$(grep -v '^\s*$' "$INTEGRATE_SKIP" | paste -sd: -)
fi

q() { printf '%q' "$1"; }
{
  echo "WHAT=$(q "$what") HEAD_SHA=$(q "$head") R=$(q "$remote_dir") FILTER=$(q "$filter") FIRST=$(q "$first") SKIP=$(q "$skip")"
  cat <<'REMOTE'
set -uo pipefail
if [ ! -d "$R/.git" ]; then git clone -q https://github.com/daniel-zn/danielzn-Apollo.git "$R" || exit 1; fi
cd "$R" || exit 1
git config core.autocrlf false
git fetch -q origin || exit 1
[ -s "$R.bundle" ] && { git fetch -q "$R.bundle" HEAD || exit 1; }
rm -f "$R.bundle"
git checkout -q -f --detach "$HEAD_SHA" && git submodule sync -q --recursive && git submodule update -q --init --recursive --force \
  && git clean -qffd -e build -e node_modules || exit 1
git log --oneline -1
# Files the tests copy from the source tree: a stale copy mustn't stand in for a deleted file.
rm -rf build/tests/docs build/tests/src build/tests/src_assets
if [ -f build/build.ninja ]; then cmake -B build -S . > /dev/null || exit 1
else cmake -B build -G Ninja -S . -DBUILD_DOCS=OFF -DBUILD_TESTS=ON -DCMAKE_BUILD_TYPE=RelWithDebInfo -DSUNSHINE_ASSETS_DIR=assets > cmake.log 2>&1 \
  || { tail -40 cmake.log; exit 1; }
fi
build() { ninja -C build "$1" > ninja.log 2>&1 || { grep -E 'error|FAILED' ninja.log | head -40; tail -20 ninja.log; echo "BUILD FAILED: $1"; exit 1; }; echo "built $1"; }
case "$WHAT" in
  build) build sunshine; exit 0 ;;
  web) build web-ui; exit 0 ;;
esac
build test_sunshine
cd build/tests || exit 1
# Runs one gtest process; prints "@@ PASS|FAIL|SKIP|CRASH <test>" per test. A crash ends the process: the test it
# was in is reported as CRASH and the rest of that run doesn't run. Returns 1 when any test failed.
run() {
  find . -name '*.gcda' -delete 2>/dev/null
  timeout 1800 ./test_sunshine.exe --gtest_filter="$1" > run.log 2>&1 < /dev/null; local code=$?
  awk -v code="$code" '
    /^\[ RUN      \] / { cur = $4; next }
    /^\[       OK \] / { if ($4 == cur) { print "@@ PASS " cur; cur = "" } next }
    /^\[  SKIPPED \] / { if ($4 == cur) { print "@@ SKIP " cur; cur = "" } next }
    /^\[  FAILED  \] / { n = $4; sub(/,$/, "", n); if (n == cur) { print "@@ FAIL " cur; cur = "" } next }
    END { if (cur != "") print "@@ CRASH " cur " (exit " code ")" }' run.log > results.txt
  cat results.txt
  if grep -qE '^@@ (FAIL|CRASH)' results.txt; then
    grep -B2 -A25 -E '^\[  FAILED  \] |^\[ RUN      \] ' run.log | grep -vE '^\[       OK \]|^\[ RUN      \]' | head -150
    return 1
  fi
  [ "$code" -eq 0 ] || { echo "test_sunshine exited $code with no failed test"; tail -30 run.log; return 1; }
  grep -E '^\[==========\] |^\[  PASSED  \]|^\[  SKIPPED \] [0-9]' run.log
}
neg=$SKIP
if [ -n "$FIRST" ]; then
  echo "== failed lately or covering the change, first: $FIRST"
  run "$FIRST${neg:+-$neg}" || exit 1
  neg=${neg:+$neg:}$FIRST
fi
echo "== tests: $FILTER${neg:+ (leaving out passed/first: $(echo "$neg" | tr ':' '\n' | wc -l))}"
run "$FILTER${neg:+-$neg}" || exit 1
REMOTE
} > "$tmp/remote.sh"

code=0
"${ssh[@]}" "$bash_exe -l -s" < "$tmp/remote.sh" 2>&1 | tr -d '\r' | tee "$tmp/out.log" || code=$?
[ "$code" -eq 0 ] || code=1
[ "$what" = unit ] || exit $code

# Hand the per-test results to integrate, and fail when a chosen test didn't run.
grep -E '^@@ (FAIL|CRASH) ' "$tmp/out.log" | awk '{print $3}' > "$tmp/failed" || true
grep -E '^@@ PASS ' "$tmp/out.log" | awk '{print $3}' > "$tmp/passed" || true
[ -n "${INTEGRATE_FAILED:-}" ] && cat "$tmp/failed" >> "$INTEGRATE_FAILED"
[ -n "${INTEGRATE_PASSED:-}" ] && cat "$tmp/passed" >> "$INTEGRATE_PASSED"
if [ "$code" -eq 0 ] && [ -n "${APOLLO_TESTS:-}" ]; then
  grep -E '^@@ ' "$tmp/out.log" | awk '{print $3}' > "$tmp/ran"
  [ -n "${INTEGRATE_SKIP:-}" ] && [ -f "$INTEGRATE_SKIP" ] && cat "$INTEGRATE_SKIP" >> "$tmp/ran"
  IFS=, read -ra names <<< "$APOLLO_TESTS"
  for n in "${names[@]}"; do
    [ -n "$n" ] || continue
    if [[ $n == *.* ]]; then grep -qxF "$n" "$tmp/ran" || { echo "chosen test didn't run: $n"; code=1; }
    else
      suites=$(file_suites "$n" | tr ':' '\n' | sed -E 's#^\*/##; s#\.\*$##' | sort -u)
      grep -qE "(^|/)($(echo "$suites" | paste -sd'|' -))\." "$tmp/ran" || { echo "no test of $n ran"; code=1; }
    fi
  done
fi
echo "unit: $(wc -l < "$tmp/passed" | tr -d ' ') passed, $(wc -l < "$tmp/failed" | tr -d ' ') failed"
exit $code

# Benchmark only, not for merge. Sourced from the repository root.
set -u
OUT=/tmp/bench; mkdir -p $OUT
PROXY_PORT=48911
now() { date +%s%N; }
secs() { awk -v a="$1" -v b="$2" 'BEGIN { printf "%.2f", (b - a) / 1e9 }'; }
settle() { for i in $(seq 1 240); do ls -d /tmp/blacksmith-save-* >/dev/null 2>&1 || break; sleep 0.5; done; }
fresh() { rm -rf "$OUT/state"; mkdir -p "$OUT/state/temp" "$OUT/state/dir"; export RUNNER_TEMP_BENCH="$OUT/state/temp" BLACKSMITH_JEST_DIR="$OUT/state/dir"; }
start_proxy() {
  node frontend/.bench/proxy.mjs $PROXY_PORT "$OUT/.tok" > "$OUT/proxy.log" 2>&1 &
  for i in $(seq 1 50); do grep -q ready "$OUT/proxy.log" 2>/dev/null && break; sleep 0.2; done
  cat "$OUT/proxy.log"
  local tok; tok=$(cat "$OUT/.tok"); echo "::add-mask::$tok"; rm -f "$OUT/.tok"
  export BLACKSMITH_VM_TOKEN="$tok" BLACKSMITH_TEST_RECORDS_URL="http://127.0.0.1:$PROXY_PORT"
}
mark() { curl -s "http://127.0.0.1:$PROXY_PORT/__mark?label=$1" > /dev/null; }
dump() { echo "BENCHNET run=$1 $(curl -s "http://127.0.0.1:$PROXY_PORT/__dump?label=$1")"; }
blines() { grep -a '\[blacksmith\]' "$1" | grep -av '^\s*\(run\|skip\) ' | sed 's/^[^[]*//' | grep -av '^\[blacksmith\]   ' | cut -c1-4000 | head -30; grep -a 'graph save refused' "$1" | head -3; }
# one NAME PLUGIN(off|cand|rel) KEY -- runs the project's own test command (Frontend CI jest job)
one() {
  local name="$1" plugin="$2" key="$3" start end rc
  fresh
  [ -n "${USE_PROXY:-}" ] && mark "$name"
  start=$(now)
  RUNNER_TEMP="$RUNNER_TEMP_BENCH" BENCH_PLUGIN="$plugin" BENCH_KEY="$key" bin/turbo run test --filter=@posthog/frontend --force --env-mode=loose -- --maxWorkers=2 --json --outputFile="$OUT/$name.json" > "$OUT/$name.log" 2>&1; rc=$?
  end=$(now)
  echo "BENCH run=$name plugin=$plugin chunk=${SHARD_INDEX:-} segment=${SEGMENT:-} sample=${SAMPLE:-} secs=$(secs $start $end) exit=$rc"
  blines "$OUT/$name.log"
  grep -a -E '(Test Suites|Tests|Time):' "$OUT/$name.log" | sed 's/\x1b\[[0-9;]*m//g'
  [ -s "$OUT/$name.json" ] || tail -60 "$OUT/$name.log"
  node frontend/.bench/results.cjs "$OUT/$name.json" "$OUT/$name.failed.json" "$name" || true
  settle
  [ -n "${USE_PROXY:-}" ] && dump "$name"
  return 0
}
# jestrun NAME PLUGIN KEY ARGS... -- jest directly in frontend/ (listings and filtered real runs)
jestrun() {
  local name="$1" plugin="$2" key="$3" start end rc; shift 3
  fresh
  [ -n "${USE_PROXY:-}" ] && mark "$name"
  start=$(now)
  (cd frontend && RUNNER_TEMP="$RUNNER_TEMP_BENCH" BENCH_PLUGIN="$plugin" BENCH_KEY="$key" ./node_modules/.bin/jest --testPathPattern='(frontend/|products/|common/)' --forceExit --maxWorkers=2 "$@") > "$OUT/$name.out" 2> "$OUT/$name.log"; rc=$?
  end=$(now)
  local sel=""
  if printf '%s\n' "$@" | grep -q -- '--listTests'; then sel=$(node -e 'const p=require("path");const l=JSON.parse(require("fs").readFileSync(process.argv[1],"utf8")).map(f=>p.relative(process.cwd(),f)).sort();console.log("listed="+l.length+" listdigest="+require("crypto").createHash("sha256").update(l.join("\n")).digest("hex").slice(0,12)+" seeded_test_listed="+l.some(f=>f.endsWith("benchSeeded.test.ts"))+" seeded2_test_listed="+l.some(f=>f.endsWith("benchSeeded2.test.ts")))' "$OUT/$name.out" 2>/dev/null); fi
  echo "BENCH run=$name plugin=$plugin secs=$(secs $start $end) exit=$rc $sel"
  blines "$OUT/$name.log"
  grep -a -E '(Test Suites|Tests):' "$OUT/$name.log" | sed 's/\x1b\[[0-9;]*m//g'
  settle
  [ -n "${USE_PROXY:-}" ] && dump "$name"
  return 0
}

#!/usr/bin/env bash
# Release benchmark of the jest plugin built from main. Not for merge. Run from the repository root.
set -u
SAMPLE="$1"; SEGMENT="$2"
KEY="rc-${GITHUB_RUN_ID}-${GITHUB_RUN_ATTEMPT}-${SEGMENT}-s${SAMPLE}"
mkdir -p /tmp/bench
settle() { for i in $(seq 1 120); do ls -d /tmp/blacksmith-save-* "${TMPDIR:-/tmp}"/blacksmith-save-* >/dev/null 2>&1 || break; sleep 0.5; done; }
one() { # name plugin(on|off) key
  local name="$1" plugin="$2" key="$3" start end rc
  start=$(date +%s.%N)
  BENCH_PLUGIN="$plugin" BENCH_KEY="$key" bin/turbo run test --filter=@posthog/frontend --force --env-mode=loose -- --maxWorkers=2 --json --outputFile="/tmp/bench/$name.json" > "/tmp/bench/$name.log" 2>&1; rc=$?
  end=$(date +%s.%N)
  echo "BENCH run=$name chunk=$SHARD_INDEX segment=$SEGMENT sample=$SAMPLE secs=$(echo "$end - $start" | bc) exit=$rc"
  grep -a '\[blacksmith\]' "/tmp/bench/$name.log" | sed 's/^[^[]*//' | cut -c1-3000 | head -20
  grep -a -E '(Test Suites|Tests|Time):' "/tmp/bench/$name.log" | sed 's/\x1b\[[0-9;]*m//g'
  [ -s "/tmp/bench/$name.json" ] || tail -40 "/tmp/bench/$name.log"
  node -e '
    const fs = require("fs"), path = require("path");
    const r = JSON.parse(fs.readFileSync(process.argv[1], "utf8"));
    const failed = [];
    for (const f of r.testResults) for (const t of f.assertionResults) if (t.status === "failed") failed.push(path.relative(process.cwd(), f.name) + " > " + t.fullName);
    const files = r.testResults.filter((f) => f.status === "failed").map((f) => path.relative(process.cwd(), f.name));
    failed.sort(); files.sort();
    fs.writeFileSync(process.argv[2], JSON.stringify({ failed, files }));
    console.log("BENCHRES run=" + process.argv[3] + " suites=" + r.numTotalTestSuites + " ran=" + r.testResults.length + " tests=" + r.numTotalTests + " passed=" + r.numPassedTests + " failed=" + r.numFailedTests + " failedfiles=" + files.length + " failedsuites=" + r.numFailedTestSuites);
  ' "/tmp/bench/$name.json" "/tmp/bench/$name.failed.json" "$name" || true
  settle
}
one warm-off off -
one warm-on on "$KEY-warm"
one baseline off -
one first on "$KEY"
one unchanged on "$KEY"
sed -i 's#return string.charAt(0).toUpperCase() + string.slice(1)#return string.charAt(0).toUpperCase() + string.slice(1).toLowerCase()#' frontend/src/lib/utils.tsx
git diff --stat -- frontend/src
one change-baseline off -
one change on "$KEY"
node -e '
  const fs = require("fs");
  const a = JSON.parse(fs.readFileSync("/tmp/bench/change-baseline.failed.json", "utf8"));
  const b = JSON.parse(fs.readFileSync("/tmp/bench/change.failed.json", "utf8"));
  const missed = a.failed.filter((t) => !b.failed.includes(t));
  const extra = b.failed.filter((t) => !a.failed.includes(t));
  console.log("BENCHCMP baseline_failed=" + a.failed.length + " on_failed=" + b.failed.length + " missed=" + missed.length + " extra=" + extra.length + " baseline_failedfiles=" + a.files.length + " on_failedfiles=" + b.files.length);
  for (const t of missed) console.log("MISSED " + t);
  for (const t of extra) console.log("EXTRA " + t);
'
git checkout -- frontend/src/lib/utils.tsx
if [ "$SAMPLE" = 1 ]; then
  python3 frontend/.bench/capture_store.py /tmp/captured 48731 & STORE=$!
  sleep 1
  BLACKSMITH_TEST_RECORDS_URL=http://127.0.0.1:48731 BLACKSMITH_VM_TOKEN=fake-vm-token one capture on "$KEY-capture"
  sleep 3; kill $STORE
  python3 frontend/.bench/inspect_capture.py /tmp/captured frontend src node_modules .test. .tsx react jest utils scenes products posthog kea lemon renders should http /home/ localhost BlacksmithOSSTests
fi
exit 0

#!/usr/bin/env bash
# Benchmark only, not for merge: release checklist step 3 (overhead), one shard, one sample.
source frontend/.bench/lib.sh
KEY="ovh-${GITHUB_RUN_ID}-${GITHUB_RUN_ATTEMPT}-${SEGMENT}-${SHARD_INDEX}-s${SAMPLE}"
rm -f frontend/src/lib/benchSeeded.test.ts frontend/src/lib/benchSeededHelper.ts
one warm-off off -
if [ $((SAMPLE % 2)) = 1 ]; then
  one baseline off -; one first cand "$KEY"; one unchanged cand "$KEY"
else
  one first cand "$KEY"; one unchanged cand "$KEY"; one baseline off -
fi
sed -i 's#return string.charAt(0).toUpperCase() + string.slice(1)$#return string.charAt(0).toUpperCase() + string.slice(1).toLowerCase()#' frontend/src/lib/utils.tsx
git diff --stat -- frontend/src/lib/utils.tsx
if [ $((SAMPLE % 2)) = 1 ]; then
  one change-baseline off -; one change cand "$KEY"
else
  one change cand "$KEY"; one change-baseline off -
fi
node frontend/.bench/compare.cjs "$OUT/change-baseline.failed.json" "$OUT/change.failed.json"
node -e 'const fs=require("fs");const a=JSON.parse(fs.readFileSync(process.argv[1]));const b=JSON.parse(fs.readFileSync(process.argv[2]));console.log("BENCHUNCHANGED ran="+b.ran.length+" first_failedfiles="+a.files.length);for(const f of b.ran) console.log("UNCHANGED_RAN "+f+(a.files.includes(f)?" (failed in first)":""))' "$OUT/first.failed.json" "$OUT/unchanged.failed.json"
git checkout -- frontend/src/lib/utils.tsx
exit 0

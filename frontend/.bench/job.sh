#!/usr/bin/env bash
# Benchmark only, not for merge: what a job of the bench branch runs.
source frontend/.bench/lib.sh
POP="pop-${BENCH_CAMPAIGN}"
PHASE=$(cat frontend/.bench/phase 2>/dev/null || echo none)
B="${GITHUB_REF_NAME##*-}"   # last part of the branch name
echo "BENCHJOB kind=$KIND phase=$PHASE idx=${IDX:-} node=$(node -v)"
# What the project's test command builds before Jest runs: listings and direct Jest runs need the same tree.
prep() { bin/turbo run build --filter='@posthog/frontend^...' > "$OUT/prep.log" 2>&1; (cd frontend && pnpm build:products) >> "$OUT/prep.log" 2>&1; echo "BENCHPREP exit=$?"; }
order() { if [ $(( $1 % 2 )) = 0 ]; then echo "rel cand"; else echo "cand rel"; fi; }
hide_seeded() { mkdir -p "$OUT/hidden"; if [ "$PHASE" = listing2 ]; then mv frontend/src/lib/benchSeeded2.test.ts frontend/src/lib/benchSeeded2Helper.ts "$OUT/hidden/"; else mv frontend/src/lib/benchSeeded.test.ts frontend/src/lib/benchSeededHelper.ts "$OUT/hidden/"; fi 2>/dev/null; }
show_seeded() { mv "$OUT"/hidden/* frontend/src/lib/ 2>/dev/null; true; }
case "$KIND" in
overhead)
  bash frontend/.bench/overhead.sh ;;
seed)
  NN=$((10#$B))
  if [ "$PHASE" = advance ]; then sed -i 's#return value \* 2#return value + value#' frontend/src/lib/benchSeededHelper.ts; fi
  if [ $NN -gt 0 ]; then f=$(sed -n "${NN}p" frontend/.bench/seedfiles.txt); printf '\n;(globalThis as any).__benchSeed%s = %s\n' $NN $NN >> "$f"; echo "seed edit #$NN"; fi
  git status --short | sed 's/^/TREE /'
  start_proxy; export USE_PROXY=1 SHARD_INDEX=1 SHARD_COUNT=1
  for b in $(order $NN); do one "seed-$PHASE-$b" $b "$POP-$b"; done ;;
measure)
  start_proxy; export USE_PROXY=1
  if [ "$PHASE" = init ]; then
    hide_seeded; export SHARD_INDEX=1 SHARD_COUNT=1
    for b in $(order 0); do one "m-init-$b" $b "$POP-$b"; done
  else
    prep
    jestrun discovered off - --listTests --json
    for p in $(seq 1 ${PAIRS:-6}); do
      o=$(order $((p + IDX)))
      hide_seeded
      for w in all 1 2; do sh=(); [ $w != all ] && sh=(--shard=$w/2)
        for b in $o; do jestrun "list-covered-$w-p$p-$b" $b "$POP-$b" --listTests --json "${sh[@]}"; done; done
      show_seeded
      for w in all 1 2; do sh=(); [ $w != all ] && sh=(--shard=$w/2)
        for b in $o; do jestrun "list-mostly-$w-p$p-$b" $b "$POP-$b" --listTests --json "${sh[@]}"; done; done
    done
    H=frontend/src/lib/benchSeededHelper.ts; [ "$PHASE" = listing2 ] && H=frontend/src/lib/benchSeeded2Helper.ts
    sed -i 's#return value \* \([23]\)$#return value * \1 + 0#' $H
    for b in $(order $IDX); do jestrun "list-edit-$b" $b "$POP-$b" --listTests --json; done
    sed -i 's#return value \* \([23]\) + 0#return value * \1#' $H
  fi ;;
fresh)
  start_proxy; export USE_PROXY=1 SHARD_INDEX=1 SHARD_COUNT=1
  NN=$((10#$B))
  for b in $(order $NN); do one "fresh-first-$b" $b "$POP-$b"; done
  for b in $(order $((NN + 1))); do one "fresh-again-$b" $b "$POP-$b"; done ;;
shards)
  start_proxy; export USE_PROXY=1 SHARD_COUNT=2
  if [ "$B" = sA ]; then s="1 2"; else s="2 1"; fi
  for b in cand rel; do for i in $s; do SHARD_INDEX=$i one "shard$i-$b" $b "$POP-$b"; done; done ;;
filter)
  start_proxy; export USE_PROXY=1; prep
  if [ "$PHASE" = hidden ]; then
    for b in cand rel; do jestrun "filter-hidden-$b" $b "$POP-$b" --testPathIgnorePatterns '/node_modules/' '/services/mcp/' 'benchSeeded'; done
  else
    for b in cand rel; do jestrun "filter-wide-$b" $b "$POP-$b"; done
  fi ;;
esac
exit 0

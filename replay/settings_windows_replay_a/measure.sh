#!/bin/bash
# Like measure2.sh, but starts again when the tool ends without its report: ahk-process.cjs can
# read plan.tsv half written and crash. The verdicts already given are kept.
W=apps/ergoptia/src/windows; F=$W/settings/engine/migration/migrate.ahk
for p in capped full; do
  b=(); [ $p = capped ] && b=(--mutant-budget=60)
  for try in 1 2 3 4 5 6; do
    rm -f ~/replay/v2-$p.json
    echo "START v2-$p try=$try $(date -u +%FT%TZ)" >> ~/replay/state3
    node tools/mutation/run.cjs tools/mutation/modules/settings-windows.mutation.json --file=$F --workers=4 --quick "${b[@]}" --report=$HOME/replay/v2-$p.json > ~/replay/v2-$p.$try.log 2>&1
    c=$?
    if [ -f ~/replay/v2-$p.json ]; then echo "END v2-$p exit=$c $(date -u +%FT%TZ)" >> ~/replay/state3; break; fi
    echo "CRASH v2-$p exit=$c $(date -u +%FT%TZ)" >> ~/replay/state3
    grep -q "reading 'replace'" ~/replay/v2-$p.$try.log || exit 2
  done
  [ -f ~/replay/v2-$p.json ] || exit 2
done
sha256sum -c ~/replay/v2.sha >> ~/replay/state3 2>&1
echo DONE >> ~/replay/state3

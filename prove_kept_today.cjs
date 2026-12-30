// prove_kept_today.cjs
//
// Hands the named kills of earlier runs to « --prove-kept » with today's state of their test.
// Why: ahk-kill-state.cjs takes the word « in » of a top-level « for Row in [[ » of a test file for a variable, so one changed table
// voids the state of every kill, and « --prove-kept » says « 0 kept kill(s) to prove ». Needed until that is repaired.
// Safe: only kills whose SOURCE is unchanged are handed over, and the proof alone keeps them (the test green without the mutant,
// red with it, in a fresh process). Your cache must be the one of the earlier runs, in .mutation-cache/.
//   node -r <absolute path>/prove_kept_today.cjs tools/mutation/run.cjs <configuration> --prove-kept --report=<json>
'use strict';
const path = require('node:path');
if (!process.argv.includes('--prove-kept')) throw new Error('prove_kept_today.cjs needs --prove-kept');
const verdicts = require(path.join(process.cwd(), 'tools/mutation/verdicts.cjs'));
const original = verdicts.pending;
let first = true;
verdicts.pending = (name, lane, mutants, cache, ...rest) => {
	if (first && lane.proveKill) {
		first = false;
		const measured = new Set(lane.coverage.all.map(({ file, test }) => `${file}\0${test}`));
		const count = { handed: 0, current: 0, gone: 0 };
		for (const mutant of mutants) {
			const known = cache.get(verdicts.identify(name, mutant));
			if (known?.state !== 'killed' || !known.killer) continue;
			const { file, test } = known.killer;
			const state = measured.has(`${file}\0${test}`) ? lane.killStateOf(file) : undefined;
			if (!state) count.gone += 1;
			else if (known.tests.length === 1 && known.tests[0][1] === state) count.current += 1;
			else {
				known.tests = [[file, state]];
				delete known.confirmed;
				count.handed += 1;
			}
		}
		console.log(`prove-kept-today: ${count.handed} named kills handed to the proof, ${count.current} already in today's state, ${count.gone} whose test is gone`);
	}
	return original(name, lane, mutants, cache, ...rest);
};

'use strict';
// Judges only the mutants a doubtful test reaches (ERGOPTI_ONLY=<list>, one test path a line);
// no other kill can rest on such a test. The rest is « not run ».
const fs = require('node:fs');
const path = require('node:path');
const verdicts = require(path.join(process.cwd(), 'tools/mutation/verdicts.cjs'));
const bad = new Set(fs.readFileSync(process.env.ERGOPTI_ONLY, 'utf8').split('\n').filter(Boolean));
const { pending } = verdicts;
verdicts.pending = (name, lane, mutants, ...rest) => {
	const mine = mutants.filter(
		(m) => m.lanes.includes(name) && (m.state === 'survived' || lane.select(m.paths, m).some((test) => bad.has(test)))
	);
	for (const m of mutants) if (!mine.includes(m) && !m.state && !m.settled) m.elsewhere = true;
	const todo = pending(name, lane, mine, ...rest);
	for (const m of mutants) if (m.elsewhere && !m.state) m.state = 'not run';
	for (const m of mine) if (m.state === 'not run') m.state = undefined;
	console.log(`${name}: ${mine.length} mutants reached by a doubtful test, ${todo.length} to run`);
	return todo;
};

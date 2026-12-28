// tools/ci/windows/windows-replay-sequence.cjs

/** Throwaway: names the tests that leave a hosted desktop unable to pass the red one. */
'use strict';

const fs = require('node:fs');
const path = require('node:path');

async function playSequence(sweep, plan, red, directory, run) {
	if (!sweep) return;
	const module = plan.filter(({ group }) => group === 'keymap-gestures').map((row) => row.name);
	let runs = 0;
	const isRed = async (before, says) => {
		const label = `sweep-${++runs}`;
		const kept = path.join(directory, `${label}.list.txt`);
		fs.writeFileSync(kept, `${[...before, red].join('\n')}\n`);
		await run(label, [`--list=${kept}`, '--list-order']).catch(() => null);
		const said = fs.readFileSync(path.join(directory, `${label}.tap.txt`), 'utf8');
		const answer = /^not ok/m.test(said);
		console.log(`SWEEP ${label} ${says}: ${answer ? 'RED' : 'green'}`);
		return answer;
	};
	const clean = async () => {
		await isRed([], 'alone, not cleaned');
		return !(await isRed(module.slice(0, sweep.cleaner), 'after the cleaner'));
	};
	await isRed([], 'alone at first');
	for (let from = sweep.from; from < sweep.to; from += sweep.size) {
		const group = module.slice(from, Math.min(from + sweep.size, sweep.to));
		if (!(await isRed(group, `tests ${from + 1} to ${from + group.length}`))) continue;
		if (!(await clean())) return;
		for (const [index, name] of group.entries())
			if (await isRed([name], `test ${from + index + 1} ${name}`)) await clean();
	}
}

module.exports = { playSequence };

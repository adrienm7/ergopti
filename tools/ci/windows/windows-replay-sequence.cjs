// tools/ci/windows/windows-replay-sequence.cjs

/** Throwaway: a stated sequence of runs of one test on one hosted desktop. */
'use strict';

const fs = require('node:fs');
const path = require('node:path');

async function playSequence(steps, plan, red, directory, run) {
	const module = plan.filter(({ group }) => group === 'keymap-gestures').map((row) => row.name);
	const last = module.indexOf(red);
	for (const [index, step] of (steps ?? []).entries()) {
		const label = `step-${index + 1}`;
		const kept = path.join(directory, `${label}.list.txt`);
		const before = module.slice(step.from ?? last, last);
		fs.writeFileSync(kept, `${[...before, red].join('\n')}\n`);
		Object.assign(process.env, step.env ?? {});
		await run(label, [`--list=${kept}`, '--list-order']).catch(() => null);
		for (const name of Object.keys(step.env ?? {})) delete process.env[name];
		const said = fs.readFileSync(path.join(directory, `${label}.tap.txt`), 'utf8');
		const lost = /^FAIL (.*)$/m.exec(said)?.[1] ?? '';
		const answer = /^not ok/m.test(said) ? 'RED' : 'green';
		console.log(`SEQUENCE ${label} ${JSON.stringify(step)}: ${answer} ${lost}`);
	}
}

module.exports = { playSequence };

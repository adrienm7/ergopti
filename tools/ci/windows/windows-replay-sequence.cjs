// tools/ci/windows/windows-replay-sequence.cjs

/** Throwaway: a stated sequence of runs of one test on one hosted desktop. */
'use strict';

const fs = require('node:fs');
const path = require('node:path');

/** Throwaway: which tests run before the red one in a step. */
function stepTests(step, module, red) {
	if (step.first) return [...module.slice(0, step.first), red];
	return [...(step.before ?? []), red];
}
/** Throwaway: the variables a step gives its process. */
function setStepVariable(step) {
	delete process.env.ERGOPTI_PROBE_UNHOOK;
	if (step.env) process.env[step.env] = '1';
}
/** Throwaway: a stated sequence of runs on one machine. */
async function playSequence(sequence, plan, red, directory, run) {
	const module = plan.filter(({ group }) => group === 'keymap-gestures').map((row) => row.name);
	for (const [index, step] of sequence.entries()) {
		const label = `step-${index + 1}`;
		const kept = path.join(directory, `${label}.list.txt`);
		fs.writeFileSync(kept, `${stepTests(step, module, red).join('\n')}\n`);
		setStepVariable(step);
		const order = step.plain ? [] : ['--list-order'];
		await run(label, [`--list=${kept}`, ...order]).catch(() => null);
		const said = fs.readFileSync(path.join(directory, `${label}.tap.txt`), 'utf8');
		console.log(`SEQUENCE ${label} ${step.says}: ${/^not ok/m.test(said) ? 'RED' : 'green'}`);
	}
}

module.exports = { playSequence };

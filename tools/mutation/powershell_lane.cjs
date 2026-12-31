// tools/mutation/powershell_lane.cjs

/**
 * ==============================================================================
 * MODULE: PowerShell Mutation Lane
 * DESCRIPTION:
 * Runs the tests a module lists (.ps1 files, and the Node checks that start
 * PowerShell) against one mutant of a script, in the private world of the shell
 * lane, the quickest first.
 *
 * FEATURES & RATIONALE:
 * 1. Each test first runs once over scripts that note their statements, so that
 *    a mutant is judged only by the tests that reach its statement. A statement
 *    is finer than a line: some workers hold a whole function on one.
 * 2. A test red over such a script reads its text or counts on its time: it is
 *    named and left out, as one red without any mutant is.
 * 3. The C# of the doubles is compiled once a run: it cost more than the tests.
 * 4. The scripts are written for Windows. A test that only runs there skips here,
 *    reaches no statement and judges nothing.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT } = require('../lib/repo-paths.cjs');
const { parses, weave } = require('./powershell_mutants.cjs');
const { twins } = require('./sandbox.cjs');
const { requireGuard, ShellLane } = require('./shell-lane.cjs');

/** The PowerShell tests of a module, in the sandboxes. */
class PowerShellLane extends ShellLane {
	constructor(options) {
		super(options);
		const { mutated, files, tree } = options;
		this.compiled = `${path.dirname(options.roots[0])}/compiled`;
		fs.mkdirSync(this.compiled, { recursive: true });
		this.scripts = mutated.map((file) => ({ file, copies: twins(file, files, tree) }));
		// Set by measure(): the statements each test reaches, « <script>-<rank> ».
		this.reached = new Map();
	}

	/** Runs one test, with the folder where the tests keep what they compile. */
	run(worker, file, timeoutMs, folders = []) {
		const variables = { ERGOPTI_COMPILED_DOUBLES: this.compiled, POWERSHELL_TELEMETRY_OPTOUT: '1' };
		return super.run(worker, file, timeoutMs, [...folders, this.compiled], variables);
	}

	/** The tests that reach a mutant's statement, quickest first. */
	select(paths, { statement }) {
		const script = this.scripts.findIndex(({ file }) => file === paths[0]);
		return this.order.filter((test) => this.reached.get(test).has(`${script}-${statement}`));
	}

	loads(texts) {
		return parses(texts);
	}

	/** Runs a test unmutated, then over the scripts that note what they run. */
	async measure(file, worker) {
		await super.measure(file, worker);
		if (!this.limits.has(file)) return;
		const { root } = this.sandboxes[worker];
		const folder = `${root}-reached`;
		fs.mkdirSync(folder);
		try {
			this.scripts.forEach(({ file: script, copies }, index) => {
				const source = fs.readFileSync(path.join(this.tree, script), 'utf8');
				const text = weave(source, `${folder}/${index}-`);
				for (const copy of copies) fs.writeFileSync(path.join(root, copy), text);
			});
			const { status } = await this.run(worker, file, this.limits.get(file).limit, [folder]);
			if (status === 0) this.reached.set(file, new Set(fs.readdirSync(folder)));
			else {
				console.log(`  red over a script that notes what it runs, left out: ${file}`);
				this.limits.delete(file);
			}
		} finally {
			fs.rmSync(folder, { recursive: true, force: true });
			this.sandboxes[worker].clean();
		}
	}
}

/**
 * Prepares the lane: runs each listed test once as it is and once to see what it reaches.
 * @param {{tests: (file: string) => boolean, mutated: string[], files: string[], roots: string[], each: Function, tree?: string, minTimeoutMs?: number}} options `tree` is the checkout the sandboxes copy.
 * @returns {Promise<PowerShellLane>}
 */
async function openPowerShellLane(options) {
	requireGuard();
	const lane = new PowerShellLane({ tree: REPO_ROOT, ...options });
	if (lane.checks.size === 0) throw new Error('the powershell lane selects no test');
	await options.each([...lane.checks.keys()], (file, worker) => lane.measure(file, worker));
	if (lane.limits.size === 0) throw new Error('no test of the powershell lane is green');
	lane.order = [...lane.limits]
		.sort((left, right) => left[1].ms - right[1].ms)
		.map(([file]) => file);
	return lane;
}

module.exports = { openPowerShellLane };

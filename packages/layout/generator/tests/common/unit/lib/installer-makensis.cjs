// packages/layout/generator/tests/common/unit/lib/installer-makensis.cjs

/**
 * ==============================================================================
 * MODULE: Fake makensis
 * DESCRIPTION:
 * A stand-in makensis placed alone on PATH. It records its arguments, its
 * folder and the files it sees, writes the output files it is told to and exits
 * as told.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

// The fake reads plan.json beside it and appends each call to calls.jsonl.
const FAKE = `#!${process.execPath}
const fs = require('node:fs');
const path = require('node:path');
const plan = JSON.parse(fs.readFileSync(path.join(__dirname, 'plan.json'), 'utf8'));
const argv = process.argv.slice(2);
const files = {};
const walk = (dir, prefix) => {
	for (const entry of fs.readdirSync(dir, { withFileTypes: true }))
		if (entry.isDirectory()) walk(path.join(dir, entry.name), prefix + entry.name + '/');
		else files[prefix + entry.name] = fs.readFileSync(path.join(dir, entry.name), 'utf8');
};
const probe = argv[0] === '-VERSION';
// Refuse to read, write or remove anything outside the build's own temporary folder:
// a mutant that drops the build's cwd would otherwise hand the fake the whole checkout.
const own = /^kbd-(stub|installer)-/.test(path.basename(process.cwd()));
if (!probe && !own) {
	process.stderr.write('fake makensis: not in a build folder');
	process.exit(3);
}
if (!probe) walk(process.cwd(), '');
fs.appendFileSync(path.join(__dirname, 'calls.jsonl'),
	JSON.stringify({ argv, cwd: process.cwd(), files }) + '\\n');
if (probe) {
	if (plan.vanish) fs.unlinkSync(__filename);
	process.stdout.write(plan.version);
	process.exitCode = plan.versionStatus;
} else {
	for (const [name, content] of Object.entries(plan.outputs)) fs.writeFileSync(name, content);
	if (plan.removeFolder) fs.rmSync(process.cwd(), { recursive: true });
	process.stdout.write(plan.stdout);
	process.stderr.write(plan.stderr);
	process.exitCode = plan.status;
}
`;

/** A fake toolbox: each fake() or noTool() call gets a fresh folder, alone on PATH. */
function makensisSandbox() {
	// Made at the first fake, and removed on exit too: the mutation harness stops the
	// process at the first failed test, so an after() hook alone would leave it behind.
	let root;
	let tool;
	let runs = 0;
	const savedPath = process.env.PATH;
	const dispose = () => {
		process.env.PATH = savedPath;
		if (root) fs.rmSync(root, { recursive: true, force: true });
	};
	process.once('exit', dispose);
	const noTool = () => {
		root ??= fs.mkdtempSync(path.join(os.tmpdir(), 'installer-fake-'));
		tool = path.join(root, `${runs++}`);
		fs.mkdirSync(tool);
		process.env.PATH = tool;
	};
	const calls = () => {
		const log = path.join(tool, 'calls.jsonl');
		if (!fs.existsSync(log)) return [];
		return fs.readFileSync(log, 'utf8').trim().split('\n').map(JSON.parse);
	};
	return {
		noTool,
		calls,
		dispose,
		restorePath: () => (process.env.PATH = savedPath),
		/** Puts a fresh fake alone on PATH; `plan` says how it behaves. */
		fake(plan = {}) {
			noTool();
			fs.writeFileSync(path.join(tool, 'makensis'), FAKE, { mode: 0o755 });
			const full = {
				version: 'v3.10-2\n',
				versionStatus: 0,
				outputs: { 'ergopti-layout-setup.exe': 'STUB', 'ergopti-setup.exe': 'SETUP' },
				stdout: '',
				stderr: '',
				status: 0,
				...plan
			};
			fs.writeFileSync(path.join(tool, 'plan.json'), JSON.stringify(full));
		},
		/** The one build call, run in a fresh temporary folder that is gone afterwards. */
		buildCall(prefix) {
			const builds = calls().filter((call) => call.argv[0] !== '-VERSION');
			assert.equal(builds.length, 1);
			const { cwd } = builds[0];
			assert.equal(path.dirname(cwd), fs.realpathSync(os.tmpdir()));
			assert.ok(path.basename(cwd).startsWith(prefix), cwd);
			assert.equal(fs.existsSync(cwd), false, 'the temporary folder is removed');
			return builds[0];
		}
	};
}

module.exports = { makensisSandbox };

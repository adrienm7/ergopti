// tools/mutation/swift/survey-tests.cjs

/**
 * ==============================================================================
 * MODULE: Survey of the Launcher's Tests on Linux
 * DESCRIPTION:
 * Runs each of the launcher's tests alone, several times and without any mutant,
 * and writes the ones that cannot judge here, or not each time, to
 * needs-mac-tests.json, each with the first thing it lacked. The mutation lane refuses to start when another test fails, so a
 * test never stops judging unseen.
 *
 * USAGE: node survey-tests.cjs [<workers>]
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { caged, listTests, stage } = require('./cage.cjs');
const { compile, BUNDLE, MODULE } = require('./woven-build.cjs');
const { prepare } = require('./prepare-package.cjs');

const OUTPUT = path.join(__dirname, 'needs-mac-tests.json');
const TIMEOUT_MS = 60000;
const MAX_REASON = 120;
// A test that fails now and then would refuse a whole mutation run.
const RUNS = 5;

/** What a failed run lacked, from its own words. */
function lacked({ status, timedOut, needsMac, output }) {
	if (timedOut) return 'does not end here';
	const call = /^needs-mac: (.+)/m.exec(output);
	if (call) return `reaches ${call[1]}`;
	if (needsMac) return 'its worker reaches a call only a Mac answers';
	if (status === 0) return / skipped \(/.test(output) ? 'skips itself here' : null;
	const tool = /NSFilePath=(\/(?:usr\/|bin\/|sbin\/|Library\/)[^,}]*)/.exec(output);
	if (tool) return `runs ${tool[1]}`;
	const [, words] = /error: [\w.]+ : (.*)/.exec(output) || [null, 'stops without a word'];
	return `another answer of this system: ${words.trim()}`.slice(0, MAX_REASON);
}

async function main() {
	const workers = Number(process.argv[2]) || os.availableParallelism();
	const base = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-swift-survey-'));
	try {
		const { ok, output, products } = compile(prepare(path.join(base, 'tree')), workers);
		if (!ok) throw new Error(`the package does not build:\n${output.slice(-4000)}`);
		const folders = Array.from({ length: workers }, (_, worker) =>
			stage(products, path.join(base, `stage-${worker}`), { program: MODULE, bundle: BUNDLE })
		);
		const tests = listTests(folders[0]);
		const reasons = {};
		let next = 0;
		await Promise.all(
			folders.map(async (folder) => {
				while (next < tests.length) {
					const test = tests[next++];
					let reason = null;
					for (let run = 0; run < RUNS && !reason; run += 1)
						reason = lacked(await caged(folder, [test], TIMEOUT_MS));
					if (reason) reasons[test.slice(test.indexOf('.') + 1)] = reason;
				}
			})
		);
		const sorted = Object.fromEntries(Object.entries(reasons).sort(([a], [b]) => (a < b ? -1 : 1)));
		fs.writeFileSync(OUTPUT, `${JSON.stringify(sorted, null, '\t')}\n`);
		console.log(`${tests.length} tests, ${Object.keys(sorted).length} need a Mac`);
	} finally {
		fs.rmSync(base, { recursive: true, force: true });
	}
}

main().catch((error) => {
	console.error(error);
	process.exitCode = 1;
});

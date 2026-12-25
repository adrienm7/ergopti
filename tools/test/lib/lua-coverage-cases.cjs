// tools/test/lib/lua-coverage-cases.cjs

/**
 * ==============================================================================
 * MODULE: Lua Coverage Cases
 * DESCRIPTION:
 * What test-driver-mutation.cjs requires of a Lua test the line hook breaks: it
 * is measured by the files it loads, and judges every mutant of those files.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { LuaLane } = require('../../mutation/lua-lane.cjs');
const { rel } = require('../../lib/repo-paths.cjs');

const root = rel('ergoptia.linux');
const source = `${root}/core/clock.lua`;
const other = `${root}/core/other.lua`;
const precise = `${root}/tests/unit/test_precise.lua`;
const bounded = `${root}/tests/unit/test_bounded.lua`;
const broken = `${root}/tests/unit/test_broken.lua`;

/** A lane whose line hook breaks one test, and whose other test is red anyway. */
function laneOver(folder) {
	const box = path.join(folder, '0');
	fs.mkdirSync(box);
	const lane = new LuaLane({
		driver: 'linux',
		files: [],
		roots: [box],
		cache: new Map(),
		repo: folder
	});
	lane.modes = [];
	lane.launch = async (_worker, [file], env) => {
		const whole = env.ERGOPTI_MUTATION_COVERAGE_WHOLE === '1';
		lane.modes.push(`${path.posix.basename(file)} ${whole ? 'files' : 'lines'}`);
		if (file === broken || (file === bounded && !whole)) return { status: 1 };
		const lines = whole ? '*' : '10,12';
		const rows = [file, source].map((name) => `${path.join(box, name)}\t${lines}\n`);
		fs.writeFileSync(env.ERGOPTI_MUTATION_COVERAGE, rows.join(''));
		return { status: 0 };
	};
	return lane;
}

/** Runs every case. */
async function checkLuaCoverage() {
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-mutation-lua-'));
	try {
		const lane = laneOver(folder);
		for (const file of [precise, bounded, broken]) await lane.measure(file, 0);
		assert.deepEqual(
			lane.modes,
			[
				'test_precise.lua lines',
				'test_bounded.lua lines',
				'test_bounded.lua files',
				'test_broken.lua lines',
				'test_broken.lua files'
			],
			'only a test the line hook breaks is measured by its files'
		);
		const reaching = (file, line) => lane.select([file], { line, endLine: line });
		assert.deepEqual(reaching(source, 10), [precise, bounded]);
		assert.deepEqual(
			reaching(source, 11),
			[precise, bounded],
			'the statement around a line is still searched for the measured tests'
		);
		assert.deepEqual(reaching(source, 5), [bounded], 'a line no measured test runs');
		assert.deepEqual(reaching(other, 10), [], 'a file it never loads');
		await lane.measure(bounded, 0);
		assert.equal(lane.modes.length, 5, 'its measure is kept');
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

module.exports = { checkLuaCoverage };

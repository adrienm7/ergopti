// tools/test/lib/kill-order-cases.cjs

/**
 * ==============================================================================
 * MODULE: Kill Order Cases
 * DESCRIPTION:
 * What test-driver-mutation.cjs requires of the order the tests of a mutant run
 * in: the likeliest to kill it first, and the same verdict whatever the order.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { KillOrder } = require('../../mutation/kill-order.cjs');
const { LuaLane } = require('../../mutation/lua-lane.cjs');
const { rel } = require('../../lib/repo-paths.cjs');

const root = rel('ergoptia.linux');
const source = `${root}/core/i18n/engine/locale.lua`;
const unit = (name) => `${root}/tests/unit/${name}.lua`;

/** The latest killer leads, then the source's own tests, then the quickest. */
function checkOrder() {
	const times = {
		[unit('ai/test_quick')]: 1,
		[unit('ai/test_slow')]: 90,
		[unit('core/i18n/engine/test_plural')]: 40,
		[unit('core/i18n/engine/test_locale_files')]: 70
	};
	const files = Object.keys(times);
	const order = new KillOrder();
	const sorted = (of) => order.sort(of, files, (file) => ({ file, ms: times[file] }));
	const [quick, slow, plural, locale] = files;
	assert.deepEqual(sorted(source), [locale, plural, quick, slow]);
	order.record(source, quick);
	order.record(source, slow);
	order.record(source, slow);
	assert.deepEqual(sorted(source), [slow, quick, locale, plural], 'the latest killer first');
	assert.deepEqual(
		sorted(`${root}/ai/other.lua`),
		[quick, slow, plural, locale],
		'the killers of a source say nothing of another one'
	);
	assert.deepEqual(files, Object.keys(times), 'the list given keeps its order');
}

/** A lane whose runs fail when they hold one of these files. */
function laneOver(files, red) {
	const lane = new LuaLane({
		driver: 'linux',
		files: [],
		roots: ['/tmp/none/0'],
		cache: new Map()
	});
	for (const [index, file] of files.entries()) lane.coverage.set(file, { ms: index });
	lane.runs = [];
	lane.launch = async (_worker, chunk) => {
		lane.runs.push(chunk);
		const killer = chunk.find((file) => red.includes(file));
		const loaded = killer ? chunk.slice(0, chunk.indexOf(killer) + 1) : chunk;
		const named = loaded.map((file) =>
			file.slice(root.length + 1, -'.lua'.length).replaceAll('/', '.')
		);
		const output = named.map((name) => `>>> Loading ${name}\n`).join('');
		return { status: killer ? 1 : 0, output };
	};
	// The files are green on the unchanged source.
	lane.without = async () => true;
	return lane;
}

/** A mutant is killed when any file that reaches it is red, wherever it stands. */
async function checkVerdicts() {
	const files = Array.from({ length: 40 }, (_, index) => unit(`area/test_${index}`));
	const judge = (lane) => lane.judge(0, files, null, { file: source });
	for (const red of files) {
		const lane = laneOver(files, [red]);
		assert.equal((await judge(lane)).state, 'killed', `${red} kills from its place`);
		const again = await judge(lane);
		assert.equal(again.state, 'killed');
		assert.equal(lane.runs.at(-1)[0], red, 'and leads the next mutant of the source');
		assert.ok(again.tests.length < files.length, 'which it settles alone with a few others');
	}
	const lane = laneOver(files, []);
	const survived = await judge(lane);
	assert.equal(survived.state, 'survived');
	assert.deepEqual(survived.tests, files, 'the verdict names every file');
	assert.deepEqual(lane.runs.flat().sort(), [...files].sort(), 'each ran once before it');
	lane.launch = async () => ({ timedOut: true, output: '' });
	assert.equal((await judge(lane)).state, 'timeout');
}

/** Runs every case. */
async function checkKillOrder() {
	checkOrder();
	await checkVerdicts();
}

module.exports = { checkKillOrder };

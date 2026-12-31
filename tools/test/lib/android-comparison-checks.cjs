// tools/test/lib/android-comparison-checks.cjs

/**
 * ==============================================================================
 * MODULE: Checks Of The Comparison Of Two Keyboards
 * DESCRIPTION:
 * Holds, without a phone, the tool that compares the keyboard with Android's own:
 * what it sees of a keyboard, what it counts and what it calls worse.
 *
 * FEATURES & RATIONALE:
 * 1. A phone of its own, android-fake-phone.cjs, turns, stays upright or loses one
 *    keyboard, as the emulated ones did: each time the tool must say what it tried.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const YAML = require('yaml');
const repoPaths = require('../../lib/repo-paths.cjs');

const TOOL = repoPaths.abs('ergoptia.android', 'tools', 'compare-keyboards.cjs');
const Compared = require(TOOL);
const FAKE_PHONE = path.join(__dirname, 'android-fake-phone.cjs');

/** A keyboard is there when Android draws its window; one that is hidden or of an application is not. */
function checkDrawn() {
	const window = (name, on, visible) =>
		`  Window #7 Window{69c2adc u0 ${name}}:\n    mIsImWindow=true\n    isOnScreen=${on}\n    isVisible=${visible}\n`;
	assert.ok(Compared.drawn(window('InputMethod', true, true)));
	assert.ok(!Compared.drawn(window('InputMethod', true, false)));
	assert.ok(!Compared.drawn(window('InputMethod', false, true)));
	assert.ok(!Compared.drawn(window('probe/probe.Field', true, true)));
	assert.ok(
		!Compared.drawn(window('InputMethod', false, false) + window('probe/probe.Field', true, true)),
		'Another window on the screen does not count for the keyboard'
	);
}

/** Keys have many colors; the plain page has few, whatever comes before the points. */
function checkKeyed() {
	const picture = (color, header = 16) => {
		const [width, height] = [100, 100];
		const raw = Buffer.alloc(header + width * height * 4);
		raw.writeUInt32LE(width, 0);
		raw.writeUInt32LE(height, 4);
		for (let y = 0; y < height; y++)
			for (let x = 0; x < width; x++) raw.writeUInt32LE(color(x, y), header + (y * width + x) * 4);
		return raw;
	};
	for (const header of [12, 16]) {
		assert.ok(!Compared.keyed(picture(() => 7, header)), 'a plain page');
		assert.ok(Compared.keyed(picture((x) => x, header)), 'keys');
	}
	assert.ok(!Compared.keyed(picture((x, y) => (y < 50 ? x : 7))), 'the top of the page is not it');
}

/** One failure more than Android's own keyboard may be chance; two, or never being there, are not. */
function checkWorse() {
	const did = (good, tried = Compared.TIMES) => ({ deed: { good, tried } });
	const all = Compared.TIMES;
	assert.deepEqual(Compared.worse(did(all), did(all)), []);
	assert.deepEqual(Compared.worse(did(all - 1), did(all)), []);
	assert.deepEqual(Compared.worse(did(all - 2), did(all)), ['deed']);
	assert.deepEqual(
		Compared.worse(did(all - 3), did(all - 3)),
		[],
		'A fault of Android is not ours'
	);
	assert.deepEqual(Compared.worse(did(0, 0), did(all)), ['deed']);
}

/** Each thing is tried as often with each keyboard, and a tool that lacks time says so instead of being stopped. */
function checkCounted() {
	const visits = [
		{ deeds: ['opens', 'leaves'], visit: () => [true, false] },
		{ deeds: ['turns'], visit: () => [null] }
	];
	const all = Compared.TIMES;
	assert.deepEqual(
		Compared.count(visits, 34, () => false),
		{
			counts: {
				opens: { good: all, tried: all },
				leaves: { good: 0, tried: all },
				turns: { good: 0, tried: 0 }
			},
			whole: true
		}
	);
	let asked = 0;
	const late = () => asked++ === 2;
	const { counts, whole } = Compared.count(visits, 34, late);
	assert.deepEqual([counts.opens, whole], [{ good: 2, tried: 2 }, false]);
	const deeds = Compared.VISITS.flatMap((one) => one.deeds);
	assert.equal(deeds.length, 6, 'what the two keyboards are compared on');
	assert.equal(new Set(deeds).size, deeds.length);
	const { steps } = YAML.parse(
		fs.readFileSync(repoPaths.abs('github.workflows', 'android-emulator.yml'), 'utf8')
	).jobs.type;
	const step = steps.find(({ run }) => run?.includes('compare-keyboards.cjs'));
	assert.ok(Compared.GIVEN_MS < step['timeout-minutes'] * 60000, 'it ends before it is stopped');
}

/** The comparison on a phone that turns, or that stays upright. */
const onAFakePhone = (how) =>
	spawnSync(process.execPath, [FAKE_PHONE, TOOL, how], {
		encoding: 'utf8'
	});

/** The comparison leaves for the Home screen from a page on its side, or says that it tried nothing. */
function checkTurnsOfTheComparison() {
	const { status, stdout, stderr } = onAFakePhone('turns');
	assert.equal(status, 0, stderr);
	const { counts, left } = JSON.parse(stdout);
	assert.ok(left.length >= Compared.TIMES, 'the Home screen is visited');
	assert.ok(
		left.every((side) => side),
		'each time from a page on its side'
	);
	for (const [deed, { good, tried }] of Object.entries(counts))
		assert.deepEqual([good, tried], [Compared.TIMES, Compared.TIMES], deed);
	const loses = onAFakePhone('loses');
	assert.equal(loses.status, 0, loses.stderr);
	const told = Object.entries(JSON.parse(loses.stdout).counts);
	for (const [deed, { tried }] of told)
		assert.equal(tried, Compared.TIMES, `one loss takes no other try: ${deed}`);
	const missed = told.map(([, { good, tried }]) => tried - good);
	assert.equal(
		missed.reduce((sum, one) => sum + one),
		1,
		'a keyboard that did not come is one failure, and is said'
	);
	const stuck = JSON.parse(onAFakePhone('stays').stdout).counts;
	assert.deepEqual(
		Compared.untried(stuck),
		Object.keys(counts).filter((deed) => !deed.startsWith('opens') || deed.endsWith('side')),
		'a phone that does not turn proves nothing but that it opens upright'
	);
	const none = { good: 0, tried: 0 };
	assert.deepEqual(Compared.untried({ a: none, b: { good: 0, tried: 1 } }), ['a']);
}

/** Every check of the comparison. */
function checkComparison() {
	checkDrawn();
	checkKeyed();
	checkWorse();
	checkCounted();
	checkTurnsOfTheComparison();
}

module.exports = Object.freeze({ checkComparison });

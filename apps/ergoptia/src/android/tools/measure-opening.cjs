// apps/ergoptia/src/android/tools/measure-opening.cjs

/**
 * ==============================================================================
 * MODULE: Android Keyboard First Opening
 * DESCRIPTION:
 * On a running Android, opens the keyboard as after an install, without any data,
 * then several times as after a restart, its process started anew. Prints how long
 * each step of the opening took, as the keyboard itself noted it (Opening.java).
 *
 * FEATURES & RATIONALE:
 * 1. After an install the words are unpacked and prepared once; after a restart
 *    they only open. Both are told apart, since a person meets the first one once.
 * 2. The emojis are read at the first word that may name one: they are no part of
 *    an opening, and a step that shows them there tells they are read too early.
 * 3. No time is judged: an emulated phone is as slow as the machine that runs it.
 *    A step that never ends fails, since the keyboard would wait for it for ever.
 *
 * USAGE:  node {ergoptia.android}/tools/measure-opening.cjs   (after build-probe.cjs)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const carriedFiles = require('./carried-files.cjs');
const Phone = require('./phone.cjs');
const { spread } = require('./measure-frames.cjs');
const { ask, start } = require('./type-on-systems.cjs');
const { APP, OUT, shell, until } = Phone;

const RESULT = path.join(OUT, 'opening');
const RESTARTS = 6;
const MICROSECONDS = 1000;
/** What holds the main thread, then what other threads read meanwhile. */
const MAIN = ['created', 'view', 'shown', 'drawn'];
const BESIDE = ['hotstrings', 'learned', 'words'];
const CARRIES_WORDS = carriedFiles.variant() === carriedFiles.COMPLETE;

/**
 * The steps of an opening.
 * @param {string} told « name began ended;… », in microseconds since the first step began.
 * @returns {Record<string, {took: number, at: number}>} Milliseconds: how long each took, and when it ended.
 */
function stepsOf(told) {
	return Object.fromEntries(
		told
			.split(';')
			.filter(Boolean)
			.map((step) => {
				const [name, began, ended] = step.split(' ');
				return [name, { took: (ended - began) / MICROSECONDS, at: ended / MICROSECONDS }];
			})
	);
}

/** Opens the keyboard in a new process, and waits for every step to have ended. */
function open(prepare) {
	start(prepare, RESULT);
	const wanted = [...MAIN, ...BESIDE].filter((name) => CARRIES_WORDS || name !== 'words');
	return until('The end of every step of the opening', () => {
		const steps = stepsOf(ask('KEYBOARD', 'opening') ?? '');
		return wanted.every((name) => steps[name]) && steps;
	});
}

/** The steps of several openings: the median and the worst of each. */
function table(openings) {
	const row = (values) => {
		const { median, most } = spread(values);
		return { median: Number(median.toFixed(1)), worst: Number(most.toFixed(1)) };
	};
	const names = Object.keys(openings[0]);
	return {
		mainThread: row(openings.map((o) => MAIN.reduce((sum, name) => sum + o[name].took, 0))),
		...Object.fromEntries(names.map((name) => [name, row(openings.map((o) => o[name].took))])),
		...(openings[0].words && { wordsReadyAt: row(openings.map((o) => o.words.at)) })
	};
}

function main() {
	fs.rmSync(RESULT, { recursive: true, force: true });
	fs.mkdirSync(RESULT, { recursive: true });
	const installed = open(() => {
		Phone.install('test.apk');
		shell('pm', 'clear', APP);
	});
	const restarted = Array.from({ length: RESTARTS }, () => open(() => {}));
	const result = { afterInstall: table([installed]), afterRestart: table(restarted) };
	fs.writeFileSync(path.join(RESULT, 'result.json'), `${JSON.stringify(result, null, '\t')}\n`);
	for (const [when, rows] of Object.entries(result)) {
		console.log(`\n${when} (ms)`);
		console.table(rows);
	}
}

if (require.main === module) main();

module.exports = Object.freeze({ stepsOf, table });

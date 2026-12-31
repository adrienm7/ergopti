// tools/test/lib/android-fake-fields.cjs

/**
 * ==============================================================================
 * MODULE: Android Fake Fields
 * DESCRIPTION:
 * A phone with one application and the keyboard, whose field sometimes holds the words
 * in a wrong order: because the application set its text, or because the keyboard wrote
 * at a wrong place. Only the first is tried again, and once.
 *
 * ROOT CAUSE ENCODED:
 * On 2026-12-31 the contacts of Android 16 set their first name anew after « bonjour »:
 * the cursor went back to the start, and the keyboard was held for the culprit.
 *
 * USAGE:  node {tools.test}/lib/android-fake-fields.cjs once|always|keyboard|own
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const programs = require('node:child_process');
const { mock } = require('node:test');
const repoPaths = require('../../lib/repo-paths.cjs');

const [RIGHT, WRONG] = ['Bonjour était ', ' Était Bonjour '];
const LOGGED = 'W RemoteInputConnectionImpl: Session id mismatch header.sessionId: 0';

/** Types in one field of the phone; prints the result, what the run says and how many times it typed. */
function play(how) {
	const tools = (file) => repoPaths.abs('ergoptia.android', 'tools', file);
	let opened = 0;
	let taps = 0;
	// Before anything of the tools is loaded: they keep the programs they find then
	mock.method(fs, 'writeFileSync', () => {});
	mock.method(Atomics, 'wait', () => 'timed-out');
	mock.method(programs, 'spawnSync', (_program, args) => ({
		status: 0,
		stdout: Buffer.from(answer(args.join(' '))),
		stderr: ''
	}));
	const { APP } = require(tools('phone.cjs'));
	const isWrong = () => how !== 'once' || opened === 1;
	const screen = () => {
		const node = (attributes) =>
			`<node ${Object.entries({ bounds: '[0,0][9,9]', ...attributes })
				.map(([name, value]) => `${name}="${value}"`)
				.join(' ')}/>`;
		const field = {
			class: 'android.widget.EditText',
			package: how === 'own' ? APP : 'contacts',
			text: isWrong() ? WRONG : RIGHT
		};
		const names = [...'bjretai', 'Espace', 'Touche magique ★'];
		return [field, ...names.map((name) => ({ package: APP, 'content-desc': name }))]
			.map(node)
			.join('');
	};
	const answer = (line) => {
		if (line.startsWith('shell am start') && line.includes('field')) opened++;
		if (line.startsWith('shell input tap')) taps++;
		if (line.startsWith('shell cat')) return screen();
		if (line.startsWith('logcat')) return isWrong() && how !== 'keyboard' ? LOGGED : '';
		return line.includes('boot_count') ? '1' : '';
	};
	const { PRESSED, tryField } = require(tools('type-in-fields.cjs'));
	const said = [];
	const { log } = console;
	console.log = (text) => said.push(text);
	const { ok } = tryField({ name: 'field', start: ['field'] });
	console.log = log;
	// One tap opens the keyboard, then each key takes one
	console.log(JSON.stringify({ ok, said, tries: taps / (PRESSED.length + 1) }));
}

/** An application that sets its text is tried once more; a keyboard at fault, or a page of its own, never. */
function checkFields() {
	const played = (how) => {
		const { status, stdout, stderr } = programs.spawnSync(process.execPath, [__filename, how], {
			encoding: 'utf8'
		});
		assert.equal(status, 0, stderr);
		return JSON.parse(stdout);
	};
	const once = played('once');
	assert.deepEqual([once.ok, once.tries], [true, 2], 'the application set its text once');
	assert.match(once.said[0], /^::warning::contacts set the text of its own field/);
	assert.deepEqual([played('always').ok, played('always').tries], [false, 2], 'never a third try');
	assert.deepEqual([played('keyboard').ok, played('keyboard').tries], [false, 1], 'our own fault');
	assert.deepEqual([played('own').ok, played('own').tries], [false, 1], 'our own page');
}

if (require.main === module) play(process.argv[2]);

module.exports = Object.freeze({ checkFields });

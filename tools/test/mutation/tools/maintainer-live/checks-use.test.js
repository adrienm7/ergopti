// tools/test/mutation/tools/maintainer-live/checks-use.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, Everyday Use
 * DESCRIPTION:
 * French typography judged by the shared vectors, and the exported log archive:
 * one in Downloads, with a day log and no typed text, removed afterwards.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { assertPass, assertVerdict, runCheck } from './lib/expect.cjs';

const { vectors } = JSON.parse(
	fs.readFileSync(
		repoPaths.abs('ergoptia.shared', 'tests', 'corpus', 'hotstrings', 'typography_vectors.json'),
		'utf8'
	)
);
const TYPED = [
	'the maintainer’s example',
	'quotes inside quotes',
	'signs glued to the word',
	'a quotation that ends with a sign',
	'smileys'
];
const SCREENS = [...TYPED.map((name) => vectors.find((one) => one.name === name).screen), "l'eau"];
const NAMES = [...TYPED, 'an apostrophe taken back'];
const TYPO = 'typography-while-typing';
const typoWorld = (values) => ({
	script: { run: { edit_value: values.map((value) => `value=${value}`) } }
});
const seen = (values) => NAMES.map((name, i) => `${name}: "${values[i]}"`).join('; ');

test('the typography passes on what the shared vectors say', async () => {
	await assertPass(TYPO, typoWorld(SCREENS), seen(SCREENS));
});

test('a vector typed otherwise is named', async () => {
	const values = [...SCREENS];
	values[1] = 'x';
	await assertVerdict(
		TYPO,
		typoWorld(values),
		'FAIL',
		`${TYPED[1]}: typed "x", "${SCREENS[1]}" expected`
	);
});

const EXPORT = 'logs-export';
const LINE = 'Exporting the logs as one archive';
const GOOD = { 'logs/ergopti_2026-12-26.log': 'ok', 'state.json': '{}' };

/**
 * A driver whose export row writes archives in the user's Downloads.
 * @param {object} [o] made (names), files (of the archive), status, typed, delay
 *     (sleeps before the archive appears).
 */
function exportWorld(o = {}) {
	const world = { extracted: null };
	let pending = [];
	let sleeps = 0;
	return {
		onSleep: () => {
			sleeps += 1;
			if (sleeps === (o.delay ?? 1)) for (const file of pending) fs.writeFileSync(file, 'zip');
		},
		spawn: (command, args, options, made) => {
			if (command !== 'tar.exe') return undefined;
			world.extracted = { args, options };
			// tar extracts into a folder that exists.
			if (!fs.existsSync(args[3])) return { status: 1, stderr: 'no folder' };
			for (const [name, text] of Object.entries(o.files ?? GOOD)) {
				const file = path.join(args[3], ...name.split('/'));
				fs.mkdirSync(path.dirname(file), { recursive: true });
				fs.writeFileSync(file, text);
			}
			return { status: o.status ?? 0, stderr: 'broken' };
		},
		script: (name, made) => {
			const downloads = path.join(made.home, 'Downloads');
			fs.writeFileSync(path.join(downloads, 'old.zip'), 'earlier');
			world.downloads = downloads;
			return {
				run: {
					edit_value: `value=${o.typed ?? 'ASA '}`,
					click: (args, session) => {
						session.logs.push(LINE);
						pending = (o.made ?? ['logs.zip']).map((zip) => path.join(downloads, zip));
						pending.push(path.join(downloads, 'note.txt'));
						world.kept = downloads;
						world.listed = () => fs.readdirSync(downloads).sort();
					},
					app_close: ''
				},
				errors: o.errors
			};
		},
		world
	};
}
// The archive's root files are listed before those of its folders.
const HELD = 'an expansion: "ASA "; logs.zip holds state.json, logs/ergopti_2026-12-26.log';

test('one archive with a day log and no typed text passes and is removed', async () => {
	const options = exportWorld();
	const { verdict, lines, world } = await runCheck(EXPORT, options);
	assert.deepEqual({ ...verdict }, { state: 'PASS', detail: HELD });
	const { args, options: spawned } = options.world.extracted;
	assert.deepEqual(args, [
		'-xf',
		path.join(world.home, 'Downloads', 'logs.zip'),
		'-C',
		path.join(world.sessions[0].root, 'archive')
	]);
	assert.equal(spawned.encoding, 'utf8');
	assert.ok(lines.some((line) => line.includes('re:Export the logs')));
});

test('the archive is waited for, at most 60 times', async () => {
	const late = await runCheck(EXPORT, exportWorld({ delay: 60 }));
	assert.equal(late.verdict.state, 'PASS', late.verdict.detail);
	const never = await runCheck(EXPORT, exportWorld({ delay: 61 }));
	assert.equal(never.verdict.detail, '0 archives in the Downloads folder');
	assert.equal(never.lines.at(-1), 'sleep 500 x60');
});

test('two archives are not judged', async () => {
	await assertVerdict(
		EXPORT,
		exportWorld({ made: ['a.zip', 'b.zip'] }),
		'FAIL',
		'2 archives in the Downloads folder'
	);
});

test('a missing day log, a foreign file and a typed text are each named', async () => {
	const files = {
		'logs/ergopti.log': "Auto-expand: 'secret'",
		'other.txt': "Terminator-expand: 'x'",
		'x.log.bak': 'ok'
	};
	const { verdict } = await runCheck(EXPORT, exportWorld({ files }));
	assert.equal(verdict.state, 'FAIL');
	const problems = verdict.detail.split('; ').sort();
	assert.deepEqual(problems, [
		'logs/ergopti.log holds a typed text',
		'other.txt holds a typed text',
		'the archive holds no day log',
		'the archive holds other.txt',
		'the archive holds x.log.bak'
	]);
});

test('the archive is removed even when it cannot be read', async () => {
	const options = exportWorld({ status: 2 });
	const { makeWorld } = (await import('./lib/world.cjs')).default;
	const world = makeWorld(options);
	try {
		await assert.rejects(world.run(EXPORT), /^Error: tar: broken$/);
		assert.deepEqual(options.world.listed(), ['note.txt', 'old.zip']);
	} finally {
		world.dispose();
	}
});

test('a vector the check types but the shared file lost stops it', async () => {
	const gone = JSON.stringify({ vectors: vectors.filter((one) => one.name !== 'smileys') });
	const readFileSync = (file, encoding) =>
		file.endsWith('typography_vectors.json') ? gone : fs.readFileSync(file, encoding);
	await assert.rejects(
		runCheck(TYPO, { ...typoWorld(SCREENS), stubs: { fs: { ...fs, readFileSync } } }),
		/the vectors no longer hold « smileys »/
	);
});

test('an export slow to start is still waited for after other log lines', async () => {
	const options = exportWorld();
	let session = null;
	let sleeps = 0;
	const script = (name, made) => {
		const base = options.script(name, made);
		base.run.click = (args, opened) => {
			opened.logs.push('Tray menu opened');
			session = opened;
		};
		return base;
	};
	// The export line comes after 10 s, the archive 30 s of polling later.
	const onSleep = () => {
		sleeps += 1;
		if (sleeps === 40) session.logs.push(LINE);
		if (sleeps === 100) fs.writeFileSync(path.join(options.world.downloads, 'logs.zip'), 'zip');
	};
	const { verdict } = await runCheck(EXPORT, { ...options, script, onSleep });
	assert.deepEqual({ ...verdict }, { state: 'PASS', detail: HELD });
});

test('an archive that vanished once extracted is still judged', async () => {
	const options = exportWorld();
	const spawn = (command, args, ...rest) => {
		const answer = options.spawn(command, args, ...rest);
		if (command === 'tar.exe') fs.rmSync(args[1]);
		return answer;
	};
	const { verdict } = await runCheck(EXPORT, { ...options, spawn });
	assert.deepEqual({ ...verdict }, { state: 'PASS', detail: HELD });
});

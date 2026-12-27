// tools/test/mutation/tools/maintainer-live/steps.test.js

/**
 * ==============================================================================
 * MODULE: Live Check Steps
 * DESCRIPTION:
 * What the checks share: verdicts, rows and fields read from the driver's
 * answers, the files and registry values read back, and the windows closed.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import test from 'node:test';

import { parse } from 'smol-toml';

import products from '../../../../lib/product/products.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import worldModule from './lib/world.cjs';

const { makeWorld } = worldModule;

/** Runs `body` with a world and its steps. */
const inWorld = (options, body) => async () => {
	const world = makeWorld(options);
	try {
		await body(world.steps, world);
	} finally {
		world.dispose();
	}
};
const shared = (...parts) => fs.readFileSync(repoPaths.abs('ergoptia.shared', ...parts), 'utf8');

test(
	'a verdict carries its state and detail',
	inWorld({}, (steps) => {
		assert.deepEqual({ ...steps.pass('p') }, { state: 'PASS', detail: 'p' });
		assert.deepEqual({ ...steps.fail('f') }, { state: 'FAIL', detail: 'f' });
		assert.deepEqual({ ...steps.notExecuted('n') }, { state: 'NOT EXECUTED', detail: 'n' });
		assert.equal(steps.ENGLISH, "[script]\nlocale = 'en'\n");
	})
);

test(
	'the magic-key configuration switches the French pack and its two sections on',
	inWorld({}, (steps) => {
		const parsed = JSON.parse(JSON.stringify(parse(steps.MAGIC_KEY_CONFIG)));
		assert.deepEqual(parsed, {
			category_enabled: { hotstrings: true, french_magickey: true },
			hotstrings: {
				trigger_char: '★',
				french_magickey: {
					abbreviations_everyday: { enabled: true },
					text_expansion_emojis: { enabled: true }
				}
			}
		});
	})
);

test(
	'rows are read with their path, tick and dimming',
	inWorld({}, (steps) => {
		assert.deepEqual(
			JSON.parse(JSON.stringify(steps.parseRows('A > B  [checked]  [disabled] | C | '))),
			[
				{ path: ['A', 'B'], checked: true, disabled: true },
				{ path: ['C'], checked: false, disabled: false }
			]
		);
		assert.equal(steps.parseRows('').length, 0);
	})
);

test(
	'fields are read up to the next key, and from nothing',
	inWorld({}, (steps) => {
		assert.deepEqual({ ...steps.fields('a=1 2 b= c=x=y') }, { a: '1 2', b: '', c: 'x=y' });
		assert.deepEqual({ ...steps.fields(null) }, {});
	})
);

test(
	'text helpers: a literal pattern and collapsed white space',
	inWorld({}, (steps) => {
		const literal = 'a.*+?^${}()|[]\\b';
		assert.ok(new RegExp(`^${steps.escapeRegExp(literal)}$`).test(literal));
		assert.equal(steps.squash('  a \r\n\t b  '), 'a b');
	})
);

test(
	'the English catalogue is filled and names the layout menu',
	inWorld({}, (steps) => {
		const locale = steps.englishLocale();
		const raw = JSON.parse(
			fs.readFileSync(repoPaths.abs('i18n', 'data', 'locales', 'en.json'), 'utf8')
		);
		assert.deepEqual(
			JSON.parse(JSON.stringify(locale)),
			JSON.parse(JSON.stringify(products.fillCatalogue(raw)))
		);
		assert.equal(steps.LAYOUT_MENU, locale[steps.LAYOUT_MENU_KEY]);
		assert.ok(steps.LAYOUT_MENU.length > 0);
	})
);

test(
	'a shipped rule is found with its section, and a moved one is not',
	inWorld({}, (steps) => {
		const rule = steps.shippedRule('autocorrection.toml', 'asa');
		assert.match(rule.line, /^"asa" = \{/);
		const lines = shared('hotstrings', 'data', 'catalogue', 'autocorrection.toml').split(/\r?\n/);
		const at = lines.indexOf(rule.line);
		const header = lines
			.slice(0, at)
			.reverse()
			.find((line) => line.startsWith('[['));
		assert.ok(header.startsWith(`[[${rule.section}]]`), header);
		assert.equal(steps.shippedRule('autocorrection.toml', 'zz_not_a_rule_zz'), null);
	})
);

test(
	'versions are the numbers the registries declare',
	inWorld({}, (steps) => {
		const text = shared('settings', 'data', 'config_schema', 'migrations.toml');
		const declared = (name) => Number(new RegExp(`^${name} = (\\d+)`, 'm').exec(text)[1]);
		assert.equal(
			steps.registryVersion('settings/data/config_schema/migrations.toml'),
			declared('current_version')
		);
		assert.equal(steps.oldestVersion(), declared('oldest_version'));
		assert.notEqual(declared('oldest_version'), declared('current_version'));
	})
);

test(
	'a log line already there is not the awaited one; the wait is bounded',
	inWorld({}, async (steps, world) => {
		let lines = ['x old'];
		const session = { logLines: (fragment) => lines.filter((l) => l.includes(fragment)) };
		assert.equal(await steps.waitForLog(session, 'x', new Set(lines), 1000), null);
		assert.deepEqual(world.lines(), ['sleep 250 x4']);
		lines = ['x old', 'x new', 'x newer'];
		assert.equal(await steps.waitForLog(session, 'x', new Set(['x old']), 1000), 'x new');
		assert.equal(await steps.waitForLog(session, 'x', new Set(), 0), null);
	})
);

const answer = (stdout, status = 0, stderr = '') => ({ spawn: () => ({ status, stdout, stderr }) });

test(
	'Windows Search is closed only when it held the foreground',
	inWorld(answer('closed\r\n'), (steps, world) => {
		assert.equal(steps.closeWindowsSearch(), true);
		const [call] = world.spawned;
		assert.equal(call.file, 'powershell.exe');
		assert.deepEqual(call.args.slice(0, 2), ['-NoProfile', '-Command']);
		assert.match(
			call.args[2],
			/SearchHost'\) \{ \(New-Object -ComObject WScript\.Shell\)\.SendKeys\('\{ESC\}'\)/
		);
		assert.deepEqual(call.options, { encoding: 'utf8', windowsHide: true, timeout: 30000 });
	})
);

test(
	'no output means Windows Search was not open',
	inWorld(answer(undefined), (steps) => {
		assert.equal(steps.closeWindowsSearch(), false);
	})
);

test(
	'Explorer windows are closed on the folder alone, quotes doubled',
	inWorld({}, (steps, world) => {
		steps.closeExplorerWindows("C:\\it's");
		const [call] = world.spawned;
		assert.equal(call.file, 'powershell.exe');
		assert.ok(call.args[2].startsWith("$wanted = 'C:\\it''s'; "), call.args[2]);
		assert.match(
			call.args[2],
			/\$_\.Document\.Folder\.Self\.Path -eq \$wanted \} \| ForEach-Object \{ \$_\.Quit\(\) \}$/
		);
		assert.deepEqual(call.options, { windowsHide: true, timeout: 30000 });
	})
);

test(
	'the machine touchpad values are read, never written',
	inWorld(answer('v'), (steps, world) => {
		assert.equal(steps.touchpadRegistry(), 'v');
		const [call] = world.spawned;
		assert.equal(call.file, 'reg.exe');
		assert.deepEqual(call.args, [
			'query',
			'HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\PrecisionTouchPad',
			'/s'
		]);
		assert.deepEqual(call.options, { encoding: 'utf8', windowsHide: true });
	})
);

test(
	'an unreadable registry reads as empty',
	inWorld(answer(undefined), (steps) => {
		assert.equal(steps.touchpadRegistry(), '');
	})
);

test(
	'files of the configuration folder are read as bytes, backups by name',
	inWorld({}, (steps, world) => {
		const session = { config: path.join(world.scratch, 'c'), root: world.scratch };
		assert.equal(steps.configBytes(session, 'autohotkey/config.toml'), null);
		assert.equal(steps.backupNames(session, /./).length, 0);
		fs.mkdirSync(path.join(session.config, 'autohotkey'), { recursive: true });
		fs.writeFileSync(path.join(session.config, 'autohotkey', 'a.backup-1'), 'z');
		fs.writeFileSync(path.join(session.config, 'autohotkey', 'other'), 'z');
		assert.equal(steps.configBytes(session, 'autohotkey/a.backup-1').toString(), 'z');
		assert.deepEqual([...steps.backupNames(session, /backup/)], ['a.backup-1']);
	})
);

test(
	'the private touchpad key is read name by value, or is absent or refused',
	inWorld({}, (steps, world) => {
		const session = { root: world.scratch };
		assert.equal(steps.privateTouchpadKey(session), null);
		const file = path.join(world.scratch, 'touchpad_registry_private.txt');
		fs.writeFileSync(
			file,
			'﻿ergopti-touchpad-private-key 1\nwhen\nA REG_DWORD 3\n\nB REG_DWORD 0\n'
		);
		assert.deepEqual(
			[...steps.privateTouchpadKey(session)],
			[
				['A', 3],
				['B', 0]
			]
		);
		fs.writeFileSync(file, 'other\n');
		assert.throws(() => steps.privateTouchpadKey(session), {
			message: `${file} does not start with the private key header`
		});
		assert.equal(steps.touchpadFactoryProblem(null, 'X'), 'X wrote no private touchpad key');
		const odd = steps.touchpadFactoryProblem(new Map([['Extra', 1]]), 'Y');
		assert.ok(odd.startsWith('Y left the private touchpad key off its factory values: '), odd);
		assert.ok(odd.endsWith(', Extra'), odd);
	})
);

/** A session whose rows answer `rows`, recording what was clicked. */
function rowsSession(rows) {
	const calls = [];
	return {
		calls,
		run: async (...args) => {
			calls.push(args);
			return rows;
		},
		quiesce: async () => ({ pid: 9 })
	};
}

test(
	'a category already on is left alone; an absent or doubled row is refused',
	inWorld({}, async (steps) => {
		const on = rowsSession('M > Enable x  [checked] | ');
		assert.equal(await steps.ensureCategoryOn(on, 5, 're:M$', 'Enable x'), 5);
		assert.equal(on.calls.length, 1);
		await assert.rejects(steps.ensureCategoryOn(rowsSession(''), 5, 'm', 'Enable x'), {
			message: '0 "Enable x" rows in the tray'
		});
		await assert.rejects(steps.ensureCategoryOn(rowsSession('a | b'), 5, 'm', 'E'), {
			message: '2 "E" rows in the tray'
		});
		const off = rowsSession('M > Enable x');
		assert.equal(await steps.ensureCategoryOn(off, 5, 're:M$', 'Enable x', 'Sure?'), 9);
		assert.deepEqual(JSON.parse(JSON.stringify(off.calls[1])), [
			'click_confirming',
			['Sure?', 're:M$', 're:^Enable x'],
			180000,
			{ followReload: true }
		]);
	})
);

test(
	'a scoped row that cannot be clicked is named in the failure',
	inWorld({}, async (steps) => {
		const session = {
			config: '/nowhere',
			configText: () => '',
			run: async () => {
				throw new Error('no such row');
			}
		};
		await assert.rejects(steps.clickScoped(session, 1, ['a'], 'Label', /./, []), {
			message: 'Label: no such row'
		});
	})
);

test(
	'the reload request reads the last line of the script as its outcome',
	inWorld(
		{ spawn: () => ({ status: 0, stdout: ' x\n{"state":"completed"} \n' }) },
		(steps, world) => {
			const made = steps.requestReload({ root: 'R' }, 5);
			assert.deepEqual(JSON.parse(JSON.stringify(made)), {
				code: 0,
				outcome: { state: 'completed' },
				text: 'x\n{"state":"completed"}'
			});
			assert.equal(world.spawned[0].options.timeout, 60005);
			assert.equal(world.spawned[0].options.env.PATH, process.env.PATH);
		}
	)
);

test(
	'with no output the reload request shows the error text',
	inWorld({ spawn: () => ({ status: null }) }, (steps) => {
		assert.deepEqual(JSON.parse(JSON.stringify(steps.requestReload({ root: 'R' }))), {
			code: null,
			outcome: null,
			text: ''
		});
	})
);

test(
	'typing goes into a fresh target and answers its text',
	inWorld({}, async (steps) => {
		const calls = [];
		const session = {
			run: async (name) => {
				calls.push(name);
				return 'value=a value=b';
			},
			type: (lines) => calls.push(JSON.stringify(lines))
		};
		assert.equal(await steps.typeInto(session, [['text', 'z']]), 'a value=b');
		assert.deepEqual(calls, [
			'edit_open',
			'[["mode","event"],["level","100"],["gap","120"],["text","z"],["wait","900"]]',
			'edit_value',
			'edit_close'
		]);
		await steps.typeInto(session, [], 7);
		assert.ok(calls.at(-3).includes('["gap","7"]'));
	})
);

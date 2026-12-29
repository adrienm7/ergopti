// tools/test/mutation/tools/maintainer-live/list-labels.test.js

/**
 * ==============================================================================
 * MODULE: Live Checks, Labels And Limits
 * DESCRIPTION:
 * Which row a failure names, the exact wait for the AI-off variant, and the
 * cases a near-right driver would otherwise slip through.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { runCheck } from './lib/expect.cjs';
import scopes from './lib/scope-driver.cjs';

const { scopeWorld } = scopes;
const detailOf = async (id, options) => (await runCheck(id, options)).verdict.detail;

for (const label of ['Shortcuts Restore again', 'Global Clear'])
	test(`a dialog left by ${label} is named by that row`, async () => {
		const options = scopeWorld({ dialog: (now) => (now === label ? 'dialogs=W' : undefined) });
		assert.equal(
			await detailOf('clear-restore-categories', options),
			`${label}: a dialog stays open: dialogs=W`
		);
	});

test('switching Metrics on for its Restore confirms the security warning', async () => {
	const options = scopeWorld();
	options.script.run.rows = (args) =>
		args[0] === '^Enable metrics' ? 'Metrics > Enable metrics' : 'M > x  [checked]';
	const clicks = options.script.run.click_confirming;
	options.script.run.click_confirming = (args, session) =>
		args[0] === 'Security Warning' ? '' : clicks(args, session);
	const { lines, verdict } = await runCheck('clear-restore-categories', options);
	assert.equal(verdict.state, 'PASS', verdict.detail);
	const asked = lines.filter((line) => line.includes('"Security Warning"'));
	assert.equal(asked.length, 1);
	assert.match(asked[0], /"re:Metrics\$","re:\^Enable metrics"/);
});

test('the variant is waited for in forty steps of half a second', async () => {
	const { lines, verdict } = await runCheck('ai-off-variant-switch-on', {
		script: { run: { ai_state: 'enabled=0 graph=full' } }
	});
	assert.equal(verdict.state, 'FAIL');
	assert.ok(lines.includes('variant: run pump ["500"] x40'), lines.join('\n'));
});

test('a folder handed over elsewhere is not the selected one', async () => {
	const answers = [
		'no file or folder exists at that path',
		'a file name without its folder cannot be located',
		"Handed the selected path 'C:\\elsewhere' to the shell"
	];
	const detail = await detailOf('win-s-open-target', {
		homeIsScratch: true,
		script: { type: (lines, session) => session.logs.push(answers.shift()) }
	});
	assert.match(detail, /^an existing folder: no log line "Handed the selected path '~/);
});

test('the key typed over a held Space must be there', async () => {
	let word = '';
	const detail = await detailOf('capsword-auto-off', {
		script: {
			run: {
				capsword_state: 'enabled=0',
				edit_open: () => {
					word = '';
				},
				edit_value: () => `value=${word}`
			},
			type: (lines) => {
				const letters = lines.map((line) => line[1]).join('');
				word += letters.includes('{Blind}a') ? 'AB' : 'cd';
			}
		}
	});
	assert.equal(
		detail,
		'the Space held over the next key: the word after it is "ABcd", expected lower case'
	);
});

test('a handwritten record whose character changed is lost', async () => {
	const record = (key, char) =>
		`[[hotstrings.terminators]]\nkey = "${key}"\nchar = "${char}"\nconsume = true\n`;
	const detail = await detailOf('handwritten-delimiters', {
		script: {
			run: {
				add_delimiter: (args, session) =>
					session.write(
						'autohotkey/config.toml',
						record('custom_cur', 'x') + record('custom_new', '§')
					),
				info: 'pid=1'
			}
		}
	});
	assert.match(detail, /Add lost the handwritten record/);
});

test('two layouts ticked at once are both named', async () => {
	const rows = 'a > b > One  [checked] | a > b > Two  [checked]';
	const detail = await detailOf('layout-emulation-row', {
		windows: repoPaths.abs('ergoptia.windows'),
		script: {
			quiesce: () => ({ pid: 1, reloaded: true }),
			run: { rows, emulation_choices: '[]', foreground_chars: 'chars=q hkl=1' }
		}
	});
	assert.ok(detail.includes('a fresh profile ticks "One, Two"'), detail);
});

test('one restore case alone fails the check', async () => {
	const on = ['asa ', 'asa,', 'asa\\n', 'c', 'ASA', 'x'];
	const detail = await detailOf('backspace-restore-rules', {
		script: (name) => ({
			run: {
				edit_value: (name === 'restore-on' ? on : ['ASA', 'c’es']).map((v) => `value=${v}`)
			}
		})
	});
	assert.equal(detail, 'asa Space, Escape, Backspace: "x", "ASA" expected');
});

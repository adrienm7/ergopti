// tools/maintainer/windows-live-checks-tray.cjs

/**
 * ==============================================================================
 * MODULE: Windows Live Checks, the tray switches
 * DESCRIPTION:
 * A row that switches a behaviour acts at once: the driver keeps running, and the
 * next real key follows the row. Each check clicks the row, requires that no
 * restart followed, and judges what a key typed into an edit control does.
 *
 * FEATURES & RATIONALE:
 * 1. Judged by the text on the screen, not by the setting: a row that stores its
 *    choice and leaves the old behaviour in place is the defect a user reports.
 * 2. Each behaviour is seen on, off and on again: « off » alone also passes when
 *    nothing ever worked.
 * ==============================================================================
 */

'use strict';

const { KEY } = require('../lib/_generated/config_keys.cjs');
const {
	bootEnglish,
	ensureCategoryOn,
	escapeRegExp,
	englishLocale,
	fail,
	LAYOUT_MENU_KEY,
	notExecuted,
	pass,
	shippedRule,
	typeInto,
	waitForLog
} = require('./windows-live-checks-steps.cjs');

const HOTSTRINGS = 're:Hotstrings \\(';
const SHORTCUTS = 're:Shortcuts$';
const TAP_HOLDS = 're:Tap-Holds$';
const CLEAR = 're:Clear all';
const RESTORE = 're:Restore recommended';
const SPACE = ['key', '{Blind}{SC039}'];
const CAPS_LOCK = ['key', '{Blind}{SC03A}'];

/** Clicks rows of one driver and collects what did not go as it should. */
class LiveTray {
	constructor(session, pid) {
		this.session = session;
		this.pid = pid;
		this.problems = [];
		this.seen = [];
	}

	/**
	 * Clicks a row, confirming a question it asks, and requires the same driver after.
	 * @param {string} label The row's name in a failure.
	 * @param {string[]} row Its path.
	 * @param {string} [dialog] Caption of a question to confirm ('.' for any).
	 */
	async click(label, row, dialog = '.') {
		await this.session.run('click_confirming', [dialog, ...row], 180000, { followReload: true });
		const settled = await this.session.quiesce(this.pid);
		if (settled.reloaded) this.problems.push(`${label} restarted the driver`);
		this.pid = settled.pid;
	}

	/**
	 * Types into a fresh edit control and compares.
	 * @param {string} moment What was done before.
	 * @param {string[][]} steps Typist lines.
	 * @param {string} expected The text the control must hold.
	 */
	async types(moment, steps, expected) {
		const typed = await typeInto(this.session, steps);
		this.seen.push(`${moment}: "${typed}"`);
		if (typed !== expected)
			this.problems.push(`${moment}: typed "${typed}", "${expected}" expected`);
	}

	/** The verdict, an error the driver logged included. */
	verdict() {
		const errors = this.session.loggedErrors();
		if (errors.length > 0) this.problems.push(`the log holds an error: ${errors[0]}`);
		return this.problems.length > 0 ? fail(this.problems.join('; ')) : pass(this.seen.join('; '));
	}
}

/**
 * A check that types real keys into a driver of its own.
 * @param {string} name Session label.
 * @param {string} toml Configuration after the English locale.
 * @param {(tray: LiveTray) => Promise<void>} body
 * @returns {(context: object) => Promise<object>}
 */
const typing = (name, toml, body) => async (context) => {
	const skip = context.otherDriverReason();
	if (skip) return notExecuted(skip);
	const { session, pid } = await bootEnglish(context, name, toml);
	// A first boot saves its full state late.
	const settled = await session.quiesce(pid, { quietMs: 4000 });
	const tray = new LiveTray(session, settled.pid);
	await body(tray);
	return tray.verdict();
};

const ASA = shippedRule('autocorrection.toml', 'asa');
const ASA_TOML = [
	'[category_enabled]',
	'hotstrings = true',
	'autocorrection = true',
	`[hotstrings.autocorrection.${ASA.section}]`,
	'enabled = true',
	'time_activation_seconds = 0',
	''
].join('\n');
const asaThen = (end) => [['text', 'asa'], end];
const COMMA = ['text', ','];

/** @type {{id: string, title: string, run: (context: object) => Promise<object>}[]} */
const CHECKS = [
	{
		id: 'hotstring-switches-live',
		title:
			'Hotstrings: the master, a section, a delimiter, Clear all and Restore act at the next key',
		run: typing('hotswitch', ASA_TOML, async (tray) => {
			const section = [HOTSTRINGS, 're:Autocorrection \\(', 're:^International acronyms'];
			const space = [HOTSTRINGS, 're:Hotstring settings', 're:^Expanders', 're: : Space$'];
			const master = [HOTSTRINGS, 're:^Enable hotstrings'];
			await tray.types('at the start', asaThen(SPACE), 'ASA ');
			await tray.click('the master off', master);
			await tray.types('the master off', asaThen(SPACE), 'asa ');
			await tray.click('the master on', master);
			await tray.types('the master on', asaThen(SPACE), 'ASA ');
			await tray.click('the section off', section);
			await tray.types('the section off', asaThen(SPACE), 'asa ');
			await tray.click('the section on', section);
			await tray.types('the section on', asaThen(SPACE), 'ASA ');
			await tray.click('the Space off', space);
			await tray.types('the Space off', asaThen(SPACE), 'asa ');
			await tray.types('the Space off, a comma', asaThen(COMMA), 'ASA,');
			await tray.click('Clear all', [HOTSTRINGS, CLEAR]);
			await tray.types('after Clear all', asaThen(COMMA), 'asa,');
			tray.pid = await ensureCategoryOn(tray.session, tray.pid, HOTSTRINGS, 'Enable hotstrings');
			await tray.click('Restore', [HOTSTRINGS, RESTORE]);
			await tray.types('after Restore', asaThen(SPACE), 'ASA ');
		})
	},
	{
		id: 'tap-holds-live',
		title:
			'Tap-Holds: Restore, Clear all and the category switch act at the next press of Caps Lock',
		run: typing('tapswitch', '[category_enabled]\ntap_holds = true\n', async (tray) => {
			// Shipped: a tap of Caps Lock types Enter. Cleared, it is Caps Lock again, so a
			// second tap puts the light back.
			const tap = [['key', '{Blind}a'], CAPS_LOCK, ['wait', '400'], ['key', '{Blind}b']];
			const natural = [
				['key', '{Blind}a'],
				CAPS_LOCK,
				['wait', '400'],
				CAPS_LOCK,
				['key', '{Blind}b']
			];
			tray.pid = await ensureCategoryOn(tray.session, tray.pid, TAP_HOLDS, 'Enable tap-holds');
			await tray.click('Restore', [TAP_HOLDS, RESTORE]);
			await tray.types('after Restore', tap, 'a\\nb');
			await tray.click('the category off', [TAP_HOLDS, 're:^Enable tap-holds']);
			await tray.types('the category off', natural, 'ab');
			await tray.click('the category on', [TAP_HOLDS, 're:^Enable tap-holds']);
			await tray.types('the category on', tap, 'a\\nb');
			await tray.click('Clear all', [TAP_HOLDS, CLEAR]);
			await tray.types('after Clear all', natural, 'ab');
			tray.pid = await ensureCategoryOn(tray.session, tray.pid, TAP_HOLDS, 'Enable tap-holds');
			await tray.click('Restore again', [TAP_HOLDS, RESTORE]);
			await tray.types('after a second Restore', tap, 'a\\nb');
		})
	},
	{
		id: 'shortcuts-live',
		title: 'Shortcuts: a Ctrl slot follows the category switch and Clear all at the next press',
		run: typing(
			'slotswitch',
			'[category_enabled]\nshortcuts = true\n[shortcuts.keyboard]\nprimary_u = "selection_uppercase"\n',
			async (tray) => {
				const chord = [
					['text', 'word'],
					['key', '^a'],
					['key', '^u'],
					['wait', '1200']
				];
				const master = [SHORTCUTS, 're:^Enable shortcuts'];
				await tray.types('at the start', chord, 'WORD');
				await tray.click('the category off', master);
				await tray.types('the category off', chord, 'word');
				await tray.click('the category on', master);
				await tray.types('the category on', chord, 'WORD');
				await tray.click('Clear all', [SHORTCUTS, CLEAR]);
				await tray.types('after Clear all', chord, 'word');
			}
		)
	},
	{
		id: 'emulation-live',
		title: 'Layouts: the base-layer row and the category switch act at the next letter',
		run: typing(
			'emuswitch',
			`[category_enabled]\nlayout = true\n[layout]\n${KEY.LAYOUT_ERGOPTI_VARIANT.split('.')[1]} = "ergopti"\n`,
			async (tray) => {
				const locale = englishLocale();
				const row = (key) => [`t:${LAYOUT_MENU_KEY}`, `re:^${escapeRegExp(locale[key])}`];
				const codes = ['10', '11', '12', '13'];
				const keys = codes.map((code) => ['key', `{Blind}{SC0${code}}`]);
				const emulated = await typeInto(tray.session, keys);
				const native = async (moment) => {
					await tray.types(moment, keys, 'qwer');
				};
				tray.seen.push(`emulated: "${emulated}"`);
				if (emulated === 'qwer' || emulated.length !== codes.length)
					tray.problems.push(`the Ergopti emulation typed "${emulated}"`);
				for (const [label, path] of [
					['the base layers', [`t:${LAYOUT_MENU_KEY}`, 're:^Emulate base and Shift']],
					['the category', row('menu.layout.enable')]
				]) {
					await tray.click(`${label} off`, path);
					await native(`${label} off`);
					await tray.click(`${label} on`, path);
					await tray.types(`${label} on`, keys, emulated);
				}
			}
		)
	},
	{
		id: 'metrics-live',
		title: 'Metrics: switched off and on twice without a restart, then a clean end',
		run: typing('metricsswitch', '', async (tray) => {
			const row = ['re:Metrics$', 're:^Enable metrics'];
			for (const round of ['first', 'second']) {
				await tray.click(`Metrics on (${round})`, row, 'Security Warning');
				await tray.types(`Metrics on (${round})`, [['text', 'abc']], 'abc');
				const before = new Set(tray.session.logLines(''));
				await tray.click(`Metrics off (${round})`, row);
				const line = await waitForLog(tray.session, 'Metrics switched off live', before, 15000);
				if (line === null) tray.problems.push(`${round}: the log does not say Metrics went off`);
			}
		})
	}
];

module.exports = { CHECKS };

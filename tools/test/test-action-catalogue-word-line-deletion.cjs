// tools/test/test-action-catalogue-word-line-deletion.cjs

/**
 * ==============================================================================
 * MODULE: Word and Line Deletion Actions (catalogue, search, keystrokes)
 * DESCRIPTION:
 * Pins the four deletions (previous word, next word, to the line start, to the
 * line end) across the shared catalogue, the picker's own search and the
 * keystrokes each OS sends.
 *
 * ROOT CAUSE ENCODED:
 * Searching « su » in the macOS key-combination picker (2026-12-20) listed
 * « Suppr. arrière », « Suppr. avant » and « → Fenêtre suivante de l’app
 * active », but no word deletion. The picker matches the label only, and the
 * word and line deletions were labelled by their chord (« ⌫ ⌥+Backspace »,
 * « ⌫ Ctrl+BackSpace »), under « Édition » on macOS and « Actions Tap-Hold »
 * on Windows and Linux; the line deletions existed on macOS only. They are now
 * labelled by what they delete in every locale, under « Touches » on every OS.
 * Each OS keeps its own word-deletion id (Option against Ctrl), because the
 * macOS namespace forbids two rows that send one keystroke.
 *
 * FEATURES & RATIONALE:
 * 1. Completeness: every catalogue action is offered on each OS or carries the
 *    reason locale key that says why not, in every locale.
 * 2. Placement: each OS offers all four deletions, under the keys heading.
 * 3. Search: the picker page's own matches() finds them by « su », « suppr »
 *    and « mot » in French and by « word » in English, on every OS.
 * 4. Keystrokes: the generated emit tables send each OS's idiom, and Linux runs
 *    its two-key line deletions through its shortcuts module.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const repoPaths = require('../lib/repo-paths.cjs');

// The driver tree's path id is named after the application.
const { TREES_REL } = require('../lib/paths.cjs');
const SP = path.join(repoPaths.REPO_ROOT, TREES_REL);
const LOCALES = repoPaths.abs('i18n.package', 'locales');
const Generator = require('../codegen/actions/codegen-action-catalogue.cjs');

const DRIVERS = ['ahk', 'hs', 'linux'];
const KEYS_HEADING = 'sg_actions.sg_order.header.keys';

// The action id each OS offers for each deletion: macOS deletes a word with
// Option, Windows and Linux with Ctrl.
const DELETIONS = {
	word_prev: { hs: 'opt_backspace', ahk: 'ctrl_backspace', linux: 'ctrl_backspace' },
	word_next: { hs: 'opt_delete_fwd', ahk: 'ctrl_delete', linux: 'ctrl_delete' },
	line_start: { hs: 'cmd_backspace', ahk: 'cmd_backspace', linux: 'cmd_backspace' },
	line_end: { hs: 'delete_line_end', ahk: 'delete_line_end', linux: 'delete_line_end' }
};
const WORD = ['word_prev', 'word_next'];
const idsOf = (driver, kinds = Object.keys(DELETIONS)) => kinds.map((k) => DELETIONS[k][driver]);

let failures = 0;

/**
 * Runs one named check and records its failure.
 * @param {string} name Check name.
 * @param {Function} fn Body that throws on failure.
 */
function check(name, fn) {
	try {
		fn();
		console.log(`  ok   ${name}`);
	} catch (error) {
		failures++;
		console.error(`  FAIL ${name}\n       ${error.message}`);
	}
}

const read = (...parts) => fs.readFileSync(path.join(...parts), 'utf8');
const registry = Generator.parseRegistry(
	read(SP, '_shared', 'shortcuts', 'data', 'actions', 'actions.toml')
);
const models = Object.fromEntries(DRIVERS.map((d) => [d, Generator.buildModel(registry, d)]));
const localeFiles = fs.readdirSync(LOCALES).filter((f) => f.endsWith('.json'));
const locales = Object.fromEntries(
	localeFiles.map((f) => [f.replace(/\.json$/, ''), JSON.parse(read(LOCALES, f))])
);

// The picker page's own matcher, cut out of the page and run alone, so the test
// follows any change to how the search matches.
const pickerSource = read(SP, '_shared', 'ui', 'action_picker', 'script.js');
const matcherSource = pickerSource.match(/^function matches\(actionEntry, q\) \{[\s\S]*?^\}/m);
const alsoSource = pickerSource.match(/^function alsoCalled\(id\) \{[\s\S]*?^\}/m);
assert.ok(matcherSource, 'the picker page must define function matches(actionEntry, q)');
assert.ok(alsoSource, 'the picker page must define function alsoCalled(id)');
const matcherContext = vm.createContext({});
vm.runInContext(
	`${matcherSource[0]}\n${alsoSource[0]}\nObject.assign(this, { matches });`,
	matcherContext
);

/**
 * The ids the picker lists for a query, as the page normalises it.
 * @param {string} driver Driver key.
 * @param {string} locale Locale code.
 * @param {string} query What the user typed.
 * @returns {string[]} Matching action ids, in picker order.
 */
function search(driver, locale, query) {
	const q = query.trim().toLowerCase().normalize('NFC');
	const model = models[driver];
	matcherContext.pageString = (key) => locales[locale][key];
	return model.sgItems
		.filter((item) => item.kind === 'action')
		.filter((item) =>
			matcherContext.matches(
				{
					label: locales[locale][model.actions[item.id].labelKey],
					id: item.id
				},
				q
			)
		)
		.map((item) => item.id);
}

console.log('\n=== Word and line deletion actions ===');

check('every action is offered on each OS or names a localized reason', () => {
	for (const [family, rows] of [
		['sg', registry.sg_actions],
		['ax', registry.ax_actions]
	]) {
		for (const [id, row] of Object.entries(rows)) {
			if (row.is_header) continue;
			for (const driver of DRIVERS) {
				if (models[driver].actions[id]) continue;
				const reason = row[`reason_${driver}`];
				assert.match(
					String(reason),
					/^platform_reason\.[a-z0-9_]+$/,
					`${family}_actions.${id} on ${driver}`
				);
				for (const [code, strings] of Object.entries(locales)) {
					assert.ok(strings[reason], `${reason} is missing from ${code}.json`);
				}
			}
		}
	}
});

check('each OS offers the four deletions under the keys heading', () => {
	for (const driver of DRIVERS) {
		let heading = null;
		const headingOf = {};
		for (const item of models[driver].sgItems) {
			if (item.kind === 'heading') heading = item.key;
			if (item.kind === 'action') headingOf[item.id] = heading;
		}
		for (const id of [...idsOf(driver), 'backspace', 'delete']) {
			assert.ok(models[driver].actions[id], `${id} missing on ${driver}`);
			assert.equal(headingOf[id], KEYS_HEADING, `${id} heading on ${driver}`);
		}
	}
});

check('every locale labels the deletions alike on every OS, with no ASCII apostrophe', () => {
	for (const [code, strings] of Object.entries(locales)) {
		for (const kind of Object.keys(DELETIONS)) {
			const labels = new Set(DRIVERS.map((d) => strings[`sg_actions.${DELETIONS[kind][d]}`]));
			assert.equal(labels.size, 1, `${kind} in ${code}.json: ${[...labels].join(' | ')}`);
			const [label] = labels;
			assert.ok(typeof label === 'string' && label.trim() !== '', `${kind} in ${code}.json`);
			assert.ok(!label.includes("'"), `${kind} in ${code}.json uses a typographic apostrophe`);
		}
	}
});

check('French search finds them by « su », « suppr » and « mot » on every OS', () => {
	for (const driver of DRIVERS) {
		for (const query of ['su', 'Suppr', 'suppr.']) {
			const found = search(driver, 'fr', query);
			for (const id of [...idsOf(driver), 'backspace', 'delete']) {
				assert.ok(found.includes(id), `« ${query} » on ${driver} lists ${id}: ${found}`);
			}
		}
		const word = search(driver, 'fr', 'mot');
		for (const id of idsOf(driver, WORD)) {
			assert.ok(word.includes(id), `« mot » on ${driver} lists ${id}: ${word}`);
		}
	}
});

check('English search finds the word deletions by « word » on every OS', () => {
	for (const driver of DRIVERS) {
		const word = search(driver, 'en', 'word');
		for (const id of idsOf(driver, WORD)) {
			assert.ok(word.includes(id), `« word » on ${driver} lists ${id}: ${word}`);
		}
		const deletions = search(driver, 'en', 'delete');
		for (const id of idsOf(driver)) {
			assert.ok(deletions.includes(id), `« delete » on ${driver} lists ${id}`);
		}
	}
});

check('macOS sends Option+Delete, Option+Fn+Delete, Cmd+Delete and Ctrl+K', () => {
	const source = read(SP, 'macos', '_generated', 'gesture_emit_actions.lua');
	const expected = {
		opt_backspace: 'key = "delete", mods = { "alt" }',
		opt_delete_fwd: 'key = "forwarddelete", mods = { "alt" }',
		cmd_backspace: 'key = "delete", mods = { "cmd" }',
		delete_line_end: 'key = "k", mods = { "ctrl" }'
	};
	for (const [id, row] of Object.entries(expected)) {
		assert.ok(source.includes(`{ id = "${id}", ${row} }`), `${id}: ${row}`);
	}
});

check('Windows sends Ctrl+BackSpace, Ctrl+Delete and the Shift+Home/End selections', () => {
	const source = read(SP, 'windows', '_generated', 'gesture_emit_actions.ahk');
	const expected = {
		ctrl_backspace: '{ Key: "BackSpace", Mods: ["Ctrl"] }',
		ctrl_delete: '{ Key: "Delete", Mods: ["Ctrl"] }',
		cmd_backspace: '{ Seq: "+{Home}{BackSpace}" }',
		delete_line_end: '{ Seq: "+{End}{Delete}" }'
	};
	for (const [id, row] of Object.entries(expected)) {
		assert.ok(source.includes(`"${id}", ${row}`), `${id}: ${row}`);
	}
});

check('Linux sends Ctrl+BackSpace and Ctrl+Delete, and owns its line deletions', () => {
	const emit = read(SP, 'linux', '_generated', 'gesture_emit_actions.lua');
	assert.ok(emit.includes('["ctrl_backspace"] = "ctrl+BackSpace"'), 'ctrl_backspace');
	assert.ok(emit.includes('["ctrl_delete"] = "ctrl+Delete"'), 'ctrl_delete');
	const manager = read(SP, 'linux', 'shortcuts', 'engine', 'manager.lua');
	for (const [id, fn] of [
		['cmd_backspace', 'delete_to_line_start'],
		['delete_line_end', 'delete_to_line_end']
	]) {
		assert.ok(!emit.includes(`["${id}"]`), `${id} is two keys, not one emit combo`);
		assert.ok(manager.includes(`["${id}"] = function() return M.${fn}() end`), id);
	}
	// The exact key order is driven through the real emitter by
	// linux/tests/unit/shortcuts/text_actions/test_selection_action_destination.lua.
});

if (failures) {
	console.error(`\n[FAIL] ${failures} word and line deletion check(s) failed.`);
	process.exit(1);
}
console.log('\n[OK] Word and line deletion actions are complete, searchable and per-OS.');

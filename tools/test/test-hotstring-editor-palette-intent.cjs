// tools/test/test-hotstring-editor-palette-intent.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Palette Intent Tests
 * DESCRIPTION:
 * The hotstring palette hands two requests to the personal editor through its
 * init data: « New » opens the add form filled with the trigger and the text
 * (in the default section, else the first), « Edit » opens an existing
 * hotstring by its trigger. A missing or unknown intent leaves the editor as
 * the menu opens it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const script = path.join(
	require('../lib/repo-paths.cjs').abs('ergoptia.shared'),
	'ui/hotstring_editor/script.js'
);
const source = fs.readFileSync(script, 'utf8');
const marker = source.indexOf('// ======= 15/ Event Wiring');
assert.ok(marker > 0, 'the editor script keeps its event wiring section');

/** A fresh editor context with recorded form calls. */
function editor(sections, defaultSection) {
	const calls = [];
	const context = vm.createContext({
		document: { getElementById: (id) => ({ id }) },
		makeHostBridge: () => () => {},
		setTimeout: (callback) => callback(),
		clearTimeout() {}
	});
	context.window = context;
	vm.runInContext(source.slice(0, marker), context);
	context.calls = calls;
	vm.runInContext(
		`D = { sections: ${JSON.stringify(sections)} };
		defaultSec = ${JSON.stringify(defaultSection)};
		showAddEntry = function (si) { calls.push(['add', si]); };
		showEditEntry = function (si, ei) { calls.push(['edit', si, ei]); };
		setTrigContent = function (el, text) { calls.push(['trigger', el.id, text]); };
		setEditorContent = function (el, text, plain) { calls.push(['output', el.id, text, plain]); };
		updateHints = function () {};
		checkPh = function () {};
		SIDE_FORM = { leave: (then) => then() };`,
		context
	);
	return { run: (intent) => context.openIntent(intent), calls };
}

const SECTIONS = [
	{ name: 'work', entries: [{ trigger: ',sig' }] },
	{ name: 'home', entries: [{ trigger: 'brb' }] }
];

let subject = editor(SECTIONS, 'home');
assert.equal(subject.run({ kind: 'create', trigger: 'ty', output: 'thank you' }), true);
assert.deepEqual(
	JSON.parse(JSON.stringify(subject.calls)),
	[
		['add', 1],
		['trigger', 'e-trig', 'ty'],
		['output', 'e-out', 'thank you', false]
	],
	'New fills the add form of the default section'
);

subject = editor(SECTIONS, null);
subject.run({ kind: 'create', trigger: 'ty', output: 'x' });
assert.deepEqual(
	JSON.parse(JSON.stringify(subject.calls[0])),
	['add', 0],
	'else the first section'
);

subject = editor(SECTIONS, null);
assert.equal(subject.run({ kind: 'edit', trigger: 'brb' }), true);
assert.deepEqual(
	JSON.parse(JSON.stringify(subject.calls)),
	[['edit', 1, 0]],
	'Edit opens the entry by its trigger'
);

subject = editor(SECTIONS, null);
assert.equal(
	subject.run({ kind: 'edit', trigger: 'missing' }),
	false,
	'an unknown trigger opens nothing'
);
assert.equal(subject.run(undefined), false, 'no intent opens nothing');
assert.equal(subject.run({ kind: 'create', trigger: 'ty' }), false, 'a creation needs its text');
assert.equal(subject.calls.length, 0);
console.log('PASS hotstring editor palette intents (create prefilled, edit by trigger)');

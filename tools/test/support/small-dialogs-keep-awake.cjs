// tools/test/support/small-dialogs-keep-awake.cjs

/**
 * ==============================================================================
 * MODULE: Anti-Sleep Library Test Fixtures
 * DESCRIPTION:
 * Opens the anti-sleep library page over a fake host, with strings that show
 * their placeholders, and a document of two presets.
 * ==============================================================================
 */

'use strict';

const vm = require('node:vm');
const { loadPage } = require('./small-dialogs-page.cjs');

const PREFIX = 'keepawake.library.';

/** Every string the page formats, by its short name. */
const FORMATTED = {
	active: 'in use',
	image_alt: 'picture {1}',
	copy_name: 'copy of {1}',
	confirm_delete: 'delete {1}? {2}',
	refused: 'refused: {1}'
};

/** The host's strings: a known key reads as its own name between brackets. */
const STRINGS = Object.fromEntries(
	[
		'window_title',
		'heading',
		'enabled',
		'threshold',
		'max_distance',
		'remove',
		'saved',
		'image_added',
		'image_failed',
		'exported',
		'imported',
		'import_failed',
		'new_name',
		'reason.other',
		'reason.duplicate',
		'toolbar'
	]
		.map((name) => [PREFIX + name, '<' + name + '>'])
		.concat(Object.entries(FORMATTED).map(([name, text]) => [PREFIX + name, text]))
);

/** A document with a plain preset (in use) and a full one. */
function makeDoc() {
	return {
		active: 'one',
		presets: [
			{
				id: 'one',
				name: 'First',
				keep_awake: true,
				auto_click: false,
				allowed_apps: { macos: ['Mac app'], windows: ['win.exe'], linux: ['one', 'two'] },
				images: [],
				texts: []
			},
			{
				id: 'two',
				name_key: PREFIX + 'heading',
				keep_awake: false,
				auto_click: true,
				allowed_apps: {},
				images: [
					{ id: 'img_1', file: 'a.png', enabled: true, threshold: 0.8 },
					{ id: 'img_2', file: 'b.png', enabled: false }
				],
				texts: [{ id: 'text_1', variants: ['Yes', 'Oui'], enabled: false, max_distance: 2 }]
			}
		]
	};
}

/**
 * Opens the page and, unless `data` is null, sends it the initial data.
 * `page.confirms` lists the questions asked; `page.accept` answers them.
 * @param {object|null} [data] Overrides of the initial data.
 * @returns {object} The page.
 */
function open(data = {}) {
	const page = loadPage('keep_awake_library', {
		bridge: 'hsKeepAwake',
		globals: { tellNamedRegions: () => {} }
	});
	page.confirms = [];
	page.accept = true;
	page.regions = 0;
	page.context.tellNamedRegions = () => (page.regions += 1);
	page.context.confirm = (question) => {
		page.confirms.push(question);
		return page.accept;
	};
	if (data !== null)
		page.context.initData({ strings: STRINGS, os: 'linux', doc: makeDoc(), ...data });
	return page;
}

/** Makes Math.random of the page answer the given values, then stay on the last. */
function rig(page, values) {
	page.context.__values = values.slice();
	vm.runInContext(
		'Math.random = () => (__values.length > 1 ? __values.shift() : __values[0]);',
		page.context
	);
}

/** The buttons of the preset list. */
const presetButtons = (page) => page.el('preset-list').children.map((item) => item.children[0]);

/** Selects the preset at an index of the list. */
const select = (page, index) => presetButtons(page)[index].click();

/** What the status line says, and whether it reads as an error. */
const status = (page) => [
	page.el('status').textContent,
	page.el('status').classList.contains('error')
];

/** The posted messages since the last call. */
const posted = (page) => page.messages.splice(0);

/** The message of one store edit. */
const edit = (op, ...args) => ({ action: 'edit', op, args });

module.exports = {
	PREFIX,
	STRINGS,
	edit,
	makeDoc,
	open,
	posted,
	presetButtons,
	rig,
	select,
	status
};

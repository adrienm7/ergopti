// tools/test/lib/owned_thing_cases.cjs

/**
 * ==============================================================================
 * MODULE: Owned Thing Cases
 * DESCRIPTION:
 * What test-user-features.cjs plants to prove that a new window, menu entry,
 * notification, widget, special keyboard, phone page or stored choice is refused
 * until a feature has it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { phonePanels, widgetKinds } = require('../../lib/features/owned_things.cjs');

/** How the lists are read: the titles of the pages of a phone, and both lists of widgets. */
function readerCases() {
	// The title of a page is in the code, or in the texts both phones share.
	const pages = `static final int MENU = -1, SIZE = 0, WIDGETS = 1, FLOWS = 2;
		String[] PAGES = {
			"Taille",
			Shared.Texts.WIDGETS_PAGE_TITLE,
			Shared.Workflows.TITLE,
		};`;
	assert.deepEqual(Object.fromEntries(phonePanels(pages, { widgets: { pageTitle: 'Widgets' } })), {
		size: 'Taille',
		widgets: 'Widgets',
		flows: undefined
	});
	// Both forms of the list a module may keep, each kind named with its module.
	const planting = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-widgets-'));
	try {
		const lists = {
			'packages/phone/catalog/common/widgets.json': '{"widgets":[{"id":"speed"}]}',
			'packages/desk/catalog/common/widgets.toml': '[[widget]]\nid = "speed"\n'
		};
		for (const [file, text] of Object.entries(lists)) {
			fs.mkdirSync(path.dirname(path.join(planting, file)), { recursive: true });
			fs.writeFileSync(path.join(planting, file), text);
		}
		assert.deepEqual(widgetKinds(['packages/phone', 'packages/desk', 'packages/none'], planting), [
			'phone/speed',
			'desk/speed'
		]);
	} finally {
		fs.rmSync(planting, { recursive: true, force: true });
	}
}

/**
 * Runs every case.
 * @param {{planted: Function, refuses: Function}} tools How the test changes a copy.
 */
function ownedThingCases({ planted, refuses }) {
	readerCases();
	refuses(
		'a new window',
		({ sources }) => sources.owned.windows.push('lamps'),
		/« window:lamps » is in no feature/
	);
	refuses(
		'a new menu entry in a section nobody has whole',
		({ sources }) =>
			sources.owned.menu.entries.set('lamp', { sections: new Set(['new_menu']), paths: new Set() }),
		/« command:lamp » is in no feature/
	);
	assert.deepEqual(
		planted(({ sources }) =>
			sources.owned.menu.entries.set('lamp', {
				sections: new Set(['new_menu']),
				paths: new Set(['script.locale'])
			})
		),
		[],
		'a menu entry that writes a setting belongs to the feature of the setting'
	);
	refuses(
		'a new choice a phone stores',
		({ sources }) => sources.owned.stored.push('lamps'),
		/« stored:lamps » is in no feature/
	);
	refuses(
		'a new notification',
		({ sources }) => sources.owned.notices.push('lamp_broken'),
		/« notice:lamp_broken » is in no feature/
	);
	assert.deepEqual(
		planted(({ sources }) => sources.owned.notices.push('screenshot_lamps')),
		[],
		'a notification of a group belongs to the feature of the group'
	);
	refuses(
		'a new page of the phones that its code draws',
		({ sources }) => sources.owned.drawn.push('lamps'),
		/« panel:lamps » is in no feature/
	);
	refuses(
		'a new special keyboard',
		({ sources }) => sources.owned.keyboards.push('lamps'),
		/« keyboard:lamps » is in no feature/
	);
	refuses(
		'a new kind of widget',
		({ sources }) => sources.owned.widgets.push('lamps/clock'),
		/« widget:lamps\/clock » is in no feature/
	);
	refuses(
		'a group of notifications that is gone',
		({ sources }) =>
			(sources.owned.notices = sources.owned.notices.filter(
				(name) => !name.startsWith('touchpad.')
			)),
		/covers the notice « touchpad\.\* », which does not exist/
	);
}

module.exports = { ownedThingCases };

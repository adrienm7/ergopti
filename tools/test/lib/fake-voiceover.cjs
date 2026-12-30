// tools/test/lib/fake-voiceover.cjs

/**
 * ==============================================================================
 * MODULE: Fake VoiceOver
 * DESCRIPTION:
 * Stands for VoiceOver and for a page that begins by its title, so that the walk's
 * entry into a page runs without a Mac. Its cursor enters on the page's first item;
 * when the item under it is removed it is on the next one, and « next heading » looks
 * after it, as heard on the hosted Macs (run 52797245577).
 * ==============================================================================
 */

'use strict';

const GUIDEPUP = '@guidepup/guidepup';
const PHRASES = [
	`${GUIDEPUP}/lib/macOS/VoiceOver/lastSpokenPhrase`,
	`${GUIDEPUP}/lib/macOS/VoiceOver/cleanSpokenPhrase`
];

/** Runs work with some modules answered by others, and a clock that waits for nobody. */
async function replaced(modules, work) {
	const { now } = Date;
	const { setTimeout: wait } = globalThis;
	let time = 0;
	Date.now = () => time;
	globalThis.setTimeout = (done, milliseconds = 0) => {
		time += milliseconds;
		return setImmediate(done);
	};
	const files = Object.keys(modules).map((name) => [require.resolve(name), modules[name]]);
	const kept = files.map(([file]) => [file, require.cache[file]]);
	for (const [file, exports] of files) require.cache[file] = { exports };
	try {
		return await work();
	} finally {
		Date.now = now;
		globalThis.setTimeout = wait;
		for (const [file, module] of kept)
			if (module) require.cache[file] = module;
			else delete require.cache[file];
	}
}

/**
 * Enters a page with the walk's own VoiceOver reader, then asks for its headings.
 * @param {string[]} headings The page's items, from its top.
 * @returns {Promise<string[]>} What VoiceOver said at each « next heading ».
 */
function headingsHeard(headings) {
	let said = 'VoiceOver on';
	let cursor = null;
	const items = headings.map((heading) => ({ heading }));
	const remove = (item) => {
		if (cursor === item) cursor = items[items.indexOf(item) + 1];
		items.splice(items.indexOf(item), 1);
	};
	const byId = (id) => items.find((item) => item.id === id) ?? null;
	const page = {
		bringToFront: async () => {},
		locator: () => ({ waitFor: async () => {} }),
		async evaluate(script, argument) {
			globalThis.document = {
				body: { prepend: (item) => items.unshift(item) },
				getElementById: byId,
				querySelector: (selector) => byId(selector.slice(1)),
				createElement: () => {
					const item = { style: {}, setAttribute() {}, remove: () => remove(item) };
					return item;
				}
			};
			try {
				return script(argument);
			} finally {
				delete globalThis.document;
			}
		}
	};
	const voiceOver = {
		start: async () => {},
		stop: async () => {},
		perform: async (command) => {
			if (command === 'chooser') said = 'Item chooser';
		},
		type: async () => (said = 'web content'),
		interact: async () => (cursor = items[0]),
		nextHeading: async () => {
			const next = items.slice(items.indexOf(cursor) + 1).find((item) => item.heading);
			if (next) cursor = next;
			said = next ? next.heading : 'No more headings';
		}
	};
	const modules = {
		[GUIDEPUP]: {
			voiceOver,
			voiceOverKeyCodeCommands: { openItemChooser: 'chooser' },
			MacOSKeyCodes: {},
			macOSActivateId: async () => {}
		},
		[PHRASES[0]]: { lastSpokenPhrase: async () => said },
		[PHRASES[1]]: { cleanSpokenPhrase: (phrase) => phrase }
	};
	return replaced(modules, async () => {
		const { reader } = require('../screen-reader/readers.cjs').openReader('voiceover');
		await reader.start();
		try {
			await reader.toContent(page);
			const heard = [];
			for (let move = 0; move <= headings.length; move++)
				heard.push((await reader.nextHeading()).join(' '));
			return heard;
		} finally {
			await reader.stop();
		}
	});
}

module.exports = { headingsHeard };

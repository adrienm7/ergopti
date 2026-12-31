// tools/test/test-user-guides.cjs

/**
 * ==============================================================================
 * MODULE: User Guides Gate
 * DESCRIPTION:
 * Every feature says how it is used, on every system that has it, and no guide
 * names a menu, a setting or a window that is not there. Runs the check over the
 * repository, then plants each mistake in a copy and expects its line.
 *
 * ROOT CAUSE:
 * The site told what the app does and never how: the maintainer could not find
 * how a widget is made. A guide with typed names would lie at the first rename.
 *
 * WHAT IS CHECKED:
 * 1. A feature without a guide is refused, but those of a list that only shrinks.
 * 2. Every reference exists on every system the step is shown on.
 * 3. The sentences: short, addressed to nobody in French, no name typed by hand.
 * 4. A renamed menu entry changes the guide.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadUserFeatures, readAll } = require('../lib/features/user-features.cjs');
const {
	loadGuides,
	readGuideFiles,
	siteGuides,
	waitingProblems
} = require('../lib/features/user_guides.cjs');

const all = readAll();
const model = loadUserFeatures(all);
const files = readGuideFiles(all.files);
const { guides, missing, problems } = loadGuides(all.sources, files, model);

assert.deepEqual(problems, [], 'every guide says what the app has');
assert.deepEqual(waitingProblems(missing), [], 'every feature has a guide, or waits for one');

/** The guide the mistakes are planted in: a feature of the three computers. */
const TRIED = 'keep-awake';

/** What the check gives once the guide is changed in a copy. */
function planted(change, sources = all.sources) {
	const copy = structuredClone(files);
	const holder = copy.find(({ data }) => data.guides[TRIED]).data;
	change(holder.guides[TRIED], holder.guides);
	return loadGuides(sources, copy, model);
}

function refuses(what, change, expected) {
	const found = planted(change).problems;
	assert.ok(
		found.some((problem) => expected.test(problem)),
		`${what}: expected ${expected}, got ${found.join(' | ') || 'nothing'}`
	);
}

const step = (en, fr) => (guide) => (guide.steps = { computers: [{ en, fr }] });
const FINE = 'Cliquer.';

refuses('a menu that is gone', step('Open {menu:gone}.', FINE), /windows has no \{menu:gone\}/);
refuses(
	'an entry one system does not draw',
	step('Open {menu:permissions_assistant}.', FINE),
	/linux has no \{menu:permissions_assistant\}/
);
refuses(
	'an entry that several menus show',
	step('Click {menu:scope_restore}.', FINE),
	/has no \{menu:scope_restore\}/
);
assert.deepEqual(planted(step('Click {menu:gestures/scope_restore}.', FINE)).problems, []);
refuses('a setting that is gone', step('Set {setting:a.b}.', FINE), /has no \{setting:a\.b\}/);
refuses('a button that is gone', step('Click {text:gone.key}.', FINE), /has no \{text:gone\.key\}/);
refuses('a kind nobody knows', step('Open {door:front}.', FINE), /has no \{door:front\}/);
refuses('a window that is gone', step('Open {window:gone}.', FINE), /has no \{window:gone\}/);
refuses('a phone row on a computer', step('Set {phone:caps}.', FINE), /has no \{phone:caps\}/);
refuses('someone addressed', step('Click.', 'Vous cliquez ici.'), /speaks to someone/);
refuses('a name typed by hand', step('Open “Tools” now.', FINE), /give its reference/);
refuses('a step without a period', step('Click it', FINE), /no period/);
refuses('a long sentence', step(`${'word '.repeat(31)}.`, FINE), /31 words, at most 30/);
refuses(
	'a system left out',
	(guide) => (guide.steps = { windows: guide.steps.computers }),
	/has no steps for macos, which has the feature/
);
refuses(
	'a link to nothing',
	(guide) => (guide.related = ['gone']),
	/leads to « gone », which does not exist/
);
refuses(
	'a guide of a feature of another module',
	(guide, own) => (own['gif-search'] = guide),
	/gif-search is no feature of this module/
);
refuses('a language left out', (guide) => delete guide.steps.computers[0].fr, /fr/);

// A link written on one side is shown on both.
const linked = planted((guide, own) => {
	guide.related = ['keyboard-shortcuts'];
	own['keyboard-shortcuts'] = { steps: guide.steps };
}).guides;
assert.ok(linked['keyboard-shortcuts'].related.includes(TRIED));

// The words are those of the app: a renamed entry renames the guide.
const french = (sources) =>
	planted(step('Open {menu:keep_awake_switch}.', 'Ouvrir {menu:keep_awake_switch}.'), sources)
		.guides[TRIED].systems.linux.steps[0].fr;
const { locales } = all.sources;
const RENAMED = 'Rester éveillé';
const renamed = {
	...all.sources,
	locales: {
		...locales,
		fr: Object.fromEntries(
			Object.entries(locales.fr).map(([key, text]) => [
				key,
				french(all.sources).includes(text) && key.includes('keep_awake') ? RENAMED : text
			])
		)
	}
};
assert.ok(!french(all.sources).includes(RENAMED));
assert.ok(french(renamed).endsWith(`> ${RENAMED} ».`), french(renamed));

// What several systems share is said once, and names them only when some do not say it.
const [X, Y, BOTH, ONE] = ['x', 'y', 'both', 'one'].map((en) => ({ en }));
const parts = (step, ...limits) => ({ steps: [step], limits, tips: [BOTH] });
assert.deepEqual(
	siteGuides({
		b: { systems: { windows: parts(X), macos: parts(Y, ONE), linux: parts(X) }, related: ['a'] },
		a: { systems: {}, related: [] }
	}),
	{
		a: { ways: [], limits: [], tips: [], related: [] },
		b: {
			ways: [
				{ systems: ['windows', 'linux'], steps: [X] },
				{ systems: ['macos'], steps: [Y] }
			],
			limits: [{ words: ONE, systems: ['macos'] }],
			tips: [{ words: BOTH, systems: null }],
			related: ['a']
		}
	}
);

// The list of the guides to come only shrinks.
assert.match(waitingProblems(['new'], []).join(), /the feature « new » has no guide/);
assert.match(waitingProblems([], ['old']).join(), /« old » has its guide/);

console.log(`User guides: ${Object.keys(guides).length} guides OK, ${missing.length} to write`);

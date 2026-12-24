// tools/test/svelte-site/static/site-static-data.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Pages Data Loader Test
 * DESCRIPTION:
 * Behaviour of site-data.server.js over a small repository written for the test:
 * the loader reads its paths from the working directory.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { mkdirSync, mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, join } from 'node:path';
import { pathToFileURL } from 'node:url';
import repoPaths from '../../../lib/repo-paths.cjs';
import names from '../support/site-names.cjs';

const LOADER = pathToFileURL(repoPaths.abs('site.routes', names.APP_ROUTE, 'site-data.server.js'));
const root = mkdtempSync(join(tmpdir(), 'site-data-'));
process.on('exit', () => rmSync(root, { recursive: true, force: true }));

// The loader reads the real tree's layout, below the root of the test repository.
const SHARED = repoPaths.rel('ergoptia.shared');
const APPS = repoPaths.rel('ergoptia.macos', 'apps');
/** Where the stand-in paths module puts the shared tree. */
const SHARED_ID_FOLDER = `ids/${'ergoptia.shared'}`;
const CATALOGUE = `${SHARED_ID_FOLDER}/hotstrings/data/catalogue`;
const EXTENSION = 'ids/layouts.registry/ergopti';

/** Write a file of the test repository; an object is written as JSON. */
function write(path, content) {
	mkdirSync(dirname(join(root, path)), { recursive: true });
	writeFileSync(join(root, path), typeof content === 'string' ? content : JSON.stringify(content));
}
const remove = (path) => rmSync(join(root, path), { recursive: true, force: true });

write('package.json', { imports: { '#paths': './paths.cjs', '#products': './products.cjs' } });
write(
	'paths.cjs',
	"const path = require('node:path'); exports.abs = (id, ...parts) => path.join(__dirname, 'ids', id, ...parts);"
);
write('products.cjs', 'exports.fillCatalogue = (catalogue) => catalogue;');

// Hotstrings

/** A catalogue file holding `count` entries. */
const entries = (count, meta = '') =>
	`${meta}\n[[section]]\n${Array.from({ length: count }, (_, at) => `"k${at}" = { output = "v" }`).join('\n')}\n`;

write(
	`${CATALOGUE}/_index.toml`,
	`[menu]\ncategories_order = ["alpha", "beta"]
[languages]\norder = ["french", "english"]
[languages.french]\ncategories_order = ["alpha"]`
);
write(
	`${CATALOGUE}/defaults.toml`,
	'[colors]\nglobal_default = "#000001"\n[delays]\ndefault_sec = 2'
);
write(
	`${CATALOGUE}/alpha.toml`,
	`title = "not a section"
[_meta]
color = "#abcdef"
delay = 0.5
description = { fr = "Alpha FR", en = "Alpha EN" }
ignored = [ { "x" = { output = "no" } } ]
[[_meta.more]]
[[one]]
"a" = { output = "1" }
"b" = { output = "2" }
"c" = { other = "3" }
"d" = "text"
"e" = ""
[[one]]
"f" = { output = "4" }`
);
// The catalogue's own _meta, written as a list, holds no entry.
write(
	`${CATALOGUE}/beta.toml`,
	'[[_meta]]\n"x" = { output = "no" }\n[settings]\nx = 1\n[[s]]\n"a" = { output = "1" }'
);
write(`${CATALOGUE}/french/alpha.toml`, entries(10));
write(
	`${EXTENSION}/manifest.toml`,
	`[extension.hotstring_bindings.whole]\ncategory = "gamma"
[extension.hotstring_bindings.part]\ncategory = "beta"\nsections = ["s"]`
);
write(`${EXTENSION}/hotstrings/whole.toml`, entries(100, '[_meta]\ndescription = {}'));
write(`${EXTENSION}/hotstrings/part.toml`, entries(1000));

// Locales

const LOCALES = `${SHARED}/core/i18n/data/locales`;
const codes = ['fr', 'en', 'de', 'zz', 'x', 'kn', 'ab.json'];
for (const code of codes) write(`${LOCALES}/${code}.json`, {});
write(`${LOCALES}/notes.txt`, '');
write(`${LOCALES}/json.bak`, '');
// Only the final extension leaves a file name: these two are two locales.
write(`${LOCALES}/p.json.q.json`, {});
write(`${LOCALES}/p.q.json.json`, {});
write(`${SHARED_ID_FOLDER}/core/i18n/data/locales/fr.json`, {
	'sg_actions.sg_order.header.first': '##  Premier # 1',
	'sg_actions.sg_order.header.sub': '#Sous A # b',
	'sg_actions.open': 'Ouvrir',
	'ax_actions.zoom': 'Zoomer'
});
write(`${SHARED_ID_FOLDER}/core/i18n/data/locales/en.json`, {
	'sg_actions.sg_order.header.first': '# First',
	'sg_actions.open': 'Open',
	'ax_actions.zoom': 'Zoom'
});
write(`${SHARED}/core/i18n/data/locale_names.json`, {
	locales: { fr: { name: 'Français', flag: 'F' }, en: { name: 'English' }, zz: { flag: 'Z' } }
});
write(`${SHARED}/core/i18n/data/locale_order.json`, { order: ['fr', 'en'] });

// Actions, apps, webviews, models

const ACTIONS = `${SHARED}/shortcuts/data/actions/actions.toml`;
write(
	ACTIONS,
	`\uFEFF\uFEFF\uFEFF[sg_order]
items = ["##orphan", "open", "#first", "--", "none", "open", "title", "unknown", "##sub", "shut"]
[sg_actions.open]
platform = "ahk"
[sg_actions.shut]
[sg_actions.title]
is_header = true
[sg_actions.none]
[sg_actions."--"]
[ax_actions.zoom]
platform = "hs"
[ax_actions.pan]`
);

/** The Info.plist of a bundle. */
const plist = (body) => `<plist><dict>\n${body}\n</dict></plist>`;
const key = (name, value) => `<key>${name}</key>\n\t<string>${value}</string>`;
write(
	`${APPS}/b.app.helper.app/Contents/Info.plist`,
	plist(`${key('CFBundleName', 'zed')}
<key>ErgoptiDescription</key>
	<dict>
		${key('fr', 'Aide')}
		<key>en</key><string>Help</string>
	</dict>
<key>Other</key><dict></dict>`)
);
write(
	`${APPS}/b.app.helper.app/Contents/Resources/AppIcon.svg`,
	'<?xml version="1.0" encoding="UTF-8"?>\n\n  <svg>one</svg>'
);
write(
	`${APPS}/display.app/Contents/Info.plist`,
	plist(`${key('CFBundleName', 'ignored')}${key('CFBundleDisplayName', 'Éclair')}`)
);
write(`${APPS}/display.app/Contents/Resources/AppIcon.svg`, '<?xml?><svg>two</svg>');
write(`${APPS}/abc.app/Contents/Info.plist`, plist(''));
write(`${APPS}/file.app`, 'not a bundle');
write(`${APPS}/folder/Contents/Info.plist`, plist(''));

const UI = `${SHARED}/ui`;
// Two names UTF-8 and UTF-16 order differently: the list follows the page's.
const WIDE = '\uFF21';
const ASTRAL = '\u{1F600}';
for (const id of ['metrics', 'about', 'plain', WIDE, ASTRAL]) write(`${UI}/${id}/index.html`, '');
write(`${UI}/apps.manifest.json`, { apps: { metrics: { width: 10, height: 20 }, about: {} } });

write(`${SHARED_ID_FOLDER}/ai/data/models.json`, [
	{ label: 'p', families: [{ label: 'f', models: [{}, {}, {}] }] }
]);

process.chdir(root);
const { overviewData, hotstringsData, featuresData, installationData } = await import(LOADER.href);

// Hotstring counts

const hotstrings = hotstringsData();
assert.deepEqual(hotstrings, {
	hotstringCategories: [
		{
			id: 'alpha',
			label: 'Alpha FR',
			labelEn: 'Alpha EN',
			count: 13,
			color: '#abcdef',
			delaySec: 0.5
		},
		{ id: 'beta', label: 'beta', labelEn: 'beta', count: 1001, color: '#000001', delaySec: 2 },
		{ id: 'gamma', label: 'gamma', labelEn: 'gamma', count: 100, color: '#000001', delaySec: 2 }
	],
	hotstringTotal: 1114
});

assert.deepEqual(overviewData(), {
	hotstringTotal: 1114,
	aiTotalModels: 3,
	localesCount: 9
});

// Without defaults, order, languages or bindings.
write(`${CATALOGUE}/defaults.toml`, '');
assert.deepEqual(
	hotstringsData().hotstringCategories.map(({ color, delaySec }) => [color, delaySec]),
	[
		['#abcdef', 0.5],
		['#1e88e5', 0.75],
		['#1e88e5', 0.75]
	]
);
write(
	`${CATALOGUE}/_index.toml`,
	'[menu]\ncategories_order = ["beta"]\n[languages]\norder = ["klingon"]'
);
write(`${EXTENSION}/manifest.toml`, '');
assert.deepEqual(
	hotstringsData().hotstringCategories.map(({ id, count }) => [id, count]),
	[['beta', 1]]
);
write(`${CATALOGUE}/_index.toml`, '');
write(`${EXTENSION}/manifest.toml`, '[extension]');
assert.deepEqual(hotstringsData(), { hotstringCategories: [], hotstringTotal: 0 });

// Actions and webviews

const open = { id: 'open', label: 'Ouvrir', labelEn: 'Open', platform: 'ahk', axis: false };
const features = featuresData();
assert.deepEqual(features.actionGroups, [
	{
		title: 'Premier # 1',
		titleEn: 'First',
		sections: [
			{ title: '', titleEn: '', actions: [open] },
			{
				title: 'Sous A # b',
				titleEn: 'sub',
				actions: [{ id: 'shut', label: 'shut', labelEn: 'shut', platform: 'all', axis: false }]
			}
		]
	},
	{
		title: 'Axes continus',
		titleEn: 'Continuous axes',
		sections: [
			{
				title: '',
				titleEn: '',
				actions: [
					{ id: 'zoom', label: 'Zoomer', labelEn: 'Zoom', platform: 'hs', axis: true },
					{ id: 'pan', label: 'pan', labelEn: 'pan', platform: 'all', axis: true }
				]
			}
		]
	}
]);
assert.deepEqual(features.webviews, [
	{ id: 'about', width: 800, height: 600 },
	{ id: 'metrics', width: 10, height: 20 },
	{ id: 'plain', width: 800, height: 600 },
	{ id: ASTRAL, width: 800, height: 600 },
	{ id: WIDE, width: 800, height: 600 }
]);
assert.deepEqual(Object.keys(features), ['actionGroups', 'webviews']);

// Only the leading marks are dropped; no picker order and no axis give nothing.
write(
	ACTIONS,
	'[sg_order]\nitems = ["#first", "open"]\n[sg_actions.open]\nplatform = "a\uFEFFb"\n[ax_actions]'
);
write(`${UI}/apps.manifest.json`, {});
const bare = featuresData();
assert.deepEqual(bare.actionGroups, [
	{
		title: 'Premier # 1',
		titleEn: 'First',
		sections: [{ title: '', titleEn: '', actions: [{ ...open, platform: 'a\uFEFFb' }] }]
	}
]);
assert.deepEqual(bare.webviews[1], { id: 'metrics', width: 800, height: 600 });
write(ACTIONS, '[sg_order]\nitems = ["open"]');
assert.deepEqual(featuresData().actionGroups, []);
write(ACTIONS, '');
assert.deepEqual(featuresData().actionGroups, []);

// macOS apps

assert.deepEqual(installationData(), {
	macosApps: [
		{ id: 'abc', name: 'abc.app', description: '', descriptionEn: '', icon: null },
		{
			id: 'display',
			name: 'Éclair',
			description: '',
			descriptionEn: '',
			icon: '<svg>two</svg>'
		},
		{
			id: 'b.app.helper',
			name: 'zed',
			description: 'Aide',
			descriptionEn: 'Help',
			icon: '<svg>one</svg>'
		}
	]
});

// Locales

// Only the number of locales leaves the module: one file less, one locale less.
remove(`${LOCALES}/kn.json`);
write(`${CATALOGUE}/_index.toml`, '');
assert.equal(overviewData().localesCount, 8);

console.log('[OK] passed');

// tools/test/tools-codegen/helpers/site-content-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Site Content Model Generator Tests
 * DESCRIPTION:
 * Runs a copy of codegen-site-content.cjs in a temporary tree whose readers are
 * fixtures, and states what the model must hold: the joins between sources,
 * availability and reasons per OS, the explicit gaps, the counts and every
 * refusal.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const { name: productName } = require('../../../lib/product/products.cjs');
const assert = require('node:assert/strict');
const path = require('node:path');
const { makeTree } = require('./script-tree-site.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/site/codegen-site-content.cjs`;

const OUTPUT = `${repoPath('{site}')}/content/data/_generated/site_content.json`;

const EN = `${repoPath('{i18n}')}/data/locales/en.json`;

const LOCALES = `${repoPath('{i18n}')}/data/locales`;

// ==================================
// ==================================
// ======= 1/ Stubbed Readers =======
// ==================================
// ==================================

// Each stub mirrors the call shape of the module it replaces and answers from
// fixture.json, echoing its arguments where the join is what is under test.
/** The first lines of a stub, which reaches the fixture from its own depth. */
const head = (file) =>
	`'use strict';\nconst F = require('${'../'.repeat(file.split('/').length - 1)}fixture.json');\n`;

/** The body of each stub; `head` goes before it. */
const BODIES = {
	[`${repoPath('{tools.lib}')}/site/competitors/competitors.cjs`]:
		'exports.loadCompetitors = () => F.competitors;\n' +
		'exports.products = (files) => new Map(files.map((f) => [f.dir, f.dir]));\n',
	[`${repoPath('{tools.lib}')}/site/competitors/competitors-site.cjs`]:
		'exports.siteProducts = (files) => files.map((f) => `theirs:${f.dir}`);\n' +
		'exports.siteOurs = (files) => ({ ours: files.length });\n',
	[`${repoPath('{tools.lib}')}/site/competitors/competitors-translation.cjs`]:
		"exports.LANGUAGES = ['fr', 'de'];\n" +
		'exports.loadTranslations = () => ({ fr: "textes", de: "Texte" });\n' +
		'exports.translatedSection = (file, byId, language, text) => ' +
		'`compared:${file.dir}:${byId.get(file.dir)}:${language}:${text}`;\n',
	[`${repoPath('{tools.lib}')}/modules/readme-translation.cjs`]:
		'exports.translatedReadme = (english, text, rel) => ' +
		'({ description: `${rel}|${text}|${english.of}`, sections: [`own:${rel}`] });\n',
	[`${repoPath('{tools.lib}')}/modules/modules.cjs`]: 'exports.loadModules = () => F.modules;\n',
	[`${repoPath('{tools.lib}')}/host/git-paths.cjs`]: 'exports.gitPaths = () => [...F.tracked];\n',
	[`${repoPath('{tools.test}')}/lib/js-feature-inventory.cjs`]:
		'exports.loadInventory = () => ({ checks: F.checks });\n',
	[`${repoPath('{tools.build}')}/generators/build-features-manifest.js`]:
		'exports.loadFeatureModel = () => F.featureModel;\n',
	[`${repoPath('{tools.codegen}')}/settings/codegen-feature-inventory.cjs`]:
		'exports.readSources = () => [F.inventory, "rest"];\n' +
		'exports.project = (actions, ...rest) => { if (rest.join() !== "rest") ' +
		'throw new Error("project: sources not passed whole"); return { actions }; };\n' +
		'exports.withSectionReasons = (features, sections) => features.map((f) => ' +
		'sections[f.section] ? { reason_key: sections[f.section], ...f } : f);\n',
	[`${repoPath('{tools.lib}')}/site/site-content.cjs`]:
		'exports.luaApi = (text, rel) => ({ style: "lua", items: [text, rel] });\n' +
		'exports.readmeParts = (text, rel) => ({ of: rel, text });\n' +
		'exports.recipes = (dir, read) => [dir, read(`${dir}/README.md`)];\n' +
		'exports.changelogReleases = (text, rel) => [`${rel}:${text}`];\n',
	[`${repoPath('{tools.lib}')}/site/site-js-api.cjs`]:
		'exports.jsApi = (rel, read) => ({ style: "js", items: [rel, read(rel)] });\n',
	[`${repoPath('{tools.lib}')}/site/site-analyzer-data.cjs`]:
		'exports.hotstrings = () => F.hotstrings;\nexports.layouts = () => F.layouts;\n',
	[`${repoPath('{tools.codegen}')}/settings/codegen-platform-parity.cjs`]:
		'exports.build = () => F.parity;\n',
	[`${repoPath('{tools.lib}')}/platform-stages.cjs`]:
		'exports.manifest = { systems: { windows: {}, macos: {}, linux: {}, phone: {} } };\n' +
		'exports.stageOf = (os) => ({ shown: F.stages[os] ?? null });\n'
};

const STUBS = Object.fromEntries(
	Object.entries(BODIES).map(([file, body]) => [file, head(file) + body])
);

// ==========================
// ==========================
// ======= 2/ Fixture =======
// ==========================
// ==========================

const all = { available: true, reason: null, equivalents: [] };

const inventoryRow = (p, extra = {}) => ({
	path: p,
	labels: { en: `label ${p}` },
	platforms: { windows: true, macos: true, linux: true },
	reasons: {},
	...extra
});

const FIXTURE_DATA = {
	competitors: [{ dir: `${repoPath('{packages}')}/zed` }],
	modules: [
		{
			name: 'zed',
			kind: 'package',
			group: 'g',
			parent: null,
			dir: `${repoPath('{packages}')}/zed`,
			description: 'Zed things',
			platforms: { windows: true, linux: 'no uinput' },
			entry: require('node:path').posix.join('src', 'index.cjs'),
			test: 'npm test',
			where: [{ task: 'x' }]
		},
		{
			name: 'alpha',
			kind: 'package',
			group: 'g',
			parent: 'zed',
			dir: `${repoPath('{packages}')}/alpha`,
			description: 'Alpha',
			platforms: {},
			entry: 'init.lua',
			test: 't',
			where: []
		},
		{
			name: 'data',
			kind: 'package',
			group: 'g',
			parent: null,
			dir: `${repoPath('{packages}')}/data`,
			description: 'Data',
			platforms: {},
			entry: 'table.json',
			test: 't',
			where: []
		},
		{
			name: 'tool',
			kind: 'app',
			group: 'g',
			parent: null,
			dir: 'apps/tool',
			description: 'Tool',
			platforms: {},
			entry: 'main.js',
			test: 't',
			where: []
		}
	],
	featureModel: {
		sections: [
			{
				path: 'a',
				description_key: 'sec.a',
				platforms: ['ahk', 'hs', 'linux'],
				subsections: ['s1']
			},
			{ path: 'b', description_key: 'sec.b', reason_key: 'why.b', platforms: ['hs'] }
		],
		manifest: { sections: { b: 'why.section' } },
		features: [
			{
				section: 'a',
				path: 'a.one',
				id: 'one',
				family: 'f',
				type: 'bool',
				default: false,
				default_per_platform: { linux: true },
				recommended: true,
				enum_values: ['x', 'y'],
				active_by_default: true,
				description_key: 'feat.one',
				platforms: ['ahk', 'linux'],
				reason_key: 'why.one',
				requires: ['z']
			},
			{
				section: 'b',
				path: 'b.two',
				id: 'two',
				family: 'f',
				default: 3,
				recommended: null,
				description_key: 'feat.absent',
				platforms: [],
				requires: []
			}
		]
	},
	inventory: [
		inventoryRow('sg_actions.copy'),
		inventoryRow('ax_actions.scroll', {
			platforms: { windows: false, macos: true, linux: true },
			reasons: { windows: { en: 'No axis', equivalents: ['wheel'] } }
		}),
		inventoryRow('layers.nav.up', {
			platforms: { windows: true, macos: false, linux: false },
			reasons: {
				macos: { en: 'No mac', equivalents: [] },
				linux: { en: 'No linux', equivalents: [] }
			}
		})
	],
	hotstrings: {
		total: 42,
		families: [
			{ sections: [1, 2], languages: ['fr', 'en'] },
			{ sections: [3], languages: ['en', 'de'] }
		]
	},
	layouts: [{ id: 'l1' }, { id: 'l2' }],
	parity: {
		table: [
			{
				kind: 'setting',
				path: 'p.notyet',
				label_key: 'sec.a',
				cells: {
					windows: { status: 'absent', reason_key: 'why.later' },
					macos: { status: 'supported' },
					linux: { status: 'supported' }
				}
			},
			{
				kind: 'action',
				path: 'p.never',
				label_key: 'no.label',
				cells: {
					windows: { status: 'absent', reason_key: 'why.impossible' },
					macos: { status: 'absent' },
					linux: { status: 'supported' }
				}
			},
			{
				kind: 'action',
				path: 'p.unowned',
				label_key: 'no.label',
				cells: {
					windows: { status: 'supported' },
					macos: { status: 'supported' },
					linux: { status: 'supported' }
				}
			},
			{
				kind: 'action',
				path: 'p.supportednotyet',
				label_key: 'no.label',
				cells: {
					windows: { status: 'supported', reason_key: 'why.later' },
					macos: { status: 'supported' },
					linux: { status: 'supported' }
				}
			}
		],
		parity: {
			reasons: { 'why.later': { kind: 'not_yet' }, 'why.impossible': { kind: 'os_limit' } },
			unowned: { linux: { 'p.unowned': { finding: 'F-1' } } }
		}
	},
	stages: { linux: 'beta', phone: 'draft' },
	checks: [1, 2, 3],
	tracked: [
		`${LOCALES}/fr.json`,
		`${LOCALES}/pt-BR.json`,
		`${LOCALES}/en.json`,
		`${LOCALES}/schema.json`,
		`${LOCALES}/sub/de.json`,
		`x/${LOCALES}/it.json`,
		`${repoPath('{ergoptia.windows}')}/tests/test_a.ahk`,
		`${repoPath('{ergoptia.windows}')}/tests/deep/test_b.ahk`,
		`${repoPath('{ergoptia.windows}')}/tests/helper.ahk`,
		`${repoPath('{ergoptia.windows}')}/tests/xtest_c.ahk`,
		`${repoPath('{ergoptia.windows}')}/tests/test_d.ahk.bak`,
		`${repoPath('{ergoptia.windows}')}/test_outside.ahk`,
		`${repoPath('{ergoptia.macos}')}/tests/test_a.lua`,
		`${repoPath('{ergoptia.linux}')}/tests/test_a.lua`,
		`${repoPath('{ergoptia.linux}')}/tests/test_b.lua`,
		`${repoPath('{ergoptia.linux}')}/tests/test_c.lua`,
		`${repoPath('{ergoptia.shared}')}/tests/test_a.lua`,
		`${repoPath('{ergoptia.shared}')}/tests/test_b.lua`,
		`${repoPath('{ergoptia.shared}')}/tests/test_c.lua`,
		`${repoPath('{ergoptia.shared}')}/tests/test_d.lua`
	],
	english: {
		'sec.a': 'Section A',
		'sec.b': 'Section B',
		'why.b': 'B is mac only',
		'why.one': 'One needs a Windows or Linux thing of {@app_name}',
		'why.later': 'Later',
		'why.impossible': 'Never',
		'why.section': 'Section reason',
		'feat.one': 'Feature one'
	},
	files: {
		[`${repoPath('{packages}')}/zed/README.md`]: 'zed readme',
		[`${repoPath('{packages}')}/zed/README.fr.md`]: 'zed fr',
		[`${repoPath('{packages}')}/zed/README.de.md`]: 'zed de',
		[`${repoPath('{packages}')}/zed/package.json`]: { name: '@e/zed', version: '1.2.3' },
		[`${repoPath('{packages}')}/zed/CHANGELOG.md`]: 'log',
		[`${repoPath('{packages}')}/zed/src/index.cjs`]: 'js source',
		[`${repoPath('{packages}')}/alpha/README.md`]: 'alpha readme',
		[`${repoPath('{packages}')}/alpha/README.fr.md`]: 'alpha fr',
		[`${repoPath('{packages}')}/alpha/README.de.md`]: 'alpha de',
		[`${repoPath('{packages}')}/alpha/package.json`]: {
			name: '@e/alpha',
			version: '0.1.0',
			private: true
		},
		[`${repoPath('{packages}')}/alpha/init.lua`]: 'lua source',
		[`${repoPath('{packages}')}/data/README.md`]: 'data readme',
		[`${repoPath('{packages}')}/data/README.fr.md`]: 'data fr',
		[`${repoPath('{packages}')}/data/README.de.md`]: 'data de',
		[`${repoPath('{packages}')}/data/package.json`]: {
			name: '@e/data',
			version: '2.0.0',
			private: false
		},
		[`${repoPath('{docs}')}/howto/README.md`]: 'recipe index',
		'apps/tool/README.md': 'tool readme',
		'apps/tool/package.json': { name: 'tool', version: '1.0.0', private: true },
		'manifest/products.json': {
			schema: 1,
			text_placeholders: { app_name: 'app.display' },
			products: {
				app: {
					current: { display: 'Appy', slug: 'appy', route: productName('app', 'route') },
					former: []
				},
				lab: { current: { display: 'Lab', slug: 'lab' }, former: [] }
			}
		}
	}
};

function fixture() {
	return structuredClone(FIXTURE_DATA);
}

const COPIES = [
	SCRIPT,
	`${repoPath('{tools.lib}')}/repo-paths.cjs`,
	`${repoPath('{tools.lib}')}/host/generated-file.cjs`,
	`${repoPath('{tools.lib}')}/drivers/driver-tests.cjs`,
	`${repoPath('{tools.lib}')}/paths.cjs`,
	`${repoPath('{tools.lib}')}/product/products.cjs`
];

/** Builds the tree of a fixture, after an optional edit of it. */
function tree(t, edit = () => {}) {
	const f = fixture();
	edit(f);
	const files = { ...STUBS, 'fixture.json': f, [EN]: f.english };
	for (const [rel, content] of Object.entries(f.files)) if (content !== null) files[rel] = content;
	return makeTree(t, COPIES, files);
}

const load = (repo) => require(path.join(repo.root, SCRIPT));

const model = (t, edit) => load(tree(t, edit)).buildModel();

/** Asserts that building the model of an edited fixture stops with a reason. */
const refused = (t, edit, pattern) => assert.throws(() => model(t, edit), pattern);

module.exports = {
	SCRIPT,
	OUTPUT,
	all,
	tree,
	load,
	model,
	refused
};

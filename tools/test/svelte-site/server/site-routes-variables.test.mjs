// tools/test/svelte-site/server/site-routes-variables.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Template Variables
 * DESCRIPTION:
 * The variables page's list, built from a virtual registry and virtual classic
 * scripts of the app's editor, run in a real vm context.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { resolve } from 'node:path';
import { test } from 'node:test';
import { loadSite } from '../support/site-routes-loader.mjs';

const tag = (file) => `<script src="../${file}"></script>`;
const REGISTRY = '_generated/hotstring_template_registry.js';
const SCRIPTS = [
	REGISTRY,
	'_generated/hotstring_template_data.js',
	'hotstring_template.js',
	'hotstring_template_parts.js',
	'hotstring_template_picker.js'
];
const PAGE = [
	tag('other.js'),
	...SCRIPTS.map(tag),
	tag('hotstring_template_later.js'),
	tag('unrelated_hotstring_template.js')
].join('\n');

/** The engine and picker as the app's page loads them: each file leaves something the next uses. */
const SOURCES = {
	[REGISTRY]: 'throw new Error("the registry is read as data");',
	'_generated/hotstring_template_data.js': 'var DATA = "data"; // no newline after this comment',
	'hotstring_template.js':
		'var HOTSTRING_TEMPLATE = { create: (registry) => ({ registry, bytes: new TextDecoder().decode(new TextEncoder().encode(atob(btoa("ok")))) }) };',
	'hotstring_template_parts.js': 'var PARTS = DATA + "+parts";',
	'hotstring_template_picker.js': `var HOTSTRING_TEMPLATE_PICKER = {
		create: (registry, engine) => ({
			previewOf: (example, system) =>
				example.startsWith('!')
					? { ok: false, text: 'refused' }
					: {
							ok: true,
							text: [example, system, engine.bytes, PARTS, engine.registry === registry, registry.english_names.months[0], registry.english_names.weekdays[0]].join('|')
						}
		})
	};`
};

const registry = {
	families: ['dates', 'examples', 'filters'],
	variables: [
		{ id: 'v1', family: 'dates', syntax: '{v1}', example: 'e1', os: { macos: 'no' } },
		{ id: 'skip', family: 'examples', syntax: '{s}', example: 'es' },
		{ id: 'v2', family: 'dates', syntax: '{v2}', example: '!e2' }
	],
	filters: [{ id: 'f1', syntax: '|f1', example: 'e3', os: { windows: 'partial' } }]
};

const words = (language) => ({
	'hotstring_template.family.dates': `${language} Dates`,
	'hotstring_template.family.filters': `${language} Filters`,
	'hotstring_template.var.v1': `${language} one`,
	'hotstring_template.var.v2': `${language} two`,
	'hotstring_template.filter.f1': `${language} filter`,
	'hotstring_template.refusal.open': 'r1',
	'hotstring_template.did_you_mean': 'r2',
	'hotstring_template.did_you_mean_not': 'no',
	'hotstring_template_refusal.x': 'no',
	'hotstring_templateXrefusal.x': 'no',
	'x.hotstring_template.refusal.open': 'no'
});

/** The module over the virtual page; `reads` records each file read. */
async function variables(page = PAGE) {
	const reads = [];
	const files = {
		'/ui/hotstring_editor/index.html': page,
		...Object.fromEntries(Object.entries(SOURCES).map(([name, text]) => [`/ui/${name}`, text]))
	};
	const mod = await loadSite('lib/server/template-variables.server.js', {
		'node:fs': {
			readFileSync: (file, encoding) => {
				reads.push(file);
				assert.equal(encoding, 'utf8');
				assert.ok(Object.hasOwn(files, file), `unexpected read of ${file}`);
				return files[file];
			}
		},
		'./driver-files.server.js': {
			repoPaths: { abs: (key, file) => resolve(key === 'lab.ui' ? '/ui' : `/${key}`, file) },
			readJson: (file) => {
				const shared = 'ergoptia.shared';
				assert.equal(file, `/${shared}/hotstrings/data/template_variables.json`);
				return structuredClone(registry);
			},
			readLocale: words
		}
	});
	return { ...mod, reads };
}

const systems = (windows, macos, linux) => [
	{ id: 'windows', support: windows },
	{ id: 'macos', support: macos },
	{ id: 'linux', support: linux }
];
const result = (example) => `${example}|windows|ok|data+parts|true`;

test('every variable and filter is described, with what the engine makes of its example', async () => {
	const { templateList } = await variables();
	const list = templateList();
	const entry = (syntax, text, example, shown, support) => ({
		syntax,
		text,
		example,
		result: shown,
		systems: support
	});
	assert.equal(list.count, 3);
	assert.deepEqual(list.families, [
		{
			id: 'dates',
			name: 'en Dates',
			entries: [
				entry(
					'{v1}',
					'en one',
					'e1',
					`${result('e1')}|January|Sunday`,
					systems('yes', 'no', 'yes')
				),
				entry('{v2}', 'en two', '!e2', null, systems('yes', 'yes', 'yes'))
			]
		},
		{
			id: 'filters',
			name: 'en Filters',
			entries: [
				entry(
					'|f1',
					'en filter',
					'e3',
					`${result('e3')}|January|Sunday`,
					systems('partial', 'yes', 'yes')
				)
			]
		}
	]);
	assert.deepEqual(list.refusals, {
		'hotstring_template.refusal.open': 'r1',
		'hotstring_template.did_you_mean': 'r2'
	});
	assert.deepEqual(list.scripts, SCRIPTS);
	assert.deepEqual(list.names, {
		months: [
			'January',
			'February',
			'March',
			'April',
			'May',
			'June',
			'July',
			'August',
			'September',
			'October',
			'November',
			'December'
		],
		weekdays: ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday']
	});
});

test('each language is worked out once, with its own words and day names', async () => {
	const { templateList, reads } = await variables();
	const english = templateList('en');
	const count = reads.length;
	assert.equal(templateList(), english);
	assert.equal(reads.length, count);
	const french = templateList('fr');
	assert.notEqual(french, english);
	assert.equal(french.families[0].name, 'fr Dates');
	assert.equal(french.names.months[0], 'janvier');
	assert.equal(french.names.weekdays[6], 'samedi');
	assert.equal(french.families[0].entries[0].result, `${result('e1')}|janvier|dimanche`);
	assert.equal(templateList('fr'), french);
});

test('an editor page that moved the registry or lost the picker stops the build', async () => {
	const message =
		'hotstring_editor/index.html no longer loads the template registry first and its picker';
	for (const files of [
		SCRIPTS.slice(1),
		[SCRIPTS[1], REGISTRY, ...SCRIPTS.slice(2)],
		SCRIPTS.slice(0, -1),
		[]
	]) {
		const { templateList } = await variables(files.map(tag).join('\n'));
		assert.throws(() => templateList(), { message }, files.join());
	}
});

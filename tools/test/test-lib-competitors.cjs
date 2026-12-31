// tools/test/test-lib-competitors.cjs

/**
 * ==============================================================================
 * MODULE: Competitors Registry Rules Test
 * DESCRIPTION:
 * Loads planted repositories and compares planted products: which modules must
 * hold a file, the duplicates and wrong owners each file is refused for, the age
 * of a fact, and what a comparison table states.
 *
 * ROOT CAUSE ENCODED:
 * The registry gate plants the common mistakes only. A duplicated feature, a file
 * in an exempt module or a fact one day too old was never refused in a test.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const childProcess = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const modules = require('../lib/modules/modules.cjs');

// What Git answers when a case plants it; the real Git otherwise.
const { execFileSync } = childProcess;
let gitAnswer = null;
childProcess.execFileSync = (...call) => gitAnswer ?? execFileSync(...call);

// The loader reads this planted repository instead of the real module registry.
let planted = { files: [], registry: [] };
require.cache[require.resolve('../lib/modules/modules.cjs')].exports = {
	...modules,
	repositoryFiles: () => planted.files,
	loadModules: (root, files) => {
		assert.equal(files, planted.files, 'the files are listed once');
		return planted.registry;
	}
};
const competitors = require('../lib/site/competitors/competitors.cjs');
const { isolateProcessGitEnv } = require('./lib/isolated-git-env.cjs');

isolateProcessGitEnv();
const PACKAGES = repoPaths.rel('packages');

const { COMPETITORS_FILE, INTERNAL_MODULES, EXTRA_MODULE_DIRS, SCHEMA_REL } = competitors;
const schemaText = fs.readFileSync(path.join(repoPaths.REPO_ROOT, SCHEMA_REL), 'utf8');
const schema = JSON.parse(schemaText);
const SITE = 'https://planted.example.org/';
const product = {
	name: 'Planted',
	url: SITE,
	version: 'Planted 2.1',
	platforms: ['macos', 'web'],
	price: 'free',
	source: `${SITE}pricing`,
	checked: '2026-06-01'
};
const feature = (key, extra) => ({
	key,
	support: 'yes',
	fact: `Has ${key}.`,
	source: SITE,
	...extra
});
/** Our own side of a feature, whose answer the files may not type. */
const ours = (key, extra) => ({
	key,
	absent: true,
	fact: `Lacks ${key}.`,
	source: SITE,
	...extra
});
const entry = (id, extra) => ({
	id,
	features: [],
	better: [],
	taken: [],
	differences: [],
	...extra
});
const own = (id, extra) => entry(id, { product, ...extra });
const text = (entries, extra) => JSON.stringify({ schema: 1, competitors: entries, ...extra });
const load = (sources) =>
	competitors.validateCompetitors(
		Object.entries(sources).map(([dir, value]) => ({ dir, text: value })),
		{ schema, required: new Set(Object.keys(sources)) }
	);

/** Requires a refusal whose list of problems is exactly the given one. */
function refused(action, title, ...problems) {
	let message;
	try {
		action();
	} catch (error) {
		message = error.message;
	}
	assert.ok(message, `refused: ${problems[0]}`);
	const [first, ...lines] = message.split('\n  ');
	assert.equal(first, title);
	assert.equal(lines.length, problems.length, message);
	problems.forEach((problem, i) =>
		problem instanceof RegExp
			? assert.match(lines[i], problem)
			: assert.ok(lines[i].includes(problem), `${lines[i]} says ${problem}`)
	);
}
const refusedFiles = (sources, ...problems) =>
	refused(() => load(sources), 'invalid competitors files:', ...problems);

// The files come back in the order of their folders, whatever the order read.
assert.deepEqual(
	load({
		[`${PACKAGES}/c`]: text([own('c')]),
		[`${PACKAGES}/a`]: text([own('a')]),
		[`${PACKAGES}/d`]: text([own('d')]),
		[`${PACKAGES}/b`]: text([own('b')])
	}).map(({ dir, module }) => [dir, module]),
	['a', 'b', 'c', 'd'].map((name) => [`${PACKAGES}/${name}`, name])
);

// Every shape a file can have is refused with a place, never with a crash.
const at = `${PACKAGES}/a/${COMPETITORS_FILE}: `;
refusedFiles({ [`${PACKAGES}/a`]: 'null' }, at);
refusedFiles({ [`${PACKAGES}/a`]: '{"schema":1,"competitors":{"x":1}}' }, `${at}/competitors`);
refusedFiles({ [`${PACKAGES}/a`]: '{"schema":1,"competitors":[]}' }, `${at}/competitors`);
refusedFiles({ [`${PACKAGES}/a`]: text([null]) }, `${at}/competitors/0`);
refusedFiles({ [`${PACKAGES}/a`]: text(['id']) }, `${at}/competitors/0`);
refusedFiles(
	{ [`${PACKAGES}/a`]: text([own('a'), entry('b')]) },
	/\/competitors\/1: missing « product »/
);
refusedFiles(
	{ [`${PACKAGES}/a`]: text([own('a', { features: [feature('x', { support: 'maybe' })] })]) },
	/\/competitors\/0\/features\/0\/support: /
);
assert.ok(
	competitors
		.validateFile(
			{ schema: 1, competitors: [own('a', { features: [feature('x', { '(root)': 1 })] })] },
			schema
		)
		.every((error) => error.startsWith('/competitors/0') && error.includes('(root)')),
	'only the place at the start of a problem is rewritten'
);

refusedFiles(
	{ [`${PACKAGES}/a`]: text([own('one'), own('two'), own('one'), own('two'), own('one')]) },
	`${at}competitor « one » is listed twice`,
	`${at}competitor « two » is listed twice`,
	/one product facts are also held by packages\/a; .*product_ref: "packages\/a"/,
	/two product facts are also held by packages\/a/,
	/one product facts are also held by packages\/a/
);
refusedFiles(
	{
		[`${PACKAGES}/a`]: text(
			[own('one', { features: [feature('x'), feature('y'), feature('x')] })],
			{
				ergopti: [ours('z'), ours('z')]
			}
		)
	},
	`${at}ergopti feature « z » is listed twice`,
	`${at}one feature « x » is listed twice`
);
refusedFiles(
	{ [`${PACKAGES}/a`]: text([own('one')], { ergopti: [ours('z', { support: 'yes' })] }) },
	/\/ergopti\/0: unknown key « support »/
);
const references = ['b', 'a', 'b'].map((page) => ({ label: 'Page', url: `${SITE}${page}` }));
refusedFiles(
	{ [`${PACKAGES}/a`]: text([own('one', { product: { ...product, references } })]) },
	`${at}one reference ${SITE}b is listed twice`
);
refusedFiles(
	{ [`${PACKAGES}/a`]: text([entry('one', { product_ref: '{packages}/a' })]) },
	`${at}one references its own file`,
	`${at}one product_ref « ${PACKAGES}/a » names no file`
);
refusedFiles(
	{
		[`${PACKAGES}/a`]: text([own('one')]),
		[`${PACKAGES}/b`]: text([entry('one', { product_ref: '{packages}/c' })])
	},
	`${PACKAGES}/b/${COMPETITORS_FILE}: one product_ref « ${PACKAGES}/c » is wrong; ${PACKAGES}/a owns it`
);

// Two modules state one fact the same way: each part of it counts.
for (const change of [
	{ support: 'no' },
	{ fact: 'Has another x.' },
	{ source: `${SITE}other` },
	{ version: 'Planted 1.0' },
	{ checked: '2026-01-01' }
])
	refusedFiles(
		{
			[`${PACKAGES}/a`]: text([own('one', { features: [feature('x')] })]),
			[`${PACKAGES}/b`]: text([
				entry('one', { product_ref: '{packages}/a', features: [feature('x', change)] })
			])
		},
		`${PACKAGES}/b/${COMPETITORS_FILE}: one feature x diverges from ${PACKAGES}/a`
	);
assert.equal(
	load({
		[`${PACKAGES}/a`]: text([
			own('one', { features: [feature('x')] }),
			own('two', { features: [feature('x', { support: 'no' })] })
		]),
		[`${PACKAGES}/b`]: text([
			entry('one', { product_ref: '{packages}/a', features: [feature('x')] })
		])
	}).length,
	2,
	'the same fact twice, or one feature of two products, is no divergence'
);

// A path id stands before a slash or alone; anywhere else braces are text.
assert.deepEqual(
	competitors.resolveText({
		a: '{packages}/x',
		b: ['{packages}', 'type {packages}', '{packages} types'],
		c: null,
		d: 4,
		e: true
	}),
	{
		a: `${repoPaths.rel('packages')}/x`,
		b: [repoPaths.rel('packages'), 'type {packages}', '{packages} types'],
		c: null,
		d: 4,
		e: true
	}
);

// A fact is stale from the day after the bound.
const [aged] = load({
	[`${PACKAGES}/a`]: text([
		own('one', { features: [feature('x', { checked: '2026-05-31' }), feature('y')] })
	]),
	[`${PACKAGES}/b`]: text([entry('one', { product_ref: '{packages}/a' })])
});
const where = `${PACKAGES}/a/${COMPETITORS_FILE}`;
const stale = (day, days) => competitors.staleFacts([aged], day, days);
assert.deepEqual(stale('2026-06-02', 2), []);
assert.deepEqual(stale('2026-06-03', 2), [
	{ where, what: 'one feature x', checked: '2026-05-31', age: 3 }
]);
assert.deepEqual(
	stale('2026-06-04', 2).map(({ what, age }) => [what, age]),
	[
		['one product', 3],
		['one feature x', 4]
	],
	'a feature without a day of its own is as old as its product'
);
assert.deepEqual(
	competitors.staleFacts(
		load({
			[`${PACKAGES}/a`]: text([own('one')]),
			[`${PACKAGES}/b`]: text([entry('one', { product_ref: '{packages}/a' })])
		}),
		'2027-06-01'
	).length,
	1,
	'the product is counted at its owner only'
);
assert.equal(stale('2026-11-27').length, 0, 'half a year is the default bound');
assert.equal(stale('2026-11-28').length, 1);

// A comparison table: our side, each product's, and nothing for what is not stated.
const files = load({
	[`${PACKAGES}/a`]: text(
		[
			own('one', { features: [feature('x'), feature('z')] }),
			own('two', {
				features: [feature('x', { support: 'no', version: 'Two 9', checked: '2026-01-01' })]
			})
		],
		{ ergopti: [ours('y'), ours('x', { fact: 'We have x.' })] }
	),
	[`${PACKAGES}/b`]: text([own('three', { features: [feature('b')] })])
});
const revision = { commit: 'a'.repeat(40), date: '2026-12-24' };
const request = {
	modules: ['b', 'a'],
	competitors: ['two', 'one'],
	features: ['x', 'z', 'y'],
	revision
};
const table = competitors.comparisonTable(files, request);
assert.equal(table.ergopti, revision);
assert.deepEqual(table.columns[1], {
	id: 'one',
	name: 'Planted',
	url: SITE,
	version: 'Planted 2.1',
	checked: '2026-06-01',
	platforms: ['macos', 'web'],
	price: 'free'
});
const context = { version: 'Planted 2.1', checked: '2026-06-01' };
assert.deepEqual(table.rows, [
	{
		key: 'x',
		ergopti: ours('x', { fact: 'We have x.' }),
		cells: [
			feature('x', { support: 'no', version: 'Two 9', checked: '2026-01-01' }),
			feature('x', context)
		]
	},
	{ key: 'z', ergopti: null, cells: [null, feature('z', context)] },
	{ key: 'y', ergopti: ours('y'), cells: [null, null] }
]);
for (const [change, said] of [
	[{ modules: ['c'] }, /no competitors\.json for module « c »/],
	[{ competitors: ['four'] }, /no product « four »/],
	[{ modules: ['b'], features: ['x'] }, /« x » is stated by no chosen module/],
	[{ revision: { commit: `${'a'.repeat(40)}b` } }, /revision/],
	[{ revision: { commit: `x${'a'.repeat(40)}` } }, /revision/],
	[{ revision: undefined }, /revision/]
])
	assert.throws(() => competitors.comparisonTable(files, { ...request, ...change }), said);

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-competitors-'));
try {
	/** Plants the registry and the competitors files, then loads them. */
	const loadRoot = (sources, change = (registry) => registry) => {
		const internal = Object.keys(INTERNAL_MODULES).map((name) => ({
			name,
			kind: 'package',
			dir: `${PACKAGES}/${name}`
		}));
		planted = {
			registry: change([
				{ name: 'studio', kind: 'app', dir: 'apps/studio' },
				...internal,
				{ name: 'list', kind: 'catalog', dir: `${PACKAGES}/list` }
			]),
			files: Object.keys(sources).map((dir) => `${dir}/${COMPETITORS_FILE}`)
		};
		for (const [dir, value] of Object.entries({ [path.dirname(SCHEMA_REL)]: '', ...sources })) {
			fs.mkdirSync(path.join(root, dir), { recursive: true });
			fs.writeFileSync(path.join(root, dir, COMPETITORS_FILE), value);
		}
		fs.writeFileSync(path.join(root, SCHEMA_REL), schemaText);
		return competitors.loadCompetitors(root);
	};
	const [extra] = EXTRA_MODULE_DIRS;
	assert.equal(extra, repoPaths.expand('{ergoptia}'), 'the application is compared too');
	const valid = { 'apps/studio': text([own('one')]), [extra]: text([own('two')]) };
	assert.deepEqual(
		loadRoot(valid).map(({ dir }) => dir),
		[extra, 'apps/studio'].sort()
	);
	// A folder beside them on disk that Git does not list is not read.
	refused(
		() => loadRoot({ [extra]: valid[extra] }),
		'invalid competitors files:',
		`apps/studio/${COMPETITORS_FILE}: missing`
	);
	refused(
		() => loadRoot({ 'apps/studio': valid['apps/studio'] }),
		'invalid competitors files:',
		`${extra}/${COMPETITORS_FILE}: missing`
	);
	const [first, second] = Object.keys(INTERNAL_MODULES);
	refused(
		() =>
			loadRoot({ ...valid, [`${PACKAGES}/${second}`]: text([own('three')]) }, (registry) =>
				registry.filter(({ name }) => name !== first)
			),
		'invalid competitors scope:',
		`« ${first} »`,
		`${PACKAGES}/${second}/${COMPETITORS_FILE}: the module is exempt`
	);
	for (const [name, why] of Object.entries(INTERNAL_MODULES))
		assert.ok(why.trim().length > 0, `${name} says why it is not compared`);

	// Our own revision is the commit and its day.
	const git = (...args) =>
		execFileSync('git', ['-C', root, '-c', 'user.name=t', '-c', 'user.email=t@t', ...args], {
			encoding: 'utf8',
			env: { ...process.env, GIT_COMMITTER_DATE: '2026-03-04T05:06:07+00:00' }
		}).trim();
	git('init', '-q');
	git('commit', '-q', '--allow-empty', '--no-verify', '-m', 'one');
	assert.deepEqual(competitors.ownRevision(root), {
		commit: git('rev-parse', 'HEAD'),
		date: '2026-03-04'
	});
	const sha = 'a'.repeat(40);
	for (const answer of [
		'',
		sha,
		`${sha}b 2026-03-04T00`,
		`b${sha} 2026-03-04T00`,
		'HEAD 2026-03-04T00'
	]) {
		gitAnswer = answer;
		assert.throws(
			() => competitors.ownRevision(root),
			(error) => error.message.includes(`« ${answer} »`),
			answer
		);
	}
} finally {
	fs.rmSync(root, { recursive: true, force: true });
}
// What a product does not answer stays in a list, never a no.
{
	const entry = (id, ...keys) => ({ id, features: keys.map((key) => ({ key })) });
	const file = {
		ergopti: [{ key: 'a' }, { key: 'b' }],
		competitors: [entry('x', 'a'), entry('y')]
	};
	assert.deepEqual(competitors.toLookUp([{ dir: 'mod', file }]), [
		{ where: 'mod', key: 'a', products: ['y'] },
		{ where: 'mod', key: 'b', products: ['x', 'y'] }
	]);
	assert.deepEqual(competitors.toLookUp([{ dir: 'mod', file: { competitors: [] } }]), []);
}

console.log('[OK] competitors registry: every planted mistake is refused, every fact is placed.');

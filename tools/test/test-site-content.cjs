// tools/test/test-site-content.cjs

/**
 * ==============================================================================
 * MODULE: Site Content Generators Gate
 * DESCRIPTION:
 * Holds the website's generated content ({site}/content/data/_generated/) to
 * the repository: the extractors of site-content.cjs and site-js-api.cjs
 * ({tools.lib}) on planted sources, both committed files against a fresh run,
 * the model's own invariants, and the history generator on a scratch Git
 * repository.
 *
 * WHAT IS CHECKED:
 * 1. Extractors: a README cut into title, summary, sections and examples; an
 *    unterminated fence refused; a changelog cut into releases; JSDoc read
 *    with optional params and an unknown tag refused; CommonJS, ES module
 *    re-exports and a classic script's returned object read as the API,
 *    undocumented helpers kept out; Lua functions with their LuaDoc.
 * 2. Drift: site_content.json, layout_metrics.json and data_keys.json equal
 *    their generators' output.
 * 3. Model: counts agree with the parts they count, every restricted
 *    action has its reason, every package has its API style, QWERTY's
 *    mark is 100 on every measured corpus, and each data key holds the value
 *    of the file it names, character shares summing to 100 %.
 * 4. History: stable tags newest first with their prereleases counted, a
 *    complete record on a full clone, a refusal on a shallow one unless
 *    --allow-incomplete; a Learn post dated by the first commit of its
 *    phrase or an earlier release of its changelog, a phrase no commit
 *    added refused, and unreadable front matter refused.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { execFileSync } = require('node:child_process');
const extract = require('../lib/site/site-content.cjs');
const jsApiReader = require('../lib/site/site-js-api.cjs');
const siteContent = require('../codegen/site/codegen-site-content.cjs');
const layoutMetrics = require('../codegen/site/codegen-site-layout-metrics.cjs');
const siteHistory = require('../codegen/site/codegen-site-history.cjs');
const dataKeys = require('../codegen/site/codegen-site-data-keys.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { isolatedGitEnv } = require('./lib/isolated-git-env.cjs');

const ROOT = repoPaths.REPO_ROOT;

// ==============================
// ======= 1/ Extractors =======
// ==============================

{
	const parts = extract.readmeParts(
		[
			'<!-- x/README.md -->',
			'',
			'# @scope/x',
			'',
			'Does x.',
			'',
			'## Purpose',
			'',
			'For y.',
			'',
			'## Tests',
			'',
			'```sh',
			'npm test',
			'## not a heading',
			'```'
		].join('\n'),
		'x/README.md'
	);
	assert.equal(parts.title, '@scope/x');
	assert.equal(parts.summary, 'Does x.');
	assert.deepEqual(
		parts.sections.map((section) => section.heading),
		['Purpose', 'Tests'],
		'a heading inside a fence is code, not a section'
	);
	assert.deepEqual(parts.examples, [
		{ section: 'Tests', language: 'sh', code: 'npm test\n## not a heading' }
	]);
	assert.throws(() => extract.readmeParts('# t\n```js\nx', 'r'), /unterminated code fence/);
	assert.throws(() => extract.readmeParts('no title', 'r'), /no « # » title/);
}

{
	const releases = extract.changelogReleases(
		'# x\n\n## Unreleased\n\n- One\n  continued.\n- Two\n\n## 1.2.0 (2026-12-01)\n\n- Old\n',
		'CHANGELOG.md'
	);
	assert.deepEqual(releases, [
		{ version: 'Unreleased', date: null, entries: ['One continued.', 'Two'] },
		{ version: '1.2.0', date: '2026-12-01', entries: ['Old'] }
	]);
	assert.throws(() => extract.changelogReleases('## Notes\n', 'CHANGELOG.md'), /names no release/);
}

{
	const doc = jsApiReader.parseJsDoc(
		'*\n * Adds.\n * @param {number} a - First.\n * @param {{b: number}} [opts] Options.\n * @returns {number} The sum.\n * @throws {Error} On NaN.\n ',
		'f'
	);
	assert.equal(doc.description, 'Adds.');
	assert.deepEqual(doc.params, [
		{ name: 'a', type: 'number', optional: false, description: 'First.' },
		{ name: 'opts', type: '{b: number}', optional: true, description: 'Options.' }
	]);
	assert.deepEqual(doc.returns, { type: 'number', description: 'The sum.' });
	assert.deepEqual(doc.throws, ['On NaN.']);
	assert.throws(() => jsApiReader.parseJsDoc('* @madeup x', 'f'), /unknown JSDoc tag @madeup/);
}

{
	const files = {
		'p/index.js': [
			"export * from './common.js';",
			"export { b as renamed } from './other.js';",
			'/** Local. */',
			'export function local(x) {}'
		].join('\n'),
		'p/common.js':
			'/** Common. @returns {string} S. */\nexport function common() {}\nfunction hidden() {}',
		'p/other.js':
			'/**\n * B does b.\n * @param {number} n The n.\n */\nfunction b(n) {}\nexport { b };\n/** Not exported. */\nfunction c() {}'
	};
	const api = jsApiReader.jsApi('p/index.js', (rel) => files[rel] ?? null);
	assert.equal(api.style, 'esm');
	assert.deepEqual(api.items.map((item) => item.name).sort(), ['common', 'local', 'renamed']);
	const renamed = api.items.find((item) => item.name === 'renamed');
	assert.equal(renamed.signature, 'renamed(n)');
	assert.equal(renamed.description, 'B does b.');
	assert.equal(renamed.source, 'p/other.js');
	assert.throws(
		() =>
			jsApiReader.jsApi('q.js', (rel) => (rel === 'q.js' ? "export * from './gone.js';" : null)),
		/cannot read the re-exported/
	);
}

{
	const cjs = jsApiReader.exportsOf(
		'/** A. */\nfunction a() {}\nmodule.exports = Object.freeze({ a, b: helper, c() {} });',
		'c.cjs'
	);
	assert.equal(cjs.style, 'commonjs');
	assert.deepEqual(
		cjs.names.map((entry) => [entry.name, entry.local]),
		[
			['a', 'a'],
			['b', 'helper'],
			['c', 'c']
		]
	);
	const global = jsApiReader.exportsOf(
		"var LIB = (function () {\n\t'use strict';\n\tfunction inner() { return { no: 1 }; }\n\treturn { one, two };\n})();",
		'g.js'
	);
	assert.equal(global.style, 'global LIB');
	assert.deepEqual(
		global.names.map((entry) => entry.name),
		['one', 'two'],
		'only the object the wrapper returns last is public'
	);
	assert.throws(() => jsApiReader.exportsOf('const x = 1;', 'n.js'), /no export the reader knows/);
}

{
	const lua = extract.luaApi(
		'--- Says hi.\n--- @param name string The name.\n--- @return string The greeting.\nfunction M.hello(name)\nend\nlocal function hidden() end\n',
		'm.lua'
	);
	assert.deepEqual(lua.items, [
		{
			name: 'hello',
			kind: 'function',
			signature: 'hello(name)',
			description: 'Says hi.',
			params: [{ name: 'name', type: 'string', optional: false, description: 'The name.' }],
			returns: { type: 'string', description: 'The greeting.' },
			throws: [],
			deprecated: false,
			source: 'm.lua'
		}
	]);
}

// =========================
// ======= 2/ Drift =======
// =========================

const contentText = siteContent.render();
const metricsText = layoutMetrics.render();
const keysText = dataKeys.render();
for (const [rel, text, generator] of [
	[siteContent.OUTPUT, contentText, 'codegen-site-content.cjs'],
	[layoutMetrics.OUTPUT, metricsText, 'codegen-site-layout-metrics.cjs'],
	[dataKeys.OUTPUT, keysText, 'codegen-site-data-keys.cjs']
]) {
	const file = path.join(ROOT, rel);
	assert.ok(
		fs.existsSync(file),
		`${rel} is missing; run node ${repoPaths.rel('tools.codegen', 'site', generator)}`
	);
	assert.equal(
		fs.readFileSync(file, 'utf8'),
		text,
		`${rel} is stale; run node ${repoPaths.rel('tools.codegen', 'site', generator)}`
	);
}

// =========================
// ======= 3/ Model =======
// =========================

const model = JSON.parse(contentText);
assert.equal(model.schema_version, siteContent.SCHEMA_VERSION);
assert.equal(
	model.counts.hotstrings,
	model.hotstrings.families.reduce(
		(sum, family) => sum + family.sections.reduce((s, section) => s + section.count, 0),
		0
	)
);
assert.equal(model.counts.actions, model.actions.length);
assert.equal(
	model.counts.settings,
	model.modules.reduce((sum, module) => sum + module.settings.length, 0)
);
assert.ok(model.counts.ui_languages.includes('en') && model.counts.ui_languages.includes('fr'));
assert.ok(model.counts.tests.js_checks > 0 && model.counts.tests.windows_ahk_files > 0);
for (const action of model.actions)
	for (const [osName, state] of Object.entries(action.platforms))
		assert.ok(
			state.available || (typeof state.reason === 'string' && state.reason.length > 0),
			`${action.path}: unavailable on ${osName} without a reason`
		);
for (const entry of [...model.packages, ...model.apps]) {
	assert.ok(entry.api && typeof entry.api.style === 'string', `${entry.name}: no API style`);
	assert.ok(entry.readme.title, `${entry.name}: README without a title`);
	assert.equal(entry.install.npm === null, !entry.published, `${entry.name}: install command`);
}
assert.ok(model.packages.length > 0 && model.apps.length > 0);
{
	// The badge is the status platform_parity.toml declares, never typed elsewhere.
	const parity = require('smol-toml').parse(
		fs.readFileSync(
			repoPaths.abs('ergoptia.shared', 'settings/data/features/platform_parity.toml'),
			'utf8'
		)
	);
	for (const os of ['windows', 'macos', 'linux']) {
		const platform = model.platforms[os];
		assert.equal(platform.status, parity.platform_status?.[os]?.status ?? null, `${os}: status`);
		for (const gap of platform.gaps)
			assert.ok(
				gap.reason || gap.finding,
				`${os} gap ${gap.path}: neither a reason nor a ledger finding`
			);
	}
}
assert.ok(model.layouts.some((layout) => layout.variants.length > 0));

const metrics = JSON.parse(metricsText);
const selection = JSON.parse(fs.readFileSync(path.join(ROOT, layoutMetrics.SELECTION), 'utf8'));
assert.deepEqual(
	metrics.corpora.map((corpus) => corpus.id),
	selection.corpora
);
assert.ok(
	['en', 'fr'].every((language) => metrics.corpora.some((corpus) => corpus.language === language)),
	'the metrics cover English and French corpora'
);
for (const corpus of metrics.corpora) {
	assert.deepEqual(
		corpus.results.map((result) => result.layout),
		layoutMetrics.measuredLayouts(selection)
	);
	const qwerty = corpus.results.find((result) => result.layout === 'qwerty');
	if (qwerty) assert.equal(qwerty.mark, 100, `${corpus.id}: QWERTY is the mark's reference`);
	for (const result of corpus.results)
		assert.deepEqual(
			Object.keys(result.metrics),
			metrics.metrics.map((metric) => metric.id)
		);
}

// The {{data:<key>}} table: the names agreed with the Learn content, each value the
// one the metrics file holds, and every key read from a declared source.
{
	const table = JSON.parse(keysText);
	const corpus = metrics.corpora[0];
	const result = corpus.results[0];
	const metric = metrics.metrics.find((entry) => typeof result.metrics[entry.id] === 'number');
	assert.deepEqual(table.keys[`analysis.${result.layout}.${metric.id}.${corpus.id}`], {
		value: result.metrics[metric.id],
		unit: metric.unit
	});
	assert.equal(table.keys[`analysis.${result.layout}.mark.${corpus.id}`].value, result.mark);
	assert.equal(table.keys['counts.hotstrings'].value, model.counts.hotstrings);
	for (const [os, platform] of Object.entries(model.platforms)) {
		const badge = Object.entries(table.keys).find(([key]) => key.endsWith(`.${os}.badge`));
		assert.equal(badge ? badge[1].value : null, platform.status, `${os}: badge key`);
	}
	assert.deepEqual(
		table.keys[`analysis.${result.layout}.finger_load_li.${corpus.id}`].value,
		result.finger_shares.li
	);
	// What the note under the finger loads says of the two layouts (layout.load.note).
	const load = (id) => corpus.results.find(({ layout }) => layout === id).finger_shares;
	assert.ok(
		load('ergopti').li < load('azerty').li,
		'The left index finger types less than on AZERTY'
	);
	assert.ok(load('ergopti').rm > load('azerty').rm, 'The right middle finger types more');
	const top = table.keys[`examples.top_letters.${corpus.id}`].value.toLowerCase().split(', ');
	const letterShare = (letter) =>
		Object.entries(table.keys)
			.filter(([key]) => key.startsWith(`corpus.${corpus.id}.char_share.`))
			.filter(([key]) => key.split('.').pop().toLowerCase() === letter)
			.reduce((sum, [, entry]) => sum + entry.value, 0);
	assert.ok(
		top.every((letter, i) => i === 0 || letterShare(top[i - 1]) >= letterShare(letter)),
		`${corpus.id}: top letters in order of frequency`
	);
	assert.ok(
		table.keys[`corpus.${corpus.id}.bigram_share_with.${top[0]}`].value > letterShare(top[0]),
		`${corpus.id}: a letter is in more bigrams than its share of characters`
	);
	const shares = Object.entries(table.keys).filter(([key]) =>
		key.startsWith(`corpus.${corpus.id}.char_share.`)
	);
	const total = shares.reduce((sum, [, entry]) => sum + entry.value, 0);
	assert.ok(Math.abs(total - 100) < 0.5, `${corpus.id}: character shares sum to ${total} %`);
	for (const key of Object.keys(table.keys))
		assert.ok(
			Object.keys(table.sources).some((family) =>
				family.includes('<')
					? key.startsWith(family.split('<')[0])
					: key === family || key.startsWith(`${family}.`)
			),
			`${key}: no declared source`
		);
}

// ===========================
// ======= 4/ History =======
// ===========================

{
	const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'site-history-'));
	try {
		const git = (date, ...args) =>
			execFileSync('git', args, {
				cwd: scratch,
				encoding: 'utf8',
				env: {
					...isolatedGitEnv(process.env),
					GIT_AUTHOR_NAME: 'Test',
					GIT_AUTHOR_EMAIL: 'test@example.invalid',
					GIT_COMMITTER_NAME: 'Test',
					GIT_COMMITTER_EMAIL: 'test@example.invalid',
					GIT_AUTHOR_DATE: date,
					GIT_COMMITTER_DATE: date,
					GIT_CONFIG_NOSYSTEM: '1'
				}
			});
		const FIRST = '2026-01-10T12:00:00+01:00';
		const SECOND = '2026-03-20T12:00:00+01:00';
		git(FIRST, 'init', '-q');
		git(FIRST, 'config', 'commit.gpgsign', 'false');
		git(FIRST, 'config', 'tag.gpgsign', 'false');
		fs.writeFileSync(path.join(scratch, 'a.txt'), 'old phrase\n');
		git(FIRST, 'add', 'a.txt');
		git(FIRST, 'commit', '-q', '-m', 'one');
		git(FIRST, 'tag', 'v1.9.0');
		const posts = path.join(scratch, siteHistory.LEARN, 'en', 'posts');
		fs.mkdirSync(posts, { recursive: true });
		fs.writeFileSync(path.join(scratch, 'a.txt'), 'old phrase\nnew phrase\n');
		const post = (history, changelog) =>
			`---\ntype: post\nhistory:\n${history}\n${changelog}---\n\nBody.\n`;
		fs.writeFileSync(
			path.join(posts, 'phrase-only.md'),
			post("  - path: a.txt\n    text: 'new phrase'", '')
		);
		fs.writeFileSync(
			path.join(posts, 'with-release.md'),
			post('  - path: a.txt\n    text: "new phrase"', 'changelog:\n  - "1.9"\n')
		);
		git(SECOND, 'add', '.');
		git(SECOND, 'commit', '-q', '-m', 'two');
		for (const tag of ['v1.10.0-dev.1', 'v1.10.0-dev.2', 'v1.10.0', 'v2.0.0-dev.1'])
			git(SECOND, 'tag', tag);
		const history = siteHistory.buildHistory({ root: scratch, paths: ['a.txt'] });
		assert.equal(history.complete, true);
		assert.deepEqual(
			history.releases.map((release) => [release.version, release.prereleases]),
			[
				['1.10.0', 2],
				['1.9.0', 0]
			],
			'stable tags ordered by version, not by name'
		);
		assert.equal(history.last_updated['a.txt'], SECOND);
		assert.equal(
			history.posts['en/phrase-only'].published,
			SECOND,
			'a post is published when its phrase was first committed, in Paris time'
		);
		assert.equal(
			history.posts['en/with-release'].published,
			FIRST,
			'an earlier release of its changelog dates it'
		);
		// A file moved since: its phrase keeps the date it was written, not the move's.
		const THIRD = '2026-05-05T12:00:00+02:00';
		fs.writeFileSync(path.join(scratch, 'before.txt'), 'moved phrase\n');
		git(SECOND, 'add', 'before.txt');
		git(SECOND, 'commit', '-q', '-m', 'three');
		git(THIRD, 'mv', 'before.txt', 'after.txt');
		git(THIRD, 'commit', '-q', '-m', 'four');
		fs.writeFileSync(
			path.join(posts, 'moved.md'),
			post("  - path: after.txt\n    text: 'moved phrase'", '')
		);
		assert.equal(
			siteHistory.buildHistory({ root: scratch, paths: ['a.txt'] }).posts['en/moved'].published,
			SECOND,
			'a phrase is dated through the renames of its file'
		);
		// A file removed since: Git still says when its phrase was written.
		git(THIRD, 'rm', '-q', 'after.txt');
		git(THIRD, 'commit', '-q', '-m', 'five');
		fs.writeFileSync(
			path.join(posts, 'moved.md'),
			post("  - path: after.txt\n    text: 'moved phrase'\n    removed: true", '')
		);
		assert.equal(
			siteHistory.buildHistory({ root: scratch, paths: ['a.txt'] }).posts['en/moved'].published,
			SECOND,
			'a phrase keeps its date once its file is removed'
		);
		fs.writeFileSync(
			path.join(posts, 'phrase-only.md'),
			post("  - path: a.txt\n    text: 'never written'", '')
		);
		assert.throws(
			() => siteHistory.buildHistory({ root: scratch, paths: ['a.txt'] }),
			/no commit added « never written »/
		);
		fs.rmSync(path.join(posts, 'phrase-only.md'));
		assert.throws(
			() => siteHistory.frontMatterHistory('---\nchangelog:\n  - two\n---\n', 'p.md'),
			/is not a version/
		);
		assert.throws(
			() => siteHistory.frontMatterHistory('---\nhistory:\n  - path: a.txt\n---\n', 'p.md'),
			/needs both path and text/
		);
		const shallow = `${scratch}-shallow`;
		execFileSync('git', ['clone', '-q', '--depth=1', `file://${scratch}`, shallow], {
			env: isolatedGitEnv(process.env)
		});
		try {
			assert.throws(
				() => siteHistory.buildHistory({ root: shallow, paths: ['a.txt'] }),
				/shallow clone/
			);
			const incomplete = siteHistory.buildHistory({
				allowIncomplete: true,
				root: shallow,
				paths: ['a.txt']
			});
			assert.equal(incomplete.complete, false);
			assert.deepEqual(incomplete.last_updated, {});
			assert.deepEqual(incomplete.posts, {}, 'no post date from a shallow clone');
		} finally {
			fs.rmSync(shallow, { recursive: true, force: true });
		}
	} finally {
		fs.rmSync(scratch, { recursive: true, force: true });
	}
}

console.log('site content: extractors, drift, model and history hold');

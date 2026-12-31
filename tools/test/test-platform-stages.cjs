// tools/test/test-platform-stages.cjs

/**
 * Holds the release stage of the app on each system to its one declaration, the
 * platforms manifest. The README files said Linux was an alpha while the site
 * said beta.
 *
 * 1. Changing the one value changes every surface: the README files, the data
 *    keys of the site, the package descriptions and the release notes are
 *    rendered again with each stage in place of the committed one.
 * 2. No tracked text types a stage beside the name of a system.
 */

'use strict';

const assert = require('node:assert/strict');
const { execFileSync, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const { SOURCE_REL, manifest, stageOf, validate } = require('../lib/platform-stages.cjs');
const { FILES, MARK, expected, fill } = require('../codegen/codegen-platform-stages.cjs');
const products = require('../lib/product/products.cjs');
const { readSpelled } = require('./lib/spelled-paths.cjs');

const ROOT = repoPaths.REPO_ROOT;
const read = (rel) => readSpelled(path.join(ROOT, rel));

/** The committed manifest with another stage for Linux. */
const withLinux = (stage) => ({
	...manifest,
	systems: { ...manifest.systems, linux: { ...manifest.systems.linux, stage } }
});

// ================================
// ======= 1/ The stages =======
// ================================

assert.deepEqual(Object.keys(manifest.systems).sort(), ['android', 'linux', 'macos', 'windows']);
assert.deepEqual(stageOf('linux', withLinux('stable')), { shown: null, notice: '' });
assert.equal(stageOf('linux', withLinux('alpha')).shown, 'alpha');
assert.match(stageOf('linux', withLinux('alpha')).notice, /^The Linux version is an alpha/);
assert.throws(() => validate(withLinux('gamma')), /linux is « gamma », not one of/);
assert.throws(() => stageOf('beos'), /no system « beos »/);
const [stage] = Object.keys(manifest.stages).filter((id) => manifest.stages[id].notice);
const withStage = (changes) => ({
	...manifest,
	stages: { ...manifest.stages, [stage]: { ...manifest.stages[stage], ...changes } }
});
for (const [changed, refused] of [
	[{ ...manifest, schema: 2 }, 'unsupported schema 2'],
	[withStage({ meaning: ' ' }), `stage ${stage} says nothing of what it means`],
	[withStage({ notice: '' }), `the notice of ${stage} does not name the {system}`],
	[withStage({ notice: 'No name.' }), `the notice of ${stage} does not name the {system}`],
	[{ ...manifest, systems: { linux: { name: '', stage } } }, 'system linux has no name']
])
	assert.throws(() => validate(changed), { message: `${SOURCE_REL}: ${refused}` });

// The release workflow reads the sentence from the command line.
const command = (...args) =>
	spawnSync(process.execPath, [repoPaths.abs('tools.lib', 'platform-stages.cjs'), ...args], {
		encoding: 'utf8'
	});
assert.equal(command('notice', 'linux').stdout, `${stageOf('linux').notice}\n`);
for (const args of [[], ['notice'], ['stage', 'linux'], ['notice', 'linux', 'more']]) {
	const { status, stdout, stderr } = command(...args);
	assert.deepEqual([status, stdout], [2, '']);
	assert.equal(stderr, 'usage: platform-stages.cjs notice <system>\n');
}

// Every language of the site has a word for each stage that shows.
const { $comment: _, ...words } = JSON.parse(read(repoPaths.rel('site.learn', 'statuses.json')));
const shown = Object.keys(manifest.stages).filter((id) => manifest.stages[id].notice);
for (const [language, stages] of Object.entries(words))
	assert.deepEqual(Object.keys(stages).sort(), shown.sort(), `statuses.json: ${language}`);
assert.deepEqual(Object.keys(words).sort(), ['en', 'fr']);

// ==============================================
// ======= 2/ One value, every surface =======
// ==============================================

/** Renders the surfaces built from the committed manifest, with another one in its place. */
const RENDER = `
	const fs = require('node:fs');
	const readFile = fs.readFileSync;
	fs.readFileSync = (file, ...rest) =>
		String(file).replaceAll('\\\\', '/').endsWith(process.env.STAGE_SOURCE)
			? process.env.STAGE_MANIFEST
			: readFile(file, ...rest);
	const [metadata, siteContent] = process.argv.slice(1);
	const app = require(metadata);
	console.log(JSON.stringify({
		site: require(siteContent).buildModel().platforms.linux.status,
		packages: app.field('debian-description'),
		rpm: app.field('linux-stage')
	}));
`;

function surfaces(stage) {
	const output = execFileSync(
		process.execPath,
		[
			'-e',
			RENDER,
			repoPaths.abs('tools.lib', 'product/app-metadata.cjs'),
			repoPaths.abs('tools.codegen', 'site/codegen-site-content.cjs')
		],
		{
			cwd: ROOT,
			encoding: 'utf8',
			env: {
				...process.env,
				STAGE_SOURCE: SOURCE_REL,
				STAGE_MANIFEST: JSON.stringify(withLinux(stage))
			}
		}
	);
	return JSON.parse(output);
}

for (const stage of Object.keys(manifest.stages)) {
	const { shown, notice } = stageOf('linux', withLinux(stage));
	const { site, packages, rpm } = surfaces(stage);
	assert.equal(site, shown, `${stage}: the site`);
	assert.equal(rpm, notice, `${stage}: the RPM description`);
	assert.equal(packages.includes('The Linux version'), notice !== '', `${stage}: the packages`);
	assert.ok(packages.includes(notice), `${stage}: the packages say the notice`);
	for (const file of FILES) {
		const text = fill(read(file), withLinux(stage));
		const mark = `<!-- stage:linux -->${shown ? ` (${shown})` : ''}<!-- /stage -->`;
		assert.ok(text.includes(mark), `${stage}: ${file}`);
	}
}

// The release notes ask for the sentence of each system under its own heading.
const notes = read(repoPaths.rel('github', 'actions/publish-release/action.yml'));
for (const [id, { name }] of Object.entries(manifest.systems))
	assert.ok(
		notes.includes(
			`${id}_stage="$(node ${repoPaths.rel('tools.lib', 'platform-stages.cjs')} notice ${id})"\n`
		) &&
			notes.includes(`#### ${name} — ${products.name('app', 'display')}\n\n        $${id}_stage\n`),
		`the release notes say the stage of ${name}`
	);

// ===========================================
// ======= 3/ Never typed by hand =======
// ===========================================

// What may stand between a system and a stage that speaks of it: « Linux
// (alpha) », « the Linux driver is still in beta », « Linux reste en bêta ».
const LINK = String.raw`(?:[\s(,:·*_\x60-]|<\/?\w+>|\b(?:is|are|was|still|remains?|stays?|in|an?|the|its|where|app|driver|version|build|port|support|est|reste|encore|toujours|en|une?|le|la|pilote|application)\b)`;
const SYSTEM = String.raw`\b(?:Linux|Windows|macOS|Android)\b`;
const STAGE = String.raw`\b(?:alpha|beta|bêta)(?![\w-]|\s*=|\.?\d)`;
const BEFORE = String.raw`(?:\s+(?:version|driver|build|app|on|for|of|sur|pour|de|du|the))*\s+`;
const TYPED = new RegExp(`${SYSTEM}${LINK}{1,14}?${STAGE}|${STAGE}${BEFORE}${SYSTEM}`, 'giu');

/** The stages typed beside a system in a text, its generated marks left out. */
const typed = (text) => text.replace(MARK, '').match(TYPED) ?? [];

for (const planted of [
	'| The app on Linux (alpha) | The package |',
	'The Linux driver (alpha); see its README',
	'on Linux, where the app is still in alpha, its own engine',
	'<span>Linux <small>(alpha)</small></span>',
	'Le pilote Linux reste en bêta.',
	'sur Windows et macOS (Linux en alpha)',
	'The beta version for macOS',
	'Windows beta',
	'Android (alpha)'
])
	assert.equal(typed(planted).length, 1, `not refused: ${planted}`);
for (const kept of [
	'Linux<!-- stage:linux --> (beta)<!-- /stage -->',
	'Linux {{data:platforms.app.linux.badge}}',
	'Hammerspoon 2 (beta, JavaScript, macOS 27)',
	'Keyviz v2.1.2-beta (Windows, macOS, Linux)',
	'an alpha channel, same value as macOS'
])
	assert.deepEqual(typed(kept), [], `refused: ${kept}`);

// What keeps its words: the source, this test, history, and texts that quote another program.
const KEPT = new RegExp(
	`^(?:${[
		SOURCE_REL,
		repoPaths.rel('tools.test', 'test-platform-stages.cjs'),
		repoPaths.rel('docs.audits'),
		repoPaths.rel('docs.memory')
	].join('|')})|CHANGELOG|/vendor/|/_generated/`
);
const TEXT = /\.(?:md|svelte|html|js|cjs|mjs|ts|tsx|json|toml|ya?ml|sh|lua|ahk|py|swift|xml|txt)$/;
const tracked = execFileSync('git', ['grep', '-lIiE', '(alpha|beta|bêta)'], {
	cwd: ROOT,
	encoding: 'utf8',
	maxBuffer: 64 * 1024 * 1024
})
	.split('\n')
	.filter((file) => TEXT.test(file) && !KEPT.test(file));
assert.ok(tracked.length > 50, 'the scan reads the repository');
const found = tracked.flatMap((file) =>
	typed(read(file)).map((text) => `${file}: « ${text.replace(/\s+/g, ' ')} »`)
);
assert.deepEqual(
	found,
	[],
	`a release stage is typed beside a system; declare it in ${SOURCE_REL} and read it from there`
);

// ==================================
// ======= 4/ The marks =======
// ==================================

const marked = execFileSync('git', ['grep', '-lE', '<!-- stage:[a-z]+ -->', '--', '*.md'], {
	cwd: ROOT,
	encoding: 'utf8'
})
	.split('\n')
	.filter(Boolean);
assert.deepEqual(marked.sort(), [...FILES].sort(), 'the generator fills every file with a mark');

Promise.all(FILES.map(async (file) => [file, await expected(file)])).then((rendered) => {
	for (const [file, text] of rendered)
		assert.equal(read(file), text, `${file}: run npm run gen:platform-stages`);
	console.log(
		`platform stages: linux is ${manifest.systems.linux.stage}; ${tracked.length} files type none.`
	);
});

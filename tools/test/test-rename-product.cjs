// tools/test/test-rename-product.cjs

/**
 * ==============================================================================
 * MODULE: Product Rename Command Test
 * DESCRIPTION:
 * {tools.maintainer}/rename-product.cjs must move every replaced value to
 * `former` (so the product-name ratchet keeps refusing the old spelling),
 * refuse unknown products and fields, write nothing in a dry run, rewrite every
 * text that types a replaced name, move the files named after it, carry the
 * digests that pin a rewritten file, and leave the repository's folders alone.
 *
 * ROOT CAUSE ENCODED:
 * The rename rewrote the name inside repository paths too, though no folder
 * moved: a trial of 2026-12-25 broke 734 paths in 171 files, the CI workflows
 * among them, while some 280 shipped files kept the old name.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const repoPaths = require('../lib/repo-paths.cjs');
const products = require('../lib/product/products.cjs');
const {
	parseArgs,
	planRename,
	literalPairs,
	planTree
} = require('../maintainer/rename-product.cjs');
const { rewriter } = require('../lib/product-rewrite.cjs');
const { restampTranslations } = require('../lib/translation-prints.cjs');
const { splitFrontMatter } = require('./lib/learn-content-check.cjs');
const { printOf } = require('./lib/learn-translation-check.cjs');
const { printOf: printOfPart } = require('../lib/modules/readme-translation.cjs');
const { followDigests } = require('../lib/digest-follow.cjs');
const { makeCounter } = require('./test-product-name-literals.cjs');

const SCRIPT = repoPaths.abs('tools.maintainer', 'rename-product.cjs');
const MANIFEST = path.join(repoPaths.REPO_ROOT, products.MANIFEST_REL);

// A fake rename moves the old values to former and keeps every other field.
const { next, changes } = planRename(
	products.manifest,
	parseArgs(['--product', 'app', '--set', 'display=Zzz Fake', '--set', 'file_stem=ZzzFake'])
);
const oldApp = products.manifest.products.app.current;
assert.equal(changes.length, 2);
assert.equal(next.products.app.current.display, 'Zzz Fake');
assert.equal(next.products.app.current.slug, oldApp.slug);
assert.deepEqual(next.products.app.former.at(-1), {
	display: oldApp.display,
	file_stem: oldApp.file_stem
});
assert.notEqual(
	products.manifest.products.app.current.display,
	'Zzz Fake',
	'the plan must not mutate its input'
);

// After the rename both the new and the former spellings stay ratcheted.
const count = makeCounter(products.spellings(next));
assert.deepEqual(count('x', `Zzz Fake ${oldApp.display} ZzzFake ${oldApp.file_stem}`), { app: 4 });

// The settled target applies in one call.
// A fixture keeps a pending target, since the committed manifest may already
// have applied it.
const pending = structuredClone(products.manifest);
pending.products.app.current = { ...pending.products.app.current, display: 'Zzz Old' };
pending.reverse_dns.current = 'zz.old';
const target = planRename(pending, parseArgs(['--product', 'app', '--to-target']));
assert.equal(target.next.products.app.current.display, pending.products.app.target.display);
const dns = planRename(pending, parseArgs(['--reverse-dns-to-target']));
assert.deepEqual(dns.next.reverse_dns.former.at(-1), 'zz.old');

// Refusals.
assert.throws(
	() => planRename(products.manifest, parseArgs(['--product', 'nope', '--set', 'display=x'])),
	/Unknown product/
);
assert.throws(
	() => planRename(products.manifest, parseArgs(['--product', 'app', '--set', 'colour=x'])),
	/no current/
);
assert.throws(() => parseArgs(['--set', 'display=x']), /need --product/);
assert.throws(() => parseArgs([]), /Nothing to rename/);

// One name gives every field, each cased as its value is today.
const NEW = 'Qwortle';
const plan = (...args) => planRename(products.manifest, parseArgs(['--product', 'app', ...args]));
const renamed = plan('--name', NEW);
for (const [field, value] of Object.entries(renamed.next.products.app.current))
	assert.equal(value.toLowerCase(), NEW.toLowerCase(), field);
assert.equal(renamed.next.products.app.current.env_prefix, NEW.toUpperCase());
assert.equal(renamed.next.products.app.current.slug, NEW.toLowerCase());
assert.equal(renamed.next.products.app.target.cask, NEW.toLowerCase(), 'the settled name follows');
assert.throws(() => plan('--name', 'Two Words'), /one capitalized word/);

// Two fields that share a value are renamed together, to one value: a text
// cannot tell which of them it spells.
const pairs = literalPairs(products.manifest, renamed.next, 'app');
assert.deepEqual(
	pairs.map((pair) => pair.to).sort(),
	[...new Set(Object.values(renamed.next.products.app.current))].sort()
);
if (oldApp.display === oldApp.file_stem)
	for (const fields of [['display=Aaa'], ['display=Aaa', 'file_stem=Bbb']])
		assert.throws(
			() =>
				literalPairs(
					products.manifest,
					plan(...fields.flatMap((field) => ['--set', field])).next,
					'app'
				),
			/renamed to both/
		);

// The reverse-DNS root is a name the texts type too.
const rootRename = planRename(products.manifest, parseArgs(['--reverse-dns', 'org.qwortle']));
assert.deepEqual(literalPairs(products.manifest, rootRename.next, null), [
	{ from: products.manifest.reverse_dns.current, to: 'org.qwortle' }
]);

// ----- What a text becomes, on a planted product -----
const planted = rewriter(
	[
		{ from: 'Oldapp', to: 'Newapp' },
		{ from: 'oldapp', to: 'newapp' },
		{ from: 'OLDAPP', to: 'NEWAPP' }
	],
	{
		oldapp: 'apps/oldapp',
		'oldapp.shared': 'apps/oldapp/src/common',
		'oldapp.linux': 'apps/oldapp/src/linux'
	}
);
for (const [text, expected] of [
	[
		'Oldapp_2026.log, OLDAPP_HOME, /usr/bin/oldapp',
		'Newapp_2026.log, NEWAPP_HOME, /usr/bin/newapp'
	],
	['oldapp.service, fr.x.oldapp, Oldapp.exe', 'newapp.service, fr.x.newapp, Newapp.exe'],
	['layout.oldappaltgr and MyOldapp', null],
	// The path constants keep their id's name: the generator writes them from the manifest.
	['"\\(RepoPaths.oldappLinux)/x" RepoPaths.OLDAPP_LINUX, RepoPaths.oldapp', null],
	// The repository's folders, however a source writes the path.
	['apps/oldapp/src/linux/oldapp.service', 'apps/oldapp/src/linux/newapp.service'],
	['"apps\\oldapp\\src" /^apps\\/oldapp\\//', null],
	['/[\\\\/]apps[\\\\/]oldapp[\\\\/].*/', null],
	["path.join(root, 'apps', 'oldapp', 'src')", null],
	["path.join(\n\t'apps',\n\t'oldapp',\n)", null],
	['"target": "oldapp/src/linux"', null],
	// The path ids and what is made from them.
	['/\\{oldapp\\.(linux|macos)\\}/', null],
	// An escape before the name is no letter of it.
	['a\\nOldapp /\\boldapp/', 'a\\nNewapp /\\bnewapp/'],
	["{oldapp.shared}/x {oldapp} rel('oldapp.linux') abs('oldapp', 'src')", null],
	['rel(`oldapp.${os}`) $P_OLDAPP_SHARED Ids["oldapp"] the `oldapp` id', null],
	['rel(\n\t"oldapp",\n) repoAbs(\'oldapp\', x)', null],
	['RepoPaths.Abs("oldapp", x)', null],
	['`oldapp` starts', '`newapp` starts']
])
	assert.equal(planted(text), expected ?? text, text);

// The name of a module follows its folder, which no rename moves (2026-12-31): the
// first application that was a module took a name its own check refused.
for (const [file, text, expected] of [
	[
		'apps/oldapp/module.json',
		'"name": "oldapp", "test": "oldapp"',
		'"name": "oldapp", "test": "newapp"'
	],
	[
		'x/ISSUE_TEMPLATE/task.yml',
		'  - oldapp\n  - Oldapp\nrun: oldapp',
		'  - oldapp\n  - Newapp\nrun: newapp'
	],
	['x/page.md', '  - oldapp', '  - newapp'],
	['x/data.json', '"name": "oldapp"', '"name": "newapp"'],
	['package.json', '"@ergopti/oldapp"', '"@ergopti/oldapp"']
])
	assert.equal(planted(text, file), expected, file);

// A root folder at the top holding no other id, and a rename of nothing.
const top = rewriter([{ from: 'oldapp', to: 'newapp' }], { oldapp: 'oldapp' });
assert.equal(top("rel('oldapp') {oldapp} oldapp/src"), "rel('oldapp') {oldapp} newapp/src");
assert.equal(rewriter([], { oldapp: 'oldapp' })('oldapp'), 'oldapp');

// ----- A pin follows the file it names, and the file that pins it -----
{
	const { createHash } = require('node:crypto');
	const digest = (text) => createHash('sha256').update(text).digest('hex');
	const originals = new Map([
		['a', '\uFEFFOldapp\r\n'],
		['b', `a ${digest('Oldapp\n')}`],
		['c', `b ${digest(`a ${digest('Oldapp\n')}`).toUpperCase()} other ${digest('other')}`]
	]);
	const texts = new Map([['a', '\uFEFFNewapp\r\n']]);
	followDigests(texts, originals);
	assert.equal(texts.get('b'), `a ${digest('Newapp\n')}`);
	assert.equal(
		texts.get('c'),
		`b ${digest(texts.get('b')).toUpperCase()} other ${digest('other')}`
	);
}

// ----- A translation follows its page, unless it already waited for a reading -----
{
	const at = (language) => `x/content/learn/${language}/articles/a.md`;
	const english = (name) => `---\ntitle: ${name}\n---\n\n${name} works.\n`;
	const print = (text) => printOf(splitFrontMatter(text));
	const french = (mark) => `---\ntranslates: '${mark}'\ntitle: T\n---\n\nTout va.\n`;
	for (const [mark, expected] of [
		[print(english('Oldapp')), print(english('Newapp'))],
		['0123456789ab', '0123456789ab']
	]) {
		const texts = new Map([[at('en'), english('Newapp')]]);
		restampTranslations(
			texts,
			new Map([
				[at('en'), english('Oldapp')],
				[at('fr'), french(mark)]
			])
		);
		assert.equal(texts.get(at('fr')) ?? french(mark), french(expected));
	}
}

// The same for the README of a module, whose translation holds a print for each part.
{
	const at = (language) => `x/README${language}.md`;
	const page = (name) => `# x\n\n${name} works.\n\n## Use\n\nRun ${name}.\n`;
	const parts = (name) => [
		{ heading: '', markdown: `${name} works.` },
		{ heading: 'Use', markdown: `Run ${name}.` }
	];
	const french = ([first, second]) =>
		`# x\n\n<!-- translates: ${first} -->\n\nTout va.\n\n## Usage\n\n<!-- translates: ${second} -->\n\nLancez.\n`;
	const prints = (name) => parts(name).map(printOfPart);
	const old = '0123456789ab';
	for (const [held, expected] of [
		[prints('Oldapp'), prints('Newapp')],
		[[prints('Oldapp')[0], old], null]
	]) {
		const texts = new Map([[at(''), page('Newapp')]]);
		restampTranslations(
			texts,
			new Map([
				[at(''), page('Oldapp')],
				[at('.fr'), french(held)]
			])
		);
		assert.equal(texts.get(at('.fr')), expected ? french(expected) : undefined);
	}
}

// ----- The repository -----
const tree = planTree(products.manifest, pairs);
const stem = oldApp.file_stem;
const folder = repoPaths.rel(repoPaths.APP_ID);
assert(
	[...tree.moves].some(([from, to]) => from.endsWith(`/${stem}.ahk`) && to.endsWith(`/${NEW}.ahk`)),
	'the entry script moves'
);
for (const [from, to] of tree.moves)
	assert.equal(to.startsWith(`${folder}/`), from.startsWith(`${folder}/`), `${from} -> ${to}`);
const written = [...tree.texts.keys()];
for (const kind of ['.md', '.yml', '.lua', '.ahk', '.swift', '.sh'])
	assert(
		written.some((rel) => rel.endsWith(kind)),
		`${kind} files follow a rename`
	);
const { globToRegExp } = require('../lib/quality/literal-ratchet.cjs');
const asWritten = [...repoPaths.manifest.history, ...products.manifest.literal_holders.exclude].map(
	(glob) => globToRegExp(repoPaths.expand(glob))
);
for (const rel of [...written, ...tree.moves.keys()])
	assert(!asWritten.some((re) => re.test(rel)), `${rel} is history or evidence, not rewritten`);
// After a rename the folder no longer carries the current name: nothing to lose.
const lost = folder.replace(oldApp.slug, NEW.toLowerCase());
for (const [rel, text] of tree.texts)
	assert(
		lost === folder || !text.includes(lost),
		`${rel} names ${lost}, a folder that does not exist`
	);

// A dry run writes nothing.
const before = fs.readFileSync(MANIFEST);
const dry = spawnSync(process.execPath, [SCRIPT, '--product', 'app', '--name', NEW], {
	encoding: 'utf8',
	maxBuffer: 1 << 28
});
assert.equal(dry.status, 0, dry.stderr);
assert.deepEqual(fs.readFileSync(MANIFEST), before);
assert(dry.stdout.includes('Dry run'));

// The renamed manifest names the replaced folders as former ones.
assert.equal(products.formerFolders(renamed.next)[0].file_stem, stem);

console.log('rename-product: ok');

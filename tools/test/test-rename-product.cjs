// tools/test/test-rename-product.cjs

/**
 * ==============================================================================
 * MODULE: Product Rename Command Test
 * DESCRIPTION:
 * tools/maintainer/rename-product.cjs must move every replaced value to
 * `former` (so the product-name ratchet keeps refusing the old spelling),
 * refuse unknown products and fields, write nothing in a dry run, and name
 * only the manifest, the generated projections, the literal holders and the
 * module mount copies of package holders as the files it writes.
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
	rewriteLiterals,
	literalHolders,
	mountCopies
} = require('../maintainer/rename-product.cjs');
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

// A dry run writes nothing and names only the manifest and generated outputs.
const before = fs.readFileSync(MANIFEST);
const dry = spawnSync(process.execPath, [SCRIPT, '--product', 'app', '--set', 'display=Zzz Fake'], {
	encoding: 'utf8'
});
assert.equal(dry.status, 0, dry.stderr);
assert.deepEqual(fs.readFileSync(MANIFEST), before);
const written = /Files written: (.*)/.exec(dry.stdout)[1].split(', ');
const { OUTPUTS } = require('../codegen/repository/codegen-repo-paths.cjs');
assert.deepEqual(written.slice(0, 1 + Object.keys(OUTPUTS).length), [
	products.MANIFEST_REL,
	...Object.values(OUTPUTS)
]);
assert(
	written.some((rel) => rel.endsWith('app_dirs.lua')),
	'the application folders are regenerated'
);

// The literal holders follow a rename (maintainer decision, 2026-12-16).
const folderRename = planRename(
	products.manifest,
	parseArgs(['--product', 'app', '--set', 'file_stem=Zorblax', '--set', 'folder=zorblax'])
);
const pairs = literalPairs(products.manifest, folderRename.next, 'app');
assert.deepEqual(
	pairs.map((pair) => pair.to).sort(),
	['Zorblax', 'zorblax'].filter((to) => pairs.some((pair) => pair.to === to)).sort()
);
const stem = oldApp.file_stem;
assert.equal(
	rewriteLiterals(`~/Library/Logs/${stem}/x ${stem}_2026.log layout.${oldApp.folder}altgr`, pairs),
	`~/Library/Logs/Zorblax/x Zorblax_2026.log layout.${oldApp.folder}altgr`,
	'a hit is rewritten, a longer word is not'
);
// Two fields sharing one value cannot be renamed apart in a literal holder.
if (oldApp.display === oldApp.file_stem)
	assert.throws(
		() =>
			literalPairs(
				products.manifest,
				planRename(
					products.manifest,
					parseArgs(['--product', 'app', '--set', 'display=Aaa', '--set', 'file_stem=Bbb'])
				).next,
				'app'
			),
		/renamed to both/
	);
const holders = literalHolders(products.manifest);
assert(
	holders.some((rel) => rel.endsWith('.md')),
	'Markdown is a literal holder'
);
const { globToRegExp } = require('../lib/quality/literal-ratchet.cjs');
const history = repoPaths.manifest.history.map((glob) => globToRegExp(repoPaths.expand(glob)));
assert(!holders.some((rel) => history.some((re) => re.test(rel))), 'history is not rewritten');
// A package holder ships through its module mount: the copy is rewritten with
// it, or the app tree keeps the old name after a rename (rename drill, 2026-12-20).
const { mountFiles, mountList } = require('../build/mounts/build-module-mounts.cjs');
const mountedHolders = mountFiles(mountList()).filter(({ source }) => holders.includes(source));
assert(mountedHolders.length > 0, 'some literal holder ships through a module mount');
for (const { source, mount } of mountedHolders)
	assert(mountCopies([source]).includes(mount), `${source} rewrites its mount ${mount}`);
assert.deepEqual(mountCopies(['README.md']), [], 'a holder outside every package has no copy');
const writtenHolders = written.filter((rel) => holders.includes(rel));
for (const { source, mount } of mountFiles(mountList()))
	if (writtenHolders.includes(source))
		assert(written.includes(mount), `the rename writes the mount ${mount} of ${source}`);

// The renamed manifest names the replaced folders as former ones.
assert.equal(products.formerFolders(folderRename.next)[0].file_stem, stem);

console.log('rename-product: ok');

// tools/test/test-product-name-rules.cjs

/**
 * ==============================================================================
 * MODULE: Product Name Inventory Rules Test
 * DESCRIPTION:
 * States how the inventory reads its rules (name templates, refusals), how it
 * cuts one occurrence out of a text and which rule it gives it.
 *
 * FEATURES & RATIONALE:
 * 1. Every condition of a rule is met by one occurrence and missed by another.
 * 2. No product name is spelled here: they come from the products manifest.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const Inventory = require('../audit/product-name-occurrences.cjs');
const products = require('../lib/product/products.cjs');
const { rel, APP_ID } = require('../lib/repo-paths.cjs');

const LAYOUT = products.name('layout', 'slug');
const APP = products.name('app', 'slug');

const MANIFEST = {
	reverse_dns: { current: 'aa.bb', former: ['cc.dd', 'cc.dd.ee'] },
	products: {
		app: {
			current: { slug: 'x+y' },
			former: [
				{ slug: 'old' },
				{ slug: 'older' },
				{ slug: 'old' },
				{ slug: 'hidden', folder_only: true },
				{ slug: '' },
				{ slug: 7 }
			]
		}
	}
};

/** A template stands for every name it covers, longest first and taken literally. */
function templates() {
	const expand = (source) => Inventory.expandNames(source, MANIFEST);
	assert.equal(expand('a {app.former.slug} b'), 'a older|old b');
	assert.equal(expand('{app.current.slug}'), 'x\\+y');
	assert.equal(expand('{rdns} {rdns.former}'), 'aa\\.bb cc\\.dd\\.ee|cc\\.dd');
	assert.equal(expand('{n} {a.b}'), '{n} {a.b}', 'what is no template stays');
	assert.throws(() => expand('{nope.current.slug}'), /unknown product nope/);
	assert.throws(() => expand('{app.current.cask}'), /expands to no name/);
	// The repository's own manifest by default.
	assert.equal(Inventory.expandNames('{layout.current.slug}'), LAYOUT);
}

const compile = (rules, more = {}) =>
	Inventory.compileRules({ schema: 1, exclude: [], areas: [], rules, ...more }, MANIFEST);

const rule = (more) => ({ id: 'r', class: 'layout', why: 'because', line: 'a', ...more });

/** A rules file that cannot be trusted is refused, with what is wrong. */
function refusals() {
	assert.throws(() => compile([], { schema: 2 }), /unsupported schema 2/);
	assert.throws(() => compile([rule({ class: 'nope' })]), /rule r has an unknown class nope/);
	assert.throws(() => compile([rule(), rule()]), /duplicate rule id r/);
	for (const why of [undefined, '', 3])
		assert.throws(() => compile([rule({ why })]), /rule r does not say why/);
	assert.throws(() => compile([rule({ defer: 'later' })]), /only an app rule can defer/);
	assert.throws(
		() => compile([rule({ step: 'one' })]),
		/only an app rule can defer or name a step/
	);
	// An application rule renames its occurrences in a step, or says why it does not.
	const steps = { steps: [{ id: 'one' }] };
	const app = (more) => compile([rule({ class: 'app', ...more })], steps);
	assert.throws(() => app({}), /app rule r needs either a step or a defer reason/);
	assert.throws(() => app({ step: 'one', defer: 'later' }), /needs either a step or a defer/);
	assert.throws(() => app({ step: 'two' }), /rule r names an unknown step two/);
	assert.equal(app({ step: 'one' }).rules[0].step, 'one');
	assert.equal(app({ defer: 'later' }).rules[0].deferred, true);
	assert.throws(() => compile([rule({ line: undefined, whole: 'a' })]), /states no condition/);
	for (const condition of [
		{ path: ['a'] },
		{ segment: 'a' },
		{ span: 'a' },
		{ near: 'a' },
		{ line: 'a' }
	])
		assert.equal(compile([rule({ line: undefined, ...condition })]).rules.length, 1);
}

/** Path globs take the manifest's ids, and the application's without its name. */
function paths() {
	const compiled = compile([rule({ path: ['{APP}/**', '{APP.docs}/*.md', '{tools}/x'] })], {
		exclude: ['{tools}/skip'],
		areas: [{ id: 'mine', path: ['{tools}/**'] }]
	});
	const matches = (file) => compiled.rules[0].path.some((re) => re.test(file));
	assert.ok(matches(`${rel(APP_ID)}/deep/file`));
	assert.ok(matches(`${rel(`${APP_ID}.docs`)}/a.md`));
	assert.ok(matches(rel('tools', 'x')));
	assert.ok(!matches(rel('tools', 'xy')));
	assert.ok(compiled.exclude[0].test(rel('tools', 'skip')));
	assert.equal(compiled.areas[0].id, 'mine');
}

/** The first rule whose every condition holds names an occurrence. */
function conditions() {
	const hit = {
		file: 'a/f',
		segment: 'seg',
		whole: 'whole',
		span: 'span',
		near: 'near',
		line: 'line'
	};
	const first = (more) =>
		Inventory.classify(compile([rule({ line: undefined, ...more })]).rules, hit)?.id ?? null;
	const each = {
		path: [['a/*'], ['b/*']],
		segment: ['^seg$', 'whole'],
		whole: ['^whole$', 'seg'],
		span: ['^span$', 'line'],
		near: ['^near$', 'line'],
		line: ['^line$', 'span']
	};
	for (const [key, [met, missed]] of Object.entries(each)) {
		const anchor = key === 'whole' ? { line: 'line' } : {};
		assert.equal(first({ ...anchor, [key]: met }), 'r', key);
		assert.equal(first({ ...anchor, [key]: missed }), null, key);
	}
	for (const excluding of ['not_path', 'not_span']) {
		const [met, missed] = excluding === 'not_path' ? [['a/*'], ['b/*']] : ['span', 'seg'];
		assert.equal(first({ line: 'line', [excluding]: met }), null, excluding);
		assert.equal(first({ line: 'line', [excluding]: missed }), 'r', excluding);
	}
	assert.equal(first({ line: 'LINE' }), null);
	assert.equal(first({ line: 'LINE', flags: 'i' }), 'r');
	const ordered = compile([
		rule({ id: 'no', line: 'zz' }),
		rule({ id: 'one' }),
		rule({ id: 'two' })
	]);
	assert.equal(Inventory.classify(ordered.rules, { ...hit, line: 'a' }).id, 'one');
}

/** What is cut out around the name, and on which line it stands. */
function cuts() {
	const read = (text) => Inventory.occurrences('f', text);
	assert.deepEqual(read(`${APP} ${APP.toUpperCase()}`), [], "the application's name is not one");
	const text = `one\n\nrun ./x@Get-${LAYOUT.toUpperCase()}_nav➕2.dll:3 ${LAYOUT}\ntwo ${LAYOUT}`;
	const found = read(text);
	assert.deepEqual(found[0], {
		file: 'f',
		index: text.indexOf(LAYOUT.toUpperCase()),
		lineNo: 3,
		segment: `${LAYOUT.toUpperCase()}_nav➕2`,
		whole: `Get-${LAYOUT.toUpperCase()}_nav➕2`,
		span: `./x@Get-${LAYOUT.toUpperCase()}_nav➕2.dll:3`,
		near: `one run ./x@Get-⟦${LAYOUT.toUpperCase()}⟧_nav➕2.dll:3 ${LAYOUT} two ${LAYOUT}`,
		line: `run ./x@Get-${LAYOUT.toUpperCase()}_nav➕2.dll:3 ${LAYOUT}`
	});
	assert.deepEqual(
		found.map((o) => o.lineNo),
		[3, 3, 4]
	);
	assert.equal(read(`\n${LAYOUT}`)[0].lineNo, 2);
	assert.equal(read(`${LAYOUT}\n${LAYOUT}`)[1].line, LAYOUT);
	// The first character of a file belongs to the cut.
	assert.equal(read(`x${LAYOUT}`)[0].whole, `x${LAYOUT}`);
}

/** A one-line file gives 240 characters of context on each side, no more. */
function window() {
	const [long] = Inventory.occurrences('f', `${'a'.repeat(300)}${LAYOUT}${'b'.repeat(300)}`);
	assert.equal(long.line, `${'a'.repeat(240)}${LAYOUT}${'b'.repeat(240)}`);
	assert.equal(long.whole, long.line);
	assert.equal(long.span, long.line);
	assert.equal(long.segment, `${LAYOUT}${'b'.repeat(240)}`);
	// A line break ends every cut, even one the text starts or ends with.
	const [short] = Inventory.occurrences('f', `x\n${LAYOUT}\ny`);
	for (const key of ['segment', 'whole', 'span', 'line']) assert.equal(short[key], LAYOUT, key);
}

/** The phrase reads a wrapped sentence as one, and stops 60 characters away. */
function phrases() {
	const near = (text) => Inventory.occurrences('f', text)[0].near;
	assert.equal(near(`-- quit\n-- ${LAYOUT}\n-- itself`), `-- quit ⟦${LAYOUT}⟧ itself`);
	assert.equal(near(`// a\n\t// ${LAYOUT}`), `// a ⟦${LAYOUT}⟧`);
	assert.equal(
		near(`${'a'.repeat(300)}${LAYOUT}${'b'.repeat(300)}`),
		`${'a'.repeat(60)}⟦${LAYOUT}⟧${'b'.repeat(60)}`
	);
}

/** An application's name that extends the layout's is not an occurrence of the layout's. */
function slugs() {
	assert.throws(() => Inventory.nameHit('abc', 'abc'), {
		message: 'The inventory cannot tell the app from the layout: both are abc.'
	});
	const found = (app) => 'ABCD abc.d abcx'.match(Inventory.nameHit('abc', app));
	assert.deepEqual(found('abcd'), ['abc', 'abc']);
	// A name of its own hides none of the layout's.
	assert.deepEqual(found('xab'), ['ABC', 'abc', 'abc']);
}

for (const scenario of [slugs, templates, refusals, paths, conditions, cuts, window, phrases])
	scenario();
console.log('product-name inventory rules: ok');

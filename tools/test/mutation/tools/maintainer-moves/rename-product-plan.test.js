// tools/test/mutation/tools/maintainer-moves/rename-product-plan.test.js

/**
 * ==============================================================================
 * MODULE: Product Rename Plan Mutation Suite
 * DESCRIPTION:
 * What rename-product.cjs answers for a command line and a products manifest:
 * the changes it announces, the former values it keeps, the replacements a text
 * will get, and every request it refuses.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import rename from '../../../../maintainer/rename-product.cjs';

const { parseArgs, planRename, literalPairs } = rename;

const NOTHING = {
	product: null,
	name: null,
	toTarget: false,
	set: {},
	reverseDnsToTarget: false,
	reverseDns: null,
	apply: false
};

const MANIFEST = () => ({
	reverse_dns: { current: 'fr.old', target: 'fr.next', former: ['fr.older'] },
	products: {
		app: {
			current: { display: 'Oldapp', slug: 'oldapp', env: 'OLDAPP', label: 'The Oldapp' },
			target: { display: 'Nextapp', slug: 'nextapp' },
			former: [{ display: 'Older' }]
		},
		lab: { current: { display: 'Lab' }, target: {}, former: [] }
	}
});

const plan = (...argv) => planRename(MANIFEST(), parseArgs(argv));

test('each option is read into its own setting', () => {
	assert.deepEqual(parseArgs(['--product', 'app', '--name', 'New']), {
		...NOTHING,
		product: 'app',
		name: 'New'
	});
	assert.deepEqual(parseArgs(['--product', 'app', '--to-target', '--apply']), {
		...NOTHING,
		product: 'app',
		toTarget: true,
		apply: true
	});
	const set = ['--set', 'display=A = B', '--set', 'slug=b'];
	assert.deepEqual(parseArgs(['--product', 'app', ...set]).set, { display: 'A = B', slug: 'b' });
	assert.deepEqual(parseArgs(['--product', 'app', '--set', 'display==']).set, { display: '=' });
	assert.deepEqual(parseArgs(['--reverse-dns-to-target']), {
		...NOTHING,
		reverseDnsToTarget: true
	});
	assert.deepEqual(parseArgs(['--reverse-dns', 'a.b']), { ...NOTHING, reverseDns: 'a.b' });
	assert.equal(parseArgs(['--reverse-dns', 'a.b', '--apply', '--dry-run']).apply, false);
});

test('a command line that cannot be followed is refused', () => {
	for (const [argv, message] of [
		[[], 'Nothing to rename.'],
		[['--apply'], 'Nothing to rename.'],
		[['--product'], '--product needs a value.'],
		[['--product', 'app'], '--product needs --name, --to-target or --set.'],
		[['--name', 'New'], '--name, --to-target and --set need --product.'],
		[['--to-target'], '--name, --to-target and --set need --product.'],
		[['--set', 'a=b'], '--name, --to-target and --set need --product.'],
		[['--set', 'display'], '--set needs field=value.'],
		[['--set', 'display='], '--set needs field=value.'],
		[['--set', '=x'], '--set needs field=value.'],
		[['--nope'], 'Unknown argument --nope.']
	])
		assert.throws(() => parseArgs(argv), { message }, argv.join(' '));
});

test('one name gives every field its casing', () => {
	const made = plan('--product', 'app', '--name', 'Newapp');
	assert.deepEqual(made.next.products.app.current, {
		display: 'Newapp',
		slug: 'newapp',
		env: 'NEWAPP',
		label: 'Newapp'
	});
	for (const name of ['newapp', 'NEWAPP', 'New App', 'N', 'Ab1', ' Ab', 'Ab '])
		assert.throws(() => plan('--product', 'app', '--name', name), {
			message: '--name takes one capitalized word; give the others field by field (--set).'
		});
});

test('a rename keeps the replaced values as former and moves the settled name', () => {
	const manifest = MANIFEST();
	const { next, changes } = planRename(
		manifest,
		parseArgs(['--product', 'app', '--set', 'display=Newapp', '--set', 'env=OLDAPP'])
	);
	assert.deepEqual(manifest, MANIFEST(), 'the manifest given is left as it was');
	assert.deepEqual(changes, ['products.app.display: Oldapp -> Newapp']);
	assert.deepEqual(next.products.app.former, [{ display: 'Older' }, { display: 'Oldapp' }]);
	assert.deepEqual(next.products.app.target, { display: 'Newapp', slug: 'nextapp' });
	const env = planRename(MANIFEST(), parseArgs(['--product', 'app', '--set', 'env=X']));
	assert.deepEqual(env.next.products.app.target, MANIFEST().products.app.target);
});

test('the target and the last word given decide the value', () => {
	const target = plan('--product', 'app', '--to-target').next.products.app.current;
	assert.deepEqual([target.display, target.slug, target.env], ['Nextapp', 'nextapp', 'OLDAPP']);
	const mixed = plan('--product', 'app', '--to-target', '--name', 'Newapp', '--set', 'slug=z');
	assert.deepEqual(
		[mixed.next.products.app.current.display, mixed.next.products.app.current.slug],
		['Newapp', 'z']
	);
});

test('the reverse DNS root changes on its own', () => {
	const toTarget = plan('--reverse-dns-to-target');
	assert.deepEqual(toTarget.changes, ['reverse_dns: fr.old -> fr.next']);
	assert.deepEqual(toTarget.next.reverse_dns, {
		current: 'fr.next',
		target: 'fr.next',
		former: ['fr.older', 'fr.old']
	});
	assert.equal(plan('--reverse-dns', 'x.y').next.reverse_dns.current, 'x.y');
	const both = plan('--reverse-dns-to-target', '--reverse-dns', 'x.y');
	assert.equal(both.next.reverse_dns.current, 'fr.next');
});

test('a rename that names nothing new or nothing known is refused', () => {
	const current = 'Every requested value is already current.';
	for (const [argv, message] of [
		[['--reverse-dns', 'fr.old'], current],
		[['--product', 'app', '--set', 'display=Oldapp'], current],
		[['--product', 'nope', '--to-target'], 'Unknown product "nope".'],
		[['--product', 'lab', '--to-target'], 'products.lab.target is empty.'],
		[['--product', 'app', '--set', 'hue=x'], 'products.app has no current "hue".']
	])
		assert.throws(() => plan(...argv), { message }, argv.join(' '));
	for (const value of ['', 7]) {
		const manifest = MANIFEST();
		manifest.products.app.target = { slug: value };
		assert.throws(() => planRename(manifest, parseArgs(['--product', 'app', '--to-target'])), {
			message: 'slug must be a non-empty string.'
		});
	}
});

test('a product whose every value stays adds no former entry', () => {
	const made = plan('--product', 'app', '--set', 'display=Oldapp', '--reverse-dns', 'x.y');
	assert.deepEqual(made.next.products.app.former, [{ display: 'Older' }]);
});

test('the replacements are the changed values, the longest first', () => {
	const { next } = plan('--product', 'app', '--name', 'Nw', '--reverse-dns', 'org.nw');
	assert.deepEqual(literalPairs(MANIFEST(), next, 'app'), [
		{ from: 'The Oldapp', to: 'Nw' },
		{ from: 'fr.old', to: 'org.nw' },
		{ from: 'Oldapp', to: 'Nw' },
		{ from: 'oldapp', to: 'nw' },
		{ from: 'OLDAPP', to: 'NW' }
	]);
	assert.deepEqual(literalPairs(MANIFEST(), next, null), [{ from: 'fr.old', to: 'org.nw' }]);
});

test('a value two fields share must be renamed to one', () => {
	const manifest = MANIFEST();
	manifest.products.app.current = { a: 'Same', b: 'Same' };
	const next = structuredClone(manifest);
	next.products.app.current = { a: 'One', b: 'One' };
	assert.deepEqual(literalPairs(manifest, next, 'app'), [{ from: 'Same', to: 'One' }]);
	next.products.app.current.b = 'Two';
	assert.throws(() => literalPairs(manifest, next, 'app'), {
		message: '"Same" is renamed to both "One" and "Two".'
	});
});

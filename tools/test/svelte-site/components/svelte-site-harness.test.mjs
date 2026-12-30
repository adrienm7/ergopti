// tools/test/svelte-site/components/svelte-site-harness.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness Tests
 * DESCRIPTION:
 * Holds the harness the site's mutation tests run on
 * (svelte-site, a module of the mutation tooling) to what those tests rely on: the source
 * on the disk is the one compiled, a mutant reaches Node and the page, stubs
 * and state stay in their own site, and a glob follows its mutated arguments.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {
	SITE,
	componentStub,
	elements,
	openSite,
	recorder,
	run,
	snippet
} from '../../../mutation/modules/svelte-site/index.mjs';
import { compileFile } from '../../../mutation/modules/svelte-site/compile.mjs';
import { wrapObjects } from '../../../mutation/modules/svelte-site/instrumenter.mjs';
import { spawnSync } from 'node:child_process';
import { timeLimit } from '../../../mutation/modules/svelte-site/infrastructure.mjs';

const VARIABLE = '__STRYKER_ACTIVE_MUTANT__';
const NAVIGATION = 'lib/navigation.js';
/** A button that says what Stryker's own switch reads: the id of the active mutant. */
const SWITCH = '{globalThis.__stryker__?.activeMutant ?? "none"}';

/** Runs some code with a mutant active, as the command runner does. */
async function withActive(id, body) {
	process.env[VARIABLE] = id;
	try {
		return await body();
	} finally {
		delete process.env[VARIABLE];
	}
}

/** The source on the disk is the one compiled. */
async function compilesTheDisk() {
	// The disk is the source: the same path compiled again after an edit is the new text.
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'svelte-site-harness-'));
	try {
		const file = path.join(folder, 'A.svelte');
		for (const word of ['before', 'after', 'before']) {
			fs.writeFileSync(file, `<p>${word}</p>`);
			assert.match(compileFile(file, '', { client: false }).code, new RegExp(`<p>${word}</p>`));
		}
	} finally {
		fs.rmSync(folder, { recursive: true });
	}
}

/** State, pages and stubs stay in their own site. */
async function isolatesEachSite() {
	// Each site has its own modules, page and stubs.
	const probe = {
		source:
			'<script>import { page } from "$app/state"; import { resolve } from "$app/paths";' +
			'import { TRY_DEFAULT_LAYOUT as word } from "#lib/js/tryLink.js";</script>' +
			'<a href={resolve("/a/[b]", { b: "c" })}>{page.params.lang} {word}</a>'
	};
	const plain = openSite({ page: { params: { lang: 'fr' } } });
	const stubbed = openSite({
		base: '/dev',
		stubs: { 'lib/js/tryLink.js': { TRY_DEFAULT_LAYOUT: 'x' } }
	});
	stubbed.setPage({ params: { lang: 'en' } });
	assert.equal((await plain.render(probe)).html, '<a href="/a/c">fr ergopti</a>');
	assert.equal((await stubbed.render(probe)).html, '<a href="/dev/a/c">en x</a>');
	assert.throws(() => openSite({ stubs: { 'lib/js/none.js': {} } }), /Stub of no file/);

	// Each site has its own instance of a module.
	const first = await openSite({ client: true }).import(NAVIGATION);
	const second = await openSite({ client: true }).import(NAVIGATION);
	const [name] = Object.keys(first);
	assert.notEqual(first[name], second[name]);

	// Children, stubs of components and recorders, rendered.
	const parent = {
		source: '<script>import Bar from "#lib/components/site/Bar.svelte";</script><Bar share={2} />'
	};
	const child = openSite({ stubs: { '#lib/components/site/Bar.svelte': componentStub('bar') } });
	const [stub] = elements((await child.render(parent)).html, 'site-stub');
	assert.deepEqual(stub.attributes, { 'data-stub': 'bar', 'data-props': '{"share":2}' });
}

/** Globs and the parser of the instrumenter. */
async function followsMutatedGlobs() {
	// A glob answers for its arguments as they are under each mutant.
	const glob =
		'export const files = import.meta.glob(stryMutAct_1("7") ? "" : (stryCov_1("7"), "./*/try*.js"),' +
		' { eager: stryMutAct_1("8") ? false : (stryCov_1("8"), true), import: "TRY_DEFAULT_LAYOUT" });';
	const { code } = compileFile(path.join(SITE, 'lib', 'x.js'), '', { client: false, source: glob });
	const target = path.join(SITE, 'lib', 'js', 'tryLink.js');
	const body = code
		.replace(/^import \* as (\w+) from "[^"]*";/, 'const $1 = tryLink;')
		.replace('export const files =', 'return');
	assert.ok(code.includes(JSON.stringify(target)));
	const filesUnder = (active) =>
		new Function('tryLink', 'stryMutAct_1', 'stryCov_1', body)(
			{ TRY_DEFAULT_LAYOUT: 'ergopti' },
			(id) => id === active,
			() => true
		);
	assert.deepEqual(filesUnder('0'), { './js/tryLink.js': 'ergopti' });
	assert.throws(() => filesUnder('7'), /Invalid glob/);
	assert.equal(typeof filesUnder('8')['./js/tryLink.js'], 'function');

	// Stryker's parser is given no template object it would read as a block.
	assert.equal(wrapObjects('<A b={{ c: 1 }} d={[{}]} />'), '<A b={(0, { c: 1 })} d={[{}]} />');
	// Nor a destructuring {@const}, which it cannot parse at all: one declaration per name.
	assert.equal(
		wrapObjects('{#if a}{@const { b, c } = a.d}{b}{c}{/if}'),
		'{#if a}{@const __pattern0 = a.d}{@const b = __pattern0.b}{@const c = __pattern0.c}{b}{c}{/if}'
	);
	const renamed = '{#if a}{@const { b: e } = a}{e}{/if}';
	assert.equal(wrapObjects(renamed), renamed, 'only plain names are rewritten');
}

/** A page: its props, events, mutant and errors. */
async function drivesAPage() {
	// In a page: props, events, bind:, children, and the active mutant.
	const site = openSite();
	const button = {
		source:
			'<script>let { count = $bindable(0), onpick, children } = $props();</script>' +
			`<button onclick={(event) => { count += 1; onpick(event, count); }}>{count} ${SWITCH}</button>` +
			'{@render children()}'
	};
	const props = { count: 1, onpick: recorder('pick'), children: snippet('<b>k</b>') };
	const view = await withActive('41', () => site.mount(button, props));
	assert.equal(await view.html(), '<button>1 41</button><b>k</b>');
	await view.page.click('button');
	assert.deepEqual(await view.calls('pick'), [['[Event click]', 2]]);
	assert.equal((await view.props()).count, 2);
	await view.update({ count: 5 });
	assert.equal(await view.html(), '<button>5 41</button><b>k</b>');
	const unswitched = await site.mount(button, props);
	assert.equal(
		await unswitched.html(),
		`<button>1 ${process.env[VARIABLE] ?? 'none'}</button><b>k</b>`
	);

	// An uncaught error of the page fails the test that did not expect it.
	const broken = await site.open({ html: '<p>a</p>' });
	const thrown = broken.page.waitForEvent('pageerror');
	await broken.page.evaluate(() => {
		setTimeout(() => {
			throw new Error('late');
		});
	});
	await thrown;
	await assert.rejects(broken.close(), /uncaught error/);
}

// A fractional limit made every mutant's run throw, which the runner's caller
// read as a kill: a score of 100 % with no test run.
const limit = timeLimit(1234.5678);
assert.equal(limit, 21173);
assert.equal(spawnSync(process.execPath, ['-e', ''], { timeout: limit }).status, 0);

// Two cases in one file: the second one passing must not hide the first one's failure.
const INDEX = new URL('../../../mutation/modules/svelte-site/index.mjs', import.meta.url).href;
const twice = spawnSync(process.execPath, [
	'--input-type=module',
	'-e',
	`import { run } from ${JSON.stringify(INDEX)};` +
		"await run('a', () => { throw new Error('a'); }); await run('b', () => {});"
]);
assert.equal(twice.status, 1, String(twice.stderr));

await run('site mutation harness', async () => {
	await compilesTheDisk();
	await isolatesEachSite();
	await followsMutatedGlobs();
	await drivesAPage();
});

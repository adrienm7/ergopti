// tools/test/ui-pages/dialogs/layout-manager-images.test.cjs

/**
 * ==============================================================================
 * MODULE: Layout Manager Windows DLL Images
 * DESCRIPTION:
 * The images the layout manager page compiles for Windows when its host asks.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	STRINGS,
	button,
	buttons,
	entry,
	loadLayoutManager,
	plain,
	raw,
	state,
	tr,
	open,
	posted
} = require('../support/mutation-layout-manager-page.cjs');

// =====================================
// ===== 5/ Windows DLL images =========
// =====================================

/** A compiler standing for the layout editor's, which this page only calls. */
function compiler({ parsed = { ok: true, doc: 'DOC' }, build } = {}) {
	const calls = [];
	return {
		calls,
		parse: (text) => {
			calls.push(['parse', text]);
			return parsed;
		},
		windowsImages: (doc) => {
			calls.push(['build', doc]);
			return build ? build() : { dll_name: 'kb', dlls: { x64: 'AA==' } };
		}
	};
}

{
	const io = compiler();
	const page = open({}, { globals: { LayoutSourceIO: io } });
	page.context.compileSystemLayout({ id: 'a', source: 'toml' });
	assert.deepEqual(io.calls, [
		['parse', 'toml'],
		['build', 'DOC']
	]);
	assert.deepEqual(posted(page), [
		{ action: 'install_system', id: 'a', dll_name: 'kb', dlls: { x64: 'AA==' } }
	]);
	assert.equal(page.byId.get('result').hidden, true);
	for (const data of [null, undefined, {}, { id: 'a' }, { source: 's' }, { id: 1, source: 's' }])
		assert.throws(() => page.context.compileSystemLayout(data), {
			message: 'layout manager: compileSystemLayout needs an id and a source'
		});
}

/** Runs a compilation that fails after « Install for all users » on row a. */
function failedCompile(io) {
	const hostState = state({ index: { layouts: [entry('a')] } });
	const page = loadLayoutManager({ globals: { LayoutSourceIO: io } });
	page.context.initData({ strings: STRINGS, state: hostState });
	button(page, 'a', 'install_system').click();
	posted(page);
	page.context.compileSystemLayout({ id: 'a', source: 'toml' });
	assert.deepEqual(posted(page), [], 'nothing reaches the host');
	assert.ok(
		buttons(page, 'a').every((el) => !el.disabled),
		'the row is released'
	);
	const result = page.byId.get('result');
	assert.equal(result.hidden, false);
	assert.equal(
		result.textContent,
		tr('layout_manager.result_failed', 'a', raw('layout_manager.failure_compile'))
	);
	assert.equal(hostState.result, undefined, "the host's state object is left alone");
	assert.equal(page.errors.length, 1);
	assert.equal(page.errors[0][0], 'layout manager: a cannot be built for Windows');
	return { detail: result.title, error: page.errors[0][1] };
}

{
	const io = compiler({ parsed: { ok: false, error: { code: 'bad_key', path: 'keys.q' } } });
	const { detail, error } = failedCompile(io);
	assert.equal(detail, 'bad_key: keys.q');
	assert.deepEqual(
		[error.message, error.code, error.path],
		['bad_key: keys.q', 'bad_key', 'keys.q']
	);
	assert.deepEqual(plain(io.calls), [['parse', 'toml']]);
}
{
	const thrown = [
		[Object.assign(new Error('long text'), { code: 'c', path: 'p' }), 'c: p'],
		[new Error('boom'), 'boom'],
		[{ code: 5, message: 'numbered' }, 'numbered'],
		[null, 'null'],
		[undefined, 'undefined']
	];
	for (const [value, expected] of thrown) {
		const io = compiler({
			build: () => {
				throw value;
			}
		});
		assert.equal(failedCompile(io).detail, expected);
	}
}

console.log('layout manager images: all checks passed');

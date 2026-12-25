// tools/test/analyzer-formats/fingering_editor.store.test.cjs

/**
 * ==============================================================================
 * MODULE: Fingering Profiles Storage Tests
 * DESCRIPTION:
 * What fingering_editor.js promises of the saved hand: one checked profile per
 * keyboard, kept by the host or the browser, followed across pages, told to
 * the page's listeners and undo history, and refused out loud when invalid.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { page, tick, EN, KEY } = require('./fingering_editor.page.cjs');

/** A stored set giving the right index the key KeyT on a board. */
const saved = (keyboard = 'iso', fingers = { KeyT: 'ri' }) => ({
	version: 2,
	profiles: { [keyboard]: { id: 'custom', name: '', fingers, home: {} } }
});

const invalid = (code, values = {}) =>
	EN['layout_analysis.fingering.invalid'].replace(
		'{reason}',
		EN[`layout_analysis.error.${code}`].replace(/\{(\w+)\}/g, (_, name) => values[name])
	);

// ===============================
// ======= 1/ The API ============
// ===============================

function publicApi() {
	const p = page();
	const F = p.FINGERING;
	assert.equal(F.current('iso'), null);
	assert.equal(F.snapshot(), null);
	for (const bad of [undefined, 'nothing', ['iso'], 3])
		assert.throws(() => F.current(bad), /current\(\) needs a keyboard/);
	assert.throws(() => F.onChange('x'), /onChange needs a function/);
	assert.throws(() => F.onEdit(), /onEdit needs a function/);
}

// ===============================
// ======= 2/ Restoring ==========
// ===============================

function restoring() {
	const p = page();
	const F = p.FINGERING;
	const changed = [];
	const edits = [];
	F.onChange((keyboard) => changed.push(keyboard));
	F.onEdit((edit) => edits.push(edit));
	const set = saved('ansi');
	F.restore(set);
	assert.deepEqual(F.current('ansi').fingers, { KeyT: 'ri' });
	assert.equal(F.current('iso'), null, 'each keyboard its own');
	assert.deepEqual(F.snapshot(), set);
	assert.deepEqual(p.kept(), set, 'kept');
	assert.deepEqual(changed, [null], 'every keyboard may have changed');
	assert.deepEqual(edits, [], 'a restore is no new edit');
	const copy = F.snapshot();
	copy.profiles.ansi.fingers.KeyT = 'lp';
	assert.equal(F.current('ansi').fingers.KeyT, 'ri', 'a snapshot is a copy');
	for (const nothing of [null, undefined]) {
		F.restore(set);
		F.restore(nothing);
		assert.equal(F.current('ansi'), null);
		assert.equal(F.snapshot(), null);
		assert.equal(p.storage.values.has(KEY), false, 'defaults keep nothing');
	}
	F.restore(set);
	for (const bad of [
		{},
		'text',
		7,
		{ version: 1, profiles: {} },
		{ version: 2 },
		{ version: 2, profiles: null },
		{ version: 2, profiles: 5 }
	])
		assert.throws(
			() => F.restore(bad),
			(error) => error.name === 'AnalysisError' && error.code === 'fingering_not_object',
			JSON.stringify(bad)
		);
	assert.throws(() => F.restore(saved('nothing')), /unknown keyboard nothing/);
	assert.throws(
		() => F.restore({ version: 2, profiles: { nothing: 'junk' } }),
		/unknown keyboard nothing/,
		'the keyboard is named before its profile is read'
	);
	assert.throws(
		() => F.restore(saved('iso', { KeyF: 'lp' })),
		(error) => error.code === 'home_key_other_finger',
		'the keyboard refuses it'
	);
	assert.deepEqual(F.snapshot(), set, 'a refused set leaves the profiles');
}

// ===============================
// ======= 3/ At start ===========
// ===============================

function startFromStorage() {
	const p = page({ saved: JSON.stringify(saved()) });
	assert.deepEqual(p.FINGERING.current('iso').fingers, { KeyT: 'ri' });
}

function emptyStorage() {
	for (const text of [undefined, '', 'not json']) {
		const p = page({ saved: text });
		assert.equal(p.FINGERING.current('iso'), null, text);
		assert.equal(p.editor().status.textContent, '');
	}
}

function startOnceRead() {
	const p = page({ loading: true, saved: JSON.stringify(saved()) });
	assert.equal(p.FINGERING.current('iso'), null, 'once the page is read');
	p.document.dispatchEvent({ type: 'DOMContentLoaded' });
	assert.deepEqual(p.FINGERING.current('iso').fingers, { KeyT: 'ri' });
}

function startRefusal() {
	// A mounted editor hears what the start refuses.
	const p = page({ loading: true, saved: JSON.stringify({ version: 1 }) });
	const shown = p.editor();
	p.document.dispatchEvent({ type: 'DOMContentLoaded' });
	assert.equal(shown.status.textContent, invalid('fingering_not_object'));
	assert.equal(shown.status.className, 'la-error');
	assert.equal(p.FINGERING.current('iso'), null);
}

// ===============================
// ======= 4/ Other pages ========
// ===============================

function otherPages() {
	const p = page();
	const F = p.FINGERING;
	const edits = [];
	const changed = [];
	F.onEdit((edit) => edits.push(edit));
	const shown = p.editor();
	const other = p.editor();
	F.onChange((keyboard) => changed.push(keyboard));
	p.storage.values.set(KEY, JSON.stringify(saved()));
	p.storageEvent('something else');
	assert.equal(F.current('iso'), null);
	p.storageEvent();
	assert.deepEqual(F.current('iso').fingers, { KeyT: 'ri' });
	assert.deepEqual(changed, [null]);
	assert.deepEqual(edits, [], 'a load is no edit');
	assert.equal(shown.status.textContent, EN['layout_analysis.fingering.custom']);
	p.storage.values.set(KEY, '{"version":9}');
	p.storageEvent();
	for (const editor of [shown, other]) {
		assert.equal(editor.status.textContent, invalid('fingering_not_object'));
		assert.equal(editor.status.className, 'la-error');
	}
	assert.deepEqual(F.current('iso').fingers, { KeyT: 'ri' }, 'the old one stays');
}

function refusingStorage() {
	// A private window or a full quota: nothing is read or kept, nothing fails.
	const p = page();
	p.storage.refuses = true;
	p.FINGERING.restore(saved());
	assert.deepEqual(p.FINGERING.current('iso').fingers, { KeyT: 'ri' });
	p.storageEvent();
	assert.equal(p.FINGERING.current('iso'), null);
	p.FINGERING.restore(null);
}

// ===============================
// ======= 5/ A host =============
// ===============================

async function loadingHost() {
	const writes = [];
	const host = {
		loadProfile: () => Promise.resolve(saved()),
		saveProfile: (value) => {
			writes.push(JSON.parse(JSON.stringify(value)));
			return Promise.resolve();
		}
	};
	const p = page({ host, saved: JSON.stringify(saved('ansi')) });
	const edits = [];
	p.FINGERING.onEdit((edit) => edits.push(edit));
	const shown = p.editor();
	await tick();
	assert.deepEqual(p.FINGERING.current('iso').fingers, { KeyT: 'ri' });
	assert.equal(p.FINGERING.current('ansi'), null, 'the host’s, not the browser’s');
	assert.deepEqual(writes, [], 'loading writes nothing back');
	assert.deepEqual(edits, []);
	p.FINGERING.restore(null);
	assert.deepEqual(writes, [null]);
	assert.equal(p.kept().profiles.ansi.fingers.KeyT, 'ri', 'the browser’s storage is left alone');
	p.storage.values.set(KEY, JSON.stringify(saved('jis')));
	p.storageEvent();
	assert.equal(p.FINGERING.current('jis'), null, 'a host keeps it: no browser storage followed');
	assert.equal(shown.status.textContent, '');
}

async function hostLoadOutcomes() {
	for (const [loaded, words, kind] of [
		[Promise.resolve(undefined), '', 'la-muted'],
		[Promise.resolve({ version: 0 }), invalid('fingering_not_object'), 'la-error'],
		['fails', EN['layout_analysis.fingering.load_failed'], 'la-error']
	]) {
		const p = page({
			host: {
				loadProfile: () => (loaded === 'fails' ? Promise.reject(new Error('disk')) : loaded)
			}
		});
		const shown = p.editor();
		await tick();
		assert.equal(shown.status.textContent, words);
		if (words) assert.equal(shown.status.className, kind);
		assert.equal(p.FINGERING.current('iso'), null);
	}
}

async function saveOnlyHost() {
	// A host that only saves leaves the loading to the browser's storage.
	let writes = 0;
	const p = page({
		host: {
			saveProfile: () => {
				writes++;
				return Promise.reject(new Error('full'));
			}
		},
		saved: JSON.stringify(saved())
	});
	assert.deepEqual(p.FINGERING.current('iso').fingers, { KeyT: 'ri' });
	assert.equal(writes, 0, 'loading writes nothing back');
	const shown = p.editor();
	p.FINGERING.restore(saved('ansi'));
	await tick();
	assert.equal(shown.status.textContent, EN['layout_analysis.fingering.save_failed']);
	assert.equal(shown.status.className, 'la-error');
	assert.deepEqual(p.kept(), saved(), 'the host was asked, not the browser');
}

async function loadOnlyHost() {
	// A host that only loads keeps in the browser.
	const p = page({ host: { loadProfile: () => Promise.resolve(null) } });
	await tick();
	p.FINGERING.restore(saved());
	assert.deepEqual(p.kept(), saved());
}

module.exports = async () => {
	publicApi();
	restoring();
	startFromStorage();
	emptyStorage();
	startOnceRead();
	startRefusal();
	otherPages();
	refusingStorage();
	await loadingHost();
	await hostLoadOutcomes();
	await saveOnlyHost();
	await loadOnlyHost();
};

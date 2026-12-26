// tools/test/test-mutation-metrics-data-publication.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Publication And Scope
 * DESCRIPTION:
 * Publishes host snapshots to the real page and reads the applications, the
 * period, the freshness banner and the reads that follow.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { TODAY, typingPage, item } = require('./support/metrics-data-page.cjs');

let passed = 0;
let failed = 0;

function test(name, callback) {
	try {
		callback();
		passed++;
		console.log(`ok ${name}`);
	} catch (error) {
		failed++;
		console.error(`FAIL ${name}: ${error.message}`);
	}
}

const manifest = (...apps) => ({
	'2026-09-02': Object.fromEntries(apps.map((app) => [app, { chars: 1 }]))
});
const snapshot = (...apps) => ({
	manifest: manifest(...apps),
	app_icons: {},
	kc_layout: {}
});
const prefetch = { historical: { c: { z: item(4) } }, today: {} };
const apps = (page) => Array.from(page.state.available_apps);
const selected = (page) => Array.from(page.state.selected_apps).sort();

/** A page whose banner records what it was asked to show. */
function withBanner() {
	const page = typingPage();
	const shown = [];
	const incomplete = [];
	page.context.metrics_freshness = {
		show(freshness, revision) {
			shown.push([freshness, revision]);
			return freshness.state !== 'refused';
		},
		mark_incomplete(part, value) {
			incomplete.push([part, value]);
		}
	};
	return { page, shown, incomplete };
}

test('a publication without a sound revision is refused and changes nothing', () => {
	const page = typingPage();
	const publish = page.context.publishTypingMetricsData;
	const bad = [
		undefined,
		null,
		3,
		'1',
		[],
		{},
		{ manifest_revision: -1 },
		{ manifest_revision: 1.5 },
		{ manifest_revision: Number.MAX_SAFE_INTEGER + 1 },
		{ manifest_revision: 0, assets_revision: -1 },
		{ manifest_revision: 0, assets_revision: null }
	];
	for (const metadata of bad) {
		assert.throws(
			() => publish(snapshot('Refused'), metadata),
			(error) => error.name === 'TypeError' && /component revisions/.test(error.message),
			JSON.stringify(metadata)
		);
	}
	assert.deepEqual(apps(page), []);
	assert.equal(publish(snapshot('First'), { manifest_revision: 0, assets_revision: 0 }), true);
	assert.deepEqual(apps(page), ['First']);
});

test('an array carrying revision fields is not publication metadata', () => {
	const page = typingPage();
	const metadata = Object.assign([], { manifest_revision: 1 });
	assert.throws(
		() => page.context.publishTypingMetricsData(snapshot('Refused'), metadata),
		/revision/
	);
	assert.deepEqual(apps(page), []);
});

test('a publication with a missing or wrong map is refused', () => {
	const page = typingPage();
	const publish = page.context.publishTypingMetricsData;
	const both = { manifest_revision: 1, assets_revision: 1 };
	const bad = [
		undefined,
		null,
		{},
		{ ...snapshot('A'), manifest: null },
		{ ...snapshot('A'), manifest: 'text' },
		{ ...snapshot('A'), manifest: ['x'] },
		{ ...snapshot('A'), app_icons: undefined },
		{ ...snapshot('A'), app_icons: null },
		{ ...snapshot('A'), app_icons: ['x'] },
		{ ...snapshot('A'), kc_layout: undefined },
		{ ...snapshot('A'), kc_layout: 4 }
	];
	for (const payload of bad) {
		assert.throws(
			() => publish(payload, both),
			(error) => error.name === 'TypeError' && /maps/.test(error.message),
			JSON.stringify(payload)
		);
	}
	assert.deepEqual(apps(page), []);
});

test('a manifest alone needs no icons or layout, and empty Lua arrays are empty maps', () => {
	const page = typingPage();
	assert.equal(
		page.context.publishTypingMetricsData(
			{ manifest: manifest('Alone') },
			{ manifest_revision: 1 }
		),
		true
	);
	assert.deepEqual(apps(page), ['Alone']);
	assert.equal(
		page.context.publishTypingMetricsData(
			{ manifest: [], app_icons: [], kc_layout: [] },
			{ manifest_revision: 2, assets_revision: 2 }
		),
		true
	);
	assert.deepEqual(apps(page), []);
});

test('only a newer part of a publication is applied', () => {
	const page = typingPage();
	const publish = page.context.publishTypingMetricsData;
	const icons = (name) => ({ ...snapshot(name), app_icons: { [name]: 'icon' } });
	assert.equal(publish(icons('Newest'), { manifest_revision: 5, assets_revision: 5 }), true);
	assert.equal(publish(icons('Same'), { manifest_revision: 5, assets_revision: 5 }), false);
	assert.equal(publish(icons('Older'), { manifest_revision: 4, assets_revision: 4 }), false);
	assert.deepEqual(apps(page), ['Newest']);
	assert.deepEqual(Object.keys(page.context.app_icons), ['Newest']);
	// Newer assets alone: the icons change, the figures stay.
	let rendered = 0;
	page.context.render_current_tab = () => rendered++;
	assert.equal(publish(icons('Icons'), { manifest_revision: 5, assets_revision: 6 }), true);
	assert.deepEqual(apps(page), ['Newest']);
	assert.deepEqual(Object.keys(page.context.app_icons), ['Icons']);
	assert.equal(rendered, 1);
	assert.equal(publish(icons('Stale'), { manifest_revision: 2, assets_revision: 2 }), false);
	assert.equal(rendered, 1, 'nothing newer draws nothing');
});

test('the first assets of a page are applied whatever their revision', () => {
	const page = typingPage();
	page.context.publishTypingMetricsData(
		{ ...snapshot('A'), app_icons: { A: 'icon' } },
		{ manifest_revision: 0, assets_revision: 0 }
	);
	assert.deepEqual(Object.keys(page.context.app_icons), ['A']);
});

test('a publication without a prefetch leaves none waiting', () => {
	const page = typingPage();
	page.publish(manifest('a'));
	page.context.publishTypingMetricsData(snapshot('b'), { manifest_revision: 7 });
	assert.equal(page.context._prefetch_data, null);
});

test('the first publication fills the speed card even without a prefetch', () => {
	const page = typingPage();
	page.context.publishTypingMetricsData(
		{ manifest: { '2026-09-02': { a: { chars: 1200 } } } },
		{ manifest_revision: 1 }
	);
	assert.match(page.text('global_details'), /^1 200 /);
});

test('a manifest refreshed by the host updates the cards without a new read', () => {
	const page = typingPage();
	page.publish(manifest('a'), prefetch);
	page.context.metrics_manifest = { '2026-09-03': { a: { chars: 1500 }, b: { chars: 0 } } };
	page.context.refresh_manifest_projection();
	assert.deepEqual(apps(page), ['a', 'b']);
	assert.match(page.text('global_details'), /^1 500 /);
	assert.equal(page.element('app_filter_btn').innerText, page.context._t('ui_typing.apps_all'));
	assert.equal(page.state.range_request_sequence, 1);
});

test('a refreshed manifest rewrites the application button', () => {
	const page = typingPage();
	page.publish(manifest('a'));
	page.apps('a');
	page.context.metrics_manifest = manifest('a', 'b');
	page.context.refresh_manifest_projection();
	const caption = page.context._t('ui_typing.apps_some').replace('{n}', 1).replace('{total}', 2);
	assert.equal(page.element('app_filter_btn').innerText, caption);
});

test('choices made before the first publication keep their applications', () => {
	for (const [mode, chosen] of [
		['none', []],
		['subset', ['a']]
	]) {
		const page = typingPage();
		page.state.app_selection_mode = mode;
		page.state.selected_apps = new Set(chosen);
		page.publish(manifest('a', 'b'));
		assert.deepEqual(selected(page), chosen, mode);
		assert.equal(page.state.app_selection_mode, mode);
	}
});

test('the freshness banner follows the publication that carries it', () => {
	const { page, shown, incomplete } = withBanner();
	page.context.publishTypingMetricsData(snapshot('A'), {
		manifest_revision: 3,
		assets_revision: 1
	});
	assert.equal(shown.length, 0, 'a publication without a freshness leaves the banner alone');
	assert.deepEqual(incomplete, [['manifest', false]]);
	page.context.publishTypingMetricsData(
		{ ...snapshot('B'), manifest_incomplete: true },
		{ manifest_revision: 4, freshness: { state: 'stale' } }
	);
	assert.deepEqual(shown, [[{ state: 'stale' }, 4]]);
	assert.deepEqual(incomplete.at(-1), ['manifest', true]);
});

test('a freshness state without data is shown, and says whether it applied', () => {
	const { page, shown } = withBanner();
	assert.equal(page.context.setTypingMetricsFreshness({ state: 'loading' }, 2), true);
	assert.equal(page.context.setTypingMetricsFreshness({ state: 'refused' }, 3), false);
	assert.equal(shown.length, 2);
	page.context.metrics_freshness = undefined;
	assert.equal(page.context.setTypingMetricsFreshness({ state: 'loading' }, 4), false);
	// A publication still applies on a page without the banner.
	assert.equal(
		page.context.publishTypingMetricsData(
			{ ...snapshot('C'), manifest_incomplete: true },
			{ manifest_revision: 9, freshness: { state: 'stale' } }
		),
		true
	);
	assert.deepEqual(apps(page), ['C']);
});

test('the application list names each application once, sorted, without system rows', () => {
	const page = typingPage();
	page.publish({
		'2026-09-02': {
			zed: { chars: 1 },
			Éditeur: { chars: 1 },
			abc: { chars: 1 },
			_sys: { locked_ms: 1 },
			_system: { locked_ms: 1 },
			Unknown: { chars: 1 }
		},
		'2026-09-01': { '~__proto__': { chars: 1 }, abc: { chars: 1 } }
	});
	assert.deepEqual(apps(page), ['__proto__', 'abc', 'Éditeur', 'zed']);
	assert.deepEqual(selected(page), ['__proto__', 'abc', 'zed', 'Éditeur']);
	assert.equal(page.state.app_selection_mode, 'all');
	assert.deepEqual(Array.from(page.state.manifest_dates_sorted), ['2026-09-01', '2026-09-02']);
	assert.equal(page.element('app_filter_btn').innerText, page.context._t('ui_typing.apps_all'));
});

test('a new application joins « all », never a chosen set or « none »', () => {
	for (const [mode, chosen, expected] of [
		['all', ['a'], ['a', 'b', 'c']],
		['subset', ['a'], ['a']],
		['none', [], []]
	]) {
		const page = typingPage();
		page.publish(manifest('a', 'b'));
		page.state.app_selection_mode = mode;
		page.state.selected_apps = new Set(chosen);
		page.publish(manifest('a', 'b', 'c'));
		assert.deepEqual(selected(page), expected, mode);
		assert.equal(page.state.app_selection_mode, mode);
	}
});

test('a chosen set whose applications all left the history selects nothing', () => {
	const page = typingPage();
	page.publish(manifest('a', 'b'));
	page.apps('b');
	page.publish(manifest('a'));
	assert.deepEqual(selected(page), []);
	assert.equal(page.state.app_selection_mode, 'none');
	assert.equal(page.element('app_filter_btn').innerText, page.context._t('ui_typing.apps_none'));
});

test('the empty period fields take the first stored day and today', () => {
	const page = typingPage();
	page.publish({
		'2026-08-03': { a: { chars: 1 } },
		'2026-08-01': { a: { chars: 1 } }
	});
	assert.equal(page.element('date_start').value, '2026-08-01');
	assert.equal(page.element('date_end').value, TODAY);
});

test('a period field the user already filled is kept', () => {
	for (const [start, end] of [
		['2026-08-02', ''],
		['', '2026-08-20'],
		['2026-08-02', '2026-08-20']
	]) {
		const page = typingPage();
		page.period(start, end);
		page.publish({ '2026-08-01': { a: { chars: 1 } } });
		assert.equal(page.element('date_start').value, start || '2026-08-01');
		assert.equal(page.element('date_end').value, end || TODAY);
	}
});

test('the first publication asks for the range and shows the prefetched tables at once', () => {
	const page = typingPage();
	page.publish(manifest('a'), prefetch);
	assert.equal(page.state.did_apply_initial_reset, true);
	assert.equal(page.context._prefetch_data, null);
	assert.equal(page.state.data.c.z.count, 4);
	assert.equal(page.state.loading_data, false, 'the prefetch answered the request');
	assert.equal(page.state.range_request_sequence, 1);
});

test('a period or application chosen before the first reply keeps its own read', () => {
	const choices = {
		'a filtered request already sent': (page) => (page.state.range_request_sequence = 1),
		'no application': (page) => (page.state.app_selection_mode = 'none'),
		'a chosen application': (page) => {
			page.state.app_selection_mode = 'subset';
			page.state.selected_apps = new Set(['a']);
		},
		'a first day typed': (page) => page.period('2026-09-01', ''),
		'a last day typed': (page) => page.period('', '2026-09-03')
	};
	for (const [name, choose] of Object.entries(choices)) {
		const page = typingPage();
		choose(page);
		page.publish(manifest('a'), prefetch);
		assert.equal(page.state.data.c.z, undefined, name);
		assert.equal(page.state.loading_data, true, name);
		assert.equal(page.context._prefetch_data, null, name);
	}
});

test('a prefetch never lands while a reset is purging the cache', () => {
	const page = typingPage();
	page.state.active_cache_reset_id = 3;
	page.publish(manifest('a'), prefetch);
	assert.equal(page.state.data.c.z, undefined);
});

test('a later publication recomputes the cards and reads the range again', () => {
	const page = typingPage();
	page.publish(manifest('a'), prefetch);
	assert.equal(page.polled(), null, 'the answered request is not sent');
	page.publish({ '2026-09-02': { a: { chars: 1200 } } });
	assert.match(page.text('global_details'), /^1 200 /);
	const request = page.polled();
	assert.deepEqual(request.apps, ['a']);
	assert.equal(request.request_id, 2);
});

test('the page reads again when it comes back to the foreground', () => {
	const page = typingPage();
	let bound;
	page.context.addEventListener = (name, callback) => {
		if (name === 'focus') bound = callback;
	};
	page.publish(manifest('a'), prefetch);
	assert.equal(typeof bound, 'function');
	bound();
	assert.equal(page.polled().request_id, 2);
});

console.log(`typing metrics publication and scope: ${passed} passed, ${failed} failed`);
process.exitCode = failed ? 1 : 0;

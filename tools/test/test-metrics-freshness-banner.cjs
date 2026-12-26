// tools/test/test-metrics-freshness-banner.cjs

/**
 * ==============================================================================
 * MODULE: Metrics Freshness Banner Guard
 * DESCRIPTION:
 * Executes the real _shared/ui/metrics_freshness.js and asserts how the typing
 * dashboard labels data that is not current.
 *
 * ROOT CAUSE ENCODED:
 * The macOS typing dashboard took about ten seconds to show anything because
 * it projected all of history before painting. It now paints the last saved
 * snapshot at once; that snapshot can be hours or days old, so it must say
 * when it was computed and that an update is running, a first open must say
 * that data is loading, and a failed update must keep the snapshot's date
 * visible instead of leaving a permanent "updating" notice. A delayed older
 * state must never cover a newer one.
 *
 * A failed SQLite read used to make the typing dashboard refuse the whole
 * history. Hosts now show the partial counts, flagged per part (manifest,
 * n-gram range), and the banner must say the history is incomplete until both
 * parts arrive complete again.
 *
 * The banner built its text once: a locale the Windows host injects after the
 * first publication left it on its raw keys until the next state (MET-15).
 * ==============================================================================
 */

'use strict';
const repoPaths = require('../lib/repo-paths.cjs');

const { fillCatalogue } = require('../lib/product/products.cjs');

const fs = require('fs');
const vm = require('vm');
const p = require('path');

const ROOT = p.resolve(__dirname, '..', '..');
const UI = p.join(ROOT, repoPaths.rel('lab.ui'));
const REL = repoPaths.rel('lab.ui', 'metrics_freshness.js');
const LOCALES = p.join(ROOT, repoPaths.rel('i18n', 'data/locales'));

const errors = [];

function check(condition, message) {
	if (!condition) errors.push(message);
}

function load_api() {
	const file = p.join(ROOT, REL);
	const context = vm.createContext({ window: {} });
	// Loaded under its file name, so the mutation lane can follow it.
	vm.runInContext(fs.readFileSync(file, 'utf8'), context, { filename: file });
	return context.window.metrics_freshness;
}

const api = load_api();
check(
	api && typeof api.describe_freshness === 'function',
	`${REL}: must expose describe_freshness`
);

const en = fillCatalogue(JSON.parse(fs.readFileSync(p.join(LOCALES, 'en.json'), 'utf8')));
const fr = fillCatalogue(JSON.parse(fs.readFileSync(p.join(LOCALES, 'fr.json'), 'utf8')));
// 2026-09-29 14:05 local time
const AT = new Date(2026, 8, 29, 14, 5).getTime();

if (api) {
	// ── 1. A cached snapshot names when it was computed ─────────────────────
	const stale = api.describe_freshness({ state: 'stale', generated_at: AT }, fr, 'fr');
	check(stale.visible && !stale.failed, `${REL}: a stale snapshot must be labelled`);
	check(
		/^Données du 29 septembre 2026/.test(stale.text) && stale.text.includes('mise à jour en cours'),
		`${REL}: the French label must read « Données du <date> — mise à jour en cours… », got "${stale.text}"`
	);
	check(stale.text.includes('14:05'), `${REL}: the label must carry the time, got "${stale.text}"`);
	check(!stale.text.includes('{date}'), `${REL}: the placeholder must be filled`);

	// Any instant after the epoch is a date, and no publication is older than none.
	const dawn = api.describe_freshness({ state: 'stale', generated_at: 1 }, en, 'en');
	check(dawn.visible, `${REL}: an instant after the epoch is a date`);

	// ── 2. First open and failures ──────────────────────────────────────────
	const loading = api.describe_freshness({ state: 'loading' }, en, 'en');
	check(
		loading.visible && loading.text === en['ui_metrics_freshness.loading'],
		`${REL}: a first open without a snapshot must show the loading notice`
	);
	const failed = api.describe_freshness({ state: 'failed', generated_at: AT }, en, 'en');
	check(
		failed.visible && failed.failed && failed.text.includes('September 29, 2026'),
		`${REL}: a failed update must keep the snapshot's date visible, got "${failed.text}"`
	);
	const failed_empty = api.describe_freshness({ state: 'failed' }, en, 'en');
	check(
		failed_empty.failed && failed_empty.text === en['ui_metrics_freshness.failed_empty'],
		`${REL}: a failed first load must say so`
	);
	check(
		!api.describe_freshness({ state: 'fresh' }, en, 'en').visible,
		`${REL}: fresh data hides the banner`
	);
	check(
		!api.describe_freshness({ state: 'stale' }, en, 'en').visible,
		`${REL}: a stale state without a date is not shown as dated data`
	);
}

// ── 2b. Incomplete reads are labelled until every part is complete ─────────
if (api) {
	check(typeof api.describe_incomplete === 'function', `${REL}: must expose describe_incomplete`);
	if (typeof api.describe_incomplete === 'function') {
		check(
			api.describe_incomplete({ manifest: true, range: false }, fr) ===
				fr['ui_metrics_freshness.incomplete'],
			`${REL}: an incomplete manifest must show the incomplete-history notice`
		);
		check(
			api.describe_incomplete({ manifest: false, range: true }, en) ===
				en['ui_metrics_freshness.incomplete'],
			`${REL}: an incomplete n-gram range must show the incomplete-history notice`
		);
		check(
			api.describe_incomplete({ manifest: false, range: false }, en) === '',
			`${REL}: complete data shows no incomplete notice`
		);
	}
}

// ── 2c. A locale that lands after the state rewords the banner (MET-15) ────
{
	const { loadBanner } = require('./support/banner-dom.cjs');
	const page = loadBanner(p.join(ROOT, REL));
	check(
		page.window.metrics_freshness.show({ state: 'loading' }, -2) === false,
		`${REL}: a revision no host publishes must be refused`
	);
	page.window.metrics_freshness.show({ state: 'stale', generated_at: AT }, 1);
	page.window.metrics_freshness.mark_incomplete('range', true);
	const banner = page.body.children.find((child) => child.id === 'metrics_freshness_banner');
	check(Boolean(banner), `${REL}: the banner is on the page`);
	page.applyLocale(fr, 'fr');
	const text = banner ? banner.textContent : '';
	check(
		/^Données du 29 septembre 2026/.test(text) &&
			text.includes(fr['ui_metrics_freshness.incomplete']),
		`${REL}: the banner must reword itself when the locale lands after the state, got "${text}"`
	);
	check(!text.includes('ui_metrics_freshness.'), `${REL}: no raw key once the locale landed`);
}

// ── 3. The typing dashboard routes every host state through the banner ─────
const html = fs.readFileSync(p.join(UI, 'metrics_typing', 'index.html'), 'utf8');
check(
	html.indexOf('<script src="../metrics_freshness.js"></script>') > 0 &&
		html.indexOf('<script src="../metrics_freshness.js"></script>') <
			html.indexOf('<script src="data.js"></script>'),
	'metrics_typing/index.html: must load the freshness banner before data.js'
);
const data = fs.readFileSync(p.join(UI, 'metrics_typing', 'data.js'), 'utf8');
check(
	/window\.metrics_freshness\.show\(metadata\.freshness, metadata\.manifest_revision\)/.test(data),
	'metrics_typing/data.js: publications must apply their freshness with their revision'
);
check(
	/window\.setTypingMetricsFreshness = function \(freshness, revision\)/.test(data),
	'metrics_typing/data.js: the host needs a data-less freshness entry point'
);
check(
	/mark_incomplete_read\('manifest', payload\.manifest_incomplete === true\)/.test(data) &&
		/mark_incomplete_read\('range', payload\.incomplete === true\)/.test(data),
	'metrics_typing/data.js: macOS publications and range replies must forward their incomplete flags'
);
check(
	/blob\.metrics_manifest_incomplete === true/.test(html) &&
		/incomplete: next_historical_incomplete \|\| incoming\.incomplete === true/.test(html),
	'metrics_typing/index.html: Windows and Linux blobs must forward their incomplete flags'
);

// ── 3b. The apps dashboard labels an incomplete Windows read too ───────────
const apps_html = fs.readFileSync(p.join(UI, 'metrics_apps', 'index.html'), 'utf8');
check(
	apps_html.indexOf('<script src="../metrics_freshness.js"></script>') > 0 &&
		apps_html.indexOf('<script src="../metrics_freshness.js"></script>') <
			apps_html.indexOf('<script src="main.js"></script>'),
	'metrics_apps/index.html: must load the freshness banner before main.js'
);
check(
	/mark_incomplete\(\s*'manifest',\s*blob\.metrics_manifest_incomplete === true\s*\)/.test(
		apps_html
	),
	'metrics_apps/index.html: a prefetch blob must forward its metrics_manifest_incomplete flag'
);

// ── 4. Every locale carries the strings and their placeholders ─────────────
for (const file of fs.readdirSync(LOCALES).filter((f) => f.endsWith('.json'))) {
	const strings = fillCatalogue(JSON.parse(fs.readFileSync(p.join(LOCALES, file), 'utf8')));
	const placeholders = {
		'ui_metrics_freshness.stale': ['{date}'],
		'ui_metrics_freshness.loading': [],
		'ui_metrics_freshness.failed': ['{date}'],
		'ui_metrics_freshness.failed_empty': [],
		'ui_metrics_freshness.incomplete': []
	};
	for (const [key, needed] of Object.entries(placeholders)) {
		const text = strings[key];
		check(
			typeof text === 'string' && text !== '' && needed.every((n) => text.includes(n)),
			`${file}: ${key} must exist with ${needed.join(' ') || 'text'}`
		);
	}
}

if (errors.length) {
	for (const e of errors) console.error('  ✗ ' + e);
	console.error(`metrics freshness banner: ${errors.length} failure(s).`);
	process.exit(1);
}
console.log('metrics freshness banner: OK');

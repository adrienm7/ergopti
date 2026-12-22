// tools/test/test-onboarding-import-step.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Import Step
 * DESCRIPTION:
 * The first-run wizard offers to import from another application (maintainer
 * requirement of 2026-12-21). The offer lives in one shared page and three
 * hosts, and the dialog it asks for opens after the restart that applies the
 * setup: a link lost anywhere leaves a wizard that asks and does nothing, or
 * never asks, and no other gate would see it.
 *
 * WHAT IS CHECKED:
 * 1. The flow: on each driver platform the import is the last step, starts at
 *    No, never refuses Finish, and its answer is always in the payload.
 * 2. The step: the detected tools are named from the ids the host sends, an
 *    absent or malformed list only hides them, and a No to the hotstrings is
 *    recalled where that answer gates the imported ones.
 * 3. The hosts: each sends import_detected, reads import_now, stores the
 *    request under the one shared key, and opens the editor's import dialog
 *    once its boot is over.
 * 4. Every locale has the step's texts, with their placeholders.
 *
 * USAGE: node {tools}/test/test-onboarding-import-step.cjs
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { shared } = require('../lib/paths.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { fillCatalogue } = require('../lib/products.cjs');
const { LOCALE_COUNT } = require('./lib/locale-set.cjs');
const { loadPage } = require('./lib/onboarding-page.cjs');

const LOCALES = shared('core', 'i18n', 'data', 'locales');
const PLATFORMS = ['windows', 'macos', 'linux'];
const DRIVERS = {
	windows: 'ergoptia.windows',
	macos: 'ergoptia.macos',
	linux: 'ergoptia.linux'
};
const read = (driver, ...segments) =>
	fs.readFileSync(repoPaths.abs(DRIVERS[driver], ...segments), 'utf8');
const locale = (code) =>
	fillCatalogue(JSON.parse(fs.readFileSync(path.join(LOCALES, `${code}.json`), 'utf8')));
const EN = locale('en');
const SOURCES = JSON.parse(
	fs.readFileSync(shared('hotstrings', 'data', 'import_sources.json'), 'utf8')
).sources;
// This app's own export is no other application.
const OTHERS = SOURCES.filter((source) => source.own !== true);
const nameOf = (id) => SOURCES.find((source) => source.id === id).name;

const HOTSTRINGS_MASTER = { windows: true, macos: true, linux: false };
const isHidden = (page, id) => page.el(id).classList.contains('hidden');

/** Opens the wizard as a platform's host does. */
function openWizard(platform, extra) {
	const page = loadPage();
	page.window.initData(
		Object.assign(
			{
				locale: 'en',
				strings: EN,
				default_config_dir: '/fixture/',
				empty_config_dir: '/fixture/',
				config_dir: '',
				current: {},
				metrics_path: '/fixture/metrics',
				platform,
				capabilities: { gesture_registration: platform === 'windows' }
			},
			extra || {}
		)
	);
	page.messages.splice(0);
	return page;
}

/** Presses Next until the import step shows; returns how many steps came before it. */
function reachImport(page, onStep) {
	const steps = page.el('step-bar').children.length;
	for (let step = 0; step < steps; step++) {
		if (!isHidden(page, 'step-import')) return step;
		if (onStep) onStep(page);
		page.click('btn-next');
		const load = page.messages.find((message) => message.action === 'loadExistingConfig');
		if (load) page.window.applyCurrentValues({ request: load.request, values: {} });
	}
	throw new Error('the wizard never offers to import from another application');
}

const answers = (page) => {
	page.click('btn-next');
	const finish = page.messages.find((message) => message.action === 'finish');
	assert.ok(finish, 'the import step never refuses Finish');
	return finish.answers;
};

/** Answers the import question. */
function choose(page, yes) {
	page.el('import-yes').checked = yes;
	page.el('import-no').checked = !yes;
	page.el(yes ? 'import-yes' : 'import-no').dispatch('change');
}

// ====================================
// ======= 1/ The flow ================
// ====================================

for (const platform of PLATFORMS) {
	const page = openWizard(platform);
	const steps = page.el('step-bar').children.length;
	assert.equal(reachImport(page), steps - 1, `${platform}: the import offer is the last step`);
	assert.equal(page.el('btn-next').textContent, EN['onboarding.finish']);
	assert.equal(page.el('btn-next').disabled, false);
	assert.equal(isHidden(page, 'step-page'), true, `${platform}: no page shows behind it`);
	assert.equal(page.el('import-no').checked, true, `${platform}: the offer starts at No`);
	assert.equal(page.el('import-yes').checked, false);
	assert.equal(answers(page).import_now, false, `${platform}: skipped, the wizard just finishes`);

	const accepted = openWizard(platform);
	reachImport(accepted);
	choose(accepted, true);
	accepted.click('btn-back');
	assert.equal(isHidden(accepted, 'step-import'), true, `${platform}: Back leaves the step`);
	accepted.click('btn-next');
	assert.equal(accepted.el('import-yes').checked, true, `${platform}: the answer is kept`);
	assert.equal(answers(accepted).import_now, true);

	// A wizard opened again in the same window asks again.
	accepted.window.initData({
		locale: 'en',
		strings: EN,
		empty_config_dir: '/fixture/',
		platform,
		capabilities: { gesture_registration: false }
	});
	accepted.messages.splice(0);
	reachImport(accepted);
	assert.equal(accepted.el('import-no').checked, true, `${platform}: a fresh wizard starts at No`);
}

// ====================================
// ======= 2/ The step ================
// ====================================

const names = (page, id) => page.el(id).children.map((item) => item.textContent);
{
	const page = openWizard('linux', {
		import_detected: [
			{ id: 'kanata', path: '/srv/ana/.config/kanata' },
			{ id: 'espanso', path: '/srv/ana/.config/espanso/match' },
			{ id: 'gone', path: '/srv/ana/gone' }
		]
	});
	reachImport(page);
	assert.equal(isHidden(page, 'import-detected'), false);
	assert.deepEqual(names(page, 'import-detected-list'), [nameOf('espanso'), nameOf('kanata')]);
	assert.deepEqual(
		names(page, 'import-supported-list'),
		OTHERS.map((source) => source.name),
		'every other application of the catalogue is listed'
	);
	assert.ok(page.el('import-supported-summary').textContent.includes(String(OTHERS.length)));
	assert.ok(
		page.el('import-later').textContent.includes(EN['menu.hotstrings.import']),
		'the step names the menu row that opens the same import'
	);
}
for (const nothing of [undefined, null, [], {}, [null, { id: 7 }]]) {
	const page = openWizard('macos', { import_detected: nothing });
	reachImport(page);
	assert.equal(isHidden(page, 'import-detected'), true, 'no tool found: no empty list');
	assert.equal(answers(page).import_now, false);
}
for (const platform of PLATFORMS) {
	const declined = openWizard(platform);
	reachImport(declined);
	assert.equal(
		isHidden(declined, 'import-hotstrings-off'),
		!HOTSTRINGS_MASTER[platform],
		`${platform}: a No to the hotstrings is recalled where it gates the imported ones`
	);
	const on = openWizard(platform);
	reachImport(on, (page) => {
		if (page.el('page-title').textContent !== EN['menu.hotstrings.title']) return;
		if (isHidden(page, 'page-question')) return;
		page.el('page-yes').checked = true;
		page.el('page-yes').dispatch('change');
	});
	assert.equal(isHidden(on, 'import-hotstrings-off'), true, `${platform}: hotstrings are on`);
}

// ====================================
// ======= 3/ The hosts ===============
// ====================================

// The pending request has one Storage key, declared with the application's identifiers.
assert.match(
	fs.readFileSync(shared('onboarding', 'engine', 'import_request.lua'), 'utf8'),
	/M\.STORAGE_KEY = require\("core\.text\.engine\.identifiers"\)\.hotstring_import\.request_key/,
	'macOS and Linux store the request under the declared key'
);
assert.match(
	read('windows', 'onboarding', 'engine', 'import_request.ahk'),
	/SetFn\.Call\(Identifiers\.HotstringImport\.REQUEST_KEY, 1\)/,
	'Windows stores the request under the declared key'
);
const HOSTS = {
	windows: {
		wizard: read('windows', 'onboarding', 'ui', 'webview.ahk'),
		sends: /",import_detected:" \. ImportDetection_PayloadJson\(\)/,
		stores: /OnboardingImportRequest_AroundCommit\(Plan\["import_now"\],/,
		boot: read('windows', require(shared('core', 'text', 'data', 'identifiers.json')).app.ahk),
		opens:
			/TimerSetCallback\(OnboardingImportRequest_OpenPending\.Bind\(OpenPersonalEditorImport\)/,
		after: '_DriverReady := true'
	},
	macos: {
		wizard: read('macos', 'onboarding', 'ui', 'init.lua'),
		sends: /import_detected\s*=\s*import_detected,/,
		stores: /ImportRequest\.record\(require\("core\.fs\.adapters\.storage"\), import_now\)/,
		boot: read('macos', 'init.lua'),
		opens: /import_request"\)\.open_pending\([\s\S]{0,120}hotstring_editor"\)\.open\("import"\)/,
		after: 'local menubar = menu.start('
	},
	linux: {
		wizard: read('linux', 'onboarding', 'ui', 'bridge.lua'),
		sends:
			/import_detected = require\("hotstrings\.engine\.catalogue\.import_sources"\)\.detected\(\)/,
		stores: /ImportRequest\.record\(storage, import_now\)/,
		boot: read('linux', 'ergopti_hotstrings.lua'),
		opens:
			/import_request"\)\.open_pending\([\s\S]{0,160}bridge"\)\.open_import\(webview_manager\)/,
		after: 'webview_manager.set_daemon_state({'
	}
};
assert.deepEqual(Object.keys(HOSTS), PLATFORMS);
for (const [platform, host] of Object.entries(HOSTS)) {
	assert.match(host.wizard, host.sends, `${platform}: the host names the tools it found`);
	assert.match(host.wizard, host.stores, `${platform}: the host keeps the import answer`);
	const opening = host.boot.search(host.opens);
	assert.ok(opening > 0, `${platform}: the restarted driver opens the import`);
	assert.ok(
		opening > host.boot.indexOf(host.after) && host.boot.includes(host.after),
		`${platform}: the import opens only once the driver can show the editor`
	);
}

// ====================================
// ======= 4/ The texts ===============
// ====================================

const stepSource = ['import_step_view.js', 'import_step.js']
	.map((file) => fs.readFileSync(shared('ui', 'onboarding', file), 'utf8'))
	.join('\n');
const used = [...stepSource.matchAll(/\bt\('([\w.]+)'\)/g)].map((match) => match[1]);
assert.ok(used.length >= 9, 'the step reads its texts from the locales');
used.push('import.onboarding.open_failed');
const codes = fs
	.readdirSync(LOCALES)
	.filter((name) => name.endsWith('.json'))
	.map((name) => name.slice(0, -5));
assert.equal(codes.length, LOCALE_COUNT);
const holes = (text) => (text.match(/\{\w+\}/g) || []).sort();
for (const code of codes) {
	const strings = locale(code);
	for (const key of used) {
		assert.ok(strings[key], `${code}: ${key} is missing`);
		assert.deepEqual(holes(strings[key]), holes(EN[key]), `${code}: ${key} placeholders`);
	}
}

console.log(
	`ok - onboarding import step: ${PLATFORMS.length} platforms, ${codes.length} locales, ${used.length} texts`
);

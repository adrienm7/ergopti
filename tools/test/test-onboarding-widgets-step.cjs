// tools/test/test-onboarding-widgets-step.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Widgets Step
 * DESCRIPTION:
 * The first-run wizard shows the widgets of the desktop on a picture and offers their
 * gallery (maintainer requirement of 2026-12-31). The offer lives in one shared page
 * and three hosts, and the gallery opens after the restart that applies the setup: a
 * link lost anywhere leaves a button that does nothing, and no other gate would see it.
 *
 * WHAT IS CHECKED:
 * 1. The flow: on each driver platform the step is shown, nothing is chosen at the
 *    start, the button says its state, and the answer is always in the payload.
 * 2. The picture: the three widgets are painted with the texts of the language.
 * 3. The hosts: each stores the answer and opens the gallery once its boot is over.
 * 4. Every locale has the step's texts, with their placeholders.
 *
 * USAGE: node {tools}/test/test-onboarding-widgets-step.cjs
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { shared } = require('../lib/paths.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { openPage, locale, assertStepTexts } = require('./lib/onboarding-page.cjs');

const DRIVERS = {
	windows: 'ergoptia.windows',
	macos: 'ergoptia.macos',
	linux: 'ergoptia.linux'
};
const PLATFORMS = Object.keys(DRIVERS);
const EN = locale('en');
const FR = locale('fr');
const isHidden = (page, id) => page.el(id).classList.contains('hidden');
const read = (driver, ...segments) =>
	fs.readFileSync(repoPaths.abs(DRIVERS[driver], ...segments), 'utf8');

/** Presses Next until the step shows. */
function reach(page, id) {
	const steps = page.el('step-bar').children.length;
	for (let step = 0; step < steps; step++) {
		if (!isHidden(page, id)) return;
		page.click('btn-next');
		const load = page.messages.find((message) => message.action === 'loadExistingConfig');
		if (load) page.window.applyCurrentValues({ request: load.request, values: {} });
	}
	throw new Error(`the wizard never shows ${id}`);
}

/** Finishes the wizard from the step; returns its answers. */
function finish(page) {
	reach(page, 'step-import');
	page.click('btn-next');
	return page.messages.find((message) => message.action === 'finish').answers;
}

// ====================================
// ======= 1/ The flow ================
// ====================================

for (const platform of PLATFORMS) {
	const page = openPage(platform, EN);
	reach(page, 'step-widgets');
	assert.equal(isHidden(page, 'step-import'), true);
	const button = page.el('widgets-choose');
	assert.equal(button.getAttribute('aria-pressed'), 'false', `${platform}: nothing is chosen`);
	assert.ok(page.el('widgets-then').textContent.includes(EN['menu.widgets.title']));
	assert.equal(finish(page).widgets_now, false, `${platform}: skipped, nothing opens`);

	const accepted = openPage(platform, EN);
	reach(accepted, 'step-widgets');
	accepted.click('widgets-choose');
	assert.equal(accepted.el('widgets-choose').getAttribute('aria-pressed'), 'true');
	assert.equal(accepted.el('widgets-then').textContent, EN['onboarding.widgets.chosen']);
	accepted.click('widgets-choose');
	accepted.click('widgets-choose');
	assert.equal(finish(accepted).widgets_now, true, `${platform}: the last press is the answer`);
	assert.equal(finish(accepted).import_now, false, 'the import is another question');
}

// ====================================
// ======= 2/ The picture =============
// ====================================

{
	const page = openPage('linux', FR);
	reach(page, 'step-widgets');
	const desk = page.el('widgets-desk');
	assert.equal(desk.getAttribute('aria-label'), FR['onboarding.widgets.example']);
	assert.equal(desk.children.length, 3);
	assert.ok(desk.children.every((holder) => holder.getAttribute('aria-hidden') === 'true'));
	const said = desk.children.map((holder) => holder.textContent).join(' ');
	assert.ok(said.includes(FR['widgets.metric.speed']) && said.includes(FR['widgets.period.7']));
	const separator = FR['widgets.thousand'].slice(1, -3);
	assert.match(
		said,
		new RegExp(`(^|\\D)\\d${separator}\\d{3}(?!\\d)`),
		'thousands as French writes them'
	);
	assert.ok(!/widgets\.|\{\w+\}/.test(said), `a key or a hole is shown: ${said}`);
	page.click('btn-next');
	page.click('btn-back');
	assert.equal(page.el('widgets-desk').children.length, 3, 'the picture is painted once');
}

// ====================================
// ======= 3/ The hosts ===============
// ====================================

const identifiers = require(shared('core', 'text', 'data', 'identifiers.json'));
assert.match(
	fs.readFileSync(shared('onboarding', 'engine', 'asked_windows.lua'), 'utf8'),
	/REQUESTS = \{[^}]*widgets_request"\)/,
	'macOS and Linux store the gallery among what was asked for'
);
const HOSTS = {
	windows: {
		wizard: read('windows', 'onboarding', 'ui', 'webview.ahk'),
		stores: /OnboardingWidgetsRequest_AroundCommit\(Plan\["widgets_now"\], Commit\)/,
		boot: read('windows', identifiers.app.ahk),
		opens:
			/TimerSetCallback\(OnboardingWidgetsRequest_OpenPending\.Bind\(WidgetWindow_Open\.Bind\("gallery"\)\)/,
		after: '_DriverReady := true'
	},
	macos: {
		wizard: read('macos', 'onboarding', 'ui', 'init.lua'),
		stores: /AskedWindows\.record\(require\("core\.fs\.adapters\.storage"\), asked\)/,
		boot: read('macos', 'init.lua'),
		opens: /require\("onboarding\.ui\.asked_windows"\)\.open_gallery\(Storage\)/,
		opener: read('macos', 'onboarding', 'ui', 'asked_windows.lua'),
		through:
			/widgets_request"\)\.open_pending\([\s\S]{0,120}widgets\.ui\.window"\)\.open\("gallery"\)/,
		after: 'local menubar = menu.start('
	},
	linux: {
		wizard: read('linux', 'onboarding', 'ui', 'bridge.lua'),
		stores: /AskedWindows\.record\(storage, asked\)/,
		boot: read('linux', 'ergopti_hotstrings.lua'),
		opens:
			/widgets_request"\)\.open_pending\([\s\S]{0,120}widgets\.ui\.window"\)\.open\("gallery"\)/,
		after: 'webview_manager.set_daemon_state({'
	}
};
assert.deepEqual(Object.keys(HOSTS), PLATFORMS);
for (const [platform, host] of Object.entries(HOSTS)) {
	assert.match(host.wizard, host.stores, `${platform}: the host keeps the answer`);
	if (host.through) assert.match(host.opener, host.through, `${platform}: the page it opens`);
	const opening = host.boot.search(host.opens);
	assert.ok(
		host.boot.includes(host.after) && opening > host.boot.indexOf(host.after),
		`${platform}: the gallery opens only once the driver can show it`
	);
}

// ====================================
// ======= 4/ The texts ===============
// ====================================

const source = fs.readFileSync(shared('ui', 'onboarding', 'widgets_step.js'), 'utf8');
const used = [...source.matchAll(/\b_?t\(\s*'([\w.]+)'\s*\)/g)].map((match) => match[1]);
assert.ok(used.length >= 7, 'the step reads its texts from the locales');
const checked = assertStepTexts([...new Set(used)]);

console.log(`ok - onboarding widgets step: ${PLATFORMS.length} platforms, ${checked} locales`);

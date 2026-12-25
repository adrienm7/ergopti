// tools/test/mutation/onboarding-wizard-flow.callbacks.test.js

/**
 * ==============================================================================
 * MODULE: Onboarding Wizard Host Callback Tests
 * DESCRIPTION:
 * The wizard's folder step and every host callback: loaded values, metrics
 * path, gesture registration status and reading preferences.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import harness from './lib/onboarding-dom.cjs';

const { snap, plain, load, open, makePage, fakePrefs, toPage, answer } = harness;

/** Which steps are shown. */
const shown = (page) =>
	['language', 'config', 'page', 'import', 'practice'].filter(
		(name) => !page.hidden('step-' + name)
	);

test('the folder step draws its texts and the host folder', () => {
	const strings = {
		'dialog.config_folder.title': 'Folder',
		'dialog.config_folder.label': 'Where',
		'onboarding.config_folder.hint': 'Empty: {1} ({1})',
		'common.browse': 'Browse'
	};
	const page = open({ data: { strings, config_dir: '/mine' } });
	page.next();
	assert.equal(page.text('config-title'), 'Folder');
	assert.equal(page.text('config-desc'), 'Where');
	assert.equal(page.text('config-hint'), 'Empty: /empty/ (/empty/)');
	assert.equal(page.text('config-browse'), 'Browse');
	assert.equal(page.el('config-input').value, '/mine');
	assert.equal(page.el('config-input').placeholder, '/empty/');
});

test('the host default folder and a folder that is no text are read safely', () => {
	assert.equal(open().window.DEFAULT_CONFIG_DIR, '');
	const page = open({ data: { default_config_dir: '/def', config_dir: 7 } });
	assert.equal(page.window.DEFAULT_CONFIG_DIR, '/def');
	page.next();
	assert.equal(page.el('config-input').value, '');
});

test('typed edits survive a redraw and Browse sends the field', () => {
	const page = open();
	page.next();
	page.taken();
	page.click('config-browse');
	assert.deepEqual(page.taken(), [{ action: 'pickConfigDir', current: '' }]);
	page.el('config-input').value = '/typed ';
	page.el('config-input').fire('input');
	page.window.applyStrings({});
	assert.equal(page.el('config-input').value, '/typed ');
	page.click('config-browse');
	assert.deepEqual(page.taken(), [{ action: 'pickConfigDir', current: '/typed ' }]);
});

test('the picker sets the folder, and only a real path', () => {
	const page = open();
	page.next();
	page.window.setConfigDir('/picked');
	assert.equal(page.el('config-input').value, '/picked');
	page.window.setConfigDir('');
	page.window.setConfigDir(12);
	assert.equal(page.el('config-input').value, '/picked');
	page.window.applyStrings({});
	assert.equal(page.el('config-input').value, '/picked');
	page.elements.delete('config-input');
	page.window.setConfigDir('/late');
});

test('a step change tolerates a page without a scroller', () => {
	const page = open();
	page.elements.delete('step-scroll');
	page.next();
	assert.deepEqual(shown(page), ['config']);
});

test('leaving an unchanged folder only asks for the metrics path', () => {
	const page = open({ data: { config_dir: '/mine' } });
	page.next();
	page.taken();
	page.next();
	assert.deepEqual(page.taken(), [
		{ action: 'resolveMetricsPath', config_dir: '/mine', request: 1 }
	]);
});

test('a new folder is loaded, retried until answered, then remembered', () => {
	const page = open();
	page.next();
	page.taken();
	page.el('config-input').value = '  /new  ';
	page.next();
	assert.deepEqual(page.taken(), [
		{ action: 'loadExistingConfig', config_dir: '/new', request: 1 },
		{ action: 'resolveMetricsPath', config_dir: '/new', request: 1 }
	]);
	assert.equal(page.el('btn-next').disabled, true);
	assert.equal(page.text('btn-next'), 'common.loading');
	page.next();
	assert.deepEqual(page.taken(), []);
	assert.equal(page.el('step-bar').attrs['aria-valuenow'], '3');
	page.back();
	assert.equal(page.el('btn-next').disabled, false);
	assert.equal(page.text('btn-next'), 'onboarding.next');
	page.next();
	assert.deepEqual(page.taken(), [
		{ action: 'loadExistingConfig', config_dir: '/new', request: 2 },
		{ action: 'resolveMetricsPath', config_dir: '/new', request: 2 }
	]);
	page.window.applyCurrentValues({ request: 2, values: { hs: true } });
	assert.equal(page.el('btn-next').disabled, false);
	assert.equal(page.el('page-yes').checked, true);
	page.back();
	page.next();
	assert.deepEqual(page.taken(), [
		{ action: 'resolveMetricsPath', config_dir: '/new', request: 3 }
	]);
});

test('a new folder retires the values in force', () => {
	const page = open({ data: { current: { hs: true } } });
	page.next();
	page.el('config-input').value = '/new';
	page.next();
	assert.equal(page.el('page-yes').checked, false);
});

test('Unix paths keep their spaces only on a host that says so', () => {
	const cases = [
		[true, '/a ', '/a '],
		[true, ' rel ', 'rel'],
		['why', '/a ', '/a'],
		[false, '/a ', '/a']
	];
	for (const [literal, typed, sent] of cases) {
		const capabilities = { gesture_registration: false, literal_absolute_paths: literal };
		const page = open({ data: { capabilities } });
		page.next();
		page.el('config-input').value = typed;
		page.taken();
		page.next();
		assert.equal(page.taken()[0].config_dir, sent);
		page.back();
		page.el('config-input').value = typed;
		page.back();
		page.next();
		assert.equal(page.el('config-input').value, sent);
	}
});

test('loaded values are taken only for the pending request and folder', () => {
	const page = open();
	page.next();
	page.el('config-input').value = '/new';
	page.next();
	const values = { hs: true };
	const ignored = [
		null,
		{ request: 1 },
		{ request: 1, values: 'x' },
		{ request: 1, values: null },
		{ request: 1, values: [] },
		{ request: 0, values }
	];
	for (const payload of ignored) {
		page.window.applyCurrentValues(payload);
		assert.equal(page.el('btn-next').disabled, true, JSON.stringify(payload));
		assert.equal(page.el('page-yes').checked, false);
	}
	page.back();
	page.el('config-input').value = '/other';
	page.el('config-input').fire('input');
	page.window.applyCurrentValues({ request: 1, values });
	assert.equal(page.el('config-input').value, '/other');
	page.el('config-input').value = '/new';
	page.el('config-input').fire('input');
	page.taken();
	page.next();
	assert.equal(page.taken()[0].action, 'loadExistingConfig', 'the dropped reply loaded nothing');
	assert.equal(page.el('page-yes').checked, false);
});

test('a reply nobody waits for changes nothing', () => {
	const page = open();
	toPage(page);
	page.window.applyCurrentValues({ request: 0, values: { hs: true } });
	assert.equal(page.el('page-yes').checked, false);
});

test('a reply away from a page does not redraw the step', () => {
	const page = open();
	page.next();
	page.el('config-input').value = '/new';
	page.next();
	page.back();
	page.el('config-input').value = '/unsent';
	page.window.applyCurrentValues({ request: 1, values: {} });
	assert.equal(page.el('config-input').value, '/unsent');
});

test('the metrics path is taken from the latest request only', () => {
	const pages = [makePage('metrics', { consent: true })];
	const strings = { 'dialog.metrics.enable_warning': 'Stored in {1} ({1})' };
	const page = open({ pages, data: { strings, metrics_path: '/first' } });
	toPage(page);
	assert.equal(page.text('page-consent'), 'Stored in /first (/first)');
	for (const payload of [null, { request: 1 }, { request: 0, path: '/stale' }]) {
		page.window.setMetricsPath(payload);
		assert.equal(page.text('page-consent'), 'Stored in /first (/first)');
	}
	page.window.setMetricsPath({ request: 1, path: '/second' });
	assert.equal(page.text('page-consent'), 'Stored in /second (/second)');
});

test('a metrics path away from a page is kept without a redraw', () => {
	const pages = [makePage('metrics', { consent: true })];
	const strings = { 'dialog.metrics.enable_warning': '{1}' };
	const page = open({ pages, data: { strings, metrics_path: 4 } });
	toPage(page);
	assert.equal(page.text('page-consent'), '');
	page.back();
	page.el('config-input').value = '/unsent';
	page.window.setMetricsPath({ request: 1, path: '/late' });
	assert.equal(page.el('config-input').value, '/unsent');
});

test('the registration status says success or failure', () => {
	const page = open();
	const status = page.el('register-status');
	page.window.setGestureRegisterStatus(true);
	assert.equal(status.textContent, 'onboarding.gestures.register_success');
	assert.equal(status.className, 'register-status register-ok');
	page.window.setGestureRegisterStatus(false);
	assert.equal(status.textContent, 'onboarding.gestures.register_failed');
	assert.equal(status.className, 'register-status register-err');
	page.window.setGestureRegisterStatus(undefined);
	assert.equal(status.className, 'register-status register-err');
});

test('the registration buttons ask the host', () => {
	const page = open();
	page.click('register-auto');
	page.click('register-manual');
	assert.deepEqual(page.messages, [
		{ action: 'registerGesturesAuto' },
		{ action: 'registerGesturesManual' }
	]);
});

test('the reading lists offer the values and show the current one', () => {
	const prefs = fakePrefs({ font: 'dyslexic' });
	const strings = { 'menu.configuration.reading_font': 'Font' };
	const page = open({ prefs, data: { strings } });
	const option = (value, text) => ({ tag: 'option', value, text });
	const font = 'menu.configuration.reading_font';
	const spacing = 'menu.configuration.reading_spacing';
	assert.equal(page.text('reading-font-label'), 'Font');
	assert.equal(page.text('reading-spacing-label'), spacing);
	assert.deepEqual(snap(page.el('reading-font')).kids, [
		option('default', font + '.default'),
		option('dyslexic', font + '.dyslexic')
	]);
	assert.equal(page.el('reading-font').value, 'dyslexic');
	assert.equal(page.el('reading-spacing').value, 'default');
	page.window.applyStrings({});
	assert.equal(page.el('reading-spacing').kids.length, 2);
	assert.equal(page.el('reading-spacing').own, '');
});

test('a reading choice applies at once and is saved by the host', () => {
	const prefs = fakePrefs({ font: 'dyslexic' });
	const page = open({ prefs });
	page.el('reading-spacing').value = 'wide';
	page.el('reading-spacing').fire('change');
	assert.deepEqual(plain(prefs.received), [{ font: 'dyslexic', spacing: 'wide' }]);
	assert.deepEqual(page.taken(), [
		{ action: 'setReadingPreference', name: 'spacing', value: 'wide' }
	]);
});

test('the question radios do nothing away from a page', () => {
	const page = open();
	answer(page, true);
	assert.deepEqual(page.taken(), []);
	toPage(page);
	assert.equal(page.el('page-yes').checked, false);
});

test('a host with no configuration in force may send null', () => {
	const page = open({ data: { current: null } });
	toPage(page);
	assert.equal(page.el('page-yes').checked, false);
});

// The button is in the markup before the host answers « ready »
test('a click on the next button before initData does nothing', () => {
	const page = load();
	page.taken();
	page.el('btn-next').fire('click');
	assert.deepEqual(page.messages, []);
});

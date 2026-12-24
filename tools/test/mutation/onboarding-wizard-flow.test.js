// tools/test/mutation/onboarding-wizard-flow.test.js

/**
 * ==============================================================================
 * MODULE: Onboarding Wizard Flow Tests
 * DESCRIPTION:
 * The wizard's shell as a host drives it: initData and its refusals, the step
 * order, the footer and progress bar, the language and folder steps, and every
 * host callback.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import harness from './lib/onboarding-dom.cjs';

const { snap, plain, load, open, hostData, makePage, fakePrefs, toPage, answer, finish } = harness;

const CATALOGUE = {
	schema_version: 1,
	platforms: { linux: { pages: [], practice: {} } }
};
const PAGES = () => [
	makePage('hotstrings', {
		master: { path: 'hs', default: false },
		groups: [{ items: [{ path: 'practice.path', value: true, default: false, label: [] }] }]
	})
];

/** The classes of the dots of the step bar. */
const dots = (page) => snap(page.el('step-bar')).kids.map((dot) => dot.class);

/** Which steps are shown. */
const shown = (page) =>
	['language', 'config', 'page', 'import', 'practice'].filter(
		(name) => !page.hidden('step-' + name)
	);

test('loading announces the page to the onboarding bridge', () => {
	const page = load();
	assert.deepEqual(page.bridges, ['hsOnboarding']);
	assert.deepEqual(page.messages, [{ action: 'ready' }]);
	assert.deepEqual(page.documentListeners, {});
});

test('a page still loading announces itself once its DOM is there', () => {
	const page = load({ readyState: 'loading' });
	assert.deepEqual(page.messages, []);
	page.documentListeners.DOMContentLoaded();
	assert.deepEqual(page.messages, [{ action: 'ready' }]);
});

test('initData refuses a missing or foreign catalogue', () => {
	for (const catalogue of [undefined, { ...CATALOGUE, schema_version: 2 }]) {
		const page = load({ catalogue });
		assert.throws(() => page.window.initData(hostData()), {
			message: 'onboarding catalogue is missing or has an unsupported format'
		});
	}
});

test('initData refuses an incomplete host', () => {
	const page = load({ catalogue: CATALOGUE });
	const refuses = (data, message) =>
		assert.throws(() => page.window.initData(hostData(data)), { message });
	refuses({ platform: 'amiga' }, 'onboarding host names an unknown platform: amiga');
	const folder = 'onboarding host must name the configuration folder used for an empty input';
	refuses({ empty_config_dir: undefined }, folder);
	refuses({ empty_config_dir: 3 }, folder);
	refuses({ empty_config_dir: '  ' }, folder);
	const capability = 'onboarding host must state its gesture_registration capability';
	refuses({ capabilities: undefined }, capability);
	refuses({ capabilities: {} }, capability);
	refuses({ capabilities: { gesture_registration: 'true' } }, capability);
});

test('the first step lists the built-in languages until the host names them', () => {
	const page = open();
	const row = (code, flag, name, selected) => ({
		tag: 'button',
		type: 'button',
		class: selected ? 'lang-item selected' : 'lang-item',
		attrs: { 'aria-pressed': String(selected) },
		data: { code },
		kids: [
			{ tag: 'span', class: 'lang-flag', attrs: { 'aria-hidden': 'true' }, text: flag },
			{ tag: 'span', class: 'lang-name', text: name }
		]
	});
	assert.deepEqual(snap(page.el('lang-list')).kids, [
		row('en', '🇬🇧', 'English', true),
		row('fr', '🇫🇷', 'Français', false)
	]);
	assert.deepEqual(page.el('lang-list').kids[0].scrolled, [{ block: 'nearest' }]);
	assert.deepEqual(page.el('lang-list').kids[1].scrolled, []);
	assert.equal(page.text('language-title'), 'onboarding.welcome.heading');
	assert.deepEqual(page.locales, []);
});

test('the host languages replace the built-in ones, with a flag image', () => {
	const locales = [{ code: 'de', flag: 'D', flag_url: 'de.png', name: 'Deutsch' }];
	const page = open({ data: { locales, locale: 'de' } });
	const [row] = snap(page.el('lang-list')).kids;
	assert.equal(row.class, 'lang-item selected');
	assert.deepEqual(row.kids[0], {
		tag: 'span',
		class: 'lang-flag',
		attrs: { 'aria-hidden': 'true' },
		kids: [{ tag: 'img', class: 'lang-flag-img', src: 'de.png' }]
	});
	assert.equal(page.el('lang-list').kids[0].kids[0].kids[0].alt, '');
	assert.deepEqual(page.locales, ['de']);
});

test('an empty or non-list of languages keeps the built-in ones', () => {
	for (const locales of [[], { length: 1 }, undefined]) {
		const page = open({ data: { locales, locale: 'xx' } });
		assert.equal(page.el('lang-list').kids.length, 2);
		assert.deepEqual(
			page.el('lang-list').kids.map((row) => row.scrolled),
			[[], []]
		);
	}
});

test('choosing a language selects it, previews it and finishes with it', () => {
	const page = open();
	page.el('lang-list').kids[1].fire('click');
	assert.deepEqual(page.taken(), [{ action: 'previewLocale', locale: 'fr' }]);
	assert.deepEqual(
		page.el('lang-list').kids.map((row) => row.className),
		['lang-item', 'lang-item selected']
	);
	page.next();
	assert.deepEqual(page.taken(), [{ action: 'localeSelected', locale: 'fr' }]);
	assert.equal(finish(page).locale, 'fr');
});

test('strings arrive as an envelope for the selected language or as a flat map', () => {
	const page = open();
	page.window.applyStrings({ locale: 'fr', strings: { 'onboarding.welcome.title': 'Stale' } });
	assert.equal(page.document.title, 'onboarding.welcome.title');
	assert.deepEqual(page.locales, []);
	page.window.applyStrings({
		locale: 'en',
		strings: { 'onboarding.welcome.title': 'Welcome', 'onboarding.next': 'Next' }
	});
	assert.equal(page.document.title, 'Welcome');
	assert.equal(page.text('btn-next'), 'Next');
	assert.deepEqual(page.locales, ['en']);
	page.window.applyStrings({ locale: 'zz', 'onboarding.welcome.title': 'Flat' });
	assert.equal(page.document.title, 'Flat');
	page.window.applyStrings({ strings: {}, 'onboarding.welcome.title': 'Flat too' });
	assert.equal(page.document.title, 'Flat too');
	page.window.applyStrings({ locale: 'en', strings: 'x', 'onboarding.welcome.title': 'Again' });
	assert.equal(page.document.title, 'Again');
	page.window.applyStrings(undefined);
	assert.equal(page.document.title, 'onboarding.welcome.title');
	assert.deepEqual(page.locales, ['en']);
});

test('strings before the host data only set the title', () => {
	const page = load();
	page.window.applyStrings({ locale: 'en', strings: { 'onboarding.welcome.title': 'Early' } });
	assert.equal(page.document.title, 'Early');
	assert.deepEqual(page.locales, ['en']);
	assert.equal(page.el('lang-list').kids.length, 0);
	assert.equal(page.text('btn-next'), '');
});

test('the footer and the progress bar follow the step', () => {
	const strings = {
		'onboarding.window_title': 'Setup',
		'onboarding.step_progress': 'Step {1} of {2}',
		'onboarding.back': 'Back',
		'onboarding.next': 'Next',
		'onboarding.finish': 'Finish',
		'onboarding.welcome.title': 'Welcome'
	};
	const page = open({ pages: PAGES(), data: { strings } });
	const bar = (now) => ({
		role: 'progressbar',
		'aria-label': 'Setup',
		'aria-valuemin': '1',
		'aria-valuemax': '4',
		'aria-valuenow': String(now),
		'aria-valuetext': `Step ${now} of 4`
	});
	assert.equal(page.document.title, 'Welcome');
	assert.deepEqual(page.el('step-bar').attrs, bar(1));
	assert.deepEqual(snap(page.el('step-bar')).kids[0], {
		tag: 'li',
		class: 'step-dot active',
		attrs: { 'aria-hidden': 'true' }
	});
	assert.deepEqual(dots(page), ['step-dot active', 'step-dot', 'step-dot', 'step-dot']);
	assert.deepEqual(shown(page), ['language']);
	assert.equal(page.hidden('btn-back'), true);
	assert.equal(page.text('btn-back'), 'Back');
	assert.equal(page.text('btn-next'), 'Next');
	assert.equal(page.el('btn-next').disabled, false);

	page.el('step-scroll').scrollTop = 50;
	page.next();
	assert.equal(page.el('step-scroll').scrollTop, 0);
	assert.deepEqual(shown(page), ['config']);
	assert.equal(page.hidden('btn-back'), false);
	assert.deepEqual(dots(page), ['step-dot done', 'step-dot active', 'step-dot', 'step-dot']);
	assert.deepEqual(page.el('step-bar').attrs, bar(2));

	page.next();
	assert.deepEqual(shown(page), ['page']);
	page.next();
	assert.deepEqual(shown(page), ['import']);
	assert.equal(page.text('btn-next'), 'Finish');
	assert.equal(page.text('import-title'), 'import.onboarding.title');
});

test('the practice step closes the flow only when its hotstring is turned on', () => {
	const page = open({ pages: PAGES(), data: { magic_key_default: ';' } });
	toPage(page);
	answer(page, true);
	page.el('page-checklist-body').kids[0].kids[0].kids[0].checked = true;
	page.el('page-checklist-body').kids[0].kids[0].kids[0].fire('change');
	page.next();
	assert.equal(page.el('step-bar').kids.length, 5);
	page.next();
	assert.deepEqual(shown(page), ['practice']);
	assert.equal(page.text('btn-next'), 'onboarding.finish');
	page.el('practice-input').value = 'tt';
	page.click('practice-insert');
	assert.equal(page.el('practice-input').value, 'total');
});

test('the practice step takes the magic key of the page that owns it', () => {
	const pages = [
		makePage('first'),
		makePage('keys', {
			master: { path: 'keys', default: false },
			magic_key: {
				path: 'keys.magic',
				default: '★',
				recommended: '§',
				options: [],
				max_characters: 1
			}
		})
	];
	const practice = { page: 'keys', path: 'p', trigger: '*', marker: '*', output: 'out' };
	pages[1].groups = [{ items: [{ path: 'p', value: true, default: false, label: [] }] }];
	const page = open({ pages, practice, data: { current: { p: true, keys: true } } });
	toPage(page, 3);
	assert.deepEqual(shown(page), ['practice']);
	page.click('practice-insert');
	assert.equal(page.el('practice-input').value, 'out');
});

test('the import step is told when the hotstrings are left off', () => {
	const cases = [
		[makePage('hotstrings', { master: { path: 'hs', default: false } }), false],
		[makePage('other', { master: { path: 'o', default: false } }), true],
		[makePage('hotstrings'), true]
	];
	for (const [only, hidden] of cases) {
		const page = open({ pages: [only] });
		toPage(page, 1);
		assert.equal(page.hidden('import-hotstrings-off'), hidden);
	}
	const page = open({ data: { current: { hs: true } } });
	toPage(page, 1);
	assert.equal(page.hidden('import-hotstrings-off'), true);
	const two = open({
		pages: [makePage('other'), makePage('hotstrings', { master: { path: 'hs', default: false } })]
	});
	toPage(two, 2);
	assert.equal(two.hidden('import-hotstrings-off'), false);
});

test('finish carries the locale, folder, operations and import answer', () => {
	const page = open({ data: { config_dir: '/mine', import_detected: [{ id: 'alpha' }] } });
	toPage(page, 1);
	assert.equal(page.hidden('import-detected'), false);
	page.el('import-yes').checked = true;
	page.el('import-yes').fire('change');
	page.next();
	assert.deepEqual(page.taken(), [
		{
			action: 'finish',
			answers: {
				locale: 'en',
				config_dir: '/mine',
				operations: [{ path: 'hs', value: false }],
				import_now: true
			}
		}
	]);
	assert.deepEqual(shown(page), ['import']);
});

test('Back walks back and does nothing on the first step', () => {
	const page = open();
	page.back();
	assert.deepEqual(shown(page), ['language']);
	assert.equal(page.el('step-bar').attrs['aria-valuenow'], '1');
	toPage(page);
	page.back();
	assert.deepEqual(shown(page), ['config']);
	page.back();
	assert.deepEqual(shown(page), ['language']);
});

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

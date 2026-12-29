// tools/test/svelte-site/lib/site-lib-driver-window-host.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Library — Driver Window Host
 * DESCRIPTION:
 * What the site sends to an embedded driver window: its address, the entry
 * points called and their exact arguments. The window, the fetches and the
 * polling timer are given by the test.
 * ==============================================================================
 */

import assert from 'node:assert/strict';

import { load, run, test } from '../support/site-lib-loader.mjs';
import repoPaths from '../../../lib/repo-paths.cjs';

const host = await load('js/driverWindowHost.js');
/** Where the site publishes the application's sources. */
const PUBLIC = repoPaths.manifest.public
	.find((entry) => entry.path === 'src/_shared/ui')
	.url.replace('/_shared/ui', '');
const I18N = `${PUBLIC}/_shared/core/i18n/data/locales`;
const MODELS = `${PUBLIC}/_shared/ai/data/models.json`;
const UI = `/root/${PUBLIC}/_shared/ui`;

let asset;
let base = 0;
let requests;

/** A fresh static tree (the strings are cached by URL) served from `bodies`. */
function serve(bodies = {}, statuses = {}) {
	const prefix = `/s${++base}/`;
	asset = (file) => prefix + file;
	requests = [];
	globalThis.fetch = async (url) => {
		requests.push(url);
		const file = url.slice(prefix.length);
		if (statuses[file]) return { ok: false, status: statuses[file] };
		return { ok: true, json: async () => bodies[file] ?? { from: file } };
	};
}

/** The polling timer, driven by hand. */
const timers = [];
globalThis.setInterval = (tick, delay) => {
	const timer = { tick, delay, cleared: false };
	timers.push(timer);
	return timer;
};
globalThis.clearInterval = (timer) => (timer.cleared = true);

/** Lets every pending promise run. */
const settle = () => new Promise((resolve) => setImmediate(resolve));

test('the windows are written in French and English', () => {
	assert.deepEqual(host.DEMO_LOCALES, ['fr', 'en']);
});

test("a window's address; a dashboard names its demo data", () => {
	const at = (file) => `/root/${file}`;
	assert.equal(host.driverWindowSrc('changelog', at), `${UI}/changelog/index.html`);
	assert.equal(
		host.driverWindowSrc('metrics_apps', at),
		`${UI}/metrics_apps/index.html#prefetch=/root/demo/metrics_apps_prefetch.json`
	);
	assert.equal(host.driverWindowSrc('x_metrics_', at), `${UI}/x_metrics_/index.html`);
});

const entry = (trigger, output) => ({
	trigger,
	output,
	is_word: false,
	auto_expand: false,
	is_case_sensitive: false,
	final_result: false
});

const PEOPLE = {
	fr: {
		signature: 'Cordialement,\nAdrien',
		email: 'adrien@exemple.fr',
		sections: ['Signatures', 'Travail'],
		labels: ['Prénom', 'Nom', 'E-mail', 'Téléphone', 'Adresse', 'IBAN']
	},
	en: {
		signature: 'Best regards,\nAdrien',
		email: 'adrien@example.com',
		sections: ['Signatures', 'Work'],
		labels: ['First name', 'Last name', 'Email', 'Phone', 'Address', 'IBAN']
	}
};
const PHONE = '+33 6 12 34 56 78';
const ADDRESS = '15 rue Lafayette, 75009 Paris';
const IBAN = 'FR76 1234 5678 9012 3456 789';

/** The editor's demo rows of a locale. */
function editorData(locale) {
	const person = PEOPLE[locale];
	return {
		platform: 'windows',
		trigger_char: '★',
		star: '★',
		compact_view: false,
		auto_close: false,
		open_mode: 'menu',
		sections: [
			{
				name: 'signatures',
				description: person.sections[0],
				_exp: true,
				entries: [
					entry('sig★', person.signature),
					entry('np★', 'Adrien Moyaux'),
					entry('em★', person.email)
				]
			},
			{
				name: 'work',
				description: person.sections[1],
				_exp: true,
				entries: [entry('adr★', ADDRESS), entry('iban★', IBAN), entry('tel★', PHONE)]
			}
		]
	};
}

test('the hotstring demo of each locale; another is refused', () => {
	for (const locale of ['fr', 'en'])
		assert.deepEqual(host.hotstringEditorDemo(locale), editorData(locale));
	assert.throws(() => host.hotstringEditorDemo('de'), {
		message: 'No driver demo data for locale "de"'
	});
});

/** A window that records what its entry points are given. */
function recorder(extra = {}) {
	const calls = [];
	const record = (name) => (value) => calls.push([name, value]);
	return {
		calls,
		i18n_apply: record('i18n_apply'),
		initData: record('initData'),
		injectModels: record('injectModels'),
		...extra
	};
}

test('the hotstring editor gets its strings, then its rows; French unless told', async () => {
	serve();
	for (const locale of [undefined, 'en']) {
		const win = recorder();
		await host.hostDriverWindow(win, 'hotstring_editor', { asset, locale });
		const used = locale ?? 'fr';
		assert.deepEqual(win.calls, [
			['i18n_apply', { from: `${I18N}/${used}.json` }],
			['initData', editorData(used)]
		]);
	}
	await host.hostDriverWindow({}, 'hotstring_editor', { asset });
});

test('the strings of a locale are fetched once; a refusal is reported', async () => {
	serve();
	await host.hostDriverWindow(recorder(), 'hotstring_editor', { asset });
	await host.hostDriverWindow(recorder(), 'hotstring_editor', { asset });
	assert.deepEqual(requests, [asset(`${I18N}/fr.json`)]);
	serve({}, { [`${I18N}/en.json`]: 404 });
	await assert.rejects(
		host.hostDriverWindow(recorder(), 'hotstring_editor', { asset, locale: 'en' }),
		{ message: 'Locale en unavailable: HTTP 404' }
	);
});

/** The rows `injectModels` receives for a catalogue. */
async function models(catalog) {
	serve({ [MODELS]: catalog });
	const win = recorder();
	await host.hostDriverWindow(win, 'model_browser', { asset, locale: 'en' });
	assert.deepEqual(requests, [asset(`${I18N}/en.json`), asset(MODELS)]);
	assert.deepEqual(win.calls[0], ['i18n_apply', { from: `${I18N}/en.json` }]);
	assert.equal(win.calls.length, 2);
	assert.equal(win.calls[1][0], 'injectModels');
	return win.calls[1][1];
}

const catalogOf = (...list) => [{ label: 'P', families: [{ label: 'F', models: list }] }];

test('the model browser gets one row per model of the catalogue', async () => {
	const full = {
		name: 'alpha',
		parameters: { total: '30.5B', active: '3B' },
		hardware_requirements: { ollama: { ram_gb: 8 }, mlx: { ram_gb: 9 } },
		capabilities: { speed_tok_s: 42 },
		type: 'vision',
		urls: { hf: 'https://hf' }
	};
	const given = await models([
		{ label: 'empty' },
		{ label: 'E', families: [{ label: 'none' }] },
		...catalogOf(
			full,
			{ name: 'beta', hardware_requirements: { mlx: { ram_gb: 9 } } },
			{ name: 'c', hardware_requirements: {} }
		)
	]);
	const row = { family: 'F', provider: 'P' };
	const bare = {
		params_b: 0,
		active_b: 0,
		is_moe: false,
		ram_gb: 0,
		speed_tok_s: 0,
		type: 'chat',
		installed: false,
		url: ''
	};
	assert.deepEqual(given, {
		backend: 'ollama',
		active: 'alpha',
		models: [
			{
				...row,
				name: 'alpha',
				params_b: 30.5,
				active_b: 3,
				is_moe: true,
				ram_gb: 8,
				speed_tok_s: 42,
				type: 'vision',
				installed: true,
				url: 'https://hf'
			},
			{ ...row, ...bare, name: 'beta', ram_gb: 9 },
			{ ...row, ...bare, name: 'c' }
		]
	});
});

test('parameter counts are read in billions', async () => {
	const cases = [
		['30.53B', 30.53],
		['350M', 0.35],
		['350 m', 0.35],
		['7', 7],
		['12b', 12],
		['about 3.5 B', 3.5],
		['none', 0],
		['', 0],
		[5, 0]
	];
	const given = await models(
		catalogOf(...cases.map(([total], i) => ({ name: `m${i}`, parameters: { total } })))
	);
	assert.deepEqual(
		given.models.map((m) => m.params_b),
		cases.map(([, billions]) => billions)
	);
});

test('a mixture of experts has an active part smaller than its whole', async () => {
	const given = await models(
		catalogOf(
			...['0B', '7B', '8B', '6B'].map((active) => ({
				name: active,
				parameters: { total: '7B', active }
			}))
		)
	);
	assert.deepEqual(
		given.models.map((m) => m.is_moe),
		[false, false, false, true]
	);
});

test('a Qwen model is shown installed, else the first; an empty catalogue has none', async () => {
	const qwen = await models(catalogOf({ name: 'a' }, { name: 'QWEN-2' }, { name: 'qwen3' }));
	assert.equal(qwen.active, 'QWEN-2');
	assert.deepEqual(
		qwen.models.map((m) => m.installed),
		[false, true, false]
	);
	assert.deepEqual(await models([]), { backend: 'ollama', active: '', models: [] });
});

test('a window without entry points is accepted; a missing catalogue is reported', async () => {
	serve({ [MODELS]: catalogOf({ name: 'a' }) });
	await host.hostDriverWindow({}, 'model_browser', { asset });
	serve({}, { [MODELS]: 500 });
	await assert.rejects(host.hostDriverWindow(recorder(), 'model_browser', { asset }), {
		message: 'Model catalog unavailable: HTTP 500'
	});
});

/** The personal editor's rows, with inputs the visitor can change. */
function personalWindow() {
	const inputs = [
		{ name: 'email', value: 'a@b' },
		{ name: 'phone', value: '1' }
	];
	const listeners = {};
	const rows = {
		addEventListener: (type, listener) => (listeners[type] = listener),
		querySelectorAll(selector) {
			assert.equal(selector, 'input');
			return inputs.map((input) => ({ getAttribute: (a) => input[a], value: input.value }));
		}
	};
	const asked = [];
	const win = recorder({
		document: { getElementById: (id) => (asked.push(id), id === 'rows' ? rows : null) }
	});
	return { win, listeners, asked };
}

test('the personal editor gets demo fields in the locale', async () => {
	const keys = ['first_name', 'last_name', 'email', 'phone', 'address', 'iban'];
	for (const locale of ['fr', 'en']) {
		serve();
		const { win, asked } = personalWindow();
		await host.hostDriverWindow(win, 'personal_info_editor', { asset, locale });
		const person = PEOPLE[locale];
		const values = ['Adrien', 'Moyaux', person.email, PHONE, ADDRESS, IBAN];
		assert.deepEqual(win.calls, [
			[
				'initData',
				{
					strings: { from: `${I18N}/${locale}.json` },
					fields: keys.map((key, i) => ({ key, label: person.labels[i], value: values[i] }))
				}
			]
		]);
		assert.deepEqual(asked, []);
	}
});

test('each edit of the personal editor is reported', async () => {
	serve();
	const { win, listeners, asked } = personalWindow();
	const edits = [];
	await host.hostDriverWindow(win, 'personal_info_editor', {
		asset,
		onInfoChange: (fields) => edits.push(fields)
	});
	assert.deepEqual(asked, ['rows']);
	assert.deepEqual(Object.keys(listeners), ['input']);
	listeners.input();
	assert.deepEqual(edits, [{ email: 'a@b', phone: '1' }]);
	await host.hostDriverWindow(
		{ document: { getElementById: () => null } },
		'personal_info_editor',
		{
			asset,
			onInfoChange: () => {}
		}
	);
});

/** A dashboard of applications, recording its rebuild. */
function appsWindow(log) {
	return {
		i18n_apply: () => log.push('strings'),
		_lastAggData: {},
		rebuildFilterButtons: () => log.push('buttons'),
		renderDashboard: () => log.push('dashboard')
	};
}

/** A typing dashboard. */
function typingWindow(log) {
	return {
		Chart: { defaults: { animation: true } },
		recompute_speed_kpi: () => log.push('speed'),
		apply_local_filters: () => log.push('filters'),
		render_charts: () => log.push('charts')
	};
}

/** Starts hosting a dashboard and returns its polling timer. */
async function hosting(win, id, options = {}) {
	serve();
	timers.length = 0;
	const state = { done: false, error: null };
	state.promise = host.hostDriverWindow(win, id, { asset, ...options }).then(
		() => (state.done = true),
		(error) => (state.error = error)
	);
	await settle();
	assert.equal(timers.length, 1);
	assert.equal(timers[0].delay, 600);
	return [state, timers[0]];
}

test('a dashboard is rebuilt once ready, after its strings', async () => {
	const apps = [];
	const [state, timer] = await hosting(appsWindow(apps), 'metrics_apps');
	assert.deepEqual(apps, ['strings']);
	timer.tick();
	await state.promise;
	assert.equal(timer.cleared, true);
	assert.deepEqual(apps, ['strings', 'buttons', 'dashboard']);

	const typing = [];
	const win = typingWindow(typing);
	const [typed, poll] = await hosting(win, 'metrics_typing');
	poll.tick();
	await typed.promise;
	assert.deepEqual(typing, ['speed', 'filters', 'charts']);
	assert.equal(win.Chart.defaults.animation, true);
});

test('a still capture turns the chart animation off', async () => {
	const win = typingWindow([]);
	const [state, timer] = await hosting(win, 'metrics_typing', { animate: false });
	timer.tick();
	await state.promise;
	assert.equal(win.Chart.defaults.animation, false);
	const apps = [];
	const [still, poll] = await hosting(appsWindow(apps), 'metrics_apps', { animate: false });
	poll.tick();
	await still.promise;
	assert.equal(still.error, null);
	assert.equal(apps.at(-1), 'dashboard');
});

test('a dashboard is waited for until every part of it is there', async () => {
	const lacking = [
		['metrics_apps', appsWindow, '_lastAggData'],
		['metrics_apps', appsWindow, 'renderDashboard'],
		['metrics_typing', typingWindow, 'Chart'],
		['metrics_typing', typingWindow, 'apply_local_filters'],
		['metrics_typing', typingWindow, 'render_charts']
	];
	for (const [id, make, part] of lacking) {
		const log = [];
		const win = make(log);
		const kept = win[part];
		delete win[part];
		const [state, timer] = await hosting(win, id);
		timer.tick();
		await settle();
		assert.equal(state.done, false, part);
		assert.equal(timer.cleared, false, part);
		win[part] = kept;
		timer.tick();
		await state.promise;
		assert.equal(state.done, true, part);
		assert.ok(log.length >= 2, part);
	}
});

test('the twentieth try may still succeed; after it the wait fails', async () => {
	const win = appsWindow([]);
	delete win._lastAggData;
	const [late, timer] = await hosting(win, 'metrics_apps');
	for (let i = 0; i < 19; i++) timer.tick();
	win._lastAggData = {};
	timer.tick();
	await late.promise;
	assert.equal(late.done, true);

	const [never, poll] = await hosting({}, 'metrics_apps');
	for (let i = 0; i < 19; i++) poll.tick();
	await settle();
	assert.equal(never.error, null);
	assert.equal(poll.cleared, false);
	poll.tick();
	await never.promise;
	assert.equal(never.error.message, 'metrics_apps rendering never happened');
	assert.equal(poll.cleared, true);
});

test('a window that loads itself is given nothing', async () => {
	serve();
	const win = recorder();
	await host.hostDriverWindow(win, 'changelog', { asset });
	await host.hostDriverWindow(win, 'x_metrics_', { asset });
	assert.deepEqual(win.calls, []);
	assert.deepEqual(requests, []);
});

test('settling redraws a dashboard and every chart at its final size', () => {
	const log = [];
	const chart = (name) => ({
		resize: () => log.push(`${name} resize`),
		update: (mode) => log.push(`${name} update ${mode}`)
	});
	const win = typingWindow(log);
	win.Chart.instances = { 0: chart('a'), 1: chart('b') };
	host.settleDriverWindow(win, 'metrics_typing');
	const redrawn = ['a resize', 'a update none', 'b resize', 'b update none'];
	assert.deepEqual(log, ['speed', 'filters', 'charts', ...redrawn]);
	log.length = 0;
	host.settleDriverWindow(win, 'changelog');
	assert.deepEqual(log, redrawn);
	log.length = 0;
	host.settleDriverWindow({}, 'changelog');
	host.settleDriverWindow({ Chart: {} }, 'changelog');
	assert.deepEqual(log, []);
});

await run('site-lib-driver-window-host');

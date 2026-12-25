// tools/test/mutation/healthcheck-page-fixture.js

/**
 * ==============================================================================
 * MODULE: Diagnostics Page Mutation Fixture
 * DESCRIPTION:
 * Runs _shared/ui/healthcheck/script.js alone over a hand-written DOM, with its
 * model, redaction, check owner and host bridge replaced by recording doubles,
 * so each suite reads exactly what the page asked of them.
 * ==============================================================================
 */

import fs from 'node:fs';
import path from 'node:path';
import process from 'node:process';
import vm from 'node:vm';

import paths from '../../lib/paths.cjs';

const FILE = path.resolve(
	import.meta.dirname,
	'../../..',
	paths.sharedRel('ui/healthcheck/script.js')
);
const script = new vm.Script(fs.readFileSync(FILE, 'utf8'), { filename: FILE });

export const TOOLBAR_BUTTONS = [
	'btn-open-logs',
	'btn-collect-windows',
	'btn-collection-cancel',
	'btn-collection-guided',
	'btn-collection-skip',
	'btn-collection-open',
	'btn-copy',
	'btn-save',
	'btn-report',
	'btn-cancel',
	'btn-refresh'
];
export const CHECKBOXES = ['chk-details', 'chk-extensive', 'chk-day-log'];
const TEXT_ELEMENTS = [
	'collection-progress',
	'day-log-status',
	'day-log-preview',
	'day-log-preview-text',
	'deep-progress',
	'deep-results',
	'status',
	'content',
	'preview-text'
];

const STRINGS = {
	'healthcheck.deep_tests.progress': 'progress %s/%s',
	'healthcheck.day_log.summary': 'lines=%s size=%s cap=%s from=%s to=%s',
	'healthcheck.day_log.too_large': 'size=%s cap=%s',
	'healthcheck.status.saved': 'saved %s',
	'healthcheck.probe.error': 'error %s',
	'healthcheck.status.loading': '<loading>'
};

/** Plain copy in this realm. */
export const plain = (value) => JSON.parse(JSON.stringify(value));

/** A DOM element holding only what the page reads and writes. */
function element(id) {
	const listeners = {};
	return {
		id,
		hidden: false,
		disabled: false,
		checked: false,
		title: 'unset',
		textContent: 'unset',
		innerHTML: 'unset',
		className: 'unset',
		addEventListener(type, listener) {
			(listeners[type] ??= []).push(listener);
		},
		fire(type, event) {
			for (const listener of listeners[type] ?? []) listener(event ?? { target: this });
		}
	};
}

/**
 * The host's configuration.
 * @returns {object}
 */
export function config() {
	return {
		capabilities: { diagnostic_collection: true },
		schema: { report: { export_sequence_max: 100 } },
		redaction: 'rules',
		context: 'ctx'
	};
}

/**
 * A snapshot as a host sends it.
 * @param {object} [fields]
 * @returns {object}
 */
export function snapshot(fields) {
	return {
		driver: 'linux',
		generated_at: 'T1',
		export_revision: 1,
		sections: {},
		...fields
	};
}

/** The model double: each answer names what it was asked about, renders into calls. */
function fakeModel(calls) {
	return {
		renderHtml(shown) {
			calls.renderHtml.push(shown);
			return `HTML of ${shown.driver}`;
		},
		pageCheckObservations(results) {
			if (!results || results.invalid) throw new Error('invalid');
			return {
				source: 'installed_page_reported',
				qualification: 'unqualified',
				results: plain(results)
			};
		},
		formatShareable: (preview) => `SHARE ${JSON.stringify(preview)}`,
		shareSnapshot: (shown, schema) => ({
			tag: `${shown.driver}:${schema.report.export_sequence_max}`
		}),
		reportInfo: (shared) => ({ id: `info(${shared.tag})` }),
		fileName: (info) => `file ${info.id}`,
		issueFields: (info) => ({ os: info.id, count: 5 }),
		withoutOptIn(shown, schema) {
			const copy = plain(shown);
			delete copy.secret;
			copy.detailed = false;
			copy.driver = `${copy.driver}-stripped-${schema.report.export_sequence_max}`;
			return copy;
		}
	};
}

/**
 * The page's window, its redaction, check owner and timers recording into calls.
 * @param {object} model
 * @param {object} calls
 * @param {Function} [i18nApply] The page's earlier i18n_apply.
 * @returns {object}
 */
function fakeWindow(model, calls, i18nApply) {
	return {
		ErgoptiDiagnostics: model,
		ErgoptiRedact: {
			apply(text, rules, context) {
				calls.redact.push([text, rules, context]);
				return `R(${text})`;
			}
		},
		ErgoptiDiagnosticChecks: {
			start(shown, schema, rules, redact, publish, schedule, unschedule) {
				const run = {
					shown,
					schema,
					rules,
					redact,
					publish,
					schedule,
					unschedule,
					cancels: 0,
					results: { c1: { state: 'pending' } },
					cancel() {
						this.cancels += 1;
					}
				};
				calls.starts.push(run);
				return run;
			},
			progress: (shown) => shown.count ?? { completed: 2, total: 2 },
			report: (shown, schema, t) => `report ${shown.driver} ${t('healthcheck.status.loading')}`
		},
		_i18n_strings: { ...STRINGS },
		i18n_apply: i18nApply,
		setTimeout(fn, delay) {
			calls.timers.push([fn, delay]);
			return 41 + calls.timers.length;
		},
		clearTimeout(id) {
			calls.cleared.push(id);
		}
	};
}

/**
 * Loads one page.
 * @param {object} [options]
 * @param {Function} [options.i18nApply] The page's earlier i18n_apply.
 * @returns {object} The page and its recorded effects.
 */
export function loadPage({ i18nApply } = {}) {
	const elements = Object.fromEntries(
		[...TOOLBAR_BUTTONS, ...CHECKBOXES, ...TEXT_ELEMENTS].map((id) => [id, element(id)])
	);
	const calls = {
		posts: [],
		bridge: [],
		renderHtml: [],
		starts: [],
		redact: [],
		timers: [],
		cleared: []
	};
	const model = fakeModel(calls);
	const window = fakeWindow(model, calls, i18nApply);
	const context = vm.createContext({
		process,
		window,
		document: {
			getElementById: (id) => elements[id] ?? null,
			querySelectorAll: (selector) =>
				selector === '.toolbar button' ? TOOLBAR_BUTTONS.map((id) => elements[id]) : []
		},
		makeHostBridge(name) {
			calls.bridge.push(name);
			return (message) => calls.posts.push(typeof message === 'string' ? message : plain(message));
		},
		escapeHtml: (text) => `esc(${text})`,
		decodeHostBridgeResponse: (isBase64, payload) =>
			payload === 'bad' ? null : { ...JSON.parse(payload), isBase64 }
	});
	script.runInContext(context);

	const page = {
		window,
		elements,
		calls,
		model,
		el: (id) => elements[id],
		send: (message) => window.receiveDiagnostics(message),
		click: (id) => elements[id].fire('click'),
		check(id, checked) {
			elements[id].checked = checked;
			elements[id].fire('change');
		},
		relabel: () => window.i18n_apply({}),
		/** Every message posted since the last call. */
		posted: () => calls.posts.splice(0),
		init(shown = snapshot(), extra = {}) {
			page.send({ type: 'init', config: config(), snapshot: shown, ...extra });
			return shown;
		},
		action: (message) => page.send({ type: 'action', ...message })
	};
	return page;
}

/**
 * The host's answer to the export the page just asked for.
 * @param {object} request The posted export_snapshot message.
 * @param {object} shown The snapshot the request was made from.
 * @param {object} [fields] Overrides of the answer.
 * @returns {object}
 */
export function answer(request, shown, fields = {}) {
	return {
		type: 'action',
		action: 'export_snapshot',
		ok: true,
		export_sequence: request.export_sequence,
		share_text: 'SHARED TEXT',
		snapshot: {
			driver: shown.driver,
			generated_at: shown.generated_at,
			export_revision: shown.export_revision,
			sections: {},
			page_check_observations: {
				source: 'installed_page_reported',
				qualification: 'unqualified',
				results: plain(request.page_checks)
			}
		},
		...fields
	};
}

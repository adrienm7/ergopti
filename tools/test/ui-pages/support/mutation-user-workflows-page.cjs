// tools/test/ui-pages/support/mutation-user-workflows-page.cjs

/**
 * ==============================================================================
 * MODULE: User Workflows Page Harness
 * DESCRIPTION:
 * Runs the workflow editor (_shared/ui/user_workflows/) and its model outside a
 * browser: the real index.html parsed into a small document, the real host
 * bridge, model and page script in one vm context, and a recording host.
 *
 * FEATURES & RATIONALE:
 * 1. The document keeps the browser rules the page leans on: only attached
 *    elements are found by id, a select takes the value of one of its options
 *    or none, a disabled or detached control takes no focus, events bubble.
 * 2. outline() writes a subtree as text, attributes included, so one exact
 *    comparison covers every visible effect of a render.
 * 3. A message is copied when it is posted: the page keeps editing its document.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');
const { Document, dispatch, outline, plain } = require('./mutation-user-workflows-document.cjs');

const PAGE_DIR = 'user_workflows';
const PAGE_SCRIPTS = [
	'host_bridge.js',
	'workflow_model.js',
	'program_parameter.js',
	`${PAGE_DIR}/step_value.js`,
	`${PAGE_DIR}/script.js`
];
const BRIDGE_NAME = 'hsWorkflows';

/** @param {string} name A file of _shared/ui. @returns {string} Its text. */
const readUi = (name) => fs.readFileSync(shared('ui', ...name.split('/')), 'utf8');

/** @param {string} relative A path under _shared. @returns {*} The decoded JSON file. */
const readSharedJson = (relative) =>
	JSON.parse(fs.readFileSync(shared(...relative.split('/')), 'utf8'));

// ==========================================
// ==========================================
// ======= 1/ Page ==========================
// ==========================================
// ==========================================

const CATALOGUE = readSharedJson('shortcuts/data/workflows/steps.json');
const VOCABULARY = readSharedJson('shortcuts/data/actions/send_keys.json');
const TIMINGS = { wait_max_ms: 600000 };

/**
 * One recognisable text per key of the window, with the placeholders the
 * translated text takes: « editor.moved » reads « <editor.moved {1}> ».
 */
const STRINGS = Object.fromEntries(
	Object.entries(
		JSON.parse(fs.readFileSync(repoPaths.abs('i18n.package', 'locales', 'en.json'), 'utf8'))
	)
		.filter(([key]) => key.startsWith('workflows.'))
		.map(([key, text]) => {
			const slots = [...new Set(text.match(/\{\d+\}/g) || [])].sort();
			return [key, `<${[key.slice('workflows.'.length), ...slots].join(' ')}>`];
		})
);

/**
 * Reads a posted message, which is JSON text on every host: the web views of macOS
 * and Linux lose the difference between an empty array and an empty object.
 * @param {unknown} message
 * @returns {object}
 */
function readMessage(message) {
	if (typeof message !== 'string')
		throw new Error(`the page posted ${typeof message}, not JSON text`);
	return JSON.parse(message);
}

/**
 * Loads the window as its host does, up to its « ready » message.
 * @param {object} [options]
 * @param {Array<number>} [options.random] What Math.random() answers, in order.
 * @returns {object} The page: its document, its window, its messages and its gestures.
 */
function loadPage({ random = [] } = {}) {
	const document = new Document(readUi(`${PAGE_DIR}/index.html`));
	const messages = [];
	const sandbox = withMutant({
		document,
		console: {
			error(...parts) {
				throw new Error(parts.map(String).join(' '));
			}
		},
		webkit: {
			messageHandlers: {
				[BRIDGE_NAME]: { postMessage: (message) => messages.push(readMessage(message)) }
			}
		}
	});
	sandbox.window = sandbox;
	// page_locale.js, of another test, gives the page this one.
	sandbox.tellNamedRegions = () => {};
	const context = vm.createContext(sandbox);
	const draws = [...random];
	vm.runInContext('Math', context).random = () => {
		if (draws.length === 0) throw new Error('the page drew more random numbers than expected');
		return draws.shift();
	};
	for (const file of PAGE_SCRIPTS) vm.runInContext(readUi(file), context, { filename: file });

	const page = {
		document,
		window: sandbox,
		messages,
		draws,
		/** @param {string} id @returns {Element} The attached element, or a failure. */
		byId(id) {
			const element = document.getElementById(id);
			if (!element) throw new Error(`no #${id} in the page`);
			return element;
		},
		/** Takes the messages posted since the last call. */
		take: () => messages.splice(0),
		/** Presses an enabled button. */
		click(target) {
			const element = typeof target === 'string' ? page.byId(target) : target;
			if (element.disabled) throw new Error(`#${element.id} is disabled`);
			return dispatch(element, 'click');
		},
		/** Sets a control as a person does, then sends its change event. */
		change(target, value) {
			const element = typeof target === 'string' ? page.byId(target) : target;
			element.value = value;
			return dispatch(element, 'change');
		},
		/** The status line: its text, and whether it reads as an error. */
		status() {
			const element = page.byId('status');
			return [element.textContent, element.classList.contains('error')];
		},
		/** The titles of the root steps, in order. */
		titles: () =>
			page
				.byId('steps')
				.children.filter((element) => element.classList.contains('step'))
				.map((element) => element.querySelector('.step-title').textContent),
		/** Sends the host's first data; the document is kept, and edited, by the page. */
		init(data = {}) {
			sandbox.initData({
				strings: STRINGS,
				catalogue: CATALOGUE,
				vocabulary: VOCABULARY,
				timings: TIMINGS,
				...data
			});
			page.take();
			return page;
		}
	};
	return page;
}

/**
 * Opens the window on workflows, the first one selected.
 * @param {Array<object>} workflows Kept and edited by the page.
 * @param {object} [data] Further first data.
 * @param {object} [options] Those of loadPage().
 * @returns {object} The page.
 */
const openPage = (workflows, data = {}, options = {}) =>
	loadPage(options).init({ doc: { schema_version: 1, workflows }, ...data });

/**
 * @param {Array<object>} [steps]
 * @param {object} [extra] Fields over the defaults.
 * @returns {object} A workflow the model accepts.
 */
const workflow = (steps = [], extra = {}) => ({
	id: 'wf_a',
	name: 'Alpha',
	origin: 'local',
	steps,
	...extra
});

// ==========================================
// ==========================================
// ======= 2/ Model =========================
// ==========================================
// ==========================================

/** @returns {object} The API of a freshly loaded workflow_model.js. */
function loadModel() {
	const context = vm.createContext(withMutant({}));
	vm.runInContext(readUi('workflow_model.js'), context, { filename: 'workflow_model.js' });
	return context.ErgoptiWorkflowModel;
}

/** Two steps the window tests build workflows from. */
const SHELL = { kind: 'shell', command: 'true' };
const NOTIFY = { kind: 'notify', text: 'hi' };

module.exports = {
	CATALOGUE,
	NOTIFY,
	SHELL,
	STRINGS,
	TIMINGS,
	VOCABULARY,
	dispatch,
	loadModel,
	loadPage,
	openPage,
	outline,
	plain,
	workflow
};

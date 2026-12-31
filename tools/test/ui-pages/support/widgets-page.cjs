// tools/test/ui-pages/support/widgets-page.cjs

/**
 * ==============================================================================
 * MODULE: The Page Of The Desktop Widgets, In A vm Context
 * DESCRIPTION:
 * Opens common/ui/widgets/ with its real index.html and script, a host that records
 * every message, and the state the engine wrote in the vectors every system replays.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../../../lib/paths.cjs');
const { withMutant } = require('../../support/mutant-sandbox.cjs');
const { Document, dispatch, plain } = require('../support/mutation-user-workflows-document.cjs');

/** The text of a file of the shared pages. */
function readUi(name) {
	return fs.readFileSync(shared('ui', ...name.split('/')), 'utf8');
}
const STATE = JSON.parse(
	JSON.parse(fs.readFileSync(shared('tests', 'corpus', 'widgets', 'widget_vectors.json'), 'utf8'))
		.page.state
);
const STRINGS = {
	'widgets.minutes': '{n} min',
	'widgets.whole_hours': '{h} h',
	'widgets.hours': '{h} h {m}',
	'widgets.percent': '{n} %',
	'widgets.full': 'most: {n}'
};
const SCHEMES = {
	'(prefers-color-scheme: dark)': 'dark',
	'(prefers-contrast: more), (forced-colors: active)': 'contrast'
};

/** @returns {object} The page, up to its « ready » message. */
function loadPage() {
	const document = new Document(readUi('widgets/index.html'));
	document.documentElement = { lang: 'en' };
	document.createElementNS = (_, tag) => document.createElement(tag);
	Object.defineProperty(document, 'activeElement', {
		get() {
			return this.focused && this.focused.isConnected ? this.focused : null;
		}
	});
	const messages = [];
	const painted = new Map();
	const looks = {};
	const sandbox = withMutant({
		document,
		matchMedia: (query) => {
			const look = { matches: false, addEventListener: (_, listener) => (look.change = listener) };
			looks[SCHEMES[query]] = look;
			return look;
		},
		paintWidget: (holder, drawing, colors, opacity) =>
			painted.set(holder, { drawing, colors, opacity }),
		webkit: {
			messageHandlers: {
				widgets_bridge: { postMessage: (message) => messages.push(plain(message)) }
			}
		},
		_i18n_strings: STRINGS
	});
	sandbox.window = sandbox;
	const context = vm.createContext(sandbox);
	for (const file of ['host_bridge.js', 'widgets/script.js'])
		vm.runInContext(readUi(file), context, { filename: file });
	const byId = (id) => document.getElementById(id);
	const page = {
		document,
		byId,
		painted,
		looks,
		take: () => messages.splice(0),
		receive(extra = {}, go = {}) {
			sandbox.receiveWidgets({ state: JSON.stringify({ ...STATE, ...extra }), ...go });
			return page;
		},
		cards: (list) => byId(list).querySelectorAll('.card'),
		buttons: (list, card = 0) => page.cards(list)[card].querySelectorAll('button'),
		/** The select of each setting shown, by its label. */
		settings(card = 0) {
			const fields = page.cards('mine')[card].querySelectorAll('.field');
			return Object.fromEntries(
				fields
					.filter((field) => !field.hidden)
					.map((field) => [field.childNodes[0], field.children[0]])
			);
		},
		offers: (select) => select.children.map((option) => option.textContent),
		shown: (...ids) => ids.filter((id) => !byId(id).hidden)
	};
	return page;
}

/** @returns {object} The page once the host answered. */
function openPage(extra) {
	const page = loadPage();
	page.take();
	return page.receive(extra);
}

module.exports = { STATE, dispatch, loadPage, openPage, plain };

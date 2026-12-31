// tools/test/lib/cognitive-checks.cjs

/**
 * ==============================================================================
 * MODULE: Cognitive Checks
 * DESCRIPTION:
 * Checks for the success criteria a reader with a cognitive or memory
 * impairment leans on most, which axe and HTML_CodeSniffer do not measure:
 *   consistent navigation and identification (WCAG 3.2.3, 3.2.4) — the
 *     site's header and footer list the same links, in the same order and
 *     under the same names, on every page of one language;
 *   visible labels (WCAG 3.3.2) and label in name (2.5.3) — every form
 *     control shows a label (a <label>, an aria-labelledby target or the text
 *     beside it), not only an aria-label, a placeholder or a title, and its
 *     accessible name holds that visible text, so a speech user can say it;
 *   no time limit and no interruption (WCAG 2.2.1, 2.2.3, 2.2.4) — no page
 *     refreshes itself, no notice, alert or dialog is hidden by a timer while
 *     the reader is still reading it, and no setTimeout or setInterval of the
 *     shared UI hides or closes something unless an allowlist entry, reviewed
 *     by hand, says why it is not a time limit.
 *
 * Each check has two halves: a collector run in the page (page.evaluate or
 * addInitScript; self-contained, it only uses what it receives) that returns
 * plain data, and a judge run in Node that turns the data into problems. The
 * judges are proven to fail by {tools.test}/test-cognitive-checks.cjs without
 * a browser; the browser gates run the collectors on every site page, Studio
 * frame and app window and count the judges' problems in their ratchets.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');

// The counted rules, in the gates' ratchets.
const NAVIGATION_RULE = 'consistent-navigation';
const LABEL_RULE = 'visible-label';
const DISMISSAL_RULE = 'timed-dismissal';

// The roles and native controls that take a value from the reader.
const CONTROL_SELECTOR = [
	'input:not([type="hidden"], [type="submit"], [type="reset"], [type="button"], [type="image"])',
	'select',
	'textarea',
	'[role="checkbox"]',
	'[role="switch"]',
	'[role="radio"]',
	'[role="slider"]',
	'[role="spinbutton"]',
	'[role="combobox"]',
	'[role="textbox"]',
	'[role="searchbox"]'
].join(', ');

// A timer this long or longer is a delay a reader can notice; a shorter one
// (0 ms, a frame) only defers work to the next task.
const MIN_TIMED_MS = 1000;

// The elements whose disappearance is watched: notices, alerts, dialogs,
// live regions and toasts.
const NOTICE_SELECTOR = [
	'[role="alert"]',
	'[role="alertdialog"]',
	'[role="status"]',
	'[role="dialog"]',
	'[role="log"]',
	'[aria-live="polite"]',
	'[aria-live="assertive"]',
	'dialog',
	'[class*="toast"]',
	'[class*="snackbar"]',
	'[class*="notice"]',
	'[class*="flash"]'
].join(', ');

// ─── 1. Consistent navigation (WCAG 3.2.3, 3.2.4) ─────────────────────────────

/**
 * In the page: the links of each repeated navigation region, in document
 * order, each with its address (origin and trailing slash removed) and its
 * accessible name, and the region's language.
 * @param {Object<string, string>} regions - Region name to selector.
 * @returns {Object<string, {lang: string, links: Array<{href: string, name: string, lang: string}>}|null>}
 */
function collectNavigation(regions) {
	const text = (node) => {
		if (node.nodeType === Node.TEXT_NODE) return node.data;
		if (node.nodeType !== Node.ELEMENT_NODE) return '';
		if (node.getAttribute('aria-hidden') === 'true') return '';
		if (node.tagName === 'IMG') return node.getAttribute('alt') || '';
		return Array.from(node.childNodes, text).join('');
	};
	const nameOf = (link) => {
		const labelledBy = (link.getAttribute('aria-labelledby') || '').trim();
		const raw = labelledBy
			? labelledBy
					.split(/\s+/)
					.map((id) => document.getElementById(id))
					.filter(Boolean)
					.map(text)
					.join(' ')
			: link.getAttribute('aria-label') || text(link) || link.getAttribute('title') || '';
		return raw.replace(/\s+/g, ' ').trim();
	};
	const found = {};
	for (const [name, selector] of Object.entries(regions)) {
		const region = document.querySelector(selector);
		if (!region) {
			found[name] = null;
			continue;
		}
		const holder = region.closest('[lang]');
		found[name] = {
			lang: holder ? holder.getAttribute('lang') : '',
			links: Array.from(region.querySelectorAll('a[href]'), (link) => {
				const url = new URL(link.href, location.href);
				const local = url.origin === location.origin;
				let href = local ? url.pathname + url.search + url.hash : url.href;
				if (href.length > 1) href = href.replace(/\/(?=$|[?#])/, '');
				// A link inside a part written in another language (the settings
				// dialog follows the Ergopti+ pages' language in the French header)
				// carries that language: its name is compared in it.
				const own = link.closest('[lang]');
				return { href, name: nameOf(link), lang: own ? own.getAttribute('lang') : '' };
			})
		};
	}
	return found;
}

/**
 * The navigation problems of a set of pages: per language and region, each
 * page is compared with the first page of that language. A link both pages
 * hold must sit in the same relative order (3.2.3) and carry the same name
 * (3.2.4) when both read it in the same language; a page may leave a region
 * out. Links only one page holds (the other language's address of the page
 * itself) are free, and so is the name of a link written in another language
 * here than there (the settings dialog follows the visitor's Ergopti+ pages
 * language), whose translation is not a different identification.
 * @param {Array<{route: string, regions: Object<string, ?{lang: string, links: Array<{href: string, name: string, lang?: string}>}>}>} pages
 * @returns {Array<{route: string, region: string, problem: string}>}
 */
function navigationProblems(pages) {
	const problems = [];
	const references = new Map();
	for (const page of pages)
		for (const [region, found] of Object.entries(page.regions)) {
			if (!found) continue;
			const key = region + ' | ' + found.lang;
			if (!references.has(key)) references.set(key, { route: page.route, ...found });
		}
	for (const page of pages)
		for (const [region, found] of Object.entries(page.regions)) {
			// WCAG 3.2.3 asks for the same order where a block is repeated, not for
			// the block on every page (the Studio pages have no footer).
			if (!found) continue;
			const reference = references.get(region + ' | ' + found.lang);
			if (reference.route === page.route) continue;
			const first = (links) => {
				const seen = new Map();
				for (const link of links) if (!seen.has(link.href)) seen.set(link.href, link);
				return seen;
			};
			const theirs = first(reference.links);
			const mine = first(found.links);
			const shared = (map, other) => Array.from(map.keys()).filter((href) => other.has(href));
			const expected = shared(theirs, mine);
			const actual = shared(mine, theirs);
			if (expected.join('\n') !== actual.join('\n'))
				problems.push({
					route: page.route,
					region,
					problem:
						'links in another order than on ' +
						reference.route +
						': ' +
						actual.join(', ') +
						' instead of ' +
						expected.join(', ')
				});
			for (const href of expected)
				if (
					(theirs.get(href).lang ?? found.lang) === (mine.get(href).lang ?? found.lang) &&
					theirs.get(href).name !== mine.get(href).name
				)
					problems.push({
						route: page.route,
						region,
						problem:
							href +
							' is named « ' +
							mine.get(href).name +
							' » here and « ' +
							theirs.get(href).name +
							' » on ' +
							reference.route
					});
		}
	return problems;
}

// ─── 2. Visible labels and label in name (WCAG 3.3.2, 2.5.3) ──────────────────

/**
 * In the page: every rendered form control with its accessible name (the
 * accessible name computation's author steps: aria-labelledby, aria-label,
 * <label>, content for the roles named by their content, then title and
 * placeholder) and every visible label it has: its <label> elements, the
 * visible targets of its aria-labelledby, its own content for a checkbox,
 * switch or radio drawn by an element, and the visible text right before it
 * (or right after it, for a checkbox, switch or radio).
 * @param {string} selector - CONTROL_SELECTOR.
 * @returns {Array<{control: string, name: string, labels: Array<{source: string, text: string}>}>}
 */
function collectLabels(selector) {
	const controlish = 'input, select, textarea, option, [contenteditable="true"], [role="textbox"]';
	const shown = (element) =>
		element.checkVisibility({ opacityProperty: true, visibilityProperty: true }) &&
		element.getClientRects().length > 0 &&
		!clippedAway(element);
	// Read by screen readers only: clipped to a pixel (.visually-hidden).
	function clippedAway(element) {
		for (let node = element; node; node = node.parentElement) {
			const box = node.getBoundingClientRect();
			if (box.width > 2 || box.height > 2) continue;
			const style = getComputedStyle(node);
			if (style.overflow !== 'visible' || style.clipPath !== 'none' || style.clip !== 'auto')
				return true;
		}
		return false;
	}
	// The text a reader sees in an element, a nested control's value left out.
	const visibleText = (root, skip) => {
		let found = '';
		const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
		for (let node = walker.nextNode(); node; node = walker.nextNode()) {
			const parent = node.parentElement;
			if (!parent || (skip && skip.contains(node))) continue;
			if (parent.closest(controlish) && parent.closest(controlish) !== root) continue;
			if (parent.closest('script, style, template, [aria-hidden="true"]')) continue;
			if (shown(parent)) found += ' ' + node.data;
		}
		return found.replace(/\s+/g, ' ').trim();
	};
	// Every text, shown or not: what the accessible name reads.
	const allText = (root, skip) => {
		let found = '';
		const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT);
		for (let node = walker.nextNode(); node; node = walker.nextNode()) {
			const parent = node.parentElement;
			if (!parent || (skip && skip.contains(node))) continue;
			if (parent.closest('script, style, template, option')) continue;
			found += ' ' + node.data;
		}
		return found.replace(/\s+/g, ' ').trim();
	};
	const describe = (element) => {
		const parts = [];
		for (
			let node = element;
			node && node !== document.body && parts.length < 3;
			node = node.parentElement
		) {
			let part = node.tagName.toLowerCase();
			if (node.id) part += '#' + node.id;
			else if (typeof node.className === 'string' && node.className.trim())
				part += '.' + node.className.trim().split(/\s+/).slice(0, 2).join('.');
			parts.unshift(part);
		}
		return parts.join(' > ');
	};
	const byContent = (control) =>
		!/^(INPUT|SELECT|TEXTAREA)$/.test(control.tagName) &&
		/^(checkbox|switch|radio)$/.test(control.getAttribute('role') || '');
	const accessibleName = (control) => {
		const ids = (control.getAttribute('aria-labelledby') || '').trim();
		if (ids) {
			const text = ids
				.split(/\s+/)
				.map((id) => document.getElementById(id))
				.filter(Boolean)
				.map((element) => (element === control ? '' : allText(element)))
				.join(' ')
				.trim();
			if (text) return text;
		}
		const label = (control.getAttribute('aria-label') || '').trim();
		if (label) return label;
		const native = Array.from(control.labels || [], (element) => allText(element, control))
			.join(' ')
			.trim();
		if (native) return native;
		if (byContent(control) && allText(control)) return allText(control);
		return (control.getAttribute('title') || control.getAttribute('placeholder') || '').trim();
	};
	// The nearest text before (or after) the control in its container,
	// two levels up at most: the label a sighted reader pairs with it.
	const adjacent = (control, forward) => {
		let node = control;
		for (let level = 0; level < 3 && node && node !== document.body; level++) {
			for (
				let sibling = forward ? node.nextSibling : node.previousSibling;
				sibling;
				sibling = forward ? sibling.nextSibling : sibling.previousSibling
			) {
				if (sibling.nodeType === Node.TEXT_NODE) {
					if (sibling.data.trim() && shown(sibling.parentElement)) return sibling.data.trim();
					continue;
				}
				if (sibling.nodeType !== Node.ELEMENT_NODE) continue;
				if (sibling.matches(controlish) || sibling.querySelector(controlish)) return '';
				const text = visibleText(sibling);
				if (text) return text;
			}
			node = node.parentElement;
		}
		return '';
	};
	const rows = [];
	for (const control of document.querySelectorAll(selector)) {
		if (!control.checkVisibility({ visibilityProperty: true })) continue;
		if (!control.getClientRects().length) continue;
		const labels = [];
		for (const label of control.labels || []) {
			const text = visibleText(label, control);
			if (text) labels.push({ source: 'label', text });
		}
		for (const id of (control.getAttribute('aria-labelledby') || '').trim().split(/\s+/)) {
			const target = id && document.getElementById(id);
			if (!target || target === control) continue;
			const text = visibleText(target);
			if (text) labels.push({ source: 'labelledby', text });
		}
		if (byContent(control)) {
			const text = visibleText(control);
			if (text) labels.push({ source: 'content', text });
		}
		if (!labels.length) {
			const before = adjacent(control, false);
			if (before) labels.push({ source: 'adjacent', text: before });
			if (/^(checkbox|radio)$/.test(control.type) || byContent(control)) {
				const after = adjacent(control, true);
				if (after) labels.push({ source: 'adjacent', text: after });
			}
		}
		rows.push({ control: describe(control), name: accessibleName(control), labels });
	}
	return rows;
}

/** Lower case, single spaces, without the punctuation a label ends with. */
function normalizeLabel(text) {
	return String(text)
		.toLowerCase()
		.replace(/\s+/g, ' ')
		.replace(/[\s:：*…?!.]+$/u, '')
		.trim();
}

/**
 * The label problems of collected controls: a control with no visible label
 * at all, or whose accessible name holds none of its visible labels' text.
 * A visible text beside the control counts as its label only when the name
 * holds it: otherwise it may be unrelated text and the control is unlabelled.
 * @param {Array<{control: string, name: string, labels: Array<{source: string, text: string}>}>} rows
 * @returns {string[]}
 */
function labelProblems(rows) {
	const problems = [];
	for (const row of rows) {
		const name = normalizeLabel(row.name);
		const owned = row.labels.filter((label) => label.source !== 'adjacent');
		// Spaces do not change what a speech user says (« sig ★ » is « sig★»).
		const bare = (text) => text.replace(/\s+/g, '');
		const matches = (label) => bare(name).includes(bare(normalizeLabel(label.text)));
		if (!row.labels.length)
			problems.push(row.control + ': no visible label (name « ' + row.name + ' »)');
		else if (owned.length && !owned.some(matches))
			problems.push(
				row.control +
					': the name « ' +
					row.name +
					' » does not hold its visible label « ' +
					owned[0].text +
					' »'
			);
		else if (!owned.length && !row.labels.some(matches))
			problems.push(
				row.control +
					': no visible label; the text beside it, « ' +
					row.labels[0].text +
					' », is not in its name « ' +
					row.name +
					' »'
			);
	}
	return problems;
}

// ─── 3. Time limits and interruptions (WCAG 2.2.1, 2.2.3, 2.2.4) ──────────────

/**
 * Init script, run before the page's own scripts: records each notice,
 * alert, dialog or live region that a timer of at least minTimedMs hides,
 * removes or empties. The page's setTimeout and setInterval are wrapped: the
 * notices shown when such a callback starts are read again when it returns,
 * so the change is pinned on that timer. Nothing runs between timers (no
 * mutation observer): a page that redraws often is not slowed down.
 * @param {{selector: string, minTimedMs: number}} options
 */
function observeDismissals(options) {
	const record = { dismissed: [] };
	window.__cognitiveDismissals = record;
	const shownNow = (element) =>
		element.isConnected &&
		element.checkVisibility({ opacityProperty: true, visibilityProperty: true }) &&
		element.getClientRects().length > 0 &&
		(element.textContent || '').trim() !== '';
	const describe = (element) =>
		element.tagName.toLowerCase() +
		(element.id ? '#' + element.id : '') +
		(element.getAttribute('role') ? '[role=' + element.getAttribute('role') + ']' : '') +
		' « ' +
		(element.textContent || '').replace(/\s+/g, ' ').trim().slice(0, 60) +
		' »';
	const shownNotices = () =>
		document.body
			? Array.from(document.body.querySelectorAll(options.selector)).filter(shownNow)
			: [];
	const wrap = (kind) => {
		const original = window[kind];
		window[kind] = function (callback, delay, ...rest) {
			if (typeof callback !== 'function' || !(Number(delay) >= options.minTimedMs))
				return original.call(window, callback, delay, ...rest);
			return original.call(
				window,
				function (...args) {
					const before = shownNotices().map((element) => [element, describe(element)]);
					try {
						return callback.apply(this, args);
					} finally {
						for (const [element, text] of before)
							if (!shownNow(element))
								record.dismissed.push({ notice: text, delayMs: Number(delay), kind });
					}
				},
				delay,
				...rest
			);
		};
	};
	wrap('setTimeout');
	wrap('setInterval');
}

/**
 * In the page: what observeDismissals recorded, and the meta refresh tags.
 * @returns {{dismissed: Array<{notice: string, delayMs: number, kind: string}>, refresh: string[]}}
 */
function readDismissals() {
	const record = window.__cognitiveDismissals;
	if (!record) throw new Error('observeDismissals did not run in this page');
	return {
		dismissed: record.dismissed.slice(),
		refresh: Array.from(document.querySelectorAll('meta[http-equiv]'))
			.filter((meta) => meta.getAttribute('http-equiv').toLowerCase() === 'refresh')
			.map((meta) => meta.getAttribute('content') || '')
	};
}

/**
 * The time-limit problems of one page's observations: a meta refresh, and
 * each notice a timer hid.
 * @param {{dismissed: Array<{notice: string, delayMs: number, kind: string}>, refresh: string[]}} observed
 * @returns {string[]}
 */
function dismissalProblems(observed) {
	return [
		...observed.refresh.map((content) => 'meta refresh « ' + content + ' »'),
		...observed.dismissed.map(
			(entry) => entry.notice + ' hidden by a ' + entry.kind + ' of ' + entry.delayMs + ' ms'
		)
	];
}

// The code that hides, closes, removes or empties something.
const DISMISSING_CODE =
	/\.(remove|close|hide)\s*\(|\.hidden\s*=\s*true|\.open\s*=\s*false|removeAttribute\(\s*['"]open|display\s*=\s*['"]none|classList\.(remove|toggle)\(|(textContent|innerHTML|innerText)\s*=\s*['"`]{2}|setAttribute\(\s*['"]hidden/;

/** The functions a timer runs: the one it is given, or those its arrow callback calls first. */
function calledBy(call) {
	const given = /^(?:window\.)?\w+\s*\(\s*([A-Za-z_$][\w$]*)\s*,/.exec(call);
	if (given) return [given[1]];
	const arrow =
		/^(?:window\.)?\w+\s*\(\s*(?:async\s*)?\([^)]*\)\s*=>\s*(?:void\s+|await\s+)?([A-Za-z_$][\w$]*)\s*\(/.exec(
			call
		);
	return arrow ? [arrow[1]] : [];
}

/** The text of a function of a source from its name to its last brace; empty when it is not there. */
function bodyOf(source, name) {
	const definition = new RegExp(
		`function\\s+${name}\\s*\\([^)]*\\)\\s*\\{|\\b${name}\\s*=\\s*(?:function\\b|\\([^)]*\\)\\s*=>)`
	).exec(source);
	if (!definition) return '';
	let level = 0;
	let stop = source.indexOf('{', definition.index);
	for (let at = stop; at > -1 && at < source.length; at++) {
		if (source[at] === '{') level++;
		else if (source[at] === '}' && --level === 0) {
			stop = at;
			break;
		}
	}
	return source.slice(definition.index, stop + 1);
}

/**
 * Every setTimeout and setInterval call of a source text whose callback
 * hides, closes, removes or empties something (DISMISSING_CODE), each with
 * its line and its call text (the arguments up to the matching parenthesis;
 * a callback that is or calls a named function is followed to its body in the same file).
 * @param {string} source
 * @param {string} file - Its path, for the report.
 * @returns {Array<{file: string, line: number, call: string}>}
 */
function dismissingTimers(source, file) {
	const found = [];
	const pattern = /\b(?:window\.)?(setTimeout|setInterval)\s*\(/g;
	for (let match = pattern.exec(source); match; match = pattern.exec(source)) {
		let depth = 0;
		let end = match.index + match[0].length - 1;
		for (; end < source.length; end++) {
			if (source[end] === '(') depth++;
			else if (source[end] === ')' && --depth === 0) break;
		}
		const call = source.slice(match.index, end + 1);
		const body = [call, ...calledBy(call).map((name) => bodyOf(source, name))].join('\n');
		if (DISMISSING_CODE.test(body))
			found.push({
				file,
				line: source.slice(0, match.index).split('\n').length,
				call: call.replace(/\s+/g, ' ').slice(0, 160)
			});
	}
	return found;
}

/**
 * Judge the dismissing timers against the reviewed allowlist: each one must
 * match an entry of its file (the entry's `match` is a piece of its call
 * text), and each entry must still match a timer, so a stale reason cannot
 * stay behind to cover a later one.
 * @param {Array<{file: string, line: number, call: string}>} timers
 * @param {Array<{file: string, match: string, reason: string}>} allowlist
 * @returns {{unreviewed: string[], stale: string[]}}
 */
function timerProblems(timers, allowlist) {
	const used = new Set();
	const unreviewed = [];
	for (const timer of timers) {
		const entry = allowlist.find(
			(candidate) => candidate.file === timer.file && timer.call.includes(candidate.match)
		);
		if (entry) used.add(entry);
		else unreviewed.push(timer.file + ':' + timer.line + ' ' + timer.call);
	}
	const stale = allowlist
		.filter((entry) => !used.has(entry))
		.map((entry) => entry.file + ' « ' + entry.match + ' »');
	return { unreviewed, stale };
}

/**
 * The page scripts of the shared UI ({lab.ui}), the
 * third-party bundles and generated tables left out.
 * @param {string} root - The repository root.
 * @returns {Array<{file: string, source: string}>}
 */
function sharedUiScripts(root) {
	const base = path.join(root, repoPaths.rel('lab.ui'));
	const files = [];
	const walk = (folder) => {
		for (const entry of fs.readdirSync(folder, { withFileTypes: true })) {
			const full = path.join(folder, entry.name);
			if (entry.isDirectory()) {
				if (entry.name !== 'vendor' && entry.name !== '_generated') walk(full);
			} else if (/\.(js|html)$/.test(entry.name))
				files.push({
					file: path.relative(root, full).split(path.sep).join('/'),
					source: fs.readFileSync(full, 'utf8')
				});
		}
	};
	walk(base);
	return files.sort((a, b) => a.file.localeCompare(b.file));
}

module.exports = {
	CONTROL_SELECTOR,
	DISMISSAL_RULE,
	LABEL_RULE,
	MIN_TIMED_MS,
	NAVIGATION_RULE,
	NOTICE_SELECTOR,
	collectLabels,
	collectNavigation,
	dismissalProblems,
	dismissingTimers,
	labelProblems,
	navigationProblems,
	normalizeLabel,
	observeDismissals,
	readDismissals,
	sharedUiScripts,
	timerProblems
};

// tools/test/lib/heading-landmarks.cjs

/**
 * ==============================================================================
 * MODULE: Heading Order and Landmarks
 * DESCRIPTION:
 * Judges a page's outline as a screen reader user moves through it (WCAG
 * 1.3.1 info and relationships, 2.4.1 bypass blocks, 2.4.6 headings and
 * labels): one h1, no skipped heading level, one main landmark, and every
 * navigation, region, complementary, search or form landmark named, two of
 * one kind never under the same name, no footer opening with its status
 * line, which Orca says in place of the footer, and no landmark opening with a
 * check box or a radio button, which holds Orca there. collectOutline runs in the page and
 * reads what assistive technology is given (hidden and unrendered parts left
 * out); outlineProblems is pure, so {tools.test}/test-heading-landmarks.cjs
 * proves without a browser that each failure is caught. The Studio walk
 * (studio-keyboard.playwright.cjs) and the app windows' scan
 * (app-windows-accessibility.playwright.cjs) feed it their pages.
 * ==============================================================================
 */

'use strict';

/**
 * One heading or landmark, as the page reports it.
 * @typedef {object} Outline
 * @property {{level: number, text: string}[]} headings - In document order.
 * @property {{role: string, name: string, id: string, silentStart?: string}[]} landmarks -
 *   In document order; silentStart is the empty live region a landmark begins with.
 * @property {string} [footerStatus] - The status line the footer begins with (collectFooterStatus).
 * @property {string[]} [stuckStarts] - The landmarks a check box or radio button opens
 *   (collectStuckStarts).
 * @property {boolean} [modal] - Read inside an open modal dialog, the only part a reader
 *   reaches then: its headings may start below h1 and it holds no main landmark.
 */

// The landmarks a reader lists by name; banner, contentinfo and main are one of a kind.
const NAMED_ROLES = Object.freeze(['navigation', 'region', 'complementary', 'search', 'form']);

/**
 * Reads the page's headings and landmarks. Runs in the page (page.evaluate),
 * so it uses nothing from this module's scope.
 * @returns {Outline}
 */
function collectOutline() {
	const exposed = (node) =>
		!node.closest('[hidden], [aria-hidden="true"], [inert]') &&
		node.checkVisibility({ visibilityProperty: true });
	const textOf = (node) => (node ? node.textContent.replace(/\s+/g, ' ').trim() : '');
	const nameOf = (node) => {
		const ids = (node.getAttribute('aria-labelledby') || '').split(/\s+/).filter(Boolean);
		const labelled = ids
			.map((id) => textOf(document.getElementById(id)))
			.join(' ')
			.trim();
		if (labelled) return labelled;
		const label = (node.getAttribute('aria-label') || '').trim();
		return label || (node.getAttribute('title') || '').trim();
	};
	const describe = (node) =>
		node.tagName.toLowerCase() +
		(node.id ? '#' + node.id : '') +
		(node.classList.length ? '.' + node.classList[0] : '');
	// A header or footer is a page landmark only outside sectioning content.
	const sectioned = (node) =>
		Boolean(node.parentElement.closest('article, aside, main, nav, section'));
	const IMPLICIT = {
		MAIN: () => 'main',
		NAV: () => 'navigation',
		ASIDE: () => 'complementary',
		SEARCH: () => 'search',
		HEADER: (node) => (sectioned(node) ? '' : 'banner'),
		FOOTER: (node) => (sectioned(node) ? '' : 'contentinfo'),
		SECTION: (node) => (nameOf(node) ? 'region' : ''),
		FORM: (node) => (nameOf(node) ? 'form' : '')
	};
	const LANDMARKS = new Set([
		'main',
		'navigation',
		'complementary',
		'search',
		'banner',
		'contentinfo',
		'region',
		'form'
	]);
	const LIVE = 'output, [role="status"], [role="alert"], [role="log"], [aria-live]';
	// An open modal dialog is all a reader reaches: the rest of the page is inert.
	const modal = Array.from(document.querySelectorAll('dialog, [aria-modal="true"]')).find((node) =>
		node.matches('dialog') ? node.matches(':modal') : exposed(node)
	);
	const scope = modal || document.body;
	const headings = [];
	for (const node of scope.querySelectorAll('h1, h2, h3, h4, h5, h6, [role="heading"]')) {
		if (!exposed(node)) continue;
		const role = (node.getAttribute('role') || '').trim();
		if (role && role !== 'heading') continue;
		const aria = Number(node.getAttribute('aria-level'));
		const tag = /^H([1-6])$/.exec(node.tagName);
		const level = aria >= 1 ? aria : tag ? Number(tag[1]) : 2;
		headings.push({ level, text: textOf(node).slice(0, 60) || describe(node) });
	}
	const landmarks = [];
	for (const node of scope.querySelectorAll('*')) {
		const explicit = (node.getAttribute('role') || '').trim().split(/\s+/)[0];
		const role = explicit || (IMPLICIT[node.tagName] ? IMPLICIT[node.tagName](node) : '');
		if (!LANDMARKS.has(role) || !exposed(node)) continue;
		const first = Array.from(node.children).find(exposed);
		const isSilent = first && first.matches(LIVE) && textOf(first) === '';
		landmarks.push({
			role,
			name: nameOf(node),
			id: describe(node),
			...(isSilent ? { silentStart: describe(first) } : {})
		});
	}
	return { headings, landmarks, modal: Boolean(modal) };
}

/** Orca lands on it and says « status bar, blank »: never which landmark it entered. */
const silentStarts = (landmarks) =>
	landmarks
		.filter(({ silentStart }) => silentStart)
		.map(
			({ role, id, silentStart }) =>
				`${role} landmark ${id} begins with the empty live region ${silentStart}`
		);

/**
 * The landmarks a reader enters on a check box or a radio button, before any word. Orca puts
 * its caret on text only: from there it says the same landmark for ever, and the ones after
 * are out of reach. Runs in the page, as collectOutline.
 * @returns {string[]} One line per landmark: its tag or id, then the control's.
 */
function collectStuckStarts() {
	const LANDMARKS =
		'main, nav, aside, search, body > header, body > footer, section[aria-labelledby], ' +
		'section[aria-label], form[aria-labelledby], form[aria-label], [role="region"], [role="search"]';
	const CONTROLS = 'a, button, input, select, textarea, img, svg';
	const describe = (node) => node.outerHTML.match(/^<[^>]*>/)[0];
	const shown = (node) =>
		!node.closest('[hidden], [aria-hidden="true"], [inert]') &&
		node.checkVisibility({ visibilityProperty: true });
	const opensWithWords = ({ firstChild }) =>
		firstChild?.nodeType === Node.TEXT_NODE && firstChild.data.trim() !== '';
	const firstRead = (landmark) =>
		[landmark, ...landmark.querySelectorAll('*')].find(
			(node) => (node.matches(CONTROLS) || opensWithWords(node)) && shown(node)
		);
	return Array.from(document.querySelectorAll(LANDMARKS))
		.filter(shown)
		.map((landmark) => [landmark, firstRead(landmark)])
		.filter(([, first]) => first?.matches('[type="checkbox"], [type="radio"]'))
		.map(([landmark, first]) => `${describe(landmark)} begins with ${describe(first)}`);
}

/**
 * The status line the page's footer begins with, an empty one too: a reader lands on it.
 * Runs in the page, as collectOutline.
 * @returns {string} Its id or tag, empty when the footer begins with something else.
 */
function collectFooterStatus() {
	const footer = document.querySelector('body > footer');
	const status = footer?.querySelector('[role="status"], [role="alert"], [role="log"], output');
	if (!status || !footer.checkVisibility() || !status.checkVisibility()) return '';
	const range = document.createRange();
	range.setStart(footer, 0);
	range.setEndBefore(status);
	const before = range.cloneContents();
	if (before.textContent.trim() || before.querySelector('a, button, input, select')) return '';
	return status.id || status.tagName.toLowerCase();
}

/**
 * What is wrong with the way a footer begins, Orca says the status line in its place, and
 * the landmarks it cannot leave.
 */
const openingProblems = ({ footerStatus, stuckStarts = [] }) => [
	...(footerStatus ? [`the footer opens with its status line ${footerStatus}`] : []),
	...stuckStarts
];

/**
 * The problems of an outline, in words a failing assertion can print.
 * @param {Outline} outline
 * @returns {string[]} Empty when the outline passes.
 */
function outlineProblems(outline) {
	const problems = openingProblems(outline);
	const { headings, landmarks, modal } = outline;
	const firsts = headings.filter((heading) => heading.level === 1);
	if (firsts.length === 0 && !modal) problems.push('no h1');
	if (firsts.length > 1)
		problems.push(`${firsts.length} h1: ${firsts.map((heading) => heading.text).join(' | ')}`);
	// A dialog's outline starts at its own first heading.
	let previous = modal && headings.length ? headings[0].level - 1 : 0;
	for (const heading of headings) {
		if (heading.level > previous + 1)
			problems.push(
				previous === 0
					? `the first heading is h${heading.level} (${heading.text})`
					: `h${previous} then h${heading.level} skips a level (${heading.text})`
			);
		previous = heading.level;
	}
	const mains = landmarks.filter((landmark) => landmark.role === 'main');
	if (mains.length !== (modal ? 0 : 1)) problems.push(`${mains.length} main landmarks`);
	problems.push(...silentStarts(landmarks));
	const seen = new Map();
	for (const landmark of landmarks) {
		if (!NAMED_ROLES.includes(landmark.role)) continue;
		if (!landmark.name) {
			problems.push(`${landmark.role} landmark ${landmark.id} has no name`);
			continue;
		}
		const key = `${landmark.role}\u0000${landmark.name}`;
		if (seen.has(key))
			problems.push(
				`two ${landmark.role} landmarks are named « ${landmark.name} » (${seen.get(key)}, ${landmark.id})`
			);
		else seen.set(key, landmark.id);
	}
	return problems;
}

module.exports = {
	collectFooterStatus,
	collectOutline,
	collectStuckStarts,
	outlineProblems,
	NAMED_ROLES
};

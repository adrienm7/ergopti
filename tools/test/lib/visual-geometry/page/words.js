// tools/test/lib/visual-geometry/page/words.js

/**
 * ==============================================================================
 * MODULE: Shown Words Rules
 * DESCRIPTION:
 * What a screen says holds together: no former product name (« former-name »),
 * a computed figure agrees with the figures it comes from (« figure-sum »),
 * and a figure called a difference, a total or a mean says where it comes from
 * (« figure-source »).
 *
 * FEATURES & RATIONALE:
 * 1. The app's former display name is also the name of the layout with
 *    additions. A window of the app may show it alone, or in a catalogue entry
 *    that names the layout by its placeholder. The layouts' tools draw it from
 *    their data and the site writes it in its articles: there it is refused
 *    beside a word that says a program (« software », « driver »).
 * 2. A page writes data-figure-of on a computed figure: an operation, then the
 *    selectors of the figures it is made of (« same: » for one shown twice), looked up in the nearest
 *    [data-figures], or in the page. « data: <reason> » says of a figure that
 *    it is read as it is, and made of nothing shown here.
 * 3. Shown figures are rounded: a sum may differ by half a unit of the last
 *    digit of each figure, and by no more.
 * ==============================================================================
 */

(function (geometry) {
	'use strict';

	const { model, words } = geometry;
	const ATTRIBUTE = 'data-figure-of';
	/** A computed figure; an empty source is none. */
	const SOURCED = `[${ATTRIBUTE}]:not([${ATTRIBUTE}=""])`;
	const GROUP = '[data-figures]';
	const SPOKEN = ['aria-label', 'title', 'alt', 'placeholder'];
	/** How far above a word its whole sentence can be: a link in a sentence in a card. */
	const SENTENCE_DEPTH = 4;
	/** Longest text that is a label rather than a sentence. */
	const LABEL_LENGTH = 48;

	const language = () => document.documentElement.lang.slice(0, 2);
	const flat = (text) => text.replace(/\s+/g, ' ').trim();
	const ownText = (element) =>
		flat(
			Array.from(element.childNodes)
				.filter((node) => node.nodeType === Node.TEXT_NODE)
				.map((node) => node.data)
				.join(' ')
		);

	// ================================
	// ======= 1/ Former names ========
	// ================================

	const former = new RegExp(words.former, 'iu');
	const shared = new RegExp(words.shared, 'u');
	const sentences = (words.sentences[language()] || []).map((source) => new RegExp(source, 'u'));

	const program = `(?:${words.program})`;
	const besideProgram = new RegExp(
		`(?<!\\p{L})${program}\\s+${words.shared}|${words.shared}\\s+${program}(?!\\p{L})`,
		'iu'
	);
	/** The folder of the window or tool this document is, or null on a page of the site. */
	const [, screen = null] = /\/ui\/([a-z_]+)\/[^/]*$/.exec(location.pathname) || [];
	const isStrict = screen !== null && !words.layoutScreens.includes(screen);

	/** Whether a text names the layout, not the app. */
	function namesLayout(element, text) {
		if (!isStrict) return !besideProgram.test(text);
		if (new RegExp(`^${words.shared}(\\s+[\\d.]+)?$`, 'u').test(text)) return true;
		const around = [text];
		for (let node = element, depth = 0; node && depth < SENTENCE_DEPTH; depth++) {
			around.push(model.textOf(node));
			node = node.parentElement;
		}
		return around.some((each) => sentences.some((sentence) => sentence.test(each)));
	}

	/** What the page is called and described as, out of its body. */
	const headTexts = () => [
		document.title,
		...Array.from(document.querySelectorAll('meta[name="description"], meta[property^="og:"]')).map(
			(meta) => meta.content
		)
	];

	geometry.rules['former-name'] = () =>
		// The root stands for what is written in the head.
		[document.documentElement, ...model.elements()].flatMap((element) => {
			const texts = [
				ownText(element),
				...(element === document.documentElement ? headTexts() : []),
				...SPOKEN.map((name) => element.getAttribute(name) || '')
			];
			const wrong = texts
				.map(flat)
				.find((text) => former.test(text) || (shared.test(text) && !namesLayout(element, text)));
			if (!wrong) return [];
			const [name] = former.exec(wrong) || shared.exec(wrong);
			return [{ element, detail: `says « ${name} », a former name`, boxes: [model.rect(element)] }];
		});

	// =====================================
	// ======= 2/ Figures and sums =========
	// =====================================

	/** The number an element shows and the value of one unit of its last digit, or null. */
	function numberOf(element) {
		// A number field gives its value with a point in every language.
		const isField = element.matches('input[type="number"]');
		const text = element.value ?? model.textOf(element);
		const found = /[+\-−–]?\s*\d[\d\s\u00a0\u202f.,’']*/.exec(text);
		if (!found) return null;
		const decimal = isField || language() === 'en' ? '.' : ',';
		const written = found[0].replace(/[−–]/, '-').replace(/[^\d\-.,]/g, '');
		const [whole, digits = ''] = written.replace(/[.,]+$/, '').split(decimal);
		const value = Number(`${whole.replace(/[.,]/g, '')}.${digits || 0}`);
		return Number.isNaN(value) ? null : { value, unit: 10 ** -digits.length };
	}

	const sum = (figures) => figures.reduce((total, { value }) => total + value, 0);
	/** Each operation: its result, and how much a rounded figure weighs in it. */
	const OPERATIONS = {
		difference: { of: ([first, ...others]) => first.value - sum(others), weight: () => 1 },
		gap: { of: ([first, second]) => Math.abs(first.value - second.value), weight: () => 1 },
		total: { of: sum, weight: () => 1 },
		same: { of: ([figure]) => figure.value, weight: () => 1, least: 1 },
		mean: { of: (figures) => sum(figures) / figures.length, weight: (count) => 1 / count }
	};

	/** What a computed figure gets wrong, or null. */
	function wrongSum(element) {
		const [, operation, rest] =
			/^\s*([a-z]+)\s*:\s*(\S.*)$/s.exec(element.getAttribute(ATTRIBUTE)) || [];
		if (operation === 'data')
			return rest.trim().split(/\s+/).length > 2 ? null : 'gives no reason for its source';
		if (!Object.hasOwn(OPERATIONS, operation || '')) return 'names no operation it is made by';
		const place = element.closest(GROUP) || document;
		const made = rest
			.split(',')
			.flatMap((selector) => Array.from(place.querySelectorAll(selector.trim())));
		const figures = made.map(numberOf);
		const shown = numberOf(element);
		// A dash stands for a figure not known yet: there is nothing to compare.
		if (shown === null || figures.includes(null)) return null;
		const { of, weight, least = 2 } = OPERATIONS[operation];
		if (figures.length < least) return `is made of ${figures.length} figure(s) shown, not ${least}`;
		const expected = of(figures);
		const rounding =
			(shown.unit + weight(figures.length) * figures.reduce((all, { unit }) => all + unit, 0)) / 2;
		if (Math.abs(shown.value - expected) <= rounding * (1 + Number.EPSILON * 16)) return null;
		return `shows ${shown.value}, but the ${operation} of the figures shown is ${Number(expected.toFixed(4))}`;
	}

	geometry.rules['figure-sum'] = () =>
		model
			.elements()
			.filter((element) => element.matches(SOURCED))
			.flatMap((element) => {
				const detail = wrongSum(element);
				return detail ? [{ element, detail, boxes: [model.rect(element)] }] : [];
			});

	const computed = new RegExp(words.computed[language()] || '(?!)', 'iu');
	const isShownFigure = (element) =>
		element.matches(SOURCED) ||
		(model.lines(element).length === 1 && geometry.selectors.FIGURE.test(model.textOf(element)));

	/** The figures a label names: its row's, its column's or those beside it. */
	function figuresOf(label) {
		if (/\d/.test(ownText(label))) return [label];
		const cell = label.closest('th, td');
		if (cell?.closest('thead'))
			return Array.from(cell.closest('table').querySelectorAll('tbody > tr'))
				.slice(0, 1)
				.map((row) => row.cells[cell.cellIndex])
				.filter(Boolean);
		const holder = cell
			? cell.parentElement
			: label.closest('dt')?.parentElement || label.parentElement;
		return Array.from(holder.querySelectorAll('*')).filter(
			(element) => !label.contains(element) && !element.contains(label)
		);
	}

	// An article's figures are its author's: only the app and its tools compute theirs.
	geometry.rules['figure-source'] = () =>
		(screen === null ? [] : model.elements()).flatMap((label) => {
			const text = ownText(label);
			if (!text || text.length > LABEL_LENGTH || /[.!?]$/.test(text) || !computed.test(text))
				return [];
			if (label.closest('label, button, a, [role="tab"], h1, h2, h3, h4, option, caption'))
				return [];
			const figures = figuresOf(label).filter(
				(each) => each === label || (model.visible(each) && isShownFigure(each))
			);
			const said = (figure) =>
				figure.closest(SOURCED) !== null || figure.querySelector(SOURCED) !== null;
			if (!figures.length || figures.some(said)) return [];
			return [
				{
					element: label,
					detail: `names a computed figure, ${model.textOf(figures[0])}, that does not say what it is made of`,
					boxes: [model.rect(label), model.rect(figures[0])]
				}
			];
		});
})(window.__visualGeometry);

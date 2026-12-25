// tools/test/lib/visual-geometry/page/report.js

/**
 * ==============================================================================
 * MODULE: Visual Geometry Report
 * DESCRIPTION:
 * Runs the rules on the document and names what they found. An intended
 * departure is written where it is made, in the page's own source, as
 * data-geometry-intended="<rule>: <reason>" on the element (or on its direct
 * parent for a generated one); a reason is required, and one that no longer
 * excuses anything is reported so it is removed.
 * ==============================================================================
 */

(function (geometry) {
	'use strict';

	const { model } = geometry;
	const INTENDED = 'data-geometry-intended';

	/** The rules an element's own source excuses, with their reasons. */
	function excusesOf(element) {
		const written = element.getAttribute(INTENDED) || '';
		return written
			.split(';')
			.map((part) => /^\s*([a-z-]+):\s*(\S.*)$/.exec(part))
			.filter(Boolean)
			.map(([, rule]) => rule);
	}

	const holders = (element) => [element, element.parentElement].filter(Boolean);

	/** Where an element stands in the site: its repeated frame, or its own page. */
	function regionOf(element) {
		if (element.closest('header.top, #page > header')) return 'header';
		if (element.closest('footer.foot, #page > footer')) return 'footer';
		if (element.closest('aside.banner')) return 'ribbon';
		return element.closest('.settings, #a11y-settings') ? 'settings' : 'page';
	}

	const rounded = (box) =>
		Object.fromEntries(
			['left', 'top', 'right', 'bottom'].map((side) => [side, Math.round(box[side])])
		);

	/** Runs the given rules and returns their findings, excused ones left out. */
	geometry.run = (rules) => {
		const used = new Set();
		geometry.last = [];
		const found = rules.flatMap((rule) =>
			geometry.rules[rule]().flatMap(({ element, detail, boxes }) => {
				const holder = holders(element).find((each) => excusesOf(each).includes(rule));
				if (holder) {
					used.add(`${rule}|${model.describe(holder)}`);
					return [];
				}
				geometry.last.push({ element, box: element.getBoundingClientRect() });
				return [
					{
						index: geometry.last.length - 1,
						rule,
						element: model.describe(element),
						region: regionOf(element),
						text: model.textOf(element).slice(0, 60),
						detail,
						boxes: boxes.slice(0, 4).map(rounded)
					}
				];
			})
		);
		const excuses = Array.from(document.querySelectorAll(`[${INTENDED}]`)).flatMap((element) => {
			const rulesOf = excusesOf(element);
			const id = (rule) => `${rule}|${model.describe(element)}`;
			return rulesOf.length
				? rulesOf.map((rule) => ({ id: id(rule), used: used.has(id(rule)) }))
				: [{ id: id('malformed'), used: false }];
		});
		return { found, excuses };
	};
})(window.__visualGeometry);

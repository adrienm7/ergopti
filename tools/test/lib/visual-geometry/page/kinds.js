// tools/test/lib/visual-geometry/page/kinds.js

/**
 * ==============================================================================
 * MODULE: One Kind, One Look Rule
 * DESCRIPTION:
 * Elements of one kind on one screen look alike (« two-looks »): the buttons,
 * the fields and the titles of one level share their height, radius, text
 * size and weight.
 *
 * FEATURES & RATIONALE:
 * 1. Only near misses are reported: 36 beside 38 px is a mistake, a large
 *    call to action beside a small button is two roles. NEAR_RATIO parts them.
 * 2. The most common look is the kind's own; each other look is reported once,
 *    on the first element that has it.
 * ==============================================================================
 */

(function (geometry) {
	'use strict';

	const { model, limits } = geometry;

	const KINDS = {
		button: 'button, a.button, a.btn, input[type="button"], input[type="submit"]',
		field:
			'select, input:not([type]), input[type="text"], input[type="search"], input[type="number"], input[type="url"]',
		'title 1': 'h1',
		'title 2': 'h2',
		'title 3': 'h3',
		'title 4': 'h4'
	};
	const OTHER_ROLES =
		'[role="tab"], [role="option"], [role="menuitem"], [role="radio"], [role="switch"], [aria-hidden="true"]';

	/** A button that draws a box around a line of text, so its height means something. */
	function comparable(kind, element) {
		if (element.matches(OTHER_ROLES) || element.closest(geometry.selectors.DRAWINGS)) return false;
		if (kind.startsWith('title')) return true;
		if (!model.painted(element)) return false;
		return (
			kind === 'field' || (model.textOf(element).length > 1 && model.lines(element).length === 1)
		);
	}

	/** The look of an element: what a reader compares between two of a kind. */
	function lookOf(kind, element) {
		const css = model.style(element);
		const box = model.rect(element);
		const look = { 'text size': model.em(element), weight: Number(css.fontWeight) };
		if (!kind.startsWith('title')) {
			look.height = box.bottom - box.top;
			look.fill = css.backgroundColor;
			look.radius = parseFloat(css.borderTopLeftRadius) * (element.currentCSSZoom || 1);
		}
		return look;
	}

	const same = (a, b) => Math.abs(a - b) <= limits.LOOK_PX;
	const traits = (look) => Object.keys(look).filter((name) => name !== 'fill');
	const near = (a, b) => Math.max(a, b) <= Math.min(a, b) * limits.NEAR_RATIO;

	/** Buttons joined in a group lose their radius, a filled one is bolder on purpose. */
	function explained(name, look, common) {
		if (name === 'radius') {
			const [least, most] = [look.radius, common.radius].sort((a, b) => a - b);
			// A pill beside a rounded button is another shape, not a missed one.
			return most > least * limits.SAME_SHAPE;
		}
		return name === 'weight' && look.fill !== undefined && look.fill !== common.fill;
	}

	/** The traits that nearly match between two looks, when none is far apart. */
	function misses(look, common) {
		const names = traits(look).filter((name) => !same(look[name], common[name]));
		const sizes = names.filter((name) => name !== 'weight' && name !== 'radius');
		if (!sizes.every((name) => near(look[name], common[name]))) return [];
		return names.filter((name) => !explained(name, look, common));
	}

	/** The part of the screen that has a scale of its own: a bar, a foot, a dialog, a list's items. */
	const partOf = (element) =>
		[
			element.closest('header, nav, footer, dialog')?.tagName,
			/^H\d$/.test(element.tagName) && element.closest('li') !== null
		].join();

	/** The distinct looks of some elements, each with how many have it and the first of them. */
	function looksOf(kind, elements) {
		const looks = new Map();
		for (const element of elements) {
			const look = lookOf(kind, element);
			const key = traits(look)
				.map((name) => Math.round(look[name] / limits.LOOK_PX))
				.join();
			if (looks.has(key)) looks.get(key).count++;
			else looks.set(key, { element, look, count: 1 });
		}
		return Array.from(looks.values()).sort((a, b) => b.count - a.count);
	}

	const written = (name, look) => (name === 'weight' ? look[name] : geometry.px(look[name]));

	function differing(kind, elements) {
		const [common, ...others] = looksOf(kind, elements);
		return others.flatMap(({ element, look }) => {
			const names = misses(look, common.look);
			if (!names.length) return [];
			const traitsSaid = names.map(
				(name) => `${name} ${written(name, look)} instead of ${written(name, common.look)}`
			);
			return [
				{
					element,
					detail: `another ${kind} than « ${model.describe(common.element)} »: ${traitsSaid.join(', ')}`,
					boxes: [model.rect(element), model.rect(common.element)]
				}
			];
		});
	}

	geometry.rules['two-looks'] = () =>
		Object.entries(KINDS).flatMap(([kind, selector]) => {
			const elements = model
				.elements()
				.filter((element) => element.matches(selector) && comparable(kind, element));
			const parts = Object.values(Object.groupBy(elements, partOf));
			return parts.flatMap((part) => (part.length > 1 ? differing(kind, part) : []));
		});
})(window.__visualGeometry);

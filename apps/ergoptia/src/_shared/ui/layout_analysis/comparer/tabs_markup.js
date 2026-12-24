// packages/analysis/analyzer/src/web/comparer/tabs_markup.js

/**
 * ==============================================================================
 * MODULE: Tabs of the Lab's Analyser
 * DESCRIPTION:
 * The bar of tabs the Comparer and the Optimiser share: the ranking, one layout,
 * two face to face, the measures, and the Optimiser. They are two pages, each
 * mounted on its own, so a tab of the other page carries data-go, which that
 * page hands over with the text and the keyboard in use.
 * ==============================================================================
 */

window.LAYOUT_ANALYSIS_TABS = (function () {
	'use strict';

	// Each tab: its hue, the view it opens and its name.
	const TABS = [
		{ id: 'ranking', hue: 'blue', view: 'overview', name: 'layout_analysis.group.ranking' },
		{ id: 'layout', hue: 'yellow', view: 'details', name: 'layout_analysis.group.layout' },
		{ id: 'duel', hue: 'violet', view: 'duel', name: 'layout_analysis.group.duel' },
		{ id: 'measures', hue: 'red', view: 'fingers', name: 'layout_analysis.group.measures' },
		{ id: 'optimize', hue: 'teal', view: 'prepare', name: 'layout_editor.studio.tab.optimize' }
	];

	/**
	 * The bar of a page.
	 * @param {string} prefix - The page's id prefix; its title is <prefix>-title.
	 * @param {string|null} own - The one tab the page holds, or null for the Comparer,
	 *   which holds the others.
	 * @returns {string}
	 */
	return function tabs(prefix, own) {
		const item = ({ id, hue, view, name }) => {
			const here = own === null ? id !== 'optimize' : id === own;
			const leads = here ? `data-view="${view}" data-tab-of="${id}"` : `data-go="${view}"`;
			return `<li class="subject-${hue}">
				<button type="button" id="${prefix}-group-${id}" ${leads} data-i18n="${name}"></button>
			</li>`;
		};
		return `<nav class="page-tabs" aria-labelledby="${prefix}-title">
		<ul id="${prefix}-tabs">
			${TABS.map(item).join('\n\t\t\t')}
		</ul>
	</nav>`;
	};
})();

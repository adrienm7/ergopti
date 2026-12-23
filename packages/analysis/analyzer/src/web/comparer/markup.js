// packages/analysis/analyzer/src/web/comparer/markup.js

/**
 * ==============================================================================
 * MODULE: Markup of the Comparer
 * DESCRIPTION:
 * The elements comparer_page.js mounts and fills: the bar of tabs and filters,
 * one side sheet per filter, the answer block and the views. A view answers
 * one question of its tab (answer_page.js); its words are locale keys.
 * Needs sheets_markup.js and views_markup.js.
 * ==============================================================================
 */

window.LAYOUT_ANALYSIS_MARKUP = (function () {
	'use strict';

	return `<header class="page-top">
	<h1 id="la-title" data-i18n="layout_analysis.title"></h1>
	<nav class="page-tabs" aria-labelledby="la-title">
		<ul id="la-tabs">
			<li class="subject-blue">
				<button type="button" id="la-group-ranking" data-view="overview" data-tab-of="ranking" data-i18n="layout_analysis.group.ranking"></button>
			</li>
			<li class="subject-yellow">
				<button type="button" id="la-group-layout" data-view="details" data-tab-of="layout" data-i18n="layout_analysis.group.layout"></button>
			</li>
			<li class="subject-violet">
				<button type="button" id="la-group-duel" data-view="duel" data-tab-of="duel" data-i18n="layout_analysis.group.duel"></button>
			</li>
			<li class="subject-red">
				<button type="button" id="la-group-measures" data-view="fingers" data-tab-of="measures" data-i18n="layout_analysis.group.measures"></button>
			</li>
		</ul>
	</nav>
	<section class="page-search search-field" role="search" aria-labelledby="measure_search_label">
		<label id="measure_search_label" for="measure_search" data-i18n="ui_typing.page_search"></label>
		<input type="search" id="measure_search" autocomplete="off" aria-describedby="measure_search_status" />
		<output id="measure_search_status" class="la-sr-only"></output>
		<ul id="measure_search_results" hidden></ul>
	</section>
	<button type="button" id="page_filters_toggle" class="page-filters-toggle" aria-expanded="false" aria-controls="page_filters" data-i18n="ui_typing.page_filters"></button>
	<section id="page_filters" class="page-filters" aria-labelledby="page_filters_toggle">
		<button type="button" class="filter-btn la-open" data-side="text" aria-expanded="false" aria-controls="la-side-text">
			<small data-i18n="layout_analysis.corpus.label"></small> <strong id="la-now-text"></strong>
		</button>
		<button type="button" class="filter-btn la-open" data-side="board" aria-expanded="false" aria-controls="la-side-board">
			<small data-i18n="layout_analysis.keyboard.label"></small> <strong id="la-now-board"></strong>
		</button>
		<button type="button" class="filter-btn la-open" data-side="layouts" aria-expanded="false" aria-controls="la-side-layouts">
			<small data-i18n="layout_analysis.layouts.label"></small> <strong id="la-now-layouts"></strong>
		</button>
		<button type="button" class="filter-btn la-open" data-side="score" aria-expanded="false" aria-controls="la-side-score">
			<small data-i18n="layout_analysis.table.score"></small> <strong id="la-now-score"></strong>
		</button>
		<button id="la-share" class="filter-btn la-share" type="button" data-i18n="layout_analysis.share.button"></button>
		<button type="button" class="filter-btn la-open" data-side="help" aria-expanded="false" aria-controls="la-side-help" data-i18n="layout_analysis.tab.help"></button>
	</section>
</header>

${window.LAYOUT_ANALYSIS_SHEETS}

<section id="la-results" class="page-main la-results" aria-labelledby="la-title">
	<nav class="page-steps subject-blue" data-steps-of="ranking" aria-labelledby="la-group-ranking">
		<ul>
			<li><button type="button" id="la-tab-overview" data-view="overview" data-i18n="layout_analysis.tab.overview"></button></li>
			<li><button type="button" id="la-tab-table" data-view="table" data-i18n="layout_analysis.tab.table"></button></li>
			<li><button type="button" id="la-tab-pareto" data-view="pareto" data-i18n="layout_analysis.tab.pareto"></button></li>
			<li><button type="button" id="la-tab-analysers" data-view="analysers" data-i18n="layout_analysis.tab.analysers"></button></li>
		</ul>
	</nav>
	<nav class="page-steps subject-yellow" data-steps-of="layout" aria-labelledby="la-group-layout" hidden>
		<ul>
			<li><button type="button" id="la-tab-details" data-view="details" data-i18n="layout_analysis.tab.details"></button></li>
			<li><button type="button" id="la-tab-load" data-view="load" data-i18n="layout_analysis.tab.load"></button></li>
			<li><button type="button" id="la-tab-chains" data-view="chains" data-i18n="layout_analysis.tab.chains"></button></li>
			<li><button type="button" id="la-tab-trace" data-view="trace" data-i18n="layout_analysis.tab.trace"></button></li>
			<li><button type="button" id="la-tab-typing" data-view="typing" data-i18n="layout_analysis.tab.typing"></button></li>
			<li><button type="button" id="la-tab-figures" data-view="figures" data-i18n="layout_analysis.tab.figures"></button></li>
		</ul>
	</nav>
	<nav class="page-steps subject-violet" data-steps-of="duel" aria-labelledby="la-group-duel" hidden>
		<ul>
			<li><button type="button" id="la-tab-duel" data-view="duel" data-i18n="layout_analysis.tab.duel"></button></li>
			<li><button type="button" id="la-tab-heatmaps" data-view="heatmaps" data-i18n="layout_analysis.tab.heatmaps"></button></li>
		</ul>
	</nav>
	<nav class="page-steps subject-red" data-steps-of="measures" aria-labelledby="la-group-measures" hidden>
		<ul>
			<li><button type="button" id="la-tab-fingers" data-view="fingers" data-i18n="layout_analysis.tab.fingers"></button></li>
			<li><button type="button" id="la-tab-bigrams" data-view="bigrams" data-i18n="layout_analysis.tab.bigrams"></button></li>
			<li><button type="button" id="la-tab-trigrams" data-view="trigrams" data-i18n="layout_analysis.tab.trigrams"></button></li>
			<li><button type="button" id="la-tab-rows" data-view="rows" data-i18n="layout_analysis.tab.rows"></button></li>
			<li><button type="button" id="la-tab-misc" data-view="misc" data-i18n="layout_analysis.tab.misc"></button></li>
			<li><button type="button" id="la-tab-custom" data-view="custom" data-i18n="layout_analysis.tab.custom"></button></li>
		</ul>
	</nav>
	<p id="la-frame" class="page-wide la-heat-controls la-frame" hidden>
		<label class="la-filter-field" data-i18n-text="layout_analysis.frame.main">
			<select id="la-frame-main"></select>
		</label>
		<label class="la-filter-field" data-i18n-text="layout_analysis.frame.comp">
			<select id="la-frame-comp"></select>
		</label>
	</p>
	<p id="la-share-status" class="la-muted la-line" role="status" hidden></p>
	<header class="answer subject-blue">
		<h2 id="answer_title" class="answer-title"></h2>
		<p class="answer-note"></p>
		<p class="answer-figure"><strong></strong> <small></small></p>
		<figure class="answer-drawing"></figure>
	</header>
	<p id="la-status" class="la-status la-line" role="status" aria-live="polite"></p>
${window.LAYOUT_ANALYSIS_VIEWS}
</section>`;
})();

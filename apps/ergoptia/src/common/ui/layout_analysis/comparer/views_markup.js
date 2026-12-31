// packages/analysis/analyzer/src/web/comparer/views_markup.js

/**
 * ==============================================================================
 * MODULE: Views of the Comparer
 * DESCRIPTION:
 * The cards of each view, under the tab whose question they answer: the
 * ranking (score, table, two measures, other analysers), one layout, two
 * layouts face to face, and the measures by theme. comparer/markup.js places
 * them below the answer block.
 * ==============================================================================
 */

window.LAYOUT_ANALYSIS_VIEWS = (function () {
	'use strict';

	return `	<section role="region" class="page-view subject-blue" id="view_overview" data-tab="ranking" aria-labelledby="answer_title">
		<section role="region" class="page-card la-leaders-box" aria-labelledby="la-leaders-label">
			<h3 id="la-leaders-label" data-i18n="layout_analysis.leaders.title"></h3>
			<dl id="la-leaders" class="la-leaders"></dl>
		</section>
		<section role="region" class="page-card" aria-labelledby="la-chart-label">
			<h3 id="la-chart-label" data-i18n="layout_analysis.chart.title"></h3>
			<p class="la-muted" data-i18n="layout_analysis.chart.caption"></p>
			<table id="la-chart" class="la-chart la-bars" role="table" aria-labelledby="la-chart-label"></table>
		</section>
	</section>
	<section role="region" class="page-view subject-blue" id="view_table" data-tab="ranking" aria-labelledby="answer_title" hidden>
		<section class="page-card">
			<h3 id="la-ranking-label" data-i18n="layout_analysis.ranking.title"></h3>
			<details id="la-table-options" class="la-table-options">
				<summary id="la-table-columns" data-i18n="layout_analysis.table.columns"></summary>
				<fieldset id="la-column-list" class="la-column-list">
					<legend class="la-sr-only" data-i18n="layout_analysis.table.columns"></legend>
				</fieldset>
			</details>
			<label id="la-table-relative-label" class="la-check">
				<input id="la-table-relative" type="checkbox" aria-describedby="la-table-relative-help" />
			</label>
			<p id="la-table-relative-help" class="la-muted" hidden></p>
			<div class="la-ranking-tools">
				<label class="la-check" data-i18n-text="layout_analysis.table.fold">
					<input id="la-table-fold" type="checkbox" aria-describedby="la-table-fold-help" />
				</label>
				<p id="la-table-fold-help" class="la-muted" data-i18n="layout_analysis.table.fold_help"></p>
				<button id="la-table-csv" class="la-csv-button" type="button" data-i18n-text="layout_analysis.table.csv">
					<svg class="la-row-icon" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
						<path d="M12 3v12m0 0-5-5m5 5 5-5M4 17v3h16v-3" />
					</svg>
				</button>
			</div>
			<p id="la-table-csv-status" class="la-muted" role="status"></p>
			<section role="region" class="la-table-wrap" tabindex="0" aria-labelledby="la-ranking-label">
				<table id="la-table" class="la-table"></table>
			</section>
		</section>
	</section>
	<section role="region" class="page-view subject-blue" id="view_pareto" data-tab="ranking" aria-labelledby="answer_title" hidden>
		<p class="la-muted la-tab-intro page-wide" data-i18n="layout_analysis.pareto.intro"></p>
		<p class="la-heat-controls page-wide">
			<label class="la-filter-field" data-i18n-text="layout_analysis.pareto.x">
				<select id="la-pareto-x"></select>
			</label>
			<label class="la-filter-field" data-i18n-text="layout_analysis.pareto.y">
				<select id="la-pareto-y"></select>
			</label>
			<label class="la-check" data-i18n-text="layout_analysis.pareto.front_only">
				<input id="la-pareto-front" type="checkbox" />
			</label>
		</p>
		<p id="la-pareto-summary" class="la-muted page-wide"></p>
		<section role="region" class="page-card" aria-labelledby="la-pareto-chart-label">
			<h3 id="la-pareto-chart-label" data-i18n="layout_analysis.pareto.chart"></h3>
			<ul class="la-legend">
				<li data-i18n-text="layout_analysis.pareto.legend_front"><span class="la-swatch la-swatch-cat-1" aria-hidden="true"></span></li>
				<li data-i18n-text="layout_analysis.pareto.legend_other"><span class="la-swatch la-swatch-muted" aria-hidden="true"></span></li>
				<li data-i18n-text="layout_analysis.pareto.legend_details"><span class="la-swatch la-swatch-ring" aria-hidden="true"></span></li>
				<li data-i18n-text="layout_analysis.pareto.legend_versus"><span class="la-swatch la-swatch-versus" aria-hidden="true"></span></li>
			</ul>
			<figure id="la-pareto-chart" class="la-pareto-chart"></figure>
		</section>
		<section role="region" class="page-card" aria-labelledby="la-pareto-spread-label">
			<h3 id="la-pareto-spread-label"></h3>
			<p id="la-pareto-spread-text" class="la-muted"></p>
			<figure id="la-pareto-spread" class="la-pareto-chart"></figure>
			<p id="la-pareto-quantiles-note" class="la-muted" data-i18n="layout_analysis.pareto.quantiles_note"></p>
			<h4 id="la-pareto-quantiles-label"></h4>
			<section role="region" class="la-table-wrap" tabindex="0" aria-labelledby="la-pareto-quantiles-label">
				<table id="la-pareto-quantiles" class="la-table"></table>
			</section>
		</section>
		<section class="page-card">
			<h3 id="la-pareto-table-label" data-i18n="layout_analysis.pareto.table"></h3>
			<section role="region" class="la-table-wrap" tabindex="0" aria-labelledby="la-pareto-table-label">
				<table id="la-pareto-table" class="la-table" data-words="5"></table>
			</section>
		</section>
	</section>
	<section role="region" class="page-view subject-blue" id="view_analysers" data-tab="ranking" aria-labelledby="answer_title" hidden>
		<section id="la-analysers" class="page-card" hidden></section>
	</section>
	<section role="region" class="page-view subject-yellow" id="view_details" data-tab="layout" aria-labelledby="answer_title" hidden>
		<header class="page-card la-details">
			<h3 id="la-details-title"></h3>
			<p class="la-muted">
				<small id="la-details-credit" class="la-details-credit"></small>
				<a id="la-details-link" target="_blank" rel="noopener" hidden></a>
				<small id="la-details-licence" class="la-details-credit"></small>
			</p>
			<p id="la-unsupported" class="la-muted"></p>
		</header>
		<section class="page-card">
			<h3 data-i18n="layout_analysis.details.heatmap"></h3>
			<p class="la-heat-controls">
				<label class="la-sr-only" for="la-heat-metric" data-i18n="layout_analysis.details.heatmap"></label>
				<select id="la-heat-metric"></select>
				<label class="la-filter-field" data-i18n-text="layout_analysis.heat.level">
					<select id="la-heat-level"></select>
				</label>
				<label id="la-heat-diff-field" class="la-check" hidden>
					<input id="la-heat-diff" type="checkbox" />
				</label>
			</p>
			<figure id="la-heatmap" class="la-heatmap"></figure>
			<div id="la-heatmap-image"></div>
			<p id="la-heat-legend" class="la-heat-legend"></p>
			<details id="la-heat-table-box" class="la-section">
				<summary id="la-heat-table-name" data-i18n="layout_analysis.heat.table"></summary>
				<section role="region" class="la-table-wrap" tabindex="0" aria-labelledby="la-heat-table-name">
					<table id="la-heat-table" class="la-table"></table>
				</section>
			</details>
		</section>
		<section class="page-card is-half">
			<h3 id="la-contributions-label" data-i18n="layout_analysis.details.contributions"></h3>
			<table id="la-contributions" class="la-bars" aria-labelledby="la-contributions-label" role="table"></table>
		</section>
		<section class="page-card is-half">
			<h3 id="la-standing-label" data-i18n="layout_analysis.standing.title"></h3>
			<p class="la-muted" data-i18n="layout_analysis.standing.caption"></p>
			<table id="la-standing" class="la-bars" aria-labelledby="la-standing-label" role="table"></table>
		</section>
	</section>
	<section role="region" class="page-view subject-yellow" id="view_load" data-tab="layout" aria-labelledby="answer_title" hidden>
		<section class="page-card is-half la-detail-loads">
		<h3 id="la-fingers-label" data-i18n="layout_analysis.details.fingers"></h3>
		<p class="la-muted" data-i18n="layout_analysis.details.fingers_caption"></p>
		<ul class="la-legend">
			<li data-i18n-text="layout_analysis.details.share_mark"><span class="la-swatch la-swatch-load" aria-hidden="true"></span></li>
			<li data-i18n-text="layout_analysis.details.ideal_mark"><span class="la-swatch la-swatch-ideal" aria-hidden="true"></span></li>
		</ul>
		<table id="la-fingers" class="la-bars" aria-labelledby="la-fingers-label" role="table"></table>
		<h3 id="la-hands-rows-label" data-i18n="layout_analysis.details.hands_rows"></h3>
		<table id="la-hands-rows" class="la-bars" aria-labelledby="la-hands-rows-label" role="table"></table>
		</section>
		<section class="page-card is-half">
			<h3 id="la-travel-label" data-i18n="layout_analysis.travel.title"></h3>
			<p class="la-muted" data-i18n="layout_analysis.travel.caption"></p>
			<table id="la-travel" class="la-bars" aria-labelledby="la-travel-label" role="table"></table>
		</section>
	</section>
	<section role="region" class="page-view subject-yellow" id="view_chains" data-tab="layout" aria-labelledby="answer_title" hidden>
		<section role="region" class="page-card" aria-labelledby="la-ngrams-label">
			<h3 id="la-ngrams-label" data-i18n="layout_analysis.ngrams.title"></h3>
			<p id="la-ngrams-caption" class="la-muted"></p>
			<div class="la-ngrams-view">
				<figure id="la-ngrams-board" class="la-heatmap la-ngrams-board"></figure>
				<div id="la-ngrams-list"></div>
			</div>
		</section>
		<section class="page-card">
			<h3 id="la-worst-name" data-i18n="layout_analysis.worst.title"></h3>
			<p class="la-muted" data-i18n="layout_analysis.worst.caption"></p>
			<label for="la-worst-event" data-i18n="layout_analysis.worst.event"></label>
			<select id="la-worst-event"></select>
			<section role="region" class="la-table-wrap" tabindex="0" aria-labelledby="la-worst-name">
				<table id="la-worst" class="la-table"></table>
			</section>
		</section>
		<section class="page-card">
			<h3 data-i18n="layout_analysis.classes.title"></h3>
			<h4 id="la-bigram-classes-label" data-i18n="layout_analysis.classes.bigrams"></h4>
			<table id="la-bigram-classes" class="la-bars" aria-labelledby="la-bigram-classes-label" role="table"></table>
			<h4 id="la-trigram-classes-label" data-i18n="layout_analysis.classes.trigrams"></h4>
			<table id="la-trigram-classes" class="la-bars" aria-labelledby="la-trigram-classes-label" role="table"></table>
		</section>
		<section class="page-card">
			<h3 id="la-movement-name" data-i18n="layout_analysis.movement.title"></h3>
			<p class="la-muted" data-i18n="layout_analysis.movement.caption"></p>
			<p class="la-movement-rank">
				<button type="button" id="la-movement-rank" aria-describedby="la-movement-rank-note" data-i18n="layout_analysis.movement.rank"></button>
			</p>
			<p id="la-movement-rank-note" class="la-muted" data-i18n="layout_analysis.movement.rank_note"></p>
			<p id="la-movement-rank-status" class="la-muted" role="status"></p>
			<section role="region" class="la-table-wrap" tabindex="0" aria-labelledby="la-movement-name">
				<table id="la-movement" class="la-table"></table>
			</section>
			<h4 id="la-rhythm-name" data-i18n="layout_analysis.movement.rhythm_title"></h4>
			<p class="la-muted" data-i18n="layout_analysis.movement.rhythm_caption"></p>
			<section role="region" class="la-table-wrap" tabindex="0" aria-labelledby="la-rhythm-name">
				<table id="la-rhythm" class="la-table"></table>
			</section>
		</section>
		<section class="page-card">
			<h3 data-i18n="layout_analysis.matrix.title"></h3>
			<p id="la-matrix-caption" class="la-muted"></p>
			<label for="la-matrix-by" data-i18n="layout_analysis.matrix.by"></label>
			<select id="la-matrix-by"></select>
			<p id="la-matrix-legend" class="la-heat-legend"></p>
			<section role="region" class="la-matrix-wrap" tabindex="0" aria-labelledby="la-matrix-caption">
				<table id="la-matrix" class="la-matrix"></table>
			</section>
			<h4 id="la-matrix-pairs-name" data-i18n="layout_analysis.matrix.table"></h4>
			<p id="la-matrix-count" class="la-muted"></p>
			<section role="region" class="la-table-wrap" tabindex="0" aria-labelledby="la-matrix-pairs-name">
				<table id="la-matrix-pairs" class="la-table" data-words="2 5"></table>
			</section>
		</section>
	</section>
	<section role="region" class="page-view subject-yellow" id="view_trace" data-tab="layout" aria-labelledby="answer_title" hidden>
		<section class="page-card">
			<h3 data-i18n="layout_analysis.words.title"></h3>
			<p class="la-muted" data-i18n="layout_analysis.words.caption"></p>
			<p id="la-words-none" class="la-muted" data-i18n="layout_analysis.words.none" hidden></p>
			<section id="la-words-body">
				<p id="la-words-mean" class="la-muted"></p>
				<h4 id="la-words-bins-label" data-i18n="layout_analysis.words.distribution"></h4>
				<table id="la-words-bins" class="la-bars" aria-labelledby="la-words-bins-label" role="table"></table>
				<h4 id="la-words-name" data-i18n="layout_analysis.words.hardest"></h4>
				<section role="region" class="la-table-wrap" tabindex="0" aria-labelledby="la-words-name">
					<table id="la-words" class="la-table" data-words="4"></table>
				</section>
			</section>
		</section>
		<p class="la-muted la-tab-intro page-wide" data-i18n="layout_analysis.trace.intro"></p>
		<section class="page-card">
			<p class="la-field la-trace-field">
				<label for="la-trace-text" data-i18n="layout_analysis.trace.text"></label>
				<textarea id="la-trace-text" rows="3" maxlength="2000" aria-describedby="la-trace-note"></textarea>
			</p>
			<p id="la-trace-note" class="la-muted" data-i18n="layout_analysis.trace.note"></p>
			<div id="la-trace-out"></div>
		</section>
	</section>
	<section role="region" class="page-view subject-yellow" id="view_typing" data-tab="layout" aria-labelledby="answer_title" hidden>
		<section class="page-card is-half">
			<h3 id="la-layers-label" data-i18n="layout_analysis.layers.title"></h3>
			<p class="la-muted" data-i18n="layout_analysis.layers.caption"></p>
			<table id="la-layers" class="la-bars" aria-labelledby="la-layers-label" role="table"></table>
		</section>
		<section class="page-card is-half">
			<h3 data-i18n="layout_analysis.details.simplicity"></h3>
			<table id="la-simplicity" class="la-table"></table>
		</section>
		<section class="page-card">
			<h3 id="la-typing-name" data-i18n="layout_analysis.details.typing"></h3>
			<p id="la-typing-caption" class="la-muted"></p>
			<section role="region" class="la-table-wrap" tabindex="0" aria-labelledby="la-typing-name">
				<table id="la-typing" class="la-table" data-words="2"></table>
			</section>
		</section>
		<section id="la-tap-holds-box" class="page-card" hidden>
			<h3 id="la-tap-holds-name" data-i18n="layout_analysis.tap_hold.title"></h3>
			<p class="la-muted" data-i18n="layout_analysis.tap_hold.note"></p>
			<p id="la-tap-holds-summary" class="la-muted"></p>
			<section role="region" class="la-table-wrap" tabindex="0" aria-labelledby="la-tap-holds-name">
				<table id="la-tap-holds" class="la-table"></table>
			</section>
		</section>
	</section>
	<section role="region" class="page-view subject-yellow" id="view_figures" data-tab="layout" aria-labelledby="answer_title" hidden>
		<section class="page-card">
			<h3 id="la-metrics-name" data-i18n="layout_analysis.details.metrics"></h3>
			<section role="region" class="la-table-wrap" tabindex="0" aria-labelledby="la-metrics-name">
				<table id="la-metrics" class="la-table"></table>
			</section>
		</section>
	</section>
	<section role="region" class="page-view subject-violet" id="view_duel" data-tab="duel" aria-labelledby="answer_title" hidden>
		<section id="la-frame-diff" class="page-card la-frame-diff">
			<h3 id="la-frame-diff-label"></h3>
			<p id="la-frame-diff-none" class="la-muted" data-i18n="layout_analysis.frame.diff_none"></p>
			<section role="region" id="la-frame-diff-wrap" class="la-table-wrap" tabindex="0" aria-labelledby="la-frame-diff-label">
				<table id="la-frame-diff-table" class="la-table"></table>
			</section>
		</section>
	</section>
	<section role="region" class="page-view subject-violet" id="view_heatmaps" data-tab="duel" aria-labelledby="answer_title" hidden>
		<p class="page-wide la-muted la-tab-intro" data-i18n="layout_analysis.tab.intro_heatmaps"></p>
		<p class="la-heat-controls page-wide">
			<label class="la-filter-field" data-i18n-text="layout_analysis.heats.metric">
				<select id="la-heats-metric"></select>
			</label>
			<label class="la-filter-field" data-i18n-text="layout_analysis.heats.count">
				<select id="la-heats-count"></select>
			</label>
			<label class="la-check" data-i18n-text="layout_analysis.heats.shared">
				<input id="la-heats-shared" type="checkbox" />
			</label>
			<label class="la-filter-field" data-i18n-text="layout_analysis.heat.level">
				<select id="la-heats-level"></select>
			</label>
		</p>
		<p id="la-heats-legend" class="la-heat-legend page-wide"></p>
		<div id="la-heats" class="la-heat-grid page-wide"></div>
	</section>
	<section role="region" class="page-view subject-red" id="view_fingers" data-tab="measures" aria-labelledby="answer_title" hidden>
		<p class="page-wide la-muted la-tab-intro" data-i18n="layout_analysis.tab.intro_fingers"></p>
		<section class="page-card">
			<h3 id="la-finger-table-label" data-i18n="layout_analysis.fingers.title"></h3>
			<p class="la-muted" data-i18n="layout_analysis.fingers.caption"></p>
			<ul class="la-legend">
				<li data-i18n-text="layout_analysis.fingers.over"><span class="la-swatch la-swatch-more" aria-hidden="true"></span></li>
				<li data-i18n-text="layout_analysis.fingers.under"><span class="la-swatch la-swatch-less" aria-hidden="true"></span></li>
			</ul>
			<section role="region" class="la-table-wrap" tabindex="0" aria-labelledby="la-finger-table-label">
				<table id="la-finger-table" class="la-table la-heat-table"></table>
			</section>
		</section>
		<section role="region" class="page-card" aria-labelledby="la-hands-label">
			<h3 id="la-hands-label" data-i18n="layout_analysis.hands.title"></h3>
			<p class="la-muted" data-i18n="layout_analysis.hands.caption"></p>
			<ul id="la-hands-legend" class="la-legend"></ul>
			<table id="la-hands" class="la-bars" aria-labelledby="la-hands-label" role="table"></table>
		</section>
		<div id="la-charts-fingers" class="la-chart-grid page-wide"></div>
	</section>
	<section role="region" class="page-view subject-red" id="view_bigrams" data-tab="measures" aria-labelledby="answer_title" hidden>
		<p class="page-wide la-muted la-tab-intro" data-i18n="layout_analysis.tab.intro_bigrams"></p>
		<div id="la-charts-bigrams" class="la-chart-grid page-wide"></div>
	</section>
	<section role="region" class="page-view subject-red" id="view_trigrams" data-tab="measures" aria-labelledby="answer_title" hidden>
		<p class="page-wide la-muted la-tab-intro" data-i18n="layout_analysis.tab.intro_trigrams"></p>
		<section role="region" class="page-card" aria-labelledby="la-trigram-mix-label">
			<h3 id="la-trigram-mix-label" data-i18n="layout_analysis.trigram_mix.title"></h3>
			<p class="la-muted" data-i18n="layout_analysis.trigram_mix.caption"></p>
			<figure id="la-trigram-mix"></figure>
		</section>
		<div id="la-charts-trigrams" class="la-chart-grid page-wide"></div>
	</section>
	<section role="region" class="page-view subject-red" id="view_rows" data-tab="measures" aria-labelledby="answer_title" hidden>
		<p class="page-wide la-muted la-tab-intro" data-i18n="layout_analysis.tab.intro_rows"></p>
		<section role="region" class="page-card" aria-labelledby="la-row-mix-label">
			<h3 id="la-row-mix-label" data-i18n="layout_analysis.row_mix.title"></h3>
			<p class="la-muted" data-i18n="layout_analysis.row_mix.caption"></p>
			<figure id="la-row-mix"></figure>
		</section>
		<section class="page-card">
			<h3 id="la-travel-table-label" data-i18n="layout_analysis.travel.title"></h3>
			<p class="la-muted" data-i18n="layout_analysis.travel.caption"></p>
			<p id="la-travel-legend" class="la-heat-legend"></p>
			<section role="region" class="la-table-wrap" tabindex="0" aria-labelledby="la-travel-table-label">
				<table id="la-travel-table" class="la-table la-heat-table"></table>
			</section>
		</section>
		<div id="la-charts-rows" class="la-chart-grid page-wide"></div>
	</section>
	<section role="region" class="page-view subject-red" id="view_misc" data-tab="measures" aria-labelledby="answer_title" hidden>
		<p class="page-wide la-muted la-tab-intro" data-i18n="layout_analysis.tab.intro_misc"></p>
		<div id="la-charts-misc" class="la-chart-grid page-wide"></div>
	</section>
	<section role="region" class="page-view subject-red" id="view_custom" data-tab="measures" aria-labelledby="answer_title" hidden>
		<section id="la-user-metrics-box" class="page-card">
			<h3 id="la-user-metrics-name" data-i18n="layout_analysis.user_metrics.title"></h3>
			<p class="la-muted" data-i18n="layout_analysis.user_metrics.caption"></p>
			<ol id="la-user-metrics-list" class="la-user-metrics-list"></ol>
			<p class="la-user-metrics-actions">
				<button type="button" id="la-user-metrics-add" data-i18n="layout_analysis.user_metrics.add"></button>
				<output id="la-user-metrics-full" class="la-muted"></output>
			</p>
			<details class="la-query-names">
				<summary id="la-user-metrics-names-title" data-i18n="layout_analysis.user_metrics.names"></summary>
				<ul id="la-user-metrics-names" aria-labelledby="la-user-metrics-names-title"></ul>
			</details>
			<section role="region" class="la-table-wrap" tabindex="0" aria-labelledby="la-user-metrics-name">
				<table id="la-user-metrics" class="la-table" data-words="2"></table>
			</section>
			<p class="la-user-metrics-actions">
				<button type="button" id="la-user-metrics-all" data-i18n="layout_analysis.user_metrics.measure_all"></button>
			</p>
			<p id="la-user-metrics-status" class="la-muted" role="status"></p>
			<h4 id="la-user-metrics-all-name" data-i18n="layout_analysis.user_metrics.all_title" hidden></h4>
			<section role="region" id="la-user-metrics-all-wrap" class="la-table-wrap" tabindex="0" aria-labelledby="la-user-metrics-all-name" hidden>
				<table id="la-user-metrics-ranking" class="la-table"></table>
			</section>
		</section>
	</section>`;
})();

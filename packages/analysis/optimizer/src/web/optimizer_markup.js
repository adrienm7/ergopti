// packages/analysis/optimizer/src/web/optimizer_markup.js

/**
 * ==============================================================================
 * MODULE: Markup of the Optimiser
 * DESCRIPTION:
 * The elements optimizer_page.js mounts and fills: the Lab's bar of tabs, the
 * text and the keyboard, the answer block, the search's own controls, and the
 * four views (prepare, result, other options, small swaps). Its words are locale
 * keys. Needs layout_analysis/comparer/tabs_markup.js.
 * ==============================================================================
 */

window.LAYOUT_OPTIMIZER_MARKUP = (function () {
	'use strict';

	return `<header class="page-top">
	<div class="page-top-row">
		<h1 id="lo-title" data-i18n="layout_analysis.title"></h1>
		${window.LAYOUT_ANALYSIS_TABS('lo', 'optimize')}
		<button type="button" id="lo-filters-toggle" class="page-filters-toggle" aria-expanded="false" aria-controls="lo-filters" data-i18n="ui_typing.page_filters"></button>
		<section role="region" id="lo-filters" class="page-filters lo-header" data-i18n-aria-label="ui_typing.page_filters">
			<p class="lo-filter"><label for="lo-corpus" data-i18n="layout_analysis.corpus.label"></label>
				<select id="lo-corpus"></select></p>
			<p class="lo-filter"><label for="lo-keyboard" data-i18n="layout_optimizer.keyboard"></label>
				<select id="lo-keyboard"></select></p>
		</section>
	</div>
</header>
<section role="region" id="lo-page" class="page-main" aria-labelledby="lo-title">
	<nav class="page-steps subject-teal" data-steps-of="optimize" aria-labelledby="lo-group-optimize">
		<ul>
			<li><button type="button" id="lo-step-prepare" data-view="prepare" data-i18n="layout_optimizer.view.prepare"></button></li>
			<li><button type="button" id="lo-step-result" data-view="result" data-i18n="layout_optimizer.view.result"></button></li>
			<li><button type="button" id="lo-step-others" data-view="others" data-i18n="layout_optimizer.view.others"></button></li>
			<li><button type="button" id="lo-step-swaps" data-view="swaps" data-i18n="layout_optimizer.view.swaps"></button></li>
		</ul>
	</nav>
	<header class="answer subject-teal">
		<h2 id="lo-answer-title" class="answer-title"></h2>
		<p class="answer-note"></p>
		<p class="answer-figure"><strong></strong> <small></small></p>
		<figure class="answer-drawing"></figure>
	</header>
	<section role="region" class="lo-launch subject-teal is-ready" aria-labelledby="lo-run">
		<button type="button" id="lo-run" data-geometry-intended="two-looks: the page's one main action is larger than its tools" class="lo-primary" data-i18n="layout_optimizer.run"></button>
		<button type="button" id="lo-stop" data-i18n="layout_optimizer.stop" disabled hidden></button>
		<button type="button" id="lo-retry" class="lo-primary" data-i18n="layout_optimizer.retry" hidden></button>
		<p id="lo-status" class="lo-muted" role="status" aria-live="polite"></p>
		<progress id="lo-progress" max="1" value="0" aria-labelledby="lo-status"></progress>
	</section>
	<section role="region" class="page-view lo-view subject-teal" id="lo-view_prepare" data-tab="optimize" aria-labelledby="lo-answer-title">
		<section role="region" class="page-card is-half" aria-labelledby="lo-setup-title">
			<h3 id="lo-setup-title" data-i18n="layout_optimizer.result.start"></h3>
			<p class="lo-field"><label for="lo-start" data-i18n="layout_optimizer.start.label"></label>
				<select id="lo-start"></select></p>
			<fieldset class="lo-radios">
				<legend data-i18n="layout_optimizer.start.mode"></legend>
				<input type="radio" name="lo-start-mode" id="lo-start-mode-layout" value="layout" checked />
				<label for="lo-start-mode-layout" data-i18n="layout_optimizer.start.mode_layout"></label>
				<input type="radio" name="lo-start-mode" id="lo-start-mode-random" value="random" />
				<label for="lo-start-mode-random" data-i18n="layout_optimizer.start.mode_random"></label>
			</fieldset>
			<fieldset id="lo-custom" class="lo-field lo-custom" hidden>
				<legend class="lo-sr-only" data-i18n="layout_optimizer.corpus.custom"></legend>
				<textarea id="lo-text" rows="4" data-i18n-placeholder="layout_optimizer.corpus.paste_placeholder" data-i18n-aria-label="layout_optimizer.corpus.paste_placeholder"></textarea>
				<p class="lo-file"><label for="lo-file" data-i18n="layout_optimizer.corpus.file"></label>
					<input id="lo-file" type="file" accept=".txt,.md,.csv,.tsv,.html,.htm,.json,.tex,.docx,.odt,.pdf" /></p>
				<p id="lo-text-status" class="lo-muted" role="status" aria-live="polite"></p>
			</fieldset>
			<p class="lo-field lo-method">
				<label for="lo-method" data-i18n="layout_optimizer.method.label"></label>
				<select id="lo-method" aria-describedby="lo-method-help"></select>
			</p>
			<p id="lo-method-help" class="lo-muted lo-method-help"></p>
			<details class="lo-advanced">
				<summary data-i18n="layout_optimizer.budget.advanced"></summary>
				<div class="lo-row">
					<p class="lo-field"><label for="lo-seconds" data-i18n="layout_optimizer.budget.seconds"></label>
						<input id="lo-seconds" type="number" min="1" max="3600" step="1" /></p>
					<p class="lo-field"><label for="lo-iterations" data-i18n="layout_optimizer.budget.iterations"></label>
						<input id="lo-iterations" type="number" min="10" max="1000000" step="10" /></p>
					<p class="lo-field"><label for="lo-restarts" data-i18n="layout_optimizer.budget.restarts"></label>
						<input id="lo-restarts" type="number" min="1" max="64" step="1" /></p>
					<p class="lo-field"><label for="lo-seed" data-i18n="layout_optimizer.budget.seed"></label>
						<input id="lo-seed" type="number" min="0" max="4294967295" step="1" /></p>
					<p class="lo-field"><label for="lo-accuracy" data-i18n="layout_optimizer.budget.accuracy"></label>
						<select id="lo-accuracy" data-i18n-option-prefix="layout_optimizer.accuracy">
							<option value="full"></option>
							<option value="fast"></option>
						</select></p>
				</div>
				<p class="lo-muted" data-i18n="layout_optimizer.budget.help"></p>
			</details>
		</section>
		<section role="region" class="page-card is-half lo-settings" aria-labelledby="lo-settings-title">
			<h3 id="lo-settings-title" data-i18n="layout_optimizer.settings.title"></h3>
			<p class="lo-muted" data-i18n="layout_optimizer.settings.help"></p>
			<ul id="lo-settings-list" class="lo-settings-list"></ul>
			<button type="button" id="lo-settings-edit" data-geometry-intended="two-looks: a tool beside the main action" data-i18n="layout_optimizer.settings.edit"></button>
			<div id="lo-shortcuts-box" class="lo-field lo-shortcuts">
				<p id="lo-shortcuts-magic" class="lo-muted" hidden></p>
			</div>
		</section>
		<section role="region" class="page-card" aria-labelledby="lo-place-title">
			<h3 id="lo-place-title" data-i18n="layout_optimizer.place.title"></h3>
			<div class="lo-tabs" role="tablist" aria-labelledby="lo-place-title">
				<button type="button" role="tab" id="lo-tab-pins" aria-controls="lo-panel-pins" data-i18n="layout_optimizer.pins.title"></button>
				<button type="button" role="tab" id="lo-tab-shortcuts" aria-controls="lo-panel-shortcuts" data-i18n="layout_optimizer.shortcuts.tab"></button>
				<button type="button" role="tab" id="lo-tab-zones" aria-controls="lo-panel-zones" data-i18n="layout_optimizer.zones.title"></button>
			</div>
			<section id="lo-panel-pins" class="lo-tab-panel" role="tabpanel" aria-labelledby="lo-tab-pins">
				<p class="lo-muted" data-i18n="layout_optimizer.pins.help"></p>
				<div class="lo-board-box"><div id="lo-pin-board" class="lo-board lo-pin-board"></div></div>
			</section>
			<section id="lo-panel-shortcuts" class="lo-tab-panel" role="tabpanel" aria-labelledby="lo-tab-shortcuts" hidden>
				<p class="lo-muted" data-i18n="layout_optimizer.qwerty.help"></p>
				<fieldset class="lo-radios">
					<legend data-i18n="layout_optimizer.qwerty.mode"></legend>
					<input type="radio" name="lo-shortcut-mode" id="lo-shortcut-mode-letter" value="letter" checked />
					<label for="lo-shortcut-mode-letter" data-i18n="layout_optimizer.qwerty.mode_letter"></label>
					<input type="radio" name="lo-shortcut-mode" id="lo-shortcut-mode-shortcut" value="shortcut" />
					<label for="lo-shortcut-mode-shortcut" data-i18n="layout_optimizer.qwerty.mode_shortcut"></label>
				</fieldset>
				<div class="lo-buttons" id="lo-qwerty-presets"></div>
				<div class="lo-board-box"><div id="lo-qwerty-board" class="lo-board"></div></div>
				<p class="lo-muted lo-note" data-i18n="layout_optimizer.qwerty.scored"></p>
			</section>
			<section id="lo-panel-zones" class="lo-tab-panel" role="tabpanel" aria-labelledby="lo-tab-zones" hidden>
				<p class="lo-muted" data-i18n="layout_optimizer.zones.help"></p>
				<div class="lo-buttons">
					<p class="lo-field lo-inline"><label for="lo-zone-char" data-i18n="layout_optimizer.zones.char"></label>
						<select id="lo-zone-char"></select></p>
					<button type="button" id="lo-zone-clear" data-i18n="layout_optimizer.zones.clear"></button>
					<button type="button" id="lo-zones-clear" data-i18n="layout_optimizer.zones.clear_all"></button>
				</div>
				<div class="lo-board-box"><div id="lo-zone-board" class="lo-board"></div></div>
				<p id="lo-zones-summary" class="lo-muted" role="status"></p>
			</section>
		</section>
		<section role="region" class="page-card" aria-labelledby="lo-move-title">
			<h3 id="lo-move-title" data-i18n="layout_optimizer.constraints.title"></h3>
			<p class="lo-muted" data-i18n="layout_optimizer.constraints.fixed"></p>
			<ul id="lo-switches" class="lo-switches"></ul>
		</section>
		<section role="region" class="page-card" aria-labelledby="lo-change-title">
			<h3 id="lo-change-title" data-i18n="layout_optimizer.change.title"></h3>
			<p class="lo-muted" data-i18n="layout_optimizer.change.help"></p>
			<div id="lo-change" class="lo-change">
				<fieldset id="lo-change-presets" class="lo-radios lo-change-presets">
					<legend data-i18n="layout_optimizer.change.presets"></legend>
				</fieldset>
				<div class="lo-change-exact" role="group" aria-labelledby="lo-change-weight-label">
				<p class="lo-change-row">
					<label id="lo-change-weight-label" for="lo-change-weight" data-i18n="layout_optimizer.change.weight"></label>
					<input id="lo-change-weight" type="range" min="0" step="0.1" aria-describedby="lo-change-weight-help" />
					<output id="lo-change-weight-value" for="lo-change-weight"></output>
				</p>
				<p id="lo-change-weight-help" class="lo-muted lo-note" data-i18n="layout_optimizer.change.weight_help"></p>
				<p class="lo-change-row">
					<input id="lo-change-limit" type="checkbox" />
					<label id="lo-change-limit-label" for="lo-change-limit" data-i18n="layout_optimizer.change.limit"></label>
					<input id="lo-change-max" type="number" min="0" max="200" step="1"
						aria-labelledby="lo-change-limit-label lo-change-max-unit" />
					<label id="lo-change-max-unit" for="lo-change-max" data-i18n="layout_optimizer.change.limit_unit"></label>
				</p>
				<p class="lo-muted lo-note" data-i18n="layout_optimizer.change.limit_help"></p>
				</div>
			</div>
		</section>
		<details id="lo-help" class="page-card lo-help">
			<summary><h3 id="lo-help-title" data-i18n="layout_optimizer.help.title"></h3></summary>
			<p class="lo-muted" data-i18n="layout_optimizer.help.intro"></p>
			<section role="region" class="lo-help-topic" aria-labelledby="lo-help-setup">
				<h4 id="lo-help-setup" data-i18n="layout_optimizer.help.setup_title"></h4>
				<p data-i18n="layout_optimizer.help.setup_text"></p>
			</section>
			<section role="region" class="lo-help-topic" aria-labelledby="lo-help-move">
				<h4 id="lo-help-move" data-i18n="layout_optimizer.help.move_title"></h4>
				<p data-i18n="layout_optimizer.help.move_text"></p>
			</section>
			<section role="region" class="lo-help-topic" aria-labelledby="lo-help-run">
				<h4 id="lo-help-run" data-i18n="layout_optimizer.help.run_title"></h4>
				<p data-i18n="layout_optimizer.help.run_text"></p>
			</section>
			<section role="region" class="lo-help-topic" aria-labelledby="lo-help-result">
				<h4 id="lo-help-result" data-i18n="layout_optimizer.help.result_title"></h4>
				<p data-i18n="layout_optimizer.help.result_text"></p>
			</section>
			<section role="region" class="lo-help-topic" aria-labelledby="lo-help-get">
				<h4 id="lo-help-get" data-i18n="layout_optimizer.help.get_title"></h4>
				<p data-i18n="layout_optimizer.help.get_text"></p>
			</section>
			<section role="region" class="lo-help-topic" aria-labelledby="lo-help-shelf">
				<h4 id="lo-help-shelf" data-i18n="layout_optimizer.help.shelf_title"></h4>
				<p data-i18n="layout_optimizer.help.shelf_text"></p>
			</section>
			<p class="lo-muted" data-i18n="layout_optimizer.help.credit"></p>
		</details>
	</section>
	<section role="region" class="page-view lo-view subject-teal" id="lo-view_result" data-tab="optimize" aria-labelledby="lo-answer-title" hidden>
		<section role="region" id="lo-result" class="lo-result" aria-labelledby="lo-result-title" hidden>
			<section class="page-card page-wide">
				<h3 id="lo-result-title" data-i18n="layout_optimizer.result.title"></h3>
				<div class="lo-boards">
					<figure class="lo-figure">
						<figcaption data-i18n="layout_optimizer.start.label"></figcaption>
						<div class="lo-board-box"><div id="lo-start-board" class="lo-board"></div></div>
					</figure>
					<figure class="lo-figure">
						<figcaption data-i18n="layout_optimizer.result.best_board"></figcaption>
						<div class="lo-board-box"><div id="lo-result-board" class="lo-board"></div></div>
					</figure>
				</div>
				<p id="lo-changed" class="lo-muted"></p>
				<details id="lo-board-table" class="lo-chart-details lo-board-table">
					<summary id="lo-board-table-title" data-i18n="layout_optimizer.result.table"></summary>
					<section role="region" class="lo-table-box lo-board-table-box" tabindex="0"
						aria-labelledby="lo-board-table-title"><table class="lo-table">
						<thead><tr>
							<th scope="col" data-i18n="layout_editor.board.table_key"></th>
							<th scope="col" data-i18n="layout_optimizer.start.label"></th>
							<th scope="col" data-i18n="layout_optimizer.result.best_board"></th>
							<th scope="col" data-i18n="layout_optimizer.result.table_changed"></th>
						</tr></thead>
						<tbody id="lo-board-rows"></tbody>
					</table></section>
				</details>
				<div class="lo-buttons">
					<button type="button" id="lo-open-editor" class="lo-primary" data-i18n="layout_optimizer.result.open_editor" disabled></button>
					<button type="button" id="lo-open-comparer" data-i18n="layout_optimizer.result.open_comparer" disabled></button>
				</div>
			</section>
			<section class="page-card page-wide">
				<p id="lo-result-method" class="lo-muted"></p>
				<dl id="lo-score" class="lo-tiles">
					<div class="lo-tile"><dt class="lo-tile-label" data-i18n="layout_optimizer.result.start"></dt>
						<dd class="lo-tile-value"><output id="lo-score-start"></output></dd></div>
					<div class="lo-tile lo-tile-best"><dt class="lo-tile-label" data-i18n="layout_optimizer.result.best"></dt>
						<dd class="lo-tile-value"><output id="lo-score-best"></output></dd></div>
					<div id="lo-score-change" class="lo-tile"><dt class="lo-tile-label" data-i18n="layout_optimizer.result.change"></dt>
						<dd class="lo-tile-value"><output id="lo-score-gain"></output></dd></div>
				</dl>
				<figure id="lo-chart" class="lo-chart" aria-labelledby="lo-chart-title" hidden>
					<figcaption id="lo-chart-title" data-i18n="layout_optimizer.chart.title"></figcaption>
					<div class="lo-chart-box">
						<svg id="lo-chart-svg" class="lo-chart-svg" aria-hidden="true" focusable="false"></svg>
						<p id="lo-chart-tip" class="lo-chart-tip" aria-hidden="true" hidden></p>
					</div>
					<p id="lo-chart-summary" class="lo-chart-summary"></p>
					<details class="lo-chart-details">
						<summary data-i18n="layout_optimizer.chart.table"></summary>
						<div class="lo-table-box"><table class="lo-table lo-chart-table">
							<thead><tr>
								<th scope="col" data-i18n="layout_optimizer.chart.time"></th>
								<th scope="col" data-i18n="layout_optimizer.chart.best"></th>
								<th scope="col" data-i18n="layout_optimizer.chart.gain"></th>
							</tr></thead>
							<tbody id="lo-chart-rows"></tbody>
						</table></div>
					</details>
				</figure>
			</section>
			<section role="region" id="lo-tradeoff" class="page-card page-wide lo-tradeoff" aria-labelledby="lo-tradeoff-title">
				<h3 id="lo-tradeoff-title" data-i18n="layout_optimizer.tradeoff.title"></h3>
				<section role="region" class="lo-tradeoff-sum" aria-labelledby="lo-tradeoff-title">
					<dl id="lo-tradeoff-facts" class="lo-tradeoff-facts"></dl>
					<meter id="lo-tradeoff-meter" class="lo-tradeoff-meter" min="0" max="100" value="0" aria-hidden="true"></meter>
				</section>
				<section role="region" aria-labelledby="lo-tradeoff-moved-title">
					<h4 id="lo-tradeoff-moved-title" data-i18n="layout_optimizer.tradeoff.moved_title"></h4>
					<ol id="lo-tradeoff-list" class="lo-tradeoff-list" aria-labelledby="lo-tradeoff-moved-title"></ol>
				</section>
			</section>
			<section role="region" id="lo-get" class="page-card page-wide lo-get" aria-labelledby="lo-get-title">
				<h3 id="lo-get-title" data-i18n="layout_optimizer.get.title"></h3>
				<section role="region" aria-labelledby="lo-get-title">
				<p class="lo-buttons">
					<label for="lo-get-format" data-i18n="layout_editor.export.format"></label>
					<select id="lo-get-format"></select>
					<button type="button" id="lo-get-download" class="lo-primary" data-i18n="layout_editor.export.download" disabled></button>
				</p>
				<p class="lo-muted" data-i18n="layout_optimizer.get.help"></p>
				</section>
				<section role="region" aria-labelledby="lo-get-title">
				<p class="lo-buttons">
					<button type="button" id="lo-get-install" data-i18n="layout_editor.btn.install" aria-describedby="lo-get-install-note" disabled></button>
					<button type="button" id="lo-get-emulate" data-i18n="layout_editor.btn.emulate" aria-describedby="lo-get-emulate-note" disabled></button>
				</p>
				<p id="lo-get-install-note" class="lo-muted lo-note"></p>
				<p id="lo-get-emulate-note" class="lo-muted lo-note"></p>
				</section>
			</section>
			<section class="page-card page-wide">
				<h3 data-i18n="layout_optimizer.result.metrics"></h3>
				<div class="lo-metric-tables">
				<div class="lo-table-box"><table class="lo-table">
					<thead><tr>
						<th data-i18n="layout_optimizer.result.metric"></th>
						<th data-i18n="layout_optimizer.result.start"></th>
						<th data-i18n="layout_optimizer.result.best"></th>
						<th data-i18n="layout_optimizer.result.change"></th>
					</tr></thead>
					<tbody id="lo-metrics"></tbody>
				</table></div>
				<div class="lo-table-box"><table class="lo-table">
					<thead><tr>
						<th data-i18n="layout_optimizer.result.metric"></th>
						<th data-i18n="layout_optimizer.result.start"></th>
						<th data-i18n="layout_optimizer.result.best"></th>
						<th data-i18n="layout_optimizer.result.change"></th>
					</tr></thead>
					<tbody id="lo-metrics-more"></tbody>
				</table></div>
				</div>
			</section>
		</section>
	</section>
	<section role="region" class="page-view lo-view subject-teal" id="lo-view_others" data-tab="optimize" aria-labelledby="lo-answer-title" hidden>
		<section role="region" id="lo-library" class="page-card page-wide lo-library" aria-labelledby="lo-library-title" hidden>
			<h3 id="lo-library-title" data-i18n="layout_optimizer.library.title"></h3>
			<p class="lo-muted" data-i18n="layout_optimizer.library.help"></p>
			<progress id="lo-library-progress" max="1" value="0" aria-labelledby="lo-library-status"></progress>
			<p id="lo-library-status" class="lo-muted" role="status" aria-live="polite"></p>
			<div id="lo-library-body" class="lo-library-content"></div>
		</section>
		<section role="region" id="lo-shelf" class="page-card page-wide lo-shelf" aria-labelledby="lo-shelf-title" hidden>
			<h3 id="lo-shelf-title" data-i18n="layout_optimizer.shelf.title"></h3>
			<p class="lo-muted" data-i18n="layout_optimizer.shelf.help"></p>
			<ol id="lo-shelf-list" class="lo-shelf-list"></ol>
		</section>
	</section>
	<section role="region" class="page-view lo-view subject-teal" id="lo-view_swaps" data-tab="optimize" aria-labelledby="lo-answer-title" hidden>
		<section id="lo-swaps" class="page-card page-wide"></section>
	</section>
</section>`;
})();

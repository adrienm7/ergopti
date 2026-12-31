// packages/analysis/analyzer/src/web/comparer/sheets_markup.js

/**
 * ==============================================================================
 * MODULE: Sheets of the Comparer
 * DESCRIPTION:
 * One side sheet per filter of the Comparer: the text, the keyboard, the
 * layouts, the score settings, then the help. comparer/markup.js places them.
 * ==============================================================================
 */

window.LAYOUT_ANALYSIS_SHEETS = (function () {
	'use strict';

	const SHORTCUT_OPTION = window.LAYOUT_SHORTCUT_OPTION;

	return `<aside id="la-side-text" class="la-side" aria-labelledby="la-side-text-title" hidden>
	<header>
		<h2 id="la-side-text-title" tabindex="-1" data-i18n="layout_analysis.corpus.label"></h2>
		<button type="button" class="la-side-close" data-i18n="common.close"></button>
	</header>
	<div class="la-field">
		<label
			id="la-corpus-label"
			class="la-sr-only"
			for="la-corpus"
			data-i18n="layout_analysis.corpus.label"
		></label>
		<select id="la-corpus"></select>
		<p id="la-corpus-info" class="la-muted"></p>
	</div>
	<div id="la-shortcuts-box" class="la-field la-shortcuts">
		${SHORTCUT_OPTION.markup('la-shortcuts', { muted: 'la-muted', check: 'la-check', list: 'la-column-list', srOnly: 'la-sr-only' })}
	</div>
	<div class="la-corpus-file">
		<label class="la-file la-file-button la-file-primary" data-i18n-text="layout_analysis.corpus.file">
			<svg class="la-file-icon" viewBox="0 0 16 16" aria-hidden="true" focusable="false">
				<path d="M8 10.5V2.5M4.75 5.75 8 2.5l3.25 3.25M2.5 10v2.5a1 1 0 0 0 1 1h9a1 1 0 0 0 1-1V10" />
			</svg>
			<input id="la-file" type="file" />
		</label>
		<p id="la-file-formats" class="la-muted la-file-formats"></p>
		<p id="la-file-name" class="la-muted la-file-name"></p>
		<p id="la-file-error" class="la-error" hidden></p>
	</div>
	<div id="la-text-mode-field" class="la-field" hidden>
		<label for="la-text-mode" data-i18n="layout_analysis.text_mode.label"></label>
		<select id="la-text-mode" data-i18n-option-prefix="layout_analysis.text_mode">
			<option value="typed"></option>
			<option value="final"></option>
			<option value="mixed"></option>
		</select>
		<p id="la-text-mode-info" class="la-muted"></p>
	</div>
	<p id="la-custom" class="la-field la-custom" hidden>
		<textarea
			id="la-text"
			rows="5"
			data-i18n-placeholder="layout_analysis.corpus.paste_placeholder" data-i18n-aria-label="layout_analysis.corpus.paste_placeholder"
		></textarea>
	</p>
	<details id="la-blend" class="la-section la-blend">
		<summary id="la-blend-name" data-i18n="layout_analysis.blend.title"></summary>
		<p id="la-blend-caption" class="la-muted" data-i18n="layout_analysis.blend.caption"></p>
		<fieldset class="la-blend-parts" aria-describedby="la-blend-caption">
			<legend class="la-sr-only" data-i18n="layout_analysis.blend.title"></legend>
			<p class="la-blend-part">
				<label id="la-blend-corpus-label-0" for="la-blend-corpus-0"></label>
				<select id="la-blend-corpus-0"></select>
				<label id="la-blend-weight-label-0" for="la-blend-weight-0"></label>
				<input id="la-blend-weight-0" type="number" min="0" max="100" step="5" inputmode="numeric" />
			</p>
			<p class="la-blend-part">
				<label id="la-blend-corpus-label-1" for="la-blend-corpus-1"></label>
				<select id="la-blend-corpus-1"></select>
				<label id="la-blend-weight-label-1" for="la-blend-weight-1"></label>
				<input id="la-blend-weight-1" type="number" min="0" max="100" step="5" inputmode="numeric" />
			</p>
			<p class="la-blend-part">
				<label id="la-blend-corpus-label-2" for="la-blend-corpus-2"></label>
				<select id="la-blend-corpus-2"></select>
				<label id="la-blend-weight-label-2" for="la-blend-weight-2"></label>
				<input id="la-blend-weight-2" type="number" min="0" max="100" step="5" inputmode="numeric" />
			</p>
		</fieldset>
		<button id="la-blend-use" type="button" data-i18n-text="layout_analysis.blend.use"></button>
		<p id="la-blend-status" class="la-muted" role="status"></p>
	</details>
</aside>

<aside id="la-side-board" class="la-side" aria-labelledby="la-side-board-title" hidden>
	<header>
		<h2 id="la-side-board-title" tabindex="-1" data-i18n="layout_analysis.keyboard.label"></h2>
		<button type="button" class="la-side-close" data-i18n="common.close"></button>
	</header>
	<div class="la-field">
		<p class="la-heading">
			<label for="la-keyboard" data-i18n="layout_analysis.keyboard.label"></label>
			<button
				class="la-info"
				type="button"
				data-info="fingering"
				data-i18n-title="layout_analysis.info.button"
			>
				i
			</button>
		</p>
		<select id="la-keyboard" data-i18n-option-prefix="layout_analysis.keyboard"></select>
	</div>
	<p class="la-field">
		<label for="la-format" data-i18n="layout_analysis.format.label"></label>
		<select id="la-format" data-i18n-option-prefix="layout_analysis.format"></select>
	</p>
	<section id="la-fingering" class="la-weights la-fingering"></section>
</aside>

<aside id="la-side-layouts" class="la-side" aria-labelledby="la-side-layouts-title" hidden>
	<header>
		<h2 id="la-side-layouts-title" tabindex="-1" data-i18n="layout_analysis.layouts.label"></h2>
		<button type="button" class="la-side-close" data-i18n="common.close"></button>
	</header>
	<p id="la-layouts-summary" class="la-muted"></p>
	<div class="la-row">
		<label class="la-filter-field la-pick-search" data-i18n-text="layout_analysis.layouts.search">
			<input
				id="la-filter"
				type="search"
				aria-describedby="la-pick-count"
				data-i18n-placeholder="layout_analysis.layouts.filter_placeholder"
			/>
		</label>
		<label class="la-filter-field" data-i18n-text="layout_analysis.filter.origin">
			<select id="la-pick-origin"></select>
		</label>
		<label class="la-filter-field" data-i18n-text="layout_analysis.filter.language">
			<select id="la-pick-language"></select>
		</label>
	</div>
	<p id="la-pick-count" class="la-pick-count" role="status" aria-live="polite"></p>
	<p class="la-row la-pick-actions">
		<button id="la-every" type="button" data-i18n="layout_analysis.layouts.every"></button>
		<button id="la-clear" type="button" data-i18n="layout_analysis.layouts.clear"></button>
		<button id="la-all" type="button" data-i18n="layout_analysis.layouts.all"></button>
		<button id="la-none" type="button" data-i18n="layout_analysis.layouts.none"></button>
	</p>
	<section role="region" id="la-add" class="la-add" aria-labelledby="la-add-title">
		<h3 id="la-add-title" class="la-add-title" data-i18n="layout_analysis.add.title"></h3>
		<p class="la-muted" data-i18n="layout_analysis.add.help"></p>
		<p id="la-drop" class="la-drop" data-i18n-text="layout_analysis.add.drop">
			<svg class="la-drop-icon" viewBox="0 0 24 24" aria-hidden="true" focusable="false">
				<path d="M12 3v12m0 0-5-5m5 5 5-5M4 17v3h16v-3" />
			</svg>
			<label class="la-file la-file-button" data-i18n-text="layout_analysis.add.file">
				<input id="la-import" type="file" />
			</label>
		</p>
		<label class="la-paste-label" for="la-paste" data-i18n="layout_analysis.add.paste_label"></label>
		<textarea id="la-paste" class="la-paste" rows="4" spellcheck="false" aria-describedby="la-paste-detected"></textarea>
		<p class="la-paste-actions">
			<output id="la-paste-detected" class="la-detected" for="la-paste" aria-live="polite"></output>
			<button id="la-paste-add" type="button" data-i18n="layout_analysis.add.paste_button"></button>
		</p>
	</section>
	<p id="la-import-report" class="la-import-report" role="status" hidden></p>
	<p id="la-mine-status" class="la-mine-status" role="status" hidden></p>
	<nav id="la-letters" class="la-letters"></nav>
	<div id="la-layout-list" class="la-layout-list"></div>
	<details id="la-filters-box" class="la-filters-box">
	<summary>
		<b id="la-filters-label" class="la-filters-title" data-i18n="layout_analysis.filter.title"></b>
		<small id="la-table-count" class="la-muted la-table-count" role="status"></small>
	</summary>
	<fieldset class="la-filters">
		<legend class="la-sr-only" data-i18n="layout_analysis.filter.title"></legend>
		<label class="la-filter-field la-filter-name" data-i18n-text="layout_analysis.table.filter_name">
			<input id="la-row-name" type="search" />
		</label>
		<label class="la-filter-field" data-i18n-text="layout_analysis.table.filter_family">
			<select id="la-row-family"></select>
		</label>
		<label class="la-filter-field" data-i18n-text="layout_analysis.filter.origin">
			<select id="la-row-origin"></select>
		</label>
		<label class="la-filter-field" data-i18n-text="layout_analysis.filter.language">
			<select id="la-row-language"></select>
		</label>
		<label class="la-filter-field" data-i18n-text="layout_analysis.filter.complete">
			<select id="la-row-complete" data-i18n-option-prefix="layout_analysis.filter.complete_choice">
				<option value="all"></option>
				<option value="yes"></option>
				<option value="no"></option>
			</select>
		</label>
		<label class="la-filter-field la-filter-score" data-i18n-text="layout_analysis.table.score_min">
			<input id="la-row-min" type="number" step="any" />
		</label>
		<label class="la-filter-field la-filter-score" data-i18n-text="layout_analysis.table.score_max">
			<input id="la-row-max" type="number" step="any" />
		</label>
		<label class="la-filter-field la-filter-query" data-i18n-text="layout_analysis.filter.query">
			<input id="la-row-query" type="text" spellcheck="false" autocomplete="off" aria-describedby="la-row-query-hint la-row-query-status" />
		</label>
		<button id="la-table-reset" type="button" data-i18n="layout_analysis.table.reset"></button>
	</fieldset>
	<p id="la-row-query-hint" class="la-muted la-query-hint" data-i18n="layout_analysis.filter.query_hint"></p>
	<p id="la-row-query-status" class="la-query-status" role="status"></p>
	<details class="la-query-names">
		<summary id="la-query-names-title" data-i18n="layout_analysis.filter.query_names"></summary>
		<ul id="la-query-names" aria-labelledby="la-query-names-title"></ul>
	</details>
	</details>
</aside>

<aside id="la-side-score" class="la-side la-settings" aria-labelledby="la-side-score-title" hidden>
	<header>
		<h2 id="la-side-score-title" tabindex="-1" data-i18n="layout_analysis.table.score"></h2>
		<button type="button" class="la-side-close" data-i18n="common.close"></button>
	</header>
	
	<section role="region" class="la-presets" aria-labelledby="la-presets-title">
		<h3 id="la-presets-title" data-i18n="layout_analysis.presets.title"></h3>
		<p class="la-muted" data-i18n="layout_analysis.presets.help"></p>
		<ul id="la-preset-list" class="la-preset-list" aria-labelledby="la-presets-title"></ul>
		<h3 id="la-presets-mine-title" data-i18n="layout_analysis.presets.mine_title"></h3>
		<p id="la-preset-none" class="la-muted" data-i18n="layout_analysis.presets.none"></p>
		<ul id="la-preset-mine" class="la-preset-mine" aria-labelledby="la-presets-mine-title"></ul>
		<form id="la-preset-save" class="la-preset-save">
			<label for="la-preset-name" data-i18n="layout_analysis.presets.name_label"></label>
			<input id="la-preset-name" type="text" maxlength="60" autocomplete="off" />
			<button type="submit" data-i18n="layout_analysis.presets.save"></button>
		</form>
	</section>

	<section role="region" class="la-weights la-accent-2" data-section-icon="weights" aria-labelledby="la-weights-label">
		<header class="la-heading">
			<h2 id="la-weights-label" data-i18n="layout_analysis.weights.title"></h2>
			<button
				class="la-info"
				type="button"
				data-info="weights"
				data-i18n-title="layout_analysis.info.button"
			>
				i
			</button>
		</header>
		<p class="la-muted" data-i18n="layout_analysis.weights.help"></p>
		<button id="la-restore" type="button" data-i18n="layout_analysis.weights.restore"></button>
		<div id="la-weight-list" class="la-weight-groups"></div>
	</section>

	<section role="region" class="la-weights la-accent-3" data-section-icon="ideal" aria-labelledby="la-ideal-label">
		<header class="la-heading">
			<h2 id="la-ideal-label" data-i18n="layout_analysis.ideal.title"></h2>
			<button
				class="la-info"
				type="button"
				data-info="ideal_finger_load"
				data-i18n-title="layout_analysis.info.button"
			>
				i
			</button>
		</header>
		<p class="la-muted" data-i18n="layout_analysis.ideal.help"></p>
		<button
			id="la-ideal-restore"
			type="button"
			data-i18n="layout_analysis.ideal.restore"
		></button>
		<div class="la-ideal-layout">
			<svg
				id="la-ideal-hands"
				class="la-ideal-hands"
				viewBox="0 0 220 120"
				aria-hidden="true"
				focusable="false"
			></svg>
			<ul id="la-ideal-list" class="la-weight-list"></ul>
		</div>
		<p id="la-ideal-sum" data-figure-of="total: #la-ideal-list input" class="la-muted" role="status"></p>
	</section>

	<section role="region" class="la-weights la-accent-4" data-section-icon="shortcuts" aria-labelledby="la-shortcuts-label">
		<header class="la-heading">
			<h2 id="la-shortcuts-label" data-i18n="layout_analysis.shortcuts.title"></h2>
			<button
				class="la-info"
				type="button"
				data-info="shortcut_letters"
				data-i18n-title="layout_analysis.info.button"
			>
				i
			</button>
		</header>
		<p class="la-muted" data-i18n="layout_analysis.shortcuts.help"></p>
		<button
			id="la-shortcuts-restore"
			type="button"
			data-i18n="layout_analysis.shortcuts.restore"
		></button>
		<h3 data-i18n="layout_analysis.shortcuts.letters"></h3>
		<ul id="la-shortcut-letters" class="la-weight-list"></ul>
		<h3 data-i18n="layout_analysis.shortcuts.ease"></h3>
		<ul id="la-shortcut-ease" class="la-weight-list"></ul>
		<p id="la-shortcuts-status" class="la-muted" role="status"></p>
	</section>

	<section role="region" class="la-weights la-accent-6" data-section-icon="forms" aria-labelledby="la-forms-label">
		<header class="la-heading">
			<h2 id="la-forms-label" data-i18n="layout_analysis.forms.title"></h2>
			<button
				class="la-info"
				type="button"
				data-info="compact_fit"
				data-i18n-title="layout_analysis.info.button"
			>
				i
			</button>
		</header>
		<p class="la-muted" data-i18n="layout_analysis.forms.help"></p>
		<button id="la-forms-restore" type="button" data-i18n="layout_analysis.forms.restore"></button>
		<ul id="la-form-list" class="la-weight-list"></ul>
		<p id="la-forms-status" class="la-muted" role="status"></p>
	</section>
	<section role="region" class="la-weights la-config la-accent-1" data-section-icon="config" aria-labelledby="la-config-label">
		<header class="la-heading">
			<h2 id="la-config-label" data-i18n="layout_analysis.config.title"></h2>
		</header>
		<p class="la-muted" data-i18n="layout_analysis.config.help"></p>
		<p class="la-config-actions">
			<button id="la-config-export" type="button" data-i18n="layout_analysis.config.export"></button>
			<label class="la-file la-file-button" data-i18n-text="layout_analysis.config.import">
				<input id="la-config-import" type="file" accept=".json,application/json" />
			</label>
			<button id="la-config-reset" type="button" data-i18n="layout_analysis.config.reset"></button>
		</p>
		<p id="la-config-status" class="la-muted" role="status"></p>
	</section>


	
</aside>

<aside id="la-side-help" class="la-side la-help" aria-labelledby="la-side-help-title" hidden>
	<header>
		<h2 id="la-side-help-title" tabindex="-1" data-i18n="layout_analysis.tab.help"></h2>
		<button type="button" class="la-side-close" data-i18n="common.close"></button>
	</header>
	
		<p class="la-muted la-tab-intro" data-i18n="layout_analysis.help.intro"></p>
		<section role="region" class="la-figure la-figure-wide" aria-labelledby="la-help-compare">
			<h3 id="la-help-compare" data-i18n="layout_analysis.help.compare_title"></h3>
			<p data-i18n="layout_analysis.help.compare_text"></p>
		</section>
		<section role="region" class="la-figure la-figure-wide" aria-labelledby="la-help-rank">
			<h3 id="la-help-rank" data-i18n="layout_analysis.help.rank_title"></h3>
			<p data-i18n="layout_analysis.help.rank_text"></p>
		</section>
		<section role="region" class="la-figure la-figure-wide" aria-labelledby="la-help-pareto">
			<h3 id="la-help-pareto" data-i18n="layout_analysis.help.pareto_title"></h3>
			<p data-i18n="layout_analysis.help.pareto_text"></p>
		</section>
		<section role="region" class="la-figure la-figure-wide" aria-labelledby="la-help-trace">
			<h3 id="la-help-trace" data-i18n="layout_analysis.help.trace_title"></h3>
			<p data-i18n="layout_analysis.help.trace_text"></p>
		</section>
		<section role="region" class="la-figure la-figure-wide" aria-labelledby="la-help-words">
			<h3 id="la-help-words" data-i18n="layout_analysis.help.words_title"></h3>
			<p data-i18n="layout_analysis.help.words_text"></p>
		</section>
		<section role="region" class="la-figure la-figure-wide" aria-labelledby="la-help-blend">
			<h3 id="la-help-blend" data-i18n="layout_analysis.help.blend_title"></h3>
			<p data-i18n="layout_analysis.help.blend_text"></p>
		</section>
		<section role="region" class="la-figure la-figure-wide" aria-labelledby="la-help-share">
			<h3 id="la-help-share" data-i18n="layout_analysis.help.share_title"></h3>
			<p data-i18n="layout_analysis.help.share_text"></p>
		</section>
		<section role="region" class="la-figure la-figure-wide" aria-labelledby="la-help-metrics">
			<h3 id="la-help-metrics" data-i18n="layout_analysis.help.metrics_title"></h3>
			<p data-i18n="layout_analysis.help.metrics_text"></p>
			<p data-i18n="layout_analysis.help.metrics_syntax"></p>
		</section>
		<p class="la-muted" data-i18n="layout_analysis.help.credit"></p>
	
</aside>`;
})();

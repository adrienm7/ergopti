// packages/analysis/analyzer/src/web/comparer/analyser_tab.js

/**
 * ==============================================================================
 * MODULE: Other Analysers Tab
 * DESCRIPTION:
 * The « Autres analyseurs » view of the Comparer: for each compared layout,
 * its score as every public analyser of analyser_scores.js computes it, with
 * the analyser's own fingering (« official ») and with the user's finger model
 * (« custom ») side by side, each analyser with its « i » popover (source,
 * licence, fidelity). Same page on ergopti.fr and in the app's Studio window.
 *
 * FEATURES & RATIONALE:
 * 1. Follows the Comparer through LAYOUT_ANALYSIS_COMPARER.onResults, never
 *    its state: the same layouts, corpus and keyboard.
 * 2. Lazy: nothing is scored until the view is shown, then one analyser at a
 *    time in idle slices, so the Comparer stays responsive (every analyser,
 *    both fingerings, costs about 370 ms per layout on 2026-11-19), and only the
 *    best ANALYSED_MAX of the ranking: a minute for the whole library, which
 *    the Comparer compares by default. The table is drawn again at most every
 *    RENDER_MS.
 * 3. Every string is a locale key; numbers use the page's locale.
 * 4. Scores or ranks: each analyser's rank of the layouts beside the
 *    Comparer's, the cell shaded on one blue ramp (rank 1 darkest), the rank
 *    always written; every column sorts from a header button (aria-sort).
 * 5. Each analyser's header says how faithful its score is on the Comparer's
 *    corpus (a text or n-gram tables alone); a cell scored on another kind
 *    of corpus says its own in its tooltip.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page.
// eslint-disable-next-line no-unused-vars
var LAYOUT_ANALYSER_TAB = (function () {
	'use strict';

	const FINGERINGS = ['official', 'custom'];
	// Literal keys, so the locale gate finds every string the view shows.
	const FINGERING_LABEL = {
		official: () => t('layout_analysis.analysers.official'),
		custom: () => t('layout_analysis.analysers.custom')
	};
	// What the cells show: each analyser's score, or the rank it gives.
	const VIEWS = ['scores', 'ranks'];
	const VIEW_LABEL = {
		scores: () => t('layout_analysis.analysers.view_scores'),
		ranks: () => t('layout_analysis.analysers.view_ranks')
	};
	// The best layouts of the Comparer's ranking this view scores, every analyser
	// costing some 370 ms a layout (a minute for the whole library).
	const ANALYSED_MAX = 40;
	// The table is drawn again at most this often while the layouts are scored (ms).
	const RENDER_MS = 500;
	// A rank cell at least this share of the darkest is dark enough for light ink.
	const STRONG_SHARE = 0.55;
	const DIRECTION_LABEL = {
		higher: () => t('layout_analysis.analysers.better.higher'),
		lower: () => t('layout_analysis.analysers.better.lower'),
		none: () => t('layout_analysis.analysers.better.none')
	};

	// How faithful each score is on the corpus it read (analyser_models.json, per corpus).
	const FIDELITY_LABEL = {
		exact: () => t('layout_analysis.analysers.fidelity.exact'),
		close: () => t('layout_analysis.analysers.fidelity.close'),
		approximate: () => t('layout_analysis.analysers.fidelity.approximate')
	};

	/** Translates a locale key (info_popover.js t(): numbers as every number shown). */
	const t = (key, values) => window.LAYOUT_ANALYSIS_INFO.t(key, values);

	function el(tag, className, text) {
		const node = document.createElement(tag);
		if (className) node.className = className;
		// An absent text leaves the node empty, as the DOM writes no text for it.
		node.textContent = text ?? '';
		return node;
	}

	// Every number in the language of the page's strings; info_popover.js loads
	// after this script, so it is read when a number is written.
	const format = (value, digits) => window.LAYOUT_ANALYSIS_INFO.format(value, digits);
	// A number and its unit, tied by a no-break space.
	const measure = (value, digits, unit) => window.LAYOUT_ANALYSIS_INFO.measure(value, digits, unit);

	/**
	 * Draws the view in a container and follows the Comparer.
	 * @param {HTMLElement} container - Where the view goes (the owner places it).
	 * @param {{comparer?: object, onScored?: function(): void}} [options] - The
	 *   mounted Comparer (default window.LAYOUT_ANALYSIS_COMPARER), and who is told
	 *   when more layouts are scored. The user's finger model is
	 *   LAYOUT_ANALYSIS_FINGERING.current(keyboard); a change re-scores.
	 * @returns {{summary: function(): object}} Who the analysers put first.
	 * @throws {Error} On a missing container or Comparer.
	 */
	function attach(container, options) {
		if (!container || typeof container.append !== 'function')
			throw new Error('analyser_tab: attach needs an element');
		const opts = options || {};
		const comparer = opts.comparer || window.LAYOUT_ANALYSIS_COMPARER;
		const { onScored } = opts;
		if (!comparer || typeof comparer.onResults !== 'function')
			throw new Error('analyser_tab: no Comparer to follow');
		const S = window.LAYOUT_ANALYSER_SCORES;
		const INFO = window.LAYOUT_ANALYSIS_INFO;
		const analysers = S.analysers();

		const section = el('section', 'la-analysers');
		// Texts are set on every render: the page's strings may arrive after attach.
		const title = el('h2');
		const intro = el('p', 'la-muted');
		const status = el('p', 'la-muted');
		const viewField = el('label', 'la-filter-field');
		// The field's words are the label's own text, before its select.
		const viewName = document.createTextNode('');
		const view = el('select');
		view.id = 'la-analysers-view';
		viewField.append(viewName, view);
		const viewCaption = el('p', 'la-muted');
		// The scrolling box is a region named by what it shows (render()): the tab's
		// title alone is also the page's name while the scores are computed.
		const wrap = el('section', 'la-table-wrap');
		wrap.tabIndex = 0;
		const table = el('table', 'la-table la-heat-table la-analysers-table');
		wrap.append(table);
		section.append(title, intro, viewField, viewCaption, status, wrap);
		container.append(section);
		container.hidden = false;

		const state = {
			results: [],
			// How many layouts the Comparer ranked, of which results holds the best.
			total: 0,
			layouts: new Map(),
			tables: null,
			// Both are the comparison's, set with the results that are scored.
			keyboard: null,
			scores: new Map(),
			sort: null,
			view: VIEWS[0],
			job: 0,
			// What the header drawn says: its sort and its words (render()).
			head: null
		};
		view.addEventListener('change', () => {
			state.view = view.value;
			render();
		});
		const FINGERING = window.LAYOUT_ANALYSIS_FINGERING;

		/** An analyser's fidelity on the Comparer's corpus. */
		const fidelityOf = (a) => S.fidelity(a.id, state.tables);

		/**
		 * A cell's tooltip words for its fidelity, when its layout's own corpus
		 * (a « + » layout types another text) differs from the header's.
		 */
		function otherFidelity(a, r) {
			if (!r || !state.tables || r.fidelity === fidelityOf(a)) return '';
			return FIDELITY_LABEL[r.fidelity]();
		}

		/** The text of one score: its value, or the headline statistics of a score-less analyser. */
		function cellText(a, r) {
			if (!r) return '…';
			if (a.better !== 'none')
				return measure(r.value, a.digits, window.LAYOUT_ANALYSIS_INFO.analyserUnit(a));
			return a.headline
				.map(
					(part) =>
						`${t(`layout_analysis.analysers.part.${part}`)} ${measure(r.parts[part], 1, '%')}`
				)
				.join(' · ');
		}

		function header() {
			const thead = el('thead');
			const top = el('tr');
			const sub = el('tr');
			const name = el('th', '', t('layout_analysis.analysers.layout'));
			name.scope = 'col';
			top.append(name);
			sub.append(el('td'));
			for (const a of analysers) {
				const th = el('th', 'la-analyser');
				th.scope = 'colgroup';
				th.colSpan = FINGERINGS.length;
				th.append(a.name, INFO.button(`analyser.${a.id}`));
				th.append(el('small', 'la-muted', DIRECTION_LABEL[a.better]()));
				// The Comparer's corpus decides it: genkey is exact on a text only.
				if (state.tables)
					th.append(el('small', 'la-muted la-fidelity', FIDELITY_LABEL[fidelityOf(a)]()));
				top.append(th);
				for (const fingering of FINGERINGS) {
					const cell = el('th', 'la-sortable');
					cell.scope = 'col';
					// A score-less analyser has nothing to sort by.
					if (a.better === 'none') cell.textContent = FINGERING_LABEL[fingering]();
					else {
						// The sort is a button, so the keyboard reaches it.
						const button = el('button', 'la-sort', FINGERING_LABEL[fingering]());
						button.type = 'button';
						button.dataset.sort = `${a.id}.${fingering}`;
						button.addEventListener('click', () => {
							sortBy(a, fingering);
							table.querySelector(`button[data-sort="${a.id}.${fingering}"]`).focus();
						});
						cell.append(button);
						if (state.sort && state.sort.id === a.id && state.sort.fingering === fingering)
							cell.setAttribute(
								'aria-sort',
								// The values' order: the best first, lowest or highest by the analyser.
								(a.better === 'lower') !== state.sort.flip ? 'ascending' : 'descending'
							);
					}
					sub.append(cell);
				}
			}
			thead.append(top, sub);
			return thead;
		}

		/**
		 * Each layout's rank by each analyser and fingering (1: the analyser's
		 * best), among the layouts scored so far; ties share a rank.
		 * @returns {Map<string, number>} `${layout}|${analyser}|${fingering}` → rank.
		 */
		function ranks() {
			const out = new Map();
			const scored = state.results.filter((r) => state.scores.has(r.layout.id));
			for (const a of analysers) {
				// A score-less analyser's value is null: none of its layouts is ranked.
				for (const fingering of FINGERINGS) {
					const value = (r) => state.scores.get(r.layout.id)[a.id][fingering].value;
					const sorted = scored
						.filter((r) => Number.isFinite(value(r)))
						.sort((x, y) => (a.better === 'lower' ? value(x) - value(y) : value(y) - value(x)));
					sorted.forEach((r, i) => {
						const tied = i > 0 && value(sorted[i - 1]) === value(r);
						const rank = tied ? out.get(`${sorted[i - 1].layout.id}|${a.id}|${fingering}`) : i + 1;
						out.set(`${r.layout.id}|${a.id}|${fingering}`, rank);
					});
				}
			}
			return out;
		}

		function sortBy(a, fingering) {
			const same = state.sort && state.sort.id === a.id && state.sort.fingering === fingering;
			state.sort = {
				id: a.id,
				fingering,
				better: a.better,
				flip: Boolean(same && !state.sort.flip)
			};
			render();
		}

		function ordered() {
			const rows = state.results.slice();
			if (!state.sort) return rows;
			const { id, fingering, better, flip } = state.sort;
			const value = (r) => {
				const s = state.scores.get(r.layout.id);
				return s ? s[id][fingering].value : NaN;
			};
			rows.sort((x, y) => {
				const d = better === 'lower' ? value(x) - value(y) : value(y) - value(x);
				// A score not computed yet gives NaN, which a sort takes as equal.
				return flip ? -d : d;
			});
			return rows;
		}

		function render() {
			title.textContent = t('layout_analysis.analysers.title');
			intro.textContent = t('layout_analysis.analysers.intro');
			if (state.total > state.results.length)
				intro.textContent += ` ${t('layout_analysis.analysers.capped', {
					count: state.results.length,
					total: state.total
				})}`;
			viewName.textContent = t('layout_analysis.analysers.view');
			view.replaceChildren(
				...VIEWS.map((id) => {
					const option = el('option', '', VIEW_LABEL[id]());
					option.value = id;
					return option;
				})
			);
			view.value = state.view;
			wrap.setAttribute('aria-label', `${title.textContent} · ${VIEW_LABEL[state.view]()}`);
			viewCaption.textContent =
				state.view === 'ranks' ? t('layout_analysis.analysers.ranks_caption') : '';
			const byRank = state.view === 'ranks' ? ranks() : null;
			const last = byRank ? Math.max(...byRank.values(), 1) : 1;
			const tbody = el('tbody');
			for (const result of ordered()) {
				const tr = el('tr');
				const name = el('th', 'la-name', result.layout.name);
				name.scope = 'row';
				tr.append(name);
				const s = state.scores.get(result.layout.id);
				for (const a of analysers)
					for (const fingering of FINGERINGS) {
						const rank = byRank && byRank.get(`${result.layout.id}|${a.id}|${fingering}`);
						const own = s && s[a.id][fingering];
						const other = otherFidelity(a, own);
						if (!rank) {
							const cell = el('td', 'la-num', cellText(a, own));
							if (other) cell.title = other;
							tr.append(cell);
							continue;
						}
						// One blue ramp, the first rank darkest; the rank is written in the cell.
						const share = last > 1 ? (last - rank) / (last - 1) : 1;
						const cell = el('td', 'la-num la-cell la-cell-rank', format(rank, 0));
						cell.style.setProperty('--la-share', `${Math.round(share * 100)}%`);
						if (share >= STRONG_SHARE) cell.classList.add('la-cell-strong');
						cell.title = `${a.name} (${FINGERING_LABEL[fingering]()}): ${cellText(a, own)}${other ? ` · ${other}` : ''}`;
						tr.append(cell);
					}
				tbody.append(tr);
			}
			// The header stays while it says the same: the scoring draws the table
			// again every RENDER_MS, and a new header took the focus from its « i »
			// and sort buttons, so Enter on them opened nothing.
			// Each score that lands may widen its column: the button that holds the
			// focus keeps its place on screen instead of leaving by the edge.
			const held = table.contains(document.activeElement) ? document.activeElement : null;
			const place = held && held.getBoundingClientRect().left;
			const thead = header();
			const head = JSON.stringify([state.sort, thead.textContent]);
			if (head !== state.head || !table.tHead) {
				table.replaceChildren(thead, tbody);
				state.head = head;
			} else table.tBodies[0].replaceWith(tbody);
			if (held && held.isConnected) wrap.scrollLeft += held.getBoundingClientRect().left - place;
			const done = state.results.filter((r) => state.scores.has(r.layout.id)).length;
			status.textContent =
				done < state.results.length
					? t('layout_analysis.analysers.computing', { done, total: state.results.length })
					: '';
		}

		const idle = (fn) =>
			typeof window.requestIdleCallback === 'function'
				? window.requestIdleCallback(fn)
				: setTimeout(fn, 0);

		/**
		 * Scores the compared layouts while the page is idle, one analyser and
		 * fingering at a time: all of them take a third of a second a layout, over
		 * a second on a phone. A new comparison restarts.
		 */
		function compute() {
			// Stryker disable next-line UpdateOperator: a job number is only compared for equality.
			const job = ++state.job;
			const pending = state.results.filter((r) => !state.scores.has(r.layout.id));
			const parts = S.analysers().flatMap(({ id }) =>
				FINGERINGS.map((fingering) => ({ id, fingering }))
			);
			let drawn = performance.now();
			let scores = {};
			let at = 0;
			const scorePart = () => {
				const [result] = pending;
				const layout = state.layouts.get(result.layout.id);
				if (!layout)
					throw new Error(`analyser_tab: no layout ${result.layout.id} from the Comparer`);
				const { id, fingering } = parts[at++];
				scores[id] = Object.assign(scores[id] || {}, {
					[fingering]: S.score(id, layout, state.tablesOf(result), {
						keyboard: state.keyboard,
						profile: FINGERING.current(state.keyboard) || undefined,
						fingering
					})
				});
				if (at < parts.length) return;
				state.scores.set(result.layout.id, scores);
				pending.shift();
				scores = {};
				at = 0;
			};
			const next = () => {
				if (job !== state.job || pending.length === 0) return;
				const until = performance.now() + window.ERGOPTI_PAGE_TURN.SLICE_MS;
				do scorePart();
				while (pending.length > 0 && performance.now() < until);
				if (pending.length === 0 || (at === 0 && performance.now() - drawn >= RENDER_MS)) {
					render();
					if (onScored) onScored();
					drawn = performance.now();
				}
				idle(next);
			};
			render();
			idle(next);
		}

		let visible = typeof IntersectionObserver !== 'function';
		if (!visible)
			new IntersectionObserver((entries) => {
				visible = entries.some((e) => e.isIntersecting);
				if (visible) compute();
			}).observe(section);

		const restart = () => {
			state.scores = new Map();
			if (visible) compute();
			else render();
		};
		comparer.onResults((results, tables, { keyboard, layouts, tablesOf }) => {
			// Each result's own tables: the Comparer's « + » layouts type another text.
			if (typeof tablesOf !== 'function')
				throw new Error('analyser_tab: the Comparer names the tables of each result');
			// The best ANALYSED_MAX of the ranking: every analyser costs some 370 ms a
			// layout, a minute for the whole library.
			state.total = results.length;
			state.results = results
				.slice()
				.sort((a, b) => a.rank - b.rank)
				.slice(0, ANALYSED_MAX);
			state.layouts = layouts;
			state.tables = tables;
			state.tablesOf = tablesOf;
			state.keyboard = keyboard;
			restart();
		});
		// A new finger model changes every « custom » score.
		FINGERING.onChange(restart);

		/**
		 * How many analysers put each layout first, on their own finger model, among
		 * the layouts scored so far.
		 * @returns {{count: number, firsts: {name: string, value: number}[]}}
		 */
		function summary() {
			const judges = analysers.filter((a) => a.better !== 'none');
			const [fingering] = FINGERINGS;
			const byRank = ranks();
			const firsts = state.results
				.map((r) => ({
					name: r.layout.name,
					value: judges.filter((a) => byRank.get(`${r.layout.id}|${a.id}|${fingering}`) === 1)
						.length
				}))
				.filter(({ value }) => value > 0)
				.sort((x, y) => y.value - x.value);
			return { count: judges.length, firsts };
		}

		return { summary };
	}

	return { attach };
})();

// _shared/ui/metrics_freshness.js

// ==============================================================================
// MODULE: Metrics freshness banner
// DESCRIPTION:
// Tells the reader how current the numbers on a metrics dashboard are. A
// snapshot painted from the host's cache names the moment it was computed and
// says that an update is running; a first open without a snapshot shows a
// loading notice; a failed update keeps the snapshot's date on screen. Fresh
// data hides the banner. Data built from an incomplete history read is shown
// with a notice saying so.
//
// FEATURES & RATIONALE:
// 1. Host-driven only. The state comes from the host with each publication;
//    the page never guesses whether its data is current.
// 2. Ordered. Each state carries the host's publication revision and an older
//    one never replaces a newer one, so a delayed "stale" notice cannot cover
//    fresh data.
// 3. Pure core. describe_freshness and describe_incomplete turn host state
//    into display text without touching the DOM, so they are unit-tested in
//    Node.
// 4. Incomplete reads stay visible. A host that could not read the whole
//    history still shows the counts it read; the manifest and the n-gram data
//    each carry their own flag, and the notice stays until both parts arrive
//    complete. The host never caches such data, so the next read retries.
// ==============================================================================

(function () {
	'use strict';

	function lookup(strings, key) {
		return (strings && strings[key]) || key;
	}

	function fill(template, values) {
		return Object.keys(values).reduce(function (text, name) {
			return text.split('{' + name + '}').join(String(values[name]));
		}, template);
	}

	/**
	 * Formats the moment a snapshot was computed in the active locale.
	 * @param {number} ms Epoch milliseconds.
	 * @param {string} locale Active locale code.
	 * @returns {string} Date and time, e.g. "September 29, 2026 at 14:05".
	 */
	function format_moment(ms, locale) {
		const date = new Date(ms);
		try {
			return date.toLocaleString(locale || undefined, {
				day: 'numeric',
				month: 'long',
				year: 'numeric',
				hour: '2-digit',
				minute: '2-digit'
			});
		} catch (_) {
			return date.toISOString();
		}
	}

	/**
	 * Turns a host freshness state into banner state.
	 * @param {Object} freshness {state, generated_at} from the host.
	 * @param {Object} strings Active locale strings.
	 * @param {string} locale Active locale code.
	 * @returns {{visible: boolean, failed: boolean, text: string}}
	 */
	function describe_freshness(freshness, strings, locale) {
		const state = freshness && freshness.state;
		const at = Number(freshness && freshness.generated_at);
		const dated = Number.isFinite(at) && at > 0;
		if (state === 'stale' && dated) {
			return {
				visible: true,
				failed: false,
				text: fill(lookup(strings, 'ui_metrics_freshness.stale'), {
					date: format_moment(at, locale)
				})
			};
		}
		if (state === 'loading') {
			return {
				visible: true,
				failed: false,
				text: lookup(strings, 'ui_metrics_freshness.loading')
			};
		}
		if (state === 'failed') {
			return {
				visible: true,
				failed: true,
				text: dated
					? fill(lookup(strings, 'ui_metrics_freshness.failed'), {
							date: format_moment(at, locale)
						})
					: lookup(strings, 'ui_metrics_freshness.failed_empty')
			};
		}
		return { visible: false, failed: false, text: '' };
	}

	/**
	 * Labels data built from an incomplete history read.
	 * @param {Object} parts {manifest, range} incompleteness flags.
	 * @param {Object} strings Active locale strings.
	 * @returns {string} Notice text, empty when every part is complete.
	 */
	function describe_incomplete(parts, strings) {
		if (!parts || (parts.manifest !== true && parts.range !== true)) return '';
		return lookup(strings, 'ui_metrics_freshness.incomplete');
	}

	const api = {
		describe_freshness: describe_freshness,
		describe_incomplete: describe_incomplete,
		format_moment: format_moment
	};

	if (typeof document === 'undefined' || !document.createElement) {
		window.metrics_freshness = api;
		return;
	}

	let root = null;
	let applied_revision = -1;
	// The host's state, not its wording: the text is built from it at each
	// render, so a locale that lands after it rewords the banner (MET-15).
	let freshness_state = null;
	// Each part is complete until the host reports it incomplete, so only a
	// reported flag is recorded.
	const incomplete_parts = {};

	function ensure_root() {
		if (root) return;
		const style = document.createElement('style');
		style.textContent =
			'#metrics_freshness_banner{position:sticky;top:0;z-index:49;margin:0;padding:8px 14px;font-size:13px;' +
			'background:rgba(59,130,246,0.12);border-bottom:1px solid rgba(59,130,246,0.35)}' +
			'#metrics_freshness_banner:empty{padding:0;border:0}' +
			'#metrics_freshness_banner.failed{background:rgba(220,53,69,0.16);border-color:rgba(220,53,69,0.5)}' +
			'#metrics_freshness_banner.incomplete{background:rgba(245,158,11,0.16);border-color:rgba(245,158,11,0.5)}';
		document.head.appendChild(style);
		// A line of text: a paragraph, announced as a status when it changes.
		// It is put on the page at load and stays rendered, empty and flat: a
		// region created or shown together with its text is not announced
		// (NVDA, Orca).
		root = document.createElement('p');
		root.id = 'metrics_freshness_banner';
		root.setAttribute('role', 'status');
		root.setAttribute('aria-live', 'polite');
		document.body.insertBefore(root, document.body.firstChild);
	}

	/**
	 * Applies a host freshness state unless a newer one is already shown.
	 * @param {Object} freshness {state, generated_at}.
	 * @param {number} revision Host publication revision.
	 * @returns {boolean} Whether the state was applied.
	 */
	function render() {
		ensure_root();
		const freshness_view = describe_freshness(
			freshness_state,
			window._i18n_strings,
			window._i18n_locale
		);
		const notice = describe_incomplete(incomplete_parts, window._i18n_strings);
		// describe_freshness returns no text exactly when it is not visible, so the
		// visibility rule is the text's own emptiness.
		const texts = [freshness_view.text, notice].filter(Boolean);
		root.classList.toggle('failed', freshness_view.failed);
		root.classList.toggle('incomplete', !freshness_view.failed && notice !== '');
		root.textContent = texts.join(' ');
	}

	api.show = function (freshness, revision) {
		if (!Number.isSafeInteger(revision) || revision < applied_revision) return false;
		applied_revision = revision;
		freshness_state = freshness;
		render();
		return true;
	};

	/**
	 * Records whether the data just applied came from an incomplete read.
	 * @param {string} part "manifest" or "range".
	 * @param {boolean} incomplete True when the host could not read every row.
	 */
	api.mark_incomplete = function (part, incomplete) {
		if (part !== 'manifest' && part !== 'range') {
			throw new TypeError('Incomplete metrics part must be "manifest" or "range"');
		}
		// A repaint is idempotent, so an unchanged flag needs no separate path.
		incomplete_parts[part] = incomplete === true;
		render();
	};

	// Windows injects the locale after the first publication: reword then. The
	// region is drawn below, before any event can reach this listener.
	document.addEventListener('i18n:applied', render);
	// Loaded at the end of the body: the region is there before its first text.
	render();
	window.metrics_freshness = api;
})();

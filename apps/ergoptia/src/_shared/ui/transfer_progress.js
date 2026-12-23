// _shared/ui/transfer_progress.js

/**
 * ==============================================================================
 * MODULE: Transfer Progress
 * DESCRIPTION:
 * The one formatter of a live download on every shared page (the download
 * window, the Versions window): a host sends only the raw byte counts it
 * received, and this module turns them into the percentage, the size, the
 * speed and the time left the user reads, identical on Windows, macOS and
 * Linux.
 *
 * FEATURES & RATIONALE:
 * 1. Raw counts in, words out: no driver formats a size, so the three systems
 *    cannot drift apart and a host never hardcodes a unit in one language.
 * 2. Localized units without new keys: Intl.NumberFormat's unit style writes
 *    « 46 Mo » in French and « 46 MB » in English from the page's <html lang>.
 * 3. Speed over a short sliding window, so a stall shows as a falling speed
 *    instead of an average that hides it for the rest of the transfer.
 * 4. Never backwards: a late or repeated frame cannot lower the bytes shown.
 * ==============================================================================
 */

(function (root) {
	'use strict';

	// The span of samples the speed is measured over.
	var SPEED_WINDOW_MS = 5000;
	// Below this span a speed is noise (one chunk over a few milliseconds).
	var SPEED_MIN_SPAN_MS = 1000;

	/** The page's language, as page_locale.js set it. */
	function pageLocale() {
		var lang =
			typeof document !== 'undefined' && document.documentElement
				? document.documentElement.lang
				: '';
		return typeof lang === 'string' && lang !== '' ? lang : 'en';
	}

	/**
	 * Formats a byte count with the page's localized unit (decimal units, as
	 * the hosts' disk-space figures).
	 * @param {number} bytes - Non-negative byte count.
	 * @param {string} [suffix] - '-per-second' for a speed.
	 * @returns {string|null} Null for an invalid count.
	 */
	function formatBytes(bytes, suffix) {
		if (typeof bytes !== 'number' || !isFinite(bytes) || bytes < 0) return null;
		var unit = 'kilobyte';
		var value = bytes / 1e3;
		if (bytes >= 1e9) {
			unit = 'gigabyte';
			value = bytes / 1e9;
		} else if (bytes >= 1e6) {
			unit = 'megabyte';
			value = bytes / 1e6;
		}
		return new Intl.NumberFormat(pageLocale(), {
			style: 'unit',
			unit: unit + (suffix || ''),
			unitDisplay: 'short',
			maximumFractionDigits: value < 10 ? 1 : 0
		}).format(value);
	}

	/**
	 * Formats a duration as the download window always did (« 1h 05m »).
	 * @param {number} seconds - Seconds left.
	 * @returns {string|null}
	 */
	function formatDuration(seconds) {
		if (typeof seconds !== 'number' || !isFinite(seconds) || seconds <= 0) return null;
		var pad = function (n) {
			return (n < 10 ? '0' : '') + n;
		};
		if (seconds >= 3600) {
			return Math.floor(seconds / 3600) + 'h ' + pad(Math.floor((seconds % 3600) / 60)) + 'm';
		}
		if (seconds >= 60) return Math.floor(seconds / 60) + 'm ' + pad(Math.floor(seconds % 60)) + 's';
		return Math.max(1, Math.floor(seconds)) + 's';
	}

	/**
	 * Creates the meter of one transfer; a retry creates a new one.
	 * @returns {{sample: function(number, ?number, number=): Object}}
	 */
	function create() {
		var samples = [];
		var shown = 0;
		// A frame without a total keeps the one an earlier frame announced.
		var expected = null;
		return {
			/**
			 * Records the bytes received so far and describes the transfer.
			 * @param {number} done - Bytes received.
			 * @param {?number} total - Bytes expected, or null when unknown (the
			 *   last total announced is kept).
			 * @param {number} [now] - Milliseconds; Date.now() by default.
			 * @returns {{percent: ?number, size: ?string, speed: ?string, eta: ?string}}
			 */
			sample: function (done, total, now) {
				if (typeof done !== 'number' || !isFinite(done) || done < 0) {
					throw new TypeError('TransferProgress: the received bytes must be a count');
				}
				if (typeof total === 'number' && isFinite(total) && total > 0) expected = total;
				total = expected;
				var known = total !== null;
				var time = typeof now === 'number' ? now : Date.now();
				shown = Math.max(shown, known ? Math.min(done, total) : done);
				samples.push({ time: time, bytes: shown });
				while (samples.length > 2 && time - samples[1].time >= SPEED_WINDOW_MS) samples.shift();
				var first = samples[0];
				var span = time - first.time;
				var rate = span >= SPEED_MIN_SPAN_MS ? ((shown - first.bytes) * 1000) / span : null;
				var size = formatBytes(shown);
				return {
					percent: known ? Math.floor((shown * 100) / total) : null,
					size: known ? size + ' / ' + formatBytes(total) : size,
					speed: rate !== null ? formatBytes(rate, '-per-second') : null,
					eta: known && rate > 0 ? formatDuration((total - shown) / rate) : null
				};
			}
		};
	}

	root.TransferProgress = {
		create: create,
		formatBytes: formatBytes,
		formatDuration: formatDuration
	};
})(typeof window !== 'undefined' ? window : globalThis);

// _shared/ui/metrics_typing/hotstring_usage.js

/**
 * ==============================================================================
 * MODULE: Hotstring Usage Request
 * DESCRIPTION:
 * Asks the host which hotstrings the selected dates and applications hold, for
 * the ranking of the hotstring card (hotstring_habit.js draws it).
 *
 * FEATURES & RATIONALE:
 * 1. A request of its own. The answer names triggers, which the store seals
 *    under the vault, while the page's normal data is saved in clear by two
 *    hosts so the next window opens at once. The answer is kept in this module
 *    alone and goes when the window closes.
 * 2. Asked only when the card is on screen, and only again when the selection or
 *    its number of uses changed: the host opens every stored trigger to count.
 * 3. It waits for the range and the Reset. On macOS the page has one request slot
 *    the host polls, so this one never overwrites a pending request.
 * ==============================================================================
 */

const HOTSTRING_USAGE_STATE = Object.freeze({
	IDLE: 'idle',
	LOADING: 'loading',
	READY: 'ready',
	FAILED: 'failed'
});
// How long a request waits before it looks again for a free host slot.
const HOTSTRING_USAGE_RETRY_MS = 300;

const _hotstring_usage = {
	state: HOTSTRING_USAGE_STATE.IDLE,
	// The last answer { rows, unreadable, locked, incomplete }, or null.
	answer: null,
	// The dates and applications it counts, and the same with their number of uses.
	selection: '',
	key: '',
	sequence: 0,
	// The request the page waits for, 0 without one.
	active: 0,
	watchdog: null,
	// The range and Reset sequences when it was sent: a later one may have taken
	// its place in the macOS request slot.
	sent_after: '',
	retry: null,
	observer: null,
	visible: false,
	// Whether the figures changed since the last request.
	wanted: false
};

/** The selection the ranking counts, without a number of uses. */
function hotstring_usage_query() {
	return {
		start_date: document.getElementById('date_start').value,
		end_date: document.getElementById('date_end').value,
		apps: get_app_selection_request_apps()
	};
}

/** Whether the host is free to take this request. */
function hotstring_usage_host_free() {
	return !app_state.loading_data && !app_state.active_cache_reset_id && !window._lua_request;
}

/** The range and Reset requests sent so far. */
function hotstring_usage_rivals() {
	return `${app_state.range_request_sequence} ${app_state.cache_reset_sequence}`;
}

/**
 * Hands one request to the active host.
 * @param {object} request - { action, request_id, start_date, end_date, apps }.
 */
function send_hotstring_usage_request(request) {
	if (window.chrome?.webview) {
		window.chrome.webview.postMessage(JSON.stringify(request));
		return;
	}
	const bridge =
		hostHasCapability('document_bridge') && window.webkit?.messageHandlers?.metrics_typing_bridge;
	if (bridge) bridge.postMessage(request);
	else window._lua_request = JSON.stringify(request);
}

/** Ends the request the page waits for, so a late answer to it is ignored. */
function release_hotstring_usage_request() {
	clearTimeout(_hotstring_usage.watchdog);
	_hotstring_usage.watchdog = null;
	_hotstring_usage.active = 0;
}

/** Watches the card, so nothing is counted while it is off screen. */
function observe_hotstring_card() {
	if (_hotstring_usage.observer) return;
	if (typeof IntersectionObserver !== 'function') {
		_hotstring_usage.visible = true;
		return;
	}
	_hotstring_usage.observer = new IntersectionObserver((entries) => {
		_hotstring_usage.visible = entries.some((entry) => entry.isIntersecting);
		if (_hotstring_usage.visible) request_hotstring_usage();
	});
	_hotstring_usage.observer.observe(document.getElementById('hs_habit_card'));
}

/**
 * Keeps the ranking in step with the figures of the card.
 * @param {number} uses - The hotstrings used over the selection.
 */
function update_hotstring_usage(uses) {
	const selection = JSON.stringify(hotstring_usage_query());
	if (selection !== _hotstring_usage.selection) {
		_hotstring_usage.answer = null;
		_hotstring_usage.state = HOTSTRING_USAGE_STATE.IDLE;
		_hotstring_usage.selection = selection;
	}
	const key = `${uses} ${selection}`;
	const overtaken =
		_hotstring_usage.active > 0 && _hotstring_usage.sent_after !== hotstring_usage_rivals();
	if (key !== _hotstring_usage.key || overtaken) {
		_hotstring_usage.key = key;
		release_hotstring_usage_request();
		_hotstring_usage.wanted = uses > 0;
	}
	observe_hotstring_card();
	request_hotstring_usage();
}

/** Sends the wanted request once the card is on screen and the host is free. */
function request_hotstring_usage() {
	clearTimeout(_hotstring_usage.retry);
	_hotstring_usage.retry = null;
	if (!_hotstring_usage.wanted || !_hotstring_usage.visible) return;
	if (
		_hotstring_usage.answer === null &&
		_hotstring_usage.state !== HOTSTRING_USAGE_STATE.LOADING
	) {
		_hotstring_usage.state = HOTSTRING_USAGE_STATE.LOADING;
		render_hotstring_rankings();
	}
	if (!hotstring_usage_host_free()) {
		_hotstring_usage.retry = setTimeout(request_hotstring_usage, HOTSTRING_USAGE_RETRY_MS);
		return;
	}
	_hotstring_usage.wanted = false;
	const request_id = ++_hotstring_usage.sequence;
	_hotstring_usage.active = request_id;
	_hotstring_usage.sent_after = hotstring_usage_rivals();
	_hotstring_usage.watchdog = setTimeout(
		() => window.receive_hotstring_usage(null, request_id),
		RANGE_REQUEST_WATCHDOG_MS
	);
	try {
		send_hotstring_usage_request({
			action: 'hotstring_usage',
			request_id,
			...hotstring_usage_query()
		});
	} catch (error) {
		console.error('request_hotstring_usage: the host is unreachable:', error);
		window.receive_hotstring_usage(null, request_id);
	}
}

/** Asks again after a failure, from the ranking's button. */
function retry_hotstring_usage() {
	_hotstring_usage.wanted = true;
	request_hotstring_usage();
}

/**
 * Receives the host's answer.
 * @param {object|null} usage - { rows, unreadable, locked, incomplete }, or
 *   null when the host could not read the store.
 * @param {number} request_id - The request it answers.
 * @returns {boolean} Whether the page was waiting for it.
 */
window.receive_hotstring_usage = function (usage, request_id) {
	if (request_id !== _hotstring_usage.active || request_id === 0) return false;
	release_hotstring_usage_request();
	if (usage) {
		// The Lua encoders write an empty list as an object
		_hotstring_usage.answer = { ...usage, rows: Object.values(usage.rows || {}) };
		_hotstring_usage.state = HOTSTRING_USAGE_STATE.READY;
	} else if (_hotstring_usage.answer === null) {
		_hotstring_usage.state = HOTSTRING_USAGE_STATE.FAILED;
	}
	render_hotstring_rankings();
	return true;
};

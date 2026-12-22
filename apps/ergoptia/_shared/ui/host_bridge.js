// _shared/ui/host_bridge.js

// ===========================================================================
// MODULE: Host Bridge Factory
// DESCRIPTION:
// Provides makeHostBridge(name) — a factory for host-agnostic post functions
// used by every webview app. On Windows (WebView2) the payload is sent as a
// JSON string over window.chrome.webview; on macOS (WKWebView) and Linux
// (WebKit2GTK) the raw payload is posted over window.webkit.messageHandlers[name]
// — both use the same WebKit JS API, so no third probe is needed for Linux.
// String payloads bypass JSON.stringify so plain-string commands ('ready',
// 'open_link', …) travel as-is.
//
// Handler name contract — every host MUST register a message handler for the
// bridge name used by its webview app. These names are stable API:
//
//   action_picker_bridge      — _shared/ui/action_picker
//   changelog_bridge          — _shared/ui/changelog
//   config_cleanup_bridge     — _shared/ui/config_cleanup
//   dl_bridge                 — _shared/ui/download_window
//   emulation_picker_bridge   — _shared/ui/emulation_picker
//   ergotype_bridge           — _shared/ui/ergotype
//   error_dialog              — _shared/ui/error_dialog
//   hsEditor                  — _shared/ui/hotstring_editor
//   hotstring_palette_bridge  — _shared/ui/hotstring_palette
//   hotstrings_config_bridge  — _shared/ui/hotstrings_config_window
//   hsOnboarding              — _shared/ui/onboarding
//   layout_editor_window_bridge — _shared/ui/layout_editor_window
//   hsPaths                   — _shared/ui/paths_editor
//   hsWorkflows               — _shared/ui/user_workflows
//   hsKeepAwake               — _shared/ui/keep_awake_library
//   hsPersonalInfo            — _shared/ui/personal_info_editor
//   layout_manager_bridge     — _shared/ui/layout_manager
//   metrics_apps_bridge       — _shared/ui/metrics_apps
//   metrics_typing_bridge     — _shared/ui/metrics_typing
//   model_browser_bridge      — _shared/ui/model_browser
//   numeric_prompt_bridge     — _shared/ui/numeric_prompt
//   prompt_bridge             — _shared/ui/prompt_editor
//   release_notes_bridge      — _shared/ui/release_notes (Windows update prompt)
//   shortcut_sequences_bridge — _shared/ui/shortcut_sequences_editor
//   token_bridge              — _shared/ui/token_prompt
//   update_check_bridge       — _shared/ui/update_check
//   healthcheck               — _shared/ui/healthcheck
//
// The Linux host (WebKit2GTK) MUST register only the current page's handler via
// webkit_user_content_manager_register_script_message_handler() for the
// corresponding bridge name before loading the webview. Registering this entire
// catalogue would expose every native capability to every page.
// ===========================================================================

/**
 * Whether the host declared a capability before the page loaded. A host
 * declares its capabilities in window.__ergopti_host_capabilities; a page asks
 * for one by name and never compares host or platform names. A capability the
 * host did not declare is one it does not have.
 *   document_bridge — the host admits this document through the page-nonce
 *     protocol below and answers bridge messages through
 *     window.__hostBridgeResponse (the Linux WebKitGTK host).
 * @param {string} name
 * @returns {boolean}
 */
function hostHasCapability(name) {
	const capabilities = window.__ergopti_host_capabilities;
	return !!capabilities && typeof capabilities === 'object' && capabilities[name] === true;
}

// Optional document protocol of a host with the document_bridge capability.
// Other hosts and pages keep the original payload contract. This private state
// belongs to this exact JS document.
const linuxDocumentBridges = new Map();
const linuxDocumentBridgeNames = [
	'changelog_bridge',
	'dl_bridge',
	'model_browser_bridge',
	'hsPersonalInfo'
];

function getLinuxDocumentNonce(name) {
	if (!hostHasCapability('document_bridge') || !linuxDocumentBridgeNames.includes(name))
		return null;
	let state = linuxDocumentBridges.get(name);
	if (state) return state.pageNonce;
	if (!window.crypto || typeof window.crypto.getRandomValues !== 'function') return null;
	try {
		const bytes = new Uint8Array(18);
		window.crypto.getRandomValues(bytes);
		const pageNonce = Array.from(bytes, (byte) => byte.toString(16).padStart(2, '0')).join('');
		state = { pageNonce, generation: 0, token: null, admitted: false };
		linuxDocumentBridges.set(name, state);
		return pageNonce;
	} catch (_) {
		return null;
	}
}

function linuxDocumentMatches(name, generation, token, pageNonce) {
	const state = linuxDocumentBridges.get(name);
	return (
		!!state &&
		state.generation === generation &&
		state.token === token &&
		state.pageNonce === pageNonce
	);
}

function initializeLinuxDocumentBridge(name, generation, token, pageNonce) {
	if (
		!Number.isSafeInteger(generation) ||
		generation <= 0 ||
		typeof token !== 'string' ||
		!/^[A-Za-z0-9+/]{24}$/.test(token) ||
		typeof pageNonce !== 'string' ||
		!/^[0-9a-f]{36}$/.test(pageNonce) ||
		getLinuxDocumentNonce(name) !== pageNonce
	)
		return false;
	const state = linuxDocumentBridges.get(name);
	// A queued old challenge must not overwrite the current document's binding.
	if (!state || generation <= state.generation) return false;
	state.generation = generation;
	state.token = token;
	state.admitted = false;
	const handlers = window.webkit && window.webkit.messageHandlers;
	if (!handlers || !handlers[name] || typeof handlers[name].postMessage !== 'function')
		return false;
	handlers[name].postMessage({
		__ergopti_document_ack: { generation, token, page_nonce: pageNonce }
	});
	return true;
}

function confirmLinuxDocumentBridge(name, generation, token, pageNonce) {
	if (!linuxDocumentMatches(name, generation, token, pageNonce)) return false;
	const state = linuxDocumentBridges.get(name);
	if (state.admitted) return false;
	state.admitted = true;
	// The native owner admits only this fresh ready after actual ACK and
	// physical timer retirement; pre-initialization actions remain unavailable.
	makeHostBridge(name)('ready');
	return true;
}

function runLinuxOwnedDocumentEffect(name, generation, token, pageNonce, effect) {
	if (!linuxDocumentMatches(name, generation, token, pageNonce) || typeof effect !== 'function')
		return false;
	effect();
	return true;
}

/**
 * Creates a host-agnostic post function for the given WKWebView handler name.
 * Windows (WebView2) is always probed first and the call returns early to avoid
 * double-posting. Wrapped in try/catch so bridge failures degrade gracefully.
 * @param {string} name - WKWebView messageHandler name (macOS bridge identifier).
 * @returns {function(any): void}
 */
function makeHostBridge(name) {
	return function post(payload) {
		try {
			if (
				window.chrome &&
				window.chrome.webview &&
				typeof window.chrome.webview.postMessage === 'function'
			) {
				window.chrome.webview.postMessage(
					typeof payload === 'string' ? payload : JSON.stringify(payload)
				);
				return;
			}
			if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers[name]) {
				if (hostHasCapability('document_bridge') && linuxDocumentBridgeNames.includes(name)) {
					const state = linuxDocumentBridges.get(name);
					if (!state || !state.admitted) return false;
					const documentOwner = {
						generation: state.generation,
						token: state.token,
						page_nonce: state.pageNonce
					};
					window.webkit.messageHandlers[name].postMessage({
						__ergopti_document: documentOwner,
						payload
					});
					return true;
				}
				window.webkit.messageHandlers[name].postMessage(payload);
			}
		} catch (e) {
			console.error('[' + name + '] postMessage failed:', e);
		}
	};
}

/**
 * Decodes a response emitted by the Linux WebKit host bridge.
 * @param {boolean} isBase64 - Whether the payload was base64-encoded by the host.
 * @param {string} payload - Encoded JSON response body.
 * @returns {any|null} Parsed response, or null when the host payload is invalid.
 */
function decodeHostBridgeResponse(isBase64, payload) {
	try {
		const serialized = isBase64
			? new TextDecoder().decode(Uint8Array.from(atob(payload), (char) => char.charCodeAt(0)))
			: decodeURIComponent(payload);
		return JSON.parse(serialized);
	} catch (error) {
		console.error('[host bridge] failed to decode native response:', error);
		return null;
	}
}

/**
 * Runs one refresh interval only while its document is visible.
 * Page lifecycle events stop the native reads while a WebView is hidden and
 * restart one interval, with an immediate catch-up read, when it becomes visible.
 * @param {function(): void} callback - Refresh request sent to the native host.
 * @param {number} delayMs - Polling interval in milliseconds.
 * @param {boolean} [runImmediately=true] - Run on the first visible start.
 * @returns {{stop: function(): void}} Explicit teardown handle.
 */
function createVisibilityPoller(callback, delayMs, runImmediately = true) {
	let intervalId = null;
	let firstStart = true;

	const stop = () => {
		if (intervalId === null) return;
		window.clearInterval(intervalId);
		intervalId = null;
	};
	const start = () => {
		if (document.visibilityState === 'hidden' || intervalId !== null) return;
		if (!firstStart || runImmediately) callback();
		firstStart = false;
		intervalId = window.setInterval(callback, delayMs);
	};
	const syncVisibility = () => {
		if (document.visibilityState === 'hidden') stop();
		else start();
	};

	document.addEventListener('visibilitychange', syncVisibility);
	window.addEventListener('pagehide', stop);
	window.addEventListener('pageshow', start);
	start();
	return { stop };
}

/**
 * Whether the native context menu may open on a target: only in a text field,
 * where it carries the editing items (cut, copy, paste, spelling).
 * @param {EventTarget|null} target
 * @returns {boolean}
 */
function contextMenuAllowedOn(target) {
	return (
		!!target &&
		typeof target.closest === 'function' &&
		target.closest('input, textarea, [contenteditable=""], [contenteditable="true"]') !== null
	);
}

// The host windows are applications, not browsers: Windows turns WebView2's
// default context menu off (AreDefaultContextMenusEnabled), while WKWebView and
// WebKitGTK offered Reload, Back and Forward on every page, and a reload drops
// an unsaved draft (WVH-003). Outside a text field the menu stays closed.
if (typeof document !== 'undefined' && typeof document.addEventListener === 'function') {
	document.addEventListener(
		'contextmenu',
		function (event) {
			if (!contextMenuAllowedOn(event.target)) event.preventDefault();
		},
		true
	);
}

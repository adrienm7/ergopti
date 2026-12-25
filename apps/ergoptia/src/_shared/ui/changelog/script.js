// _shared/ui/changelog/script.js

/**
 * ==============================================================================
 * MODULE: Changelog Window UI Script
 * DESCRIPTION:
 * Manages the release list sidebar and markdown content pane for the changelog
 * window. Fetches release data from the GitHub API via a native bridge (AHK
 * WebView2, Hammerspoon usercontent or the Linux WebKit host), renders release
 * notes as sanitized Markdown through the shared renderer (../markdown.js), and
 * shows the releases of every update channel of the shared registry.
 *
 * FEATURES & RATIONALE:
 * 1. Bridge-agnostic: postBridgeMessage() works on WebView2 (Windows/AHK),
 *    WKWebView (macOS/Hammerspoon) and WebKitGTK (Linux).
 * 2. Native hosts own the network: they try the GitHub API, then the public
 *    releases Atom feed (./atom_feed.js converts it), honouring the system
 *    proxy. A browser preview without a host fetches the API directly.
 * 3. Bounded loading: every load arms a watchdog, so a host or network that
 *    never answers ends in a visible error with Retry and a link to the
 *    releases page instead of an endless spinner.
 * 4. Remote-content boundary: release body text never becomes active HTML; it
 *    reaches the DOM through createElement/createTextNode only, and host JSON
 *    arrives as a string that is parsed, never evaluated.
 * 5. Changelog first: CI orders a release body for github.com (downloads, then
 *    the changelog folded). The body is split into sections (./release_body.js)
 *    and shown as the changelog, expanded, then the downloads, collapsed.
 * 6. Channels from the registry: the tabs, the tag filter of each view and the
 *    ids the hosts accept come from the shared update-channel registry
 *    (../_generated/update_channel_registry.js, read by ../update_channels.js).
 *    A tab only changes what is shown; the window opens on the channel the user
 *    subscribed to, and a banner offers to subscribe to the one on screen. The
 *    host owns the subscription and answers with setSubscribedChannel().
 *    Every host fetches the same list whatever the channel (about 2 MB of
 *    release notes), so the page keeps the last complete list and a tab filters
 *    it locally: no bridge message, download or re-parse on a switch. Only a
 *    switch with no complete list (still loading, or after an error, when the
 *    host dropped its list too) asks the host again.
 * 7. One-click install: every release but the installed one carries « Install
 *    this version » (« Go back to this version » when it is older, by the
 *    shared semver order in ../version_order.js) beside « View on GitHub ». The
 *    click posts install_release with the tag and the channel on screen, and
 *    nothing else: the host backs the configuration up, downloads and verifies
 *    the release through its updater, installs it and restarts, reporting each
 *    phase through setInstallProgress(). A failure stays in the window with a
 *    Retry button. A host that cannot install (a source run, a system package)
 *    names why, and the button stays greyed with that reason.
 *    An installed release whose restart the host refused is not a failure: the
 *    host reports restart_pending (also in its install context, for a window
 *    opened later), the install buttons stay greyed, and « Restart now » posts
 *    complete_install_restart until the host restarts or the wait lapses.
 * 8. Restoring the backup: the host names the latest pre-install backup it can
 *    restore; the banner's button posts restore_backup with its id.
 * 9. Feed-only lists: the Atom feed names no files and no digests, so no host
 *    can download and verify a release from it, and a direct install is
 *    refused with the install_error_no_details warning. A host whose own
 *    updater verifies a release without the list (macOS: Sparkle checks the
 *    EdDSA signature of its channel appcast) seeds __feed_install_handoff.
 *    Its page then offers, for the newest release of the channel on screen
 *    only and only when the shared offer rule offers it, an install that posts
 *    install_through_updater: the host hands the channel to that updater,
 *    which shows its own dialog. Older rows keep the warning. Windows and
 *    Linux seed nothing: the page posts install_release as for any row, and
 *    their host installs the newest feed release itself once the downloaded
 *    asset matches a detached signature of the pinned key, refusing older rows
 *    (install_error_feed_not_newest) and every row while no key is provisioned
 *    (install_error_no_details).
 * ==============================================================================
 */

// Read native config immediately at module level — before any function runs —
// so the channels are correct even if init() runs before DOMContentLoaded.
var _channels = createUpdateChannels(window.UPDATE_CHANNEL_REGISTRY);
// The channel the user receives updates from, as the host reports it (null
// until a host says: a browser preview has no subscription).
var _subscribedChannel = _channels.resolve(window.__subscribed_channel);
// The channel whose releases are on screen: the subscribed one when the window
// opens, then whichever tab the user picks.
var _currentChannel =
	_channels.resolve(window.__changelog_channel) || _subscribedChannel || _channels.ids[0];
// Hosts whose channel change restarts the app ask the user to confirm first.
var _switchRestarts = window.__channel_switch_restarts === true;
// Banner state: 'idle', 'confirming' (restart question shown), 'pending'
// (request posted, waiting for the host) or 'failed' (the host refused).
var _subscribeState = 'idle';
var _releases = [];
// The last complete, unfiltered release list a host or the preview fetch
// delivered, or null. A tab filters it locally; an error clears it, as the
// hosts clear the list an install is looked up in.
var _allReleases = null;
// Whether _allReleases came from the Atom feed, which names no files or digests.
var _listFromFeed = false;
// Whether the host's own updater can install a feed-only list's newest release
// after verifying its signature itself (macOS: Sparkle), seeded before the page runs.
var _feedHandoff = window.__feed_install_handoff === true;
var _selectedIndex = -1;
var _currentReleaseUrl = null;
var _ghOwner = window.__changelog_gh_owner || 'adrienm7';
var _ghRepo = window.__changelog_gh_repo || 'ergopti';
var _bridgeSession =
	typeof window.__changelog_session === 'string' ? window.__changelog_session : '';
// Upper bound for one load, from request to data or error. Mirrors
// release_sources.ui_watchdog_sec in _shared/updater/data/defaults.json and
// exceeds the hosts' proxy-resolution plus API plus feed budgets (pinned by
// tools/test/test-changelog-network-resilience.cjs).
var CHANGELOG_WATCHDOG_MS = 45000;
// Per-request budget of the browser-preview fetch. Mirrors
// release_sources.source_timeout_sec in the same defaults file.
var CLIENT_FETCH_TIMEOUT_MS = 15000;
// The install phases a host reports, in order; 'failed' ends any of them.
var INSTALL_PHASES = {
	handed_off: true,
	backing_up: true,
	downloading: true,
	installing: true,
	restarting: true,
	// Installed (or armed for the quit), waiting for a restart the host refused.
	restart_pending: true,
	failed: true
};
// The restore phases a host reports.
var RESTORE_PHASES = { restoring: true, restored: true, failed: true };
// The only locale keys a host may name for an install or a restore: a host
// message is data, so any other key shows the generic failure instead.
var INSTALL_REASON_KEY = /^changelog_window\.install_error_[a-z_]+$/;
var INSTALL_BLOCKED_KEY = /^changelog_window\.install_blocked_[a-z_]+$/;
var RESTORE_REASON_KEY = /^changelog_window\.restore_error_[a-z_]+$/;
// Identifies the active load; a late timer or fetch of a superseded load is
// ignored instead of overwriting the current state.
var _loadToken = 0;
var _watchdogTimer = null;
var _hasNativeHost = _detectNativeHost();
// The running build as the host names it ("local" for a source run); null when
// no host announced one, which leaves every release without an install button.
var _installedVersion = _hostString(window.__installed_version);
// Locale key saying why this build cannot install a release (a source run, a
// system package), or '' when it can.
var _installBlockedKey = _hostKey(window.__install_blocked_key, INSTALL_BLOCKED_KEY);
// The running system a release's stated minimum is compared with, { name, version }
// (../minimum_system.js), or null when the host seeds none.
var _runningSystem = window.__running_system || null;
// The install the page asked for or the host reports:
// { tag, channel, phase, reasonKey, backupPath, transfer }, or null.
var _install = null;
// The meter of the install download on screen ({ tag, meter }), or null.
var _installMeter = null;
// The pre-install backup the host can restore ({ id, createdAt, tag }), or null.
var _restorable = _hostBackup(window.__restorable_backup);
// An installed release the host holds for its restart, seeded before the page runs.
_adoptPendingInstall(_hostPendingInstall(window.__install_pending));
// Restore state: 'idle', 'pending' (request posted), 'restoring', 'restored' or 'failed'.
var _restoreState = 'idle';
var _restoreReasonKey = '';
var _restorePath = '';

/**
 * Reports whether a native host owns this page's network access.
 * @return {boolean}
 */
function _detectNativeHost() {
	if (hostHasCapability('document_bridge')) return true;
	if (
		window.chrome &&
		window.chrome.webview &&
		typeof window.chrome.webview.postMessage === 'function'
	) {
		return true;
	}
	return !!(
		window.webkit &&
		window.webkit.messageHandlers &&
		window.webkit.messageHandlers.changelog_bridge
	);
}

/**
 * A non-empty string a host sent, or null.
 * @param {*} value
 * @return {?string}
 */
function _hostString(value) {
	return typeof value === 'string' && value !== '' ? value : null;
}

/**
 * A locale key a host sent when it matches the family allowed there, or ''.
 * @param {*} value
 * @param {RegExp} family
 * @return {string}
 */
function _hostKey(value, family) {
	return typeof value === 'string' && family.test(value) ? value : '';
}

/**
 * The installed release a host holds for its restart, or null for anything else.
 * @param {*} value - { tag, backup_path } as the host sends it.
 * @return {?{tag: string, backupPath: string}}
 */
function _hostPendingInstall(value) {
	if (!value || typeof value !== 'object') return null;
	var tag = _hostString(value.tag);
	if (!tag) return null;
	return { tag: tag, backupPath: _hostString(value.backup_path) || '' };
}

/**
 * The restorable backup a host described, or null for anything else.
 * @param {*} value - { id, created_at, tag } as the host sends it.
 * @return {?{id: string, createdAt: string, tag: string}}
 */
function _hostBackup(value) {
	if (!value || typeof value !== 'object') return null;
	var id = _hostString(value.id);
	if (!id) return null;
	return {
		id: id,
		createdAt: _hostString(value.created_at) || '',
		tag: _hostString(value.tag) || ''
	};
}

// =========================================
// =========================================
// ======= 1/ Native Bridge Interface =======
// =========================================
// =========================================

var postBridgeMessage = makeHostBridge('changelog_bridge');

if (hostHasCapability('document_bridge')) {
	window.__hostBridgeResponse = function (bridge, isBase64, payload) {
		if (bridge !== 'changelog_bridge') return;
		var response = decodeHostBridgeResponse(isBase64, payload);
		if (!response || typeof response !== 'object') return;
		if (response.action === 'open_url') {
			if (!response.opened) {
				injectError(response.error || _t('changelog_window.error_network'));
			}
			return;
		}
		if (response.action === 'releases_error') {
			// Only changelog keys are looked up; anything else shows the network error.
			var key = /^changelog_window\.error_[a-z_]+$/.test(response.error_key || '')
				? response.error_key
				: 'changelog_window.error_network';
			injectError(_t(key));
			return;
		}
		if (response.action === 'channel_changed') {
			setSubscribedChannel(response.channel, response.ok !== false);
			return;
		}
		if (response.action === 'install_progress') {
			setInstallProgress(response);
			return;
		}
		if (response.action === 'restore_progress') {
			setRestoreProgress(response);
			return;
		}
		// Release answers also say what this build can install and restore.
		if (response.install && typeof response.install === 'object') {
			setInstallContext(response.install);
		}
		// Release answers also say which channel the user receives updates from;
		// they leave a pending subscription request to its own answer.
		if (typeof response.subscribed_channel === 'string') {
			_adoptSubscription(response.subscribed_channel);
			_renderSubscribeBanner();
		}
		if (response.action !== 'releases') return;
		if (response.cache_miss) {
			// The Linux host seeds nothing before the page runs: its answer to
			// "ready" names the channel it is loading, whose tab is shown meanwhile.
			var loading = _channels.resolve(response.channel);
			if (loading && loading !== _currentChannel) {
				_currentChannel = loading;
				_renderChannelTabs();
				_renderSubscribeBanner();
			}
			return;
		}
		if (typeof response.feed === 'string') injectReleasesFeed(response.feed, response.channel);
		else if (typeof response.json === 'string') injectReleasesJson(response.json, response.channel);
		else injectReleases(response.releases, response.channel, true);
	};
}

/**
 * Posts a bridge payload bound to the Windows document session. Hosts that do
 * not publish a session token retain the historical payload shape.
 * @param {string|Object} payload
 */
function _postChangelogMessage(payload) {
	if (!_bridgeSession) {
		postBridgeMessage(payload);
		return;
	}
	var message = {};
	if (typeof payload === 'string') {
		message.action = payload;
	} else {
		Object.keys(payload).forEach(function (key) {
			message[key] = payload[key];
		});
	}
	message.session = _bridgeSession;
	postBridgeMessage(message);
}

/**
 * Called by the native backend to inject fetched release data.
 * Replaces any in-flight fetch and re-renders the release list.
 * @param {Array} releases - Array of GitHub release objects.
 * @param {string} channel - Registry channel the list is shown for.
 * @param {boolean} [partial] - True for an interim answer that is not the
 *   complete list (the Linux host's cached release): it is shown but not kept
 *   for local tab switches.
 * @param {boolean} [fromFeed] - True when the list was read from the Atom feed.
 */
function injectReleases(releases, channel, partial, fromFeed) {
	if (!Array.isArray(releases)) {
		injectError(_t('changelog_window.error_parse'));
		return;
	}
	var shown = channel === undefined ? _currentChannel : _channels.resolve(channel);
	if (!shown) {
		injectError(_t('changelog_window.error_parse'));
		return;
	}
	// Remote records are data of unknown shape; only objects are listed.
	var records = releases.filter(function (r) {
		return r !== null && typeof r === 'object';
	});
	_endLoad();
	hideError();
	_allReleases = partial === true ? null : records;
	_listFromFeed = fromFeed === true && _allReleases !== null;
	_showReleases(records, shown);
	hideLoading();
}

/**
 * Shows one channel's view of a release list: its own tags and those of every
 * more stable channel (decided by the tag family, never by GitHub's prerelease
 * flag), the newest selected.
 * @param {Array} records - Release objects, unfiltered.
 * @param {string} channel - Registry channel id.
 */
function _showReleases(records, channel) {
	_currentChannel = channel;
	_renderChannelTabs();
	_renderSubscribeBanner();
	_releases = records.filter(function (r) {
		return _channels.visibleIn(channel, r.tag_name);
	});
	_selectedIndex = -1;
	renderReleaseList();
	if (_releases.length > 0) {
		selectRelease(0);
	} else {
		clearContent();
	}
}

/**
 * Called by the native backend to signal a fetch error.
 * @param {string} message - Localised error message.
 */
function injectError(message) {
	_endLoad();
	_allReleases = null;
	_listFromFeed = false;
	showError(
		message || _t('changelog_window.error_network') || 'Impossible de charger les versions.'
	);
}

/**
 * Called by a native host with the GitHub API response text. The text is
 * parsed as data (never evaluated as script) and must be a release array.
 * @param {string} text - Raw API response body.
 * @param {string} channel - Registry channel the list is shown for.
 */
function injectReleasesJson(text, channel) {
	var releases;
	try {
		releases = JSON.parse(text);
	} catch (error) {
		releases = null;
	}
	if (!Array.isArray(releases)) {
		injectError(_t('changelog_window.error_parse'));
		return;
	}
	injectReleases(releases, channel);
}

/**
 * Called by a native host with the releases Atom feed text, the alternate
 * source used when the GitHub API is unreachable.
 * @param {string} xml - Raw feed document.
 * @param {string} channel - Registry channel the list is shown for.
 */
function injectReleasesFeed(xml, channel) {
	var releases;
	try {
		releases = parseReleasesAtom(xml, _ghOwner, _ghRepo);
	} catch (error) {
		injectError(_t('changelog_window.error_parse'));
		return;
	}
	// The feed carries no pre-release flag: the registry states which channels
	// GitHub marks as pre-releases.
	releases.forEach(function (release) {
		var owner = _channels.channelForTag(release.tag_name);
		release.prerelease = owner !== null && _channels.channel(owner).githubPrerelease;
	});
	injectReleases(releases, channel, false, true);
}

// Signal readiness so the native backend can flush queued calls.
function _initializePage() {
	var github = document.getElementById('btn-github');
	var retryButton = document.getElementById('btn-retry');
	var releasesPage = document.getElementById('btn-releases-page');
	var subscribe = document.getElementById('btn-subscribe');
	var confirm = document.getElementById('btn-subscribe-confirm');
	var cancel = document.getElementById('btn-subscribe-cancel');
	var install = document.getElementById('btn-install');
	var installRetry = document.getElementById('btn-install-retry');
	var installRestart = document.getElementById('btn-install-restart');
	var restore = document.getElementById('btn-restore');
	if (install) install.addEventListener('click', requestInstall);
	if (installRetry) installRetry.addEventListener('click', retryInstall);
	if (installRestart) installRestart.addEventListener('click', completeInstallRestart);
	if (restore) restore.addEventListener('click', requestRestore);
	if (subscribe) subscribe.addEventListener('click', requestSubscription);
	if (confirm) confirm.addEventListener('click', confirmSubscription);
	if (cancel) cancel.addEventListener('click', cancelSubscription);
	if (github) github.addEventListener('click', openOnGitHub);
	if (retryButton) retryButton.addEventListener('click', retry);
	if (releasesPage) releasesPage.addEventListener('click', openReleasesPage);
	_postChangelogMessage('ready');
}
if (document.readyState === 'loading')
	document.addEventListener('DOMContentLoaded', _initializePage);
else _initializePage();

// =======================================
// =======================================
// ======= 2/ i18n Helper & Config =======
// =======================================
// =======================================

function _t(key) {
	return (window._i18n_strings && window._i18n_strings[key]) || null;
}

/**
 * Gives the release heading, while no release is shown and it is hidden, the
 * window's name: an empty heading is still one to the tree (WCAG 1.3.1).
 */
function _nameHiddenReleaseTag() {
	var tagEl = document.getElementById('release-tag');
	if (tagEl && tagEl.hidden) tagEl.textContent = _t('changelog_window.window_title') || '';
}

/** Applies i18n strings to static data-i18n elements and dynamic labels. */
function applyLabels() {
	document.querySelectorAll('[data-i18n]').forEach(function (el) {
		var key = el.getAttribute('data-i18n');
		var val = _t(key);
		if (val) el.textContent = val;
	});

	_renderChannelTabs();
	_renderSubscribeBanner();

	var btnGh = document.getElementById('btn-github');
	if (btnGh) btnGh.textContent = _t('changelog_window.open_github');

	var btnRetry = document.getElementById('btn-retry');
	if (btnRetry) btnRetry.textContent = _t('changelog_window.retry');

	var btnPage = document.getElementById('btn-releases-page');
	var pageLabel = _t('changelog_window.open_releases_page');
	if (btnPage && pageLabel) btnPage.textContent = pageLabel;

	_nameHiddenReleaseTag();
	_renderInstallControls();
	_renderRestoreBanner();
}

// Apply labels once i18n strings arrive (either from fetch or direct injection).
// i18n.js calls window.i18n_apply which is re-used here.
var _orig_i18n_apply = window.i18n_apply;
window.i18n_apply = function (strings) {
	if (typeof _orig_i18n_apply === 'function') _orig_i18n_apply(strings);
	applyLabels();
};
// Also apply immediately in case strings are already present.
if (window._i18n_strings) applyLabels();

// ========================================
// ========================================
// ======= 3/ Channel & Fetch Logic =======
// ========================================
// ========================================

/**
 * Shows another channel's releases. A tab changes only what is on screen,
 * never the channel the user receives updates from (see requestSubscription).
 * @param {string} channel - Registry channel id.
 */
function setChannel(channel) {
	var shown = _channels.resolve(channel);
	if (!shown) return;
	if (shown === _currentChannel && _releases.length > 0) return;
	// The complete list is already here and no load replaces it: filter it.
	if (_allReleases !== null && _watchdogTimer === null) {
		if (_subscribeState !== 'pending') _subscribeState = 'idle';
		_showReleases(_allReleases, shown);
		return;
	}
	_requestReleases(shown);
}

/** Formats a template's {channel} placeholder with a channel's short label. */
function _withChannel(key, channel) {
	var record = _channels.channel(channel);
	var label = record ? _t(record.labelKey) || '' : '';
	return (_t(key) || '').split('{channel}').join(label);
}

/** Draws one tab per registry channel, in stability order, the shown one active. */
function _renderChannelTabs() {
	var toggle = document.getElementById('channel-toggle');
	if (!toggle) return;
	toggle.replaceChildren();
	_channels.ids.forEach(function (id) {
		var tab = document.createElement('button');
		tab.className = 'channel-btn' + (id === _currentChannel ? ' active' : '');
		tab.setAttribute('data-channel', id);
		// The active tab is said, not only coloured (WCAG 1.3.1, 4.1.2).
		tab.setAttribute('aria-pressed', id === _currentChannel ? 'true' : 'false');
		tab.textContent = _t(_channels.channel(id).labelKey) || '';
		tab.onclick = function () {
			setChannel(id);
		};
		toggle.appendChild(tab);
	});
}

/**
 * Shows the subscription banner while the page shows a channel the user does
 * not receive updates from, in the state of the last subscription request.
 */
function _renderSubscribeBanner() {
	var banner = document.getElementById('subscribe-banner');
	if (!banner) return;
	var differs = _subscribedChannel !== null && _currentChannel !== _subscribedChannel;
	banner.style.display = differs || _subscribeState === 'failed' ? 'flex' : 'none';
	var text = document.getElementById('subscribe-text');
	if (text) {
		text.textContent =
			_subscribeState === 'failed'
				? _t('changelog_window.subscribe_failed') || ''
				: _withChannel('changelog_window.subscribed_to', _subscribedChannel);
	}
	var button = document.getElementById('btn-subscribe');
	if (button) {
		button.textContent = _withChannel('changelog_window.subscribe', _currentChannel);
		button.disabled = _subscribeState === 'pending';
		button.style.display = differs && _subscribeState !== 'confirming' ? '' : 'none';
	}
	var confirmRow = document.getElementById('subscribe-confirm');
	if (confirmRow) confirmRow.style.display = _subscribeState === 'confirming' ? 'flex' : 'none';
	var question = document.getElementById('subscribe-confirm-text');
	if (question)
		question.textContent = _withChannel('changelog_window.subscribe_restart', _currentChannel);
	var confirmButton = document.getElementById('btn-subscribe-confirm');
	if (confirmButton) confirmButton.textContent = _t('button.confirm') || '';
	var cancelButton = document.getElementById('btn-subscribe-cancel');
	if (cancelButton) cancelButton.textContent = _t('button.cancel') || '';
}

/**
 * Asks to receive updates from the channel on screen. A host whose channel
 * change restarts the app first asks the user to confirm.
 */
function requestSubscription() {
	if (_subscribedChannel === null || _currentChannel === _subscribedChannel) return;
	if (_subscribeState === 'pending') return;
	if (_switchRestarts && _subscribeState !== 'confirming') {
		_subscribeState = 'confirming';
		_renderSubscribeBanner();
		return;
	}
	_subscribeState = 'pending';
	_renderSubscribeBanner();
	_postChangelogMessage({ action: 'set_channel', channel: _currentChannel });
}

/** Confirms the restart the host announced, then asks for the subscription. */
function confirmSubscription() {
	if (_subscribeState !== 'confirming') return;
	_subscribeState = 'pending';
	_renderSubscribeBanner();
	_postChangelogMessage({ action: 'set_channel', channel: _currentChannel });
}

/** Withdraws the pending restart question. */
function cancelSubscription() {
	if (_subscribeState !== 'confirming') return;
	_subscribeState = 'idle';
	_renderSubscribeBanner();
}

/**
 * Called by a native host with the channel the user receives updates from:
 * when the page opens, after a set_channel request (ok false when the host
 * refused it) and when the menu changed it while the page is open.
 * @param {string} channel - Registry channel id.
 * @param {boolean} ok - False when a subscription request failed.
 */
function setSubscribedChannel(channel, ok) {
	_adoptSubscription(channel);
	_subscribeState = ok === false ? 'failed' : 'idle';
	_renderSubscribeBanner();
}

/** Records the host's subscribed channel; an id outside the registry is ignored. */
function _adoptSubscription(channel) {
	var subscribed = _channels.resolve(channel);
	if (subscribed) _subscribedChannel = subscribed;
}

/**
 * Starts one bounded load of a channel, replacing any load in flight.
 * @param {string} channel - Registry channel id.
 */
function _requestReleases(channel) {
	_currentChannel = channel;
	if (_subscribeState !== 'pending') _subscribeState = 'idle';
	_renderChannelTabs();
	_renderSubscribeBanner();

	_releases = [];
	_allReleases = null;
	_listFromFeed = false;
	_selectedIndex = -1;
	var list = document.getElementById('release-list');
	if (list) list.replaceChildren();
	clearContent();
	var token = _beginLoad();

	// Raw object, not JSON.stringify()-ed: makeHostBridge() (host_bridge.js)
	// already stringifies for WebView2 and posts the object as-is for WKWebView,
	// matching the openOnGitHub() call below and the Lua bridge's read-as-table
	// convention (action_picker / hotstring_editor / metrics_apps).
	if (_hasNativeHost) _postChangelogMessage({ action: 'fetch', channel: channel });
	else _clientFetch(channel, token);
}

/**
 * Retries the current channel after an error, even when a previous load had
 * already listed releases.
 */
function retry() {
	_requestReleases(_currentChannel);
}

/**
 * Starts the watchdog of a new load and shows the spinner.
 * @return {number} Token identifying the load.
 */
function _beginLoad() {
	_loadToken += 1;
	var token = _loadToken;
	if (_watchdogTimer) clearTimeout(_watchdogTimer);
	showLoading();
	_watchdogTimer = setTimeout(function () {
		if (token !== _loadToken) return;
		_watchdogTimer = null;
		showError(_t('changelog_window.error_timeout') || _t('changelog_window.error_network') || '');
	}, CHANGELOG_WATCHDOG_MS);
	return token;
}

/** Disarms the watchdog once the active load has produced data or an error. */
function _endLoad() {
	if (_watchdogTimer) {
		clearTimeout(_watchdogTimer);
		_watchdogTimer = null;
	}
}

/**
 * Direct GitHub API fetch for a browser preview, where no native host owns the
 * network. Bounded by CLIENT_FETCH_TIMEOUT_MS.
 * @param {string} channel
 * @param {number} token - Load that owns this request.
 */
function _clientFetch(channel, token) {
	var url =
		'https://' +
		ERGOPTI_IDENTIFIERS.hosts.github_api +
		'/repos/' +
		_ghOwner +
		'/' +
		_ghRepo +
		'/releases?per_page=20';
	if (typeof fetch !== 'function') {
		injectError(_t('changelog_window.error_network'));
		return;
	}
	var controller = typeof AbortController === 'function' ? new AbortController() : null;
	var timer = setTimeout(function () {
		if (controller) controller.abort();
	}, CLIENT_FETCH_TIMEOUT_MS);

	fetch(url, controller ? { signal: controller.signal } : {})
		.then(function (r) {
			return r.ok ? r.json() : Promise.reject({ status: r.status });
		})
		.then(function (data) {
			clearTimeout(timer);
			if (token !== _loadToken) return;
			if (!Array.isArray(data)) {
				injectError(_t('changelog_window.error_parse'));
				return;
			}
			injectReleases(data, channel);
		})
		.catch(function (err) {
			clearTimeout(timer);
			if (token !== _loadToken) return;
			var status = err && typeof err.status === 'number' ? err.status : 0;
			var key =
				status === 403 || status === 429
					? 'changelog_window.error_rate_limited'
					: 'changelog_window.error_network';
			injectError(_t(key));
		});
}

// ========================================
// ========================================
// ======= 4/ Release List Rendering =======
// ========================================
// ========================================

/**
 * Formats an ISO date string into a short locale-aware date.
 * @param {string} iso - ISO 8601 date string.
 * @return {string}
 */
function _formatDate(iso) {
	if (!iso) return '';
	try {
		var d = new Date(iso);
		return d.toLocaleDateString(undefined, { year: 'numeric', month: 'short', day: 'numeric' });
	} catch (e) {
		return iso.slice(0, 10);
	}
}

/** Rebuilds the sidebar release list from _releases. */
function renderReleaseList() {
	var list = document.getElementById('release-list');
	if (!list) return;
	list.replaceChildren();

	if (_releases.length === 0) {
		var empty = document.createElement('li');
		empty.className = 'release-list-empty';
		empty.textContent = _t('changelog_window.no_releases');
		list.appendChild(empty);
		return;
	}

	_releases.forEach(function (release, idx) {
		// A button in a list item: the keyboard reaches it and Enter or Space
		// picks it (WCAG 2.1.1); aria-current names the release on screen
		// (_markSelectedRelease) and the arrow keys move along the list.
		var row = document.createElement('li');
		var item = document.createElement('button');
		item.type = 'button';
		item.className = 'release-item' + (release.prerelease ? ' prerelease' : '');
		item.setAttribute('data-idx', idx);
		item.onclick = function () {
			selectRelease(idx);
		};
		item.onkeydown = _moveInReleaseList;

		var tag = document.createElement('strong');
		tag.className = 'release-item-tag';
		tag.textContent = release.tag_name || '?';
		item.appendChild(tag);

		var date = document.createElement('time');
		date.className = 'release-item-date';
		if (release.published_at) date.setAttribute('datetime', release.published_at);
		date.textContent = _formatDate(release.published_at);
		item.appendChild(date);

		if (release.prerelease) {
			var badge = document.createElement('small');
			badge.className = 'release-item-badge badge-prerelease';
			badge.textContent = _t('changelog_window.badge_prerelease');
			item.appendChild(badge);
		} else if (idx === 0) {
			var badge2 = document.createElement('small');
			badge2.className = 'release-item-badge badge-latest';
			badge2.textContent = _t('changelog_window.badge_latest');
			item.appendChild(badge2);
		}
		if (_isInstalled(release)) {
			item.classList.add('installed');
			var installedBadge = document.createElement('small');
			installedBadge.className = 'release-item-badge badge-installed';
			installedBadge.setAttribute('data-i18n', 'changelog_window.badge_installed');
			installedBadge.textContent = _t('changelog_window.badge_installed') || '';
			item.appendChild(installedBadge);
		}

		row.appendChild(item);
		list.appendChild(row);
	});
}

/**
 * Moves the focus along the release list with the arrow keys, Home and End,
 * so a long list is walked without a Tab stop per release.
 * @param {KeyboardEvent} event
 */
function _moveInReleaseList(event) {
	var items = Array.prototype.slice.call(document.querySelectorAll('.release-item'));
	var at = items.indexOf(event.currentTarget);
	var next = {
		ArrowDown: at + 1,
		ArrowUp: at - 1,
		Home: 0,
		End: items.length - 1
	}[event.key];
	if (next === undefined || at === -1 || next < 0 || next >= items.length) return;
	event.preventDefault();
	items[next].focus();
}

// =========================================
// =========================================
// ======= 5/ Content Pane Rendering =======
// =========================================
// =========================================

/** Clears the content pane and header. */
function clearContent() {
	var tagEl = document.getElementById('release-tag');
	var metaEl = document.getElementById('release-meta');
	var bodyEl = document.getElementById('release-body');
	var btnGh = document.getElementById('btn-github');
	// Hidden until a release names it, and never empty meanwhile
	// (_nameHiddenReleaseTag).
	if (tagEl) {
		tagEl.hidden = true;
		_nameHiddenReleaseTag();
	}
	if (metaEl) metaEl.textContent = '';
	if (bodyEl) bodyEl.replaceChildren();
	if (btnGh) btnGh.style.display = 'none';
	_currentReleaseUrl = null;
	_renderInstallControls();
}

/** Marks the selected release row, for the eye and for assistive technology. */
function _markSelectedRelease() {
	document.querySelectorAll('.release-item').forEach(function (el) {
		var selected = parseInt(el.getAttribute('data-idx'), 10) === _selectedIndex;
		el.classList.toggle('selected', selected);
		if (selected) el.setAttribute('aria-current', 'true');
		else el.removeAttribute('aria-current');
	});
}

/**
 * Selects and displays a release by index.
 * @param {number} idx
 */
function selectRelease(idx) {
	if (idx < 0 || idx >= _releases.length) return;
	_selectedIndex = idx;

	// Update sidebar selection state.
	_markSelectedRelease();

	var release = _releases[idx];
	_currentReleaseUrl = _isAllowedRepositoryUrl(release.html_url) ? release.html_url : null;

	// Populate header.
	var tagEl = document.getElementById('release-tag');
	var metaEl = document.getElementById('release-meta');
	var btnGh = document.getElementById('btn-github');
	if (tagEl) {
		tagEl.textContent = release.tag_name || '';
		tagEl.hidden = !release.tag_name;
		_nameHiddenReleaseTag();
	}
	if (metaEl) {
		var parts = [];
		if (release.published_at) parts.push(_formatDate(release.published_at));
		metaEl.textContent = parts.join('  ·  ');
	}
	if (btnGh) {
		btnGh.style.display = _currentReleaseUrl ? 'block' : 'none';
	}
	_renderInstallControls();

	// Render markdown body.
	var bodyEl = document.getElementById('release-body');
	if (!bodyEl) return;
	var raw = release.body || '';
	bodyEl.replaceChildren();
	if (!raw || raw.trim() === '') {
		bodyEl.appendChild(_emptyNotes());
		return;
	}
	// Remote Markdown becomes DOM nodes only (never parsed HTML). Links stay
	// href-less; a click reaches the native open_url action, and only for URLs
	// on this repository's HTTPS surface — the same allowlist the hosts enforce.
	var markdownOptions = {
		allow: _isAllowedRepositoryUrl,
		open: function (url) {
			_postChangelogMessage({ action: 'open_url', url: url });
		},
		// Read under the release's h2: the body's own headings start at level 3.
		topLevel: 3
	};
	// CI orders the body for github.com (downloads first, changelog folded);
	// the sections are read before rendering, which strips their markers.
	var parts = splitReleaseBody(raw);
	if (parts.format === 'unknown') {
		renderMarkdownInto(bodyEl, raw, markdownOptions);
		return;
	}
	_renderReleaseSections(bodyEl, parts, markdownOptions);
}

/**
 * Renders a split release body: the changelog first and expanded, then the
 * downloads (with the intro lines that present them) folded, then the footer.
 * @param {Element} bodyEl - Content pane.
 * @param {Object} parts - splitReleaseBody() result.
 * @param {Object} markdownOptions - Link policy for renderMarkdownInto().
 */
function _renderReleaseSections(bodyEl, parts, markdownOptions) {
	var changelog = _makeReleaseSection(
		'release-section-changelog',
		'changelog_window.section_changelog',
		true
	);
	if (parts.changelog !== '') renderMarkdownInto(changelog.body, parts.changelog, markdownOptions);
	else changelog.body.appendChild(_emptyNotes());
	bodyEl.appendChild(changelog.details);

	var downloadsSource = [parts.intro, parts.downloads]
		.filter(function (source) {
			return source !== '';
		})
		.join('\n\n');
	if (downloadsSource !== '') {
		var downloads = _makeReleaseSection(
			'release-section-downloads',
			'changelog_window.section_downloads',
			false
		);
		renderMarkdownInto(downloads.body, downloadsSource, markdownOptions);
		bodyEl.appendChild(downloads.details);
	}

	if (parts.footer !== '') {
		var footer = document.createElement('footer');
		footer.className = 'release-footer';
		renderMarkdownInto(footer, parts.footer, markdownOptions);
		bodyEl.appendChild(footer);
	}
}

/**
 * Builds one collapsible page section titled by a locale key. The key is also
 * set as data-i18n, so a late locale load relabels it through applyLabels().
 * @return {{details: Element, body: Element}}
 */
function _makeReleaseSection(className, titleKey, open) {
	var details = document.createElement('details');
	details.className = 'release-section ' + className;
	if (open) details.setAttribute('open', '');
	var summary = document.createElement('summary');
	summary.className = 'release-section-title';
	summary.setAttribute('data-i18n', titleKey);
	summary.textContent = _t(titleKey) || '';
	details.appendChild(summary);
	var body = document.createElement('div');
	body.className = 'release-section-body';
	details.appendChild(body);
	return { details: details, body: body };
}

/** Builds the "no release notes" paragraph. */
function _emptyNotes() {
	var empty = document.createElement('p');
	empty.className = 'empty-notes';
	empty.setAttribute('data-i18n', 'changelog_window.no_notes');
	empty.textContent = _t('changelog_window.no_notes') || '';
	return empty;
}

/** Returns whether a URL belongs to this repository's HTTPS surface. */
function _isAllowedRepositoryUrl(value) {
	return isRepositoryUrl(value, _ghOwner, _ghRepo);
}

/** Opens the currently selected release page on GitHub. */
function openOnGitHub() {
	var url = _currentReleaseUrl;
	if (!_isAllowedRepositoryUrl(url)) {
		// Fall back to the releases index.
		url =
			'https://' + ERGOPTI_IDENTIFIERS.hosts.github + '/' + _ghOwner + '/' + _ghRepo + '/releases';
	}
	_postChangelogMessage({ action: 'open_url', url: url });
}

/** Opens the repository releases index, the manual route when loading fails. */
function openReleasesPage() {
	_postChangelogMessage({
		action: 'open_url',
		url:
			'https://' + ERGOPTI_IDENTIFIERS.hosts.github + '/' + _ghOwner + '/' + _ghRepo + '/releases'
	});
}

// ======================================
// ======================================
// ======= 6/ Release Install ===========
// ======================================
// ======================================

/**
 * Whether a release is the build that runs. A source run ("local") matches no
 * release, so every release offers an install (greyed with its reason).
 * @param {Object} release
 * @return {boolean}
 */
function _isInstalled(release) {
	if (_installedVersion === null || !release) return false;
	var tag = ReleaseVersionOrder.normalize(release.tag_name);
	return tag !== '' && tag === ReleaseVersionOrder.normalize(_installedVersion);
}

/**
 * The label of a release's install button: going back for an older release
 * than the installed build, installing otherwise (a newer release, or a build
 * the semver order cannot place, such as a source run).
 * @param {Object} release
 * @return {string} Locale key.
 */
function _installLabelKey(release) {
	var older = ReleaseVersionOrder.compare(release.tag_name, _installedVersion) < 0;
	return older ? 'changelog_window.rollback_release' : 'changelog_window.install_release';
}

/**
 * Whether an install the page asked for is still running on the host. Once
 * handed to the host's updater the install is that updater's, whose own dialog
 * may be cancelled, so the page is free again.
 */
function _installRunning() {
	return _install !== null && _install.phase !== 'failed' && _install.phase !== 'handed_off';
}

/**
 * The release of a feed-only list that the host's updater can install: the
 * newest release of the channel on screen, when the shared offer rule offers
 * it (a newer build of the installed channel, or a switch of channel). The
 * updater installs its channel's newest release this system can run, so no
 * other row has one.
 * @return {?Object} Release record, or null.
 */
function _handoffRelease() {
	if (!_listFromFeed || !_feedHandoff || _installedVersion === null || _allReleases === null) {
		return null;
	}
	var runnable = _allReleases.filter(function (release) {
		return ReleaseMinimumSystem.refusal(release.body, _runningSystem) === null;
	});
	var tags = runnable.map(function (release) {
		return release.tag_name;
	});
	var best = _channels.pickLatest(tags, _currentChannel, ReleaseVersionOrder.compare);
	if (best < 0) return null;
	var offered = _channels.shouldOffer(
		tags[best],
		_installedVersion,
		_currentChannel,
		_channels.channelForTag(_installedVersion),
		ReleaseVersionOrder.compare
	);
	return offered ? runnable[best] : null;
}

/**
 * Whether the selected release cannot be installed, whatever the catalogue
 * holds: a missing sentence must not turn a refusal into an offer.
 */
function _installRefused(release) {
	if (_installBlockedKey !== '') return true;
	return ReleaseMinimumSystem.refusal(release.body, _runningSystem) !== null;
}

/** Why the selected release cannot be installed, in the page's language, or ''. */
function _installRefusalText(release) {
	if (_installBlockedKey !== '') return _t(_installBlockedKey) || '';
	var template = _t('update_check.needs_system') || '';
	return ReleaseMinimumSystem.sentence(template, release, _runningSystem);
}

/** Fills a template's {tag} and {path} placeholders. */
function _fillInstall(key, tag, path) {
	return (_t(key) || '')
		.split('{tag}')
		.join(tag || '')
		.split('{path}')
		.join(path || '');
}

/** The status line of the install the host reports. */
function _installStatusText() {
	var tag = _install.tag;
	var path = _install.backupPath;
	if (_install.phase === 'handing_off' || _install.phase === 'handed_off')
		return _fillInstall('changelog_window.install_handed_off', tag, path);
	if (_install.phase === 'requested' || _install.phase === 'backing_up')
		return _fillInstall('changelog_window.install_backing_up', tag, path);
	if (_install.phase === 'downloading') {
		var downloading = _fillInstall('changelog_window.install_downloading', tag, path);
		var transfer = _install.transfer;
		if (!transfer) return downloading;
		return [downloading, transfer.size, transfer.speed].filter(Boolean).join(' — ');
	}
	if (_install.phase === 'installing')
		return _fillInstall('changelog_window.install_installing', tag, path);
	if (_install.phase === 'restarting')
		return _fillInstall('changelog_window.install_restarting', tag, path);
	if (_install.phase === 'restart_pending')
		return _fillInstall('changelog_window.install_restart_pending', tag, path);
	var reason = _fillInstall(
		(_install.failureReport && _install.failureReport.message_key) ||
			_install.reasonKey ||
			'changelog_window.install_error_unexpected',
		tag,
		path
	);
	if (!path) return reason;
	return reason + ' ' + _fillInstall('changelog_window.install_backup_kept', tag, path);
}

/**
 * Draws the selected release's install button, the note beside it and the
 * status of the install in progress.
 */
function _renderInstallControls() {
	var button = document.getElementById('btn-install');
	var note = document.getElementById('install-note');
	var release = _selectedIndex >= 0 ? _releases[_selectedIndex] : null;
	// No host announced its build: nothing on this page can install.
	var offered = release !== null && release !== undefined && _installedVersion !== null;
	var installed = offered && _isInstalled(release);
	var handoff = offered && !installed && release === _handoffRelease();
	var refusal = offered && !installed ? _installRefusalText(release) : '';
	if (button) {
		var shown = offered && !installed;
		button.style.display = shown ? 'block' : 'none';
		if (shown) {
			button.textContent = _t(_installLabelKey(release)) || '';
			button.disabled = (!installed && _installRefused(release)) || _installRunning();
			button.title = refusal;
		} else {
			// Hidden, it still says what it does: an empty button has no name (WCAG 4.1.2).
			button.textContent = _t('changelog_window.install_release') || '';
		}
	}
	if (note) {
		var noteKey = installed
			? 'changelog_window.installed_note'
			: handoff
				? 'changelog_window.install_handoff_note'
				: '';
		var noteText = refusal || (noteKey ? _t(noteKey) || '' : '');
		note.style.display = noteText ? 'block' : 'none';
		note.textContent = noteText;
	}
	var panel = document.getElementById('install-panel');
	var text = document.getElementById('install-text');
	var retryButton = document.getElementById('btn-install-retry');
	if (panel) panel.style.display = _install ? 'flex' : 'none';
	if (panel) panel.classList.toggle('failed', _install !== null && _install.phase === 'failed');
	var statusText = _install ? _installStatusText() : '';
	if (text) text.textContent = statusText;
	var status = document.getElementById('install-status');
	if (status && status.textContent !== statusText) status.textContent = statusText;
	var bar = document.getElementById('install-bar');
	if (bar) {
		var percent = _install && _install.transfer ? _install.transfer.percent : null;
		bar.hidden = !(_install && _install.phase === 'downloading' && percent !== null);
		bar.value = percent === null ? 0 : Math.min(percent, 99);
	}
	if (retryButton) {
		retryButton.textContent = _t('changelog_window.retry') || '';
		retryButton.style.display =
			_install && _install.phase === 'failed' && !_install.managedFailure ? '' : 'none';
	}
	var restartButton = document.getElementById('btn-install-restart');
	if (restartButton) {
		var waiting = _install !== null && _install.phase === 'restart_pending';
		restartButton.textContent = _t('changelog_window.install_restart_now') || '';
		restartButton.style.display = waiting ? '' : 'none';
		restartButton.disabled = waiting && _install.restartRequested === true;
	}
	_renderInstallFailureActions();
}

/**
 * Posts the one install request of the selected release. Nothing else is
 * asked: no confirmation, since the host backs the configuration up first.
 */
function requestInstall() {
	var release = _selectedIndex >= 0 ? _releases[_selectedIndex] : null;
	if (!release || _installedVersion === null || _isInstalled(release)) return;
	if (_installRefused(release) || _installRunning()) return;
	if (release === _handoffRelease()) {
		_postHandoff(release.tag_name, _currentChannel);
		return;
	}
	_postInstall(release.tag_name, _currentChannel);
}

/** Asks the host again for the install that failed. */
function retryInstall() {
	if (!_install || _install.phase !== 'failed' || _install.managedFailure) return;
	if (_installBlockedKey !== '') return;
	if (_install.handoff) _postHandoff(_install.tag, _install.channel);
	else _postInstall(_install.tag, _install.channel);
}

/**
 * Asks the host again for the restart that completes an installed release.
 * The button stays greyed until the host answers with the next phase.
 */
function completeInstallRestart() {
	if (!_install || _install.phase !== 'restart_pending' || _install.restartRequested) return;
	_install.restartRequested = true;
	_renderInstallControls();
	_postChangelogMessage({ action: 'complete_install_restart', tag: _install.tag });
}

/**
 * Shows the installed release a host holds for its restart, unless the page
 * already follows an install of its own.
 * @param {?{tag: string, backupPath: string}} pending
 */
function _adoptPendingInstall(pending) {
	if (!pending) return;
	if (_install !== null && _install.phase !== 'failed' && _install.phase !== 'handed_off') return;
	_install = {
		tag: pending.tag,
		channel: _currentChannel,
		phase: 'restart_pending',
		handoff: false,
		reasonKey: '',
		backupPath: pending.backupPath,
		operation: 0,
		failureEpoch: 0,
		managedFailure: false,
		failureReport: null
	};
}

/**
 * Records the request and posts it.
 * @param {string} tag - Release tag.
 * @param {string} channel - Registry channel the release was listed on.
 */
function _postInstall(tag, channel) {
	if (typeof tag !== 'string' || tag === '') return;
	_install = { tag: tag, channel: channel, phase: 'requested', reasonKey: '', backupPath: '' };
	_renderInstallControls();
	_postChangelogMessage({ action: 'install_release', tag: tag, channel: channel });
}

/**
 * Records the hand-off of a feed-only list's newest release to the host's
 * updater and posts it; the host checks again that the tag is that release.
 * @param {string} tag - Release tag.
 * @param {string} channel - Registry channel on screen, whose updater feed is read.
 */
function _postHandoff(tag, channel) {
	if (typeof tag !== 'string' || tag === '') return;
	_install = {
		tag: tag,
		channel: channel,
		phase: 'handing_off',
		reasonKey: '',
		backupPath: '',
		handoff: true
	};
	_renderInstallControls();
	_postChangelogMessage({ action: 'install_through_updater', tag: tag, channel: channel });
}

/**
 * Called by a native host with the phase of the install it runs:
 * { tag, phase, reason_key?, backup_path? }. An install the page did not ask
 * for is shown too, so a second window follows the first.
 * @param {Object} message
 */
function setInstallProgress(message) {
	if (!message || typeof message !== 'object') return;
	var tag = _hostString(message.tag);
	if (!tag || !Object.prototype.hasOwnProperty.call(INSTALL_PHASES, message.phase)) return;
	var transfer = _installTransfer(tag, message);
	_install = {
		tag: tag,
		channel: _install && _install.tag === tag ? _install.channel : _currentChannel,
		phase: message.phase,
		// A failed hand-off is retried as a hand-off, never as a direct install.
		handoff:
			message.phase === 'handed_off' ||
			(_install !== null && _install.tag === tag && _install.handoff === true),
		reasonKey: _hostKey(message.reason_key, INSTALL_REASON_KEY),
		backupPath: _hostString(message.backup_path) || '',
		operation:
			Number.isSafeInteger(message.operation) && message.operation > 0 ? message.operation : 0,
		failureEpoch:
			Number.isSafeInteger(message.failure_epoch) && message.failure_epoch > 0
				? message.failure_epoch
				: 0,
		managedFailure:
			message.phase === 'failed' && (message.managed_failure === true || !!message.failure_report),
		failureReport: message.phase === 'failed' ? _installFailureReport(message) : null,
		transfer: transfer
	};
	_renderInstallControls();
}

/**
 * Measures the download of an install from the raw byte counts its host sends
 * with the downloading phase ({ bytes_done, bytes_total? }), through the
 * shared transfer meter, so the Versions window shows the same size, speed and
 * percentage as the download window on every system.
 * @param {string} tag - Release being installed.
 * @param {Object} message - Host phase message.
 * @return {?Object} The transfer frame, or null outside a measured download.
 */
function _installTransfer(tag, message) {
	var done = message.bytes_done;
	if (message.phase !== 'downloading' || typeof done !== 'number' || !isFinite(done) || done < 0) {
		if (message.phase !== 'downloading') _installMeter = null;
		return _install && _install.tag === tag && message.phase === 'downloading'
			? _install.transfer || null
			: null;
	}
	if (!_installMeter || _installMeter.tag !== tag) {
		_installMeter = { tag: tag, meter: TransferProgress.create() };
	}
	var total = typeof message.bytes_total === 'number' ? message.bytes_total : null;
	return _installMeter.meter.sample(done, total);
}

/** Accepts only the translated public report, never native failure metadata. */
function _installFailureReport(message) {
	var report = message.failure_report;
	if (
		!report ||
		typeof report !== 'object' ||
		!Array.isArray(report.actions) ||
		!Number.isSafeInteger(message.operation) ||
		message.operation < 1 ||
		!Number.isSafeInteger(message.failure_epoch) ||
		message.failure_epoch < 1 ||
		typeof report.cause !== 'string' ||
		!/^[a-z_]+$/.test(report.cause) ||
		typeof report.message_key !== 'string' ||
		!/^network\.failure\.[a-z_]+$/.test(report.message_key)
	)
		return null;
	var actions = [];
	var seen = Object.create(null);
	report.actions.forEach(function (action) {
		if (
			!action ||
			typeof action.id !== 'string' ||
			!/^[a-z_]+$/.test(action.id) ||
			seen[action.id] ||
			typeof action.label_key !== 'string' ||
			!/^(network\.action\.[a-z_]+|error_dialog\.open_log|mlx\.use_ollama)$/.test(action.label_key)
		)
			return;
		seen[action.id] = true;
		actions.push({ id: action.id, label_key: action.label_key });
	});
	return { cause: report.cause, message_key: report.message_key, actions: actions };
}

/** Captures the exact terminal operation; the native host recomputes admission. */
function _renderInstallFailureActions() {
	var box = document.getElementById('install-failure-actions');
	if (!box) return;
	box.replaceChildren();
	var current = _install;
	box.style.display = current && current.failureReport ? 'flex' : 'none';
	if (!current || current.phase !== 'failed' || !current.failureReport) return;
	current.failureReport.actions.forEach(function (action) {
		var button = document.createElement('button');
		button.type = 'button';
		button.textContent = _t(action.label_key) || '';
		button.addEventListener('click', function () {
			if (_install !== current || current.phase !== 'failed' || _installBlockedKey !== '') return;
			_postChangelogMessage({
				action: 'install_failure_action',
				id: action.id,
				operation: current.operation,
				epoch: current.failureEpoch
			});
		});
		box.appendChild(button);
	});
}

/**
 * Called by a native host with what this build can install: { installed,
 * blocked_key, backup }. Windows and macOS seed the same values before the page
 * runs; Linux sends them in the `install` field of its release answers.
 * @param {Object} context
 */
function setInstallContext(context) {
	if (!context || typeof context !== 'object') return;
	var installed = _hostString(context.installed);
	if (installed) _installedVersion = installed;
	_installBlockedKey = _hostKey(context.blocked_key, INSTALL_BLOCKED_KEY);
	if (Object.prototype.hasOwnProperty.call(context, 'backup')) {
		_restorable = _hostBackup(context.backup);
	}
	if (context.system && typeof context.system === 'object') _runningSystem = context.system;
	_adoptPendingInstall(_hostPendingInstall(context.pending));
	renderReleaseList();
	if (_selectedIndex >= 0) {
		_markSelectedRelease();
	}
	_renderInstallControls();
	_renderRestoreBanner();
}

// ======================================
// ======================================
// ======= 7/ Configuration Restore =====
// ======================================
// ======================================

/** Formats a backup's ISO time for the banner. */
function _formatBackupTime(iso) {
	if (!iso) return '';
	var date = new Date(iso);
	if (isNaN(date.getTime())) return iso;
	return date.toLocaleString(undefined, {
		year: 'numeric',
		month: 'short',
		day: 'numeric',
		hour: '2-digit',
		minute: '2-digit'
	});
}

/** Draws the banner that offers to restore the latest pre-install backup. */
function _renderRestoreBanner() {
	var banner = document.getElementById('restore-banner');
	if (!banner) return;
	var visible = _restorable !== null || _restoreState === 'failed';
	banner.style.display = visible ? 'flex' : 'none';
	banner.classList.toggle('failed', _restoreState === 'failed');
	var text = document.getElementById('restore-text');
	if (text) {
		var key = 'changelog_window.restore_available';
		if (_restoreState === 'pending' || _restoreState === 'restoring')
			key = 'changelog_window.restore_running';
		else if (_restoreState === 'restored') key = 'changelog_window.restore_done';
		else if (_restoreState === 'failed')
			key = _restoreReasonKey || 'changelog_window.restore_error_unexpected';
		text.textContent = (_t(key) || '')
			.split('{date}')
			.join(_restorable ? _formatBackupTime(_restorable.createdAt) : '')
			.split('{tag}')
			.join(_restorable ? _restorable.tag : '')
			.split('{path}')
			.join(_restorePath);
	}
	var button = document.getElementById('btn-restore');
	if (button) {
		button.textContent = _t('changelog_window.restore_button') || '';
		var idle = _restoreState === 'idle' || _restoreState === 'failed';
		button.style.display = _restorable !== null && _restoreState !== 'restored' ? '' : 'none';
		button.disabled = !idle || _installRunning();
	}
}

/** Posts the restore of the backup the banner names. */
function requestRestore() {
	if (_restorable === null) return;
	if (_restoreState !== 'idle' && _restoreState !== 'failed') return;
	if (_installRunning()) return;
	_restoreState = 'pending';
	_restoreReasonKey = '';
	_restorePath = '';
	_renderRestoreBanner();
	_postChangelogMessage({ action: 'restore_backup', id: _restorable.id });
}

/**
 * Called by a native host with the phase of a restore:
 * { id, phase, reason_key?, backup_path? }.
 * @param {Object} message
 */
function setRestoreProgress(message) {
	if (
		!message ||
		typeof message !== 'object' ||
		!Object.prototype.hasOwnProperty.call(RESTORE_PHASES, message.phase)
	)
		return;
	_restoreState = message.phase;
	_restoreReasonKey = _hostKey(message.reason_key, RESTORE_REASON_KEY);
	_restorePath = _hostString(message.backup_path) || '';
	_renderRestoreBanner();
}

// ======================================
// ======================================
// ======= 8/ Loading & Error State =====
// ======================================
// ======================================

function showLoading() {
	var overlay = document.getElementById('loading-overlay');
	var errOverlay = document.getElementById('error-overlay');
	if (overlay) overlay.style.display = 'flex';
	if (errOverlay) errOverlay.style.display = 'none';
}

function hideLoading() {
	var overlay = document.getElementById('loading-overlay');
	if (overlay) overlay.style.display = 'none';
}

function showError(message) {
	hideLoading();
	var errOverlay = document.getElementById('error-overlay');
	var errText = document.getElementById('error-text');
	if (errText) errText.textContent = message;
	if (errOverlay) errOverlay.style.display = 'flex';
}

function hideError() {
	var errOverlay = document.getElementById('error-overlay');
	if (errOverlay) errOverlay.style.display = 'none';
}

// ======================================
// ======================================
// ======= 9/ Initialisation ===========
// ======================================
// ======================================

(function init() {
	// Draws the registry tabs and the banner; _currentChannel is set at module level.
	applyLabels();

	// A native host starts the first fetch itself once the page is ready; the
	// watchdog bounds that wait. A browser preview fetches directly.
	var token = _beginLoad();
	if (!_hasNativeHost) {
		setTimeout(function () {
			if (token === _loadToken) _clientFetch(_currentChannel, token);
		}, 0);
	}
})();

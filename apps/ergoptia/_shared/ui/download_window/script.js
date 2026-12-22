// _shared/ui/download_window/script.js

/**
 * ==============================================================================
 * MODULE: Download Window UI Script
 * DESCRIPTION:
 * Manages the UI state, progress bars, and logging output for the Ollama
 * LLM model download window. Handles communication with the Hammerspoon backend.
 *
 * FEATURES & RATIONALE:
 * 1. Vanilla DOM Updates: Keeps rendering fast without dependencies.
 * 2. Message Bridge: Communicates state cleanly to Hammerspoon.
 * ==============================================================================
 */

let globalLogLines = [];
let globalDoneState = false;
let globalDoneSucceeded = null;
// Set by done() from the Lua-side error_kind (e.g. "gated" for a private/gated
// HuggingFace repo). Read by doRetry() so the same button can either relaunch
// the download as-is or trigger the "log in and retry" flow — the Lua side
// already implements resolve_gated (models_manager_mlx_download.lua), but no
// JS trigger ever posted "resolve", so that flow was permanently unreachable.
let globalErrorKind = null;
// The meter of the transfer on screen (transfer_progress.js); a new operation
// or a retry starts a fresh one so its speed never averages over the last.
let transferMeter = null;

function _t(key) {
	return (window._i18n_strings && window._i18n_strings[key]) || null;
}

/**
 * Reads a label the page cannot show without: a missing key is logged and
 * gives null, so its caller hides the figure rather than show a raw key.
 * @param {string} key - Locale key.
 * @returns {string|null}
 */
function label(key) {
	const text = _t(key);
	if (!text) console.error('Missing i18n key: ' + key);
	return text;
}

const postBridgeMessage = makeHostBridge('dl_bridge');
let bridgeSession;

/** Sends an operation-owned action, retaining string payloads for legacy hosts. */
function postAction(action) {
	postBridgeMessage(bridgeSession === undefined ? action : { action, session: bridgeSession });
}

// Signal readiness to the AHK/Lua backend so queued JS calls can be flushed
if (document.readyState === 'loading') {
	document.addEventListener('DOMContentLoaded', function () {
		postBridgeMessage('ready');
	});
} else {
	postBridgeMessage('ready');
}

// KIND_TITLES is populated lazily in getKindTitle() after i18n is loaded
const KIND_TITLE_KEYS = {
	mlx_install: 'download_window.kind_mlx_install',
	ollama_install: 'download_window.kind_ollama_install',
	mlx_model: 'download_window.kind_mlx_model',
	ollama_model: 'download_window.kind_ollama_model',
	app_update: 'download_window.kind_app_update',
	karabiner_install: 'download_window.kind_karabiner_install',
	remap_runtime_install: 'karabiner.install_progress.window_title',
	python_install: 'download_window.kind_python_install'
};

const KIND_MODES = {
	mlx_install: 'bootstrap',
	ollama_install: 'bootstrap',
	mlx_model: 'download',
	ollama_model: 'download',
	app_update: 'download',
	karabiner_install: 'bootstrap',
	remap_runtime_install: 'bootstrap',
	python_install: 'bootstrap'
};

/**
 * Switches the body class set so the right "kind" accent and "mode" layout
 * are applied. Called by the Lua side at show() time and again whenever the
 * caller re-issues show() with a different kind.
 * @param {string} kind - A key of KIND_MODES.
 * @param {string|null} title - Override for the H2 title (null = use default for kind).
 * @param {string|null} subtitle - Override for the subtitle line (bootstrap mode only).
 * @param {number} [session] - Positive safe integer identifying the host operation.
 */
function setKind(kind, title, subtitle, session) {
	if (arguments.length >= 4 && (!Number.isSafeInteger(session) || session <= 0)) {
		throw new TypeError('Download bridge session must be a positive safe integer');
	}
	if (!kind || !KIND_MODES[kind]) return;
	if (window.clearNetworkFailure) window.clearNetworkFailure();
	globalDoneState = false;
	globalDoneSucceeded = null;
	transferMeter = null;
	bridgeSession = session;
	const mode = KIND_MODES[kind];
	// Clear previous kind/mode classes before applying the fresh ones
	document.body.classList.remove(
		'mode-download',
		'mode-bootstrap',
		'kind-mlx_install',
		'kind-ollama_install',
		'kind-mlx_model',
		'kind-ollama_model',
		'kind-app_update',
		'kind-karabiner_install',
		'kind-remap_runtime_install',
		'kind-python_install',
		'is-error'
	);
	document.body.classList.add('mode-' + mode, 'kind-' + kind);

	const titleEl = document.getElementById('title');
	const kindTitle = KIND_TITLE_KEYS[kind] ? _t(KIND_TITLE_KEYS[kind]) || kind : kind;
	if (titleEl) titleEl.textContent = title || kindTitle || _t('download_window.title');

	const subtitleEl = document.getElementById('subtitle');
	if (subtitleEl) subtitleEl.textContent = subtitle || '';
}

/**
 * Updates the bootstrap step label (second line, brighter).
 * @param {string} text - French step label.
 */
function setStep(text) {
	document.body.classList.remove('is-error');
	const el = document.getElementById('step-line');
	if (el) el.textContent = text || '';
}

/**
 * Updates the bootstrap detail line (third line, monospaced, dimmed).
 * Truncation from the left is handled in CSS via direction: rtl.
 * @param {string} text - Raw subprocess output line.
 */
function setDetail(text) {
	const el = document.getElementById('detail-line');
	if (!el) return;
	// Strip ANSI escape sequences so the user sees clean text
	const clean = String(text || '').replace(/\x1b\[[0-9;]*[A-Za-z]/g, '');
	el.textContent = clean;
}

/**
 * Updates the bootstrap progress bar fill. Pass null for indeterminate.
 * @param {number|null} pct - Percentage in [0, 100], or null for indeterminate.
 */
function setProgress(pct) {
	const fill = document.getElementById('bootstrap-bar-fill');
	if (!fill) return;
	if (pct === null || pct === undefined) {
		fill.value = 0;
		return;
	}
	fill.value = Math.max(0, Math.min(100, Number(pct) || 0));
}

/**
 * Switches the bootstrap UI to error presentation: red accent + red step.
 * @param {string} text - Short French error message.
 */
function setError(text) {
	document.body.classList.add('is-error');
	const el = document.getElementById('step-line');
	if (el) el.textContent = text || _t('download_window.error_unknown');
}

// ========================================
// ========================================
// ======= 1/ Backend Communication =======
// ========================================
// ========================================

/**
 * Disables the cancel button, updates its UI, and sends a cancellation request to the backend.
 */
function doCancel() {
	const cancelButton = document.getElementById('btn-cancel');
	if (cancelButton) {
		cancelButton.disabled = true;
		cancelButton.textContent = _t('download_window.cancelling');
	}

	postAction('cancel');
}

/**
 * Sends a request to the backend to open the Terminal for manual intervention.
 */
function doTerm() {
	postAction('terminal');
}

/**
 * Sends a retry request to relaunch the download. When the last failure was a
 * gated/private HuggingFace repo (globalErrorKind === 'gated'), posts 'resolve'
 * instead so the Lua side runs its "log in and retry" flow (resolve_gated) —
 * a plain retry would just fail again with the identical gated error.
 */
function doRetry() {
	postAction(globalErrorKind === 'gated' ? 'resolve' : 'retry');
}

// =============================
// =============================
// ======= 2/ UI Updates =======
// =============================
// =============================

/**
 * Resets the UI to its initial state for a retry, preventing zombie placeholders.
 */
function resetUI() {
	if (window.clearNetworkFailure) window.clearNetworkFailure();
	globalLogLines = [];
	globalDoneState = false;
	globalDoneSucceeded = null;
	globalErrorKind = null;
	transferMeter = null;

	const barFill = document.getElementById('bar-fill');
	barFill.value = 0;
	barFill.classList.remove('error');

	const pctEl = document.getElementById('pct');
	pctEl.textContent = '0 %';
	pctEl.style.color = ThemeTokens.color('green-dark');

	document.getElementById('file-count').style.display = 'none';
	document.getElementById('file-count').textContent = '';

	document.getElementById('stats-details').style.display = 'none';
	document.getElementById('eta-container').style.display = 'none';
	// Emptied, not hidden: the status stays rendered so its next text is said.
	document.getElementById('done-msg').textContent = '';
	document.getElementById('done-msg').classList.remove('ok', 'error');
	document.getElementById('stats-fallback').style.display = 'block';

	const logArea = document.getElementById('log-area');
	logArea.textContent = '';
	logArea.style.display = 'none';

	const cancelBtn = document.getElementById('btn-cancel');
	if (cancelBtn) {
		const cancelLabel = _t('download_window.btn_cancel');
		if (cancelLabel) {
			cancelBtn.style.display = 'inline-block';
			cancelBtn.disabled = false;
			cancelBtn.textContent = cancelLabel;
		} else {
			// A locale failure must never display a hard-coded foreign-language
			// action. Hide the unavailable control and keep the failure diagnosable.
			cancelBtn.style.display = 'none';
			cancelBtn.disabled = true;
			console.error('Missing i18n key: download_window.btn_cancel');
		}
	}

	const retryBtn = document.getElementById('btn-retry');
	if (retryBtn) retryBtn.style.display = 'none';
}

/**
 * Sets the displayed model name in the UI.
 * @param {string} modelName - The name of the model being downloaded.
 */
function setModel(modelName) {
	document.getElementById('model').textContent = modelName;
}

/**
 * Updates the progress bar and statistics display.
 * @param {number|string} percentage - The completion percentage.
 * @param {string} downloadedSize - The formatted downloaded size string.
 * @param {string} speed - The current download speed.
 * @param {string} eta - The estimated time remaining.
 * @param {string} fileCount - Optional file progress string (e.g., "47/102").
 */
function update(percentage, downloadedSize, speed, eta, fileCount) {
	if (globalDoneState) return; // Cap at 99% during download: 100% is reserved exclusively for done()

	const cappedPercentage = Math.min(Math.max(0, parseInt(percentage) || 0), 99);
	document.getElementById('bar-fill').value = cappedPercentage;
	document.getElementById('pct').textContent = cappedPercentage + ' %'; // Line 1: Fichiers (next to percentage, pushed right by CSS)

	const fileCountEl = document.getElementById('file-count');
	const fileCountLabel = fileCount ? label('download_window.file_count') : null;
	if (fileCountLabel) {
		fileCountEl.textContent = fileCountLabel.replace('%s', fileCount);
		fileCountEl.style.display = 'block';
	} else {
		fileCountEl.style.display = 'none';
	} // Line 2: Taille & Vitesse

	const statsDetails = document.getElementById('stats-details');
	let detailsParts = [];

	// A missing key hides its figure, never an English label in a page of
	// another language (UPD-12)
	const sizeLabel = downloadedSize ? label('download_window.size_label') : null;
	if (sizeLabel) detailsParts.push(sizeLabel + `<b>${downloadedSize}</b>`);
	const speedLabel = speed ? label('download_window.speed_label') : null;
	if (speedLabel) detailsParts.push(speedLabel + `<b>${speed}</b>`);

	if (detailsParts.length > 0) {
		statsDetails.innerHTML = detailsParts.join(
			// An em space each side of the dash: the gap the stats always had.
			' — '
		);
		statsDetails.style.display = 'block';
		document.getElementById('stats-fallback').style.display = 'none';
	} else {
		statsDetails.style.display = 'none';
		document.getElementById('stats-fallback').style.display = 'block';
	} // Line 3: Temps restant

	const etaContainer = document.getElementById('eta-container');
	const etaEl = document.getElementById('eta');
	if (eta) {
		etaEl.textContent = eta;
		etaContainer.style.display = 'block';
	} else {
		etaContainer.style.display = 'none';
	}
}

/**
 * Shows a transfer from its raw counts: every host sends the bytes it
 * received and the page words them (transfer_progress.js), so a download looks
 * the same on the three systems. A download kind fills the size, speed and
 * time-left lines; an install kind fills its bar and its detail line.
 * @param {number} done - Bytes received so far.
 * @param {?number} total - Bytes expected, or null when the source gave none.
 * @param {?number} [filesDone] - Files finished, for a multi-file download.
 * @param {?number} [filesTotal] - Files expected.
 */
function updateTransfer(done, total, filesDone, filesTotal) {
	if (globalDoneState) return;
	if (!transferMeter) transferMeter = TransferProgress.create();
	const frame = transferMeter.sample(done, total);
	const files =
		Number.isSafeInteger(filesDone) && Number.isSafeInteger(filesTotal) && filesTotal > 0
			? Math.min(filesDone, filesTotal) + '/' + filesTotal
			: null;
	let percent = frame.percent;
	if (percent === null && files !== null) percent = Math.floor((filesDone * 100) / filesTotal);
	if (document.body.classList.contains('mode-bootstrap')) {
		setProgress(percent);
		const parts = [];
		const sizeLabel = label('download_window.size_label');
		if (sizeLabel && frame.size) parts.push(sizeLabel + frame.size);
		const speedLabel = frame.speed ? label('download_window.speed_label') : null;
		if (speedLabel) parts.push(speedLabel + frame.speed);
		const etaLabel = frame.eta ? label('download_window.eta_label') : null;
		if (etaLabel) parts.push(etaLabel + ' ' + frame.eta);
		setDetail(parts.join(' — '));
		return;
	}
	update(percent === null ? 0 : percent, frame.size, frame.speed, frame.eta, files);
}

/**
 * Forces the display of the raw terminal log area in the UI.
 */
function showLog() {
	document.getElementById('log-area').style.display = 'block';
	postAction('expand');
}

/**
 * Appends a new line to the internal log buffer and updates the scrollable log text area.
 * Keeps a maximum of 200 lines to prevent performance issues.
 * @param {string} line - The log string to append.
 */
function addLog(line) {
	if (!line) return; // Strip ANSI colors and control sequences from terminal output

	const cleanLine = String(line).replace(/\x1b\[[0-9;]*[A-Za-z]/g, ''); // Hide noisy transfer progress bars that visually duplicate the main UI bar

	if (/%\|.*it\/s/.test(cleanLine) || /\|\s*\d+\s*\/\s*\d+\s*\[/.test(cleanLine)) {
		return;
	}

	globalLogLines.push(cleanLine);
	if (globalLogLines.length > 200) globalLogLines.shift();

	const logArea = document.getElementById('log-area');
	logArea.textContent = globalLogLines.join('\n');
	logArea.scrollTop = logArea.scrollHeight;
}

/**
 * Replaces the log area with a live step log, one line per step or action:
 * the running line is highlighted and a failed line is red. Text is set
 * through textContent, never parsed as markup.
 * @param {Array<[string, string]>} lines - Pairs of state and text, oldest first.
 */
function setStepLog(lines) {
	const logArea = document.getElementById('log-area');
	logArea.textContent = '';
	for (const [state, text] of lines) {
		// Phrasing content: the log area is a <pre>, which holds no <div>.
		const row = document.createElement('span');
		row.className = 'step-line step-' + state;
		if (state === 'running') row.setAttribute('aria-current', 'step');
		row.textContent = text;
		logArea.appendChild(row);
	}
	logArea.style.display = 'block';
	logArea.scrollTop = logArea.scrollHeight;
}

/**
 * Transitions the UI to its final state (success or error).
 * @param {boolean} isSuccess - True if the download completed successfully, false otherwise.
 * @param {string} message - The final message to display to the user.
 * @param {string} errorKind - The error kind, such as "gated". Read by doRetry()
 *   so the retry button triggers the Lua-side "log in and retry" flow instead
 *   of a plain retry when the failure was a gated/private HuggingFace repo.
 */
function done(isSuccess, message, errorKind) {
	globalErrorKind = errorKind || null;
	if (window.clearNetworkFailure) window.clearNetworkFailure();
	globalDoneState = true;
	globalDoneSucceeded = isSuccess === true;

	const cancelButton = document.getElementById('btn-cancel');
	if (cancelButton) cancelButton.style.display = 'none';

	const progressBar = document.getElementById('bar-fill');
	if (isSuccess) {
		progressBar.value = 100;
		progressBar.classList.remove('error');
		document.getElementById('pct').textContent = '100 %';
	} else {
		progressBar.classList.add('error');
		progressBar.value = 100;
		document.getElementById('pct').textContent = '❌';
		document.getElementById('pct').style.color = ThemeTokens.color('red-dark');
	} // Hide specific stats, files count and ETA to make room for the final message

	document.getElementById('file-count').style.display = 'none';
	document.getElementById('eta-container').style.display = 'none';
	document.getElementById('stats-details').style.display = 'none';
	document.getElementById('stats-fallback').style.display = 'none';

	const doneMessageElement = document.getElementById('done-msg');
	doneMessageElement.textContent =
		message || (isSuccess ? _t('download_window.done_success') : _t('download_window.done_failed'));
	doneMessageElement.classList.toggle('ok', isSuccess);
	doneMessageElement.classList.toggle('error', !isSuccess);

	if (!isSuccess) {
		const retryBtn = document.getElementById('btn-retry');
		if (retryBtn) retryBtn.style.display = 'inline-block';
	}
}

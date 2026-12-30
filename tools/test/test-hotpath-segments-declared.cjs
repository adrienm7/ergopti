// tools/test/test-hotpath-segments-declared.cjs

/**
 * ==============================================================================
 * MODULE: HotPath Segment Inventory
 * DESCRIPTION:
 * Instrumentation is the one kind of code whose absence is invisible. A missing
 * assertion fails a test; a missing segment produces a profile that looks clean
 * because nothing measured the slow part. The performance backlog was written
 * around exactly that: "what is left is mostly unmeasured, and silence reads as
 * optimal".
 *
 * So the segments are inventoried here rather than trusted. Each entry names the
 * hot path it covers and why it exists — a segment deleted during a refactor
 * fails with the reason it was added, not with a diff.
 *
 * WHAT IS CHECKED:
 * 1. Every segment in the inventory is still emitted by the driver.
 * 2. Every segment the driver emits is in the inventory. A new one is cheap to
 *    add and the point is that the list stays the answer to "what is measured" —
 *    a segment nobody wrote down is one nobody looks for in the log.
 * 3. The parse is floored: a regex that stopped matching would report zero
 *    segments and pass over nothing.
 * ==============================================================================
 */

'use strict';

const fs = require('fs');
const path = require('path');

const ROOT = path.resolve(__dirname, '..', '..');
const WIN = path.join(ROOT, 'apps/ergoptia/src/windows');

// Segment → why it exists. Order is the keystroke path first, then render, then
// idle, because that is the order a latency investigation walks them in.
const INVENTORY = {
	'Hook.KeyDown':
		'the first stage of every keystroke: two tap-hold trackers plus the whole EVT_KB_DOWN fan-out, inside the hook callback',
	'Hook.KeyUp': 'the release half of the same path — a slow release is a stuck-feeling key',
	RemapEmit: 'the layout remap that turns a physical key into the emitted one',
	'GameKeys.Send':
		'the send of a held or released key, the usual stage of an emulated keystroke since the game keys: a send Windows held was reported as a call outside the profiler',
	'GameKeys.ForegroundDecide':
		'the game keys decision of a new window in front (its process, the installed layout, a layout switch), moved out of the #HotIf criteria where a slow query let keys through unremapped',
	OnChar: 'the character event both the hotstring engine and the LLM bridge consume',
	'HSE.FeedChar': 'the hotstring engine consuming one character',
	'HSE.Dispatch': 'the hotstring engine deciding and firing an expansion',
	'HSE.Preflight':
		'resolving the frozen expansion and its live admission gates before output ownership',
	'HSE.OutputHost':
		'the fresh foreground identity and title probe before any expansion mutates input',
	'HSE.NativeSend':
		'the native atomic or paste send, distinguished from preparation and buffer commit',
	'LLM.OnChar':
		'the other consumer of every character — the profiler showed slow OnChar events with no matching slow HSE.FeedChar, and this was the only unattributed candidate',
	'LLM.PrefixObservers':
		'the deferred AI agent and prediction observers, separated from ordered prefix input admission',
	'LLM.PrefixMirror':
		'the synchronous bounded AI context edit before canonical hotstring admission',
	'Prefix.FocusAdmission':
		'the focused-control ownership check before accepting a physical character',
	'Prefix.Gates':
		'the pause, game, recording-field, terminal-replay and split-scalar gates every physical character passes first',
	'Prefix.SelectionWrap':
		'the selection-wrap check, which reads UI Automation when a wrapping symbol is typed',
	'Prefix.HotstringGate':
		'the Hotstrings master gate and the disabled-apps check for the window in front',
	'Prefix.StampInput': 'the last-sent-key stamp that time-gated hotstrings read',
	'Prefix.Fallbacks':
		'the time gate of a matched winner and the magic-key fallbacks (personal-info combo, user code, repeat)',
	'Prefix.Dictionary':
		'the dictionary autocorrection gate, its admission and lookup, on an end character',
	'Prefix.AppendChar':
		'the preview buffer update of an unmatched character: stale suggestion teardown and render scheduling',
	'Reminder.Find':
		'the search for a hotstring that gives the word just typed by hand, at a word end while the reminder is on',
	'Prefix.RenderFlush':
		'the whole deferred preview render (hide, decisions, Build, Present), a timer thread that otherwise bills its unsegmented time to the key callback it interrupts',
	'Prefix.PreviewDecisions':
		'the canonical engine decisions collected before tooltip metadata and GUI construction',
	'Prefix.PreviewMetadata': 'the metadata attached to accepted preview decisions before rendering',
	'KL.Ingest': 'the keystats ingest, which closes the per-keystroke budget with the hook fan-out',
	'KL.KeyIngest': 'the keystats ingest of one physical key-down, inside Hook.KeyDown',
	'KL.Shortcut': 'the keystats shortcut detection of one key-down',
	'KL.WpmObserve': 'the speed widget typing-burst observation of one key-down',
	'KL.PrivacyFilter': 'the metrics privacy classification of the window in front, per character',
	'KL.NoteActivity': 'the keystats activity clock and session bookkeeping of one input',
	'KL.Ergo': 'the ergonomic statistics of one keystroke',
	'KL.Roi': 'the trigger-ROI word tracking of one character',
	'KL.WpmPush': 'the speed widget update after each recorded character',
	'KL.RoiPrune':
		'the bounded trigger-ROI survivor selection, measured separately so pruning cost stays distinguishable from per-keystroke ingest',
	'KLR.CandidateClone':
		'the O(database-size) SQLite backup paid before an incremental metrics projection can publish atomically',
	'KLR.CandidateOverlay':
		'the copy-on-write overlay of the shared reader image a worker refreshes instead of copying it',
	'Dictionary.Correct':
		'the offline dictionary lookup that corrects the word just ended, run on the end key before it is replayed',
	'Dictionary.Complete':
		'the offline dictionary prefix search that offers a completion after a letter of the word being typed',
	'Tooltip.Build': 'building the tooltip GUI rows',
	'Tooltip.ResolvePos': 'resolving where the tooltip goes, including the UIA path',
	'Tooltip.CaretFollow':
		'moving a shown tooltip to the caret position the feed pushed, on every caret move',
	'Tooltip.Present':
		'the composite present: clamp, prepare, corners, border, reveal (sub-attributed by HotPath_BreakdownMark)',
	'Tooltip.DequeuePresent':
		'the same present from the destack rebuild, so a slow row expiry is not mistaken for a slow render',
	'Tooltip.LlmPresent': 'presenting an LLM prediction preview',
	'Tooltip.LlmBuild':
		'measuring and building rich prediction controls before position resolution and presentation',
	'LLM.Render':
		'the rich tooltip call through its publication receipt; excludes preceding display-slot preparation and the generation chain',
	'Tooltip.BorderPixelLoop':
		'the per-pixel border draw, the one step that scales with tooltip size',
	'Gesture.Invoke':
		'the single choke point all three dispatchers share (gesture, shortcut slot, tap-hold), so one segment covers every user-triggered action',
	'Config.TomlWrite':
		'a config save: full read-modify-write plus canonicalisation, run from menu callbacks, so a slow one blocks the tray menu while the user watches',
	'Config.TomlBuild':
		'the detached TOML candidate build before a transactional config publication, including exact-subtree reconstruction and stage verification',
	'Menu.populate_leaf':
		'prepared native leaf registration before popup paint or in one-shot background work, so menu construction stalls are attributed separately from startup',
	'Menu.deferred_build':
		'a whole submenu built at its first open, before Windows paints it, so the first-open wait is measured on its own',
	'Updater.Poll':
		'the async update check, which calls WaitForResponse(0) on a COM object every tick — a COM call that blocks stalls the whole message pump',
	'Webview.Eval':
		'the host-to-page half of the webview bridge — ExecuteScriptAsync is named async but the COM marshalling is not free, and this is what pushes the init payload',
	'UIA.SelectionPoll': 'the idle UI-Automation selection poll',
	'UIA.WorkerSpawn':
		'the UIA probe worker process start, admitted only with free memory: on a starved PC it held the keyboard hook 655 ms (field log 2026-12-17)',
	'Metrics.FocusRefresh':
		'the canonical 20 Hz focus snapshot — WM_GETTEXT has a 5 ms SendMessageTimeoutW deadline and every partial identity fails privacy closed',
	// Stall spans (HotPath_TimerSpan): repeating timers on the thread that answers the
	// keyboard hook, named by the stall alarm instead of « no [HotPath] segment » (#119).
	'Layout.Poll':
		'the one-second keyboard layout poll, with its privacy filter and AltGr family follow',
	'KL.AVVolume': 'the one-second master volume poll of the metrics',
	'KL.AVCapture': 'the screen capture process scan of the metrics',
	'KL.Topology': 'the window geometry poll of the metrics',
	'KL.Flush': 'the keystats buffer flush every 200 ms',
	'KL.ContextRefresh': 'the keystats focus projection every 250 ms',
	'Process.FocusPoll': 'the process lifecycle poll every 250 ms (foreground process and title)',
	'KL.NetWifi':
		'the 15 s Wi-Fi poll of the metrics: it asks the native thread for a read (the WLAN calls held this thread, stalls 15 s apart in the field log of 2026-12-17)',
	'KL.NetWifiCollect': 'the metrics taking what the native Wi-Fi thread found',
	'KL.NetReach': 'the 30 s internet reachability poll of the metrics',
	'KL.NetVpn': 'the 20 s VPN adapter poll of the metrics',
	'KL.Sensors': 'the one-minute system sensor snapshot of the metrics',
	'KL.IngestTick': 'the keystats journal ingest every 5 s',
	'WPM.TrayReadout': 'the notification-area WPM icon repaint (Shell_NotifyIcon to Explorer)',
	'KeyboardHookGuard.Tick':
		'the periodic forced reinstall of the keyboard hook, which re-registers every hotkey'
};

const errors = [];

function walk(dir, acc = []) {
	for (const e of fs.readdirSync(dir, { withFileTypes: true })) {
		const p = path.join(dir, e.name);
		if (e.isDirectory()) {
			if (['tests', 'vendor', '_generated'].includes(e.name)) continue;
			walk(p, acc);
		} else if (e.name.endsWith('.ahk')) acc.push(p);
	}
	return acc;
}

const declared = new Map();
for (const f of walk(WIN)) {
	const rel = path.relative(ROOT, f).replace(/\\/g, '/');
	const src = fs.readFileSync(f, 'utf8');
	for (const m of src.matchAll(/HotPath_(?:LogIfSlow|TimerSpan)\(\s*"([^"]+)"/g)) {
		if (!declared.has(m[1])) declared.set(m[1], rel);
	}
}

if (declared.size < 10) {
	errors.push(
		`parsed ${declared.size} HotPath segment(s) from the driver — expected at least 10. The parser ` +
			'drifted, and an inventory over nothing passes forever.'
	);
}

for (const [name, why] of Object.entries(INVENTORY)) {
	if (!declared.has(name)) {
		errors.push(
			`the "${name}" segment is gone. It measured: ${why}. Instrumentation is the one kind of code ` +
				'whose absence is invisible — the profile just looks clean.'
		);
	}
}

for (const [name, where] of declared) {
	if (!INVENTORY[name]) {
		errors.push(
			`"${name}" (${where}) is emitted but not in the inventory. Add it with a line saying what hot ` +
				'path it covers — a segment nobody wrote down is one nobody looks for in the log.'
		);
	}
}

// ==================================================
// ==================================================
// ======= 2/ Pre-Logger Boot Stamps ================
// ==================================================
// ==================================================

// The stamps taken BEFORE BootProfile_Begin, when the logger does not exist
// yet: they record a tick only, and are replayed as log lines once it does.
// Without them the whole span from process creation to BootProfile_Begin is one
// opaque "script parse + load: ~N ms" with no attribution inside it.
const BOOT_STAMPS = [
	'Auto-execute entered', // Separate source loading from executable initializers.
	'Single-owner gate completed', // Attribute contention with the previous driver.
	'Bundle extracted',
	'UIA include initialised', // Attribute the selection dependency's include work.
	'Diagnostics and core state initialised', // Bound core auto-execute state.
	'Adapters initialised', // Bound native adapter state initialization.
	'Hotstring and TOML state initialised', // Bound parser and engine declarations.
	'Manifest, updater and locale state initialised', // Attribute data-backed defaults.
	'WebView and metrics UI state initialised', // Detect eager UI initialization.
	'Keystats modules initialised', // Separate sensor state from registration.
	'LLM defaults loaded', // Attribute shared model defaults parsing.
	'Module includes initialised',
	'Paths and shared configuration loaded', // Attribute locator and shared defaults.
	'Personal shortcuts file ensured', // Attribute the first-run personal file write.
	'Safe tray and startup commands installed', // Bound the pre-onboarding safe tray.
	'Configuration schema source prepared', // Attribute the read-only schema build.
	'Tray reset + onboarding',
	'Configuration migration checked', // Attribute migration registry parsing.
	'Configuration TOML snapshot parsed', // Attribute the cached configuration read.
	'Script preferences applied', // Separate preference application from locale load.
	'Config parsed (TOML + i18n)',
	'Hotstring engine initialised'
];

// The AI runtime's include graph (ai/graph.ahk) stamps inside the entry's span.
const entry = ['Ergoptia.ahk', 'ai/graph.ahk']
	.map((file) => fs.readFileSync(path.join(WIN, file), 'utf8'))
	.join('\n');
const stamped = [...entry.matchAll(/BootProfile_Stamp\(\s*"([^"]+)"/g)].map((m) => m[1]);

if (stamped.length === 0) {
	errors.push(
		'parsed 0 BootProfile_Stamp call(s) from Ergoptia.ahk — the parser drifted, and the boot ' +
			'stamp check below would pass over nothing'
	);
}
for (const name of BOOT_STAMPS) {
	if (!stamped.includes(name)) {
		errors.push(
			`the pre-logger boot stamp "${name}" is gone. Without it the span from process creation to ` +
				'BootProfile_Begin collapses back into one opaque number with no attribution inside it.'
		);
	}
}
for (const name of stamped) {
	if (!BOOT_STAMPS.includes(name)) {
		errors.push(`Ergoptia.ahk takes a boot stamp "${name}" that is not in the inventory — add it`);
	}
}

// ==================================================
// ==================================================
// ======= 3/ Report ================================
// ==================================================
// ==================================================

if (errors.length > 0) {
	console.error('\x1b[31m[FAIL] the instrumentation inventory and the driver disagree:\x1b[0m');
	for (const e of errors) console.error(`  - ${e}`);
	process.exit(1);
}

console.log(
	`\x1b[32m[OK] ${declared.size} HotPath segment(s) and ${stamped.length} pre-logger boot stamp(s), ` +
		'all declared, all emitted.\x1b[0m'
);

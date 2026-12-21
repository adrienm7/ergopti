// packages/features/emulator/src/web/browser_limits.js

/**
 * ==============================================================================
 * MODULE: Browser Limits
 * DESCRIPTION:
 * The Ergoptia features a browser cannot run, by stable id, with the module
 * that owns each and how a faithful simulation shows it. The page translates
 * the ids (README, « What the browser cannot run »); no visitor text lives here.
 * ==============================================================================
 */

/** How a simulation shows a feature it cannot run. */
export const SIMULATIONS = Object.freeze({
	TOAST: 'toast', // name the action (its label key) and the chord the driver sends
	CHORD: 'chord', // show the chord and its usual meaning instead of running it
	EXAMPLE: 'example', // type an example value from per-locale data
	NOTE: 'note' // state the difference once, near the demo
});

/** Every feature that cannot run in a browser. */
export const BROWSER_LIMITS = Object.freeze([
	{ id: 'os_shortcuts', module: 'layouts', simulation: SIMULATIONS.CHORD },
	{ id: 'system_layout_install', module: 'layouts', simulation: SIMULATIONS.NOTE },
	{ id: 'reserved_browser_keys', module: 'tap-hold', simulation: SIMULATIONS.NOTE },
	{ id: 'tap_actions_copy_paste_alt_tab', module: 'tap-hold', simulation: SIMULATIONS.TOAST },
	{ id: 'os_key_repeat', module: 'tap-hold', simulation: SIMULATIONS.NOTE },
	{ id: 'macos_karabiner_semantics', module: 'tap-hold', simulation: SIMULATIONS.NOTE },
	{
		id: 'window_media_system_layer_actions',
		module: 'keyboard-web',
		simulation: SIMULATIONS.TOAST
	},
	{ id: 'layer_call_handlers', module: 'keyboard-web', simulation: SIMULATIONS.TOAST },
	{ id: 'caps_lock_lock', module: 'keyboard-web', simulation: SIMULATIONS.NOTE },
	{ id: 'dynamic_hotstrings', module: 'hotstrings', simulation: SIMULATIONS.EXAMPLE },
	{ id: 'selection_clipboard_llm', module: 'hotstrings', simulation: SIMULATIONS.EXAMPLE },
	{ id: 'final_result_and_cascade_limit', module: 'hotstrings', simulation: SIMULATIONS.NOTE },
	{ id: 'app_use_and_persistence', module: 'metrics', simulation: SIMULATIONS.NOTE }
]);

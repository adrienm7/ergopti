// packages/services/metrics/_generated/web/recorder_timings.js

// ==========================================
// AUTO-GENERATED — do not edit manually
// Source: apps/ergoptia/src/_shared/core/timing/data/constants.toml [keystats]
// Run: node tools/build/site/gen-metrics-web-recorder-timings.cjs
// ==========================================

// The typing timings the web recorder shares with the drivers, in milliseconds.
export const RECORDER_TIMINGS = Object.freeze({
	wpm_window_ms: 15000,
	wpm_min_duration_ms: 2000,
	wpm_idle_reset_ms: 5000,
	micro_idle_timeout_ms: 30000,
	session_timeout_ms: 300000,
	max_keystroke_delay_ms: 5000
});

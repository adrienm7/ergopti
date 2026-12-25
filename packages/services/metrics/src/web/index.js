// packages/services/metrics/src/web/index.js

/**
 * ==============================================================================
 * MODULE: @ergopti/metrics (web entry)
 * DESCRIPTION:
 * The typing measures a page can take without an app: the live speed, the typing
 * sessions and the recorder that joins them, on the timings the drivers use.
 *
 * FEATURES & RATIONALE:
 * 1. Tree-shakeable named exports, no side effect at import.
 * 2. No clock of its own: every call takes the time of its event, so a test or a
 *    replay gives the same numbers as a live page.
 * ==============================================================================
 */

export { METRICS_WPM } from '../../_generated/web/wpm.js';
export { RECORDER_TIMINGS } from '../../_generated/web/recorder_timings.js';
export { createLiveWpm } from './live_wpm.js';
export { createPageText } from './page_text.js';
export { REQUIRED_TIMINGS, createRecorder } from './recorder.js';
export {
	IDLE_END,
	IDLE_START,
	SESSION_END,
	SESSION_START,
	createSessionTracker
} from './session_events.js';

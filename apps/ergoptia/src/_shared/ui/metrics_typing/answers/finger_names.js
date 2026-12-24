// _shared/ui/metrics_typing/answers/finger_names.js

/**
 * ==============================================================================
 * MODULE: Names of the Fingers
 * DESCRIPTION:
 * The finger and its hand, written the same way in every view. When a view is
 * drawn is shared with the screen-time window (view_drawings.js).
 * ==============================================================================
 */

// The analyser's id of each finger, whose names say the hand in full.
const FINGER_IDS = {
	r_pinky: 'lp',
	r_ring: 'lr',
	r_mid: 'lm',
	r_idx: 'li',
	r_thumb: 'lt',
	l_thumb: 'rt',
	l_idx: 'ri',
	l_mid: 'rm',
	l_ring: 'rr',
	l_pinky: 'rp'
};

/** The finger and its hand in words: « Index gauche ». */
function finger_full_name(finger) {
	return _t(`layout_analysis.finger.${FINGER_IDS[finger]}`);
}

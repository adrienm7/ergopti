// tools/test/test-mutation-video-scenes-keys.cjs

/**
 * ==============================================================================
 * MODULE: Video Scene Tests (shortcuts, gestures, menu, AI, keyboard)
 * DESCRIPTION:
 * What each of these scenes of the video app shows frame by frame: its timing,
 * its data lookups and the cues it sounds. The cases sit in support/.
 * ==============================================================================
 */

'use strict';

require('./support/video-scenes-shortcuts.cjs');
require('./support/video-scenes-gestures.cjs');
require('./support/video-scenes-predictions.cjs');
require('./support/video-scenes-menu.cjs');

console.log('video shortcut, menu and AI scenes: OK');

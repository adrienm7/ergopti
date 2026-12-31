// tools/test/lib/ui-focus-metrics.cjs

/**
 * ==============================================================================
 * MODULE: Metrics Surfaces That Take No Focus
 * DESCRIPTION:
 * The entries of the allowlist of test-ui-focus-fix.cjs for what the metrics draw on
 * the screen: the speed widget of macOS and the widgets of the desktop.
 * ==============================================================================
 */

'use strict';

module.exports = [
	{
		file: 'macos/metrics/ui/wpm/widget.lua',
		kinds: { 'mac.level': 1, 'overlay.adapter': 1 },
		reason: 'WPM widget: a click-through HUD canvas, never focused'
	},
	{
		file: 'macos/metrics/adapters/widget_surface.lua',
		kinds: { 'mac.level': 2 },
		reason:
			'desktop widgets: canvases just above the desktop icons, or above the windows when the user asks for it; never focused'
	},
	{
		file: 'windows/metrics/adapters/widget_surface.ahk',
		kinds: { 'win.topmost': 2 },
		reason:
			'desktop widgets: under the windows, or above them when the user asks for it; never activated'
	},
	{
		file: 'linux/metrics/adapters/widget_surface.lua',
		kinds: { 'linux.keepAbove': 1, 'linux.typeHint': 1 },
		reason:
			'desktop widgets: under the windows, or above them when the user asks for it; never take focus'
	}
];

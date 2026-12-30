// tools/test/mutation/tools/modules/menu-download-binding.test.js

/**
 * ==============================================================================
 * MODULE: Native Download Row Reader Tests
 * DESCRIPTION:
 * The refusals of menu-native-download-binding.cjs ({tools.lib}/menu) that need
 * more than a lost line: a name taken by a parameter, brackets that never close,
 * statements in another order.
 *
 * ROOT CAUSE ENCODED:
 * The reader credits a menu row to code it never runs. A name that a parameter
 * hides is another object, although every statement around it reads the same.
 * ==============================================================================
 */

import test from 'node:test';

import Download from '../../../../lib/menu/menu-native-download-binding.cjs';
import { driverFile, refusesEach } from '../lib/driver-owners.js';

const LOADED = 'local renderer = rawget(package.loaded, "menu.engine.manifest_menu")';
const RENDERED = 'local rendered = render_owner(rows, "llm_download_shortcut_frame")';
const CAPTION =
	'local action, label, disabled = rawget(row, "action"), rawget(row, "label"), rawget(row, "disabled")';

test('the download row is refused when a name it relies on may be another object', () => {
	refusesEach(
		Download.retainedNativeDownloadProjection,
		driverFile('ergoptia.macos', 'ai/ui/menu/init.lua'),
		[
			[
				'a parameter hides the renderer',
				LOADED,
				`local function other(first, renderer) end\n${LOADED}`
			],
			[
				'a bracket opened after a name never closes',
				'and getmetatable(renderer) == nil\n',
				'and getmetatable[renderer[1) == nil\n'
			],
			[
				'the row is rendered before its caption is read',
				`${CAPTION} ${RENDERED}`,
				`${RENDERED}\n${CAPTION}`
			]
		]
	);
});

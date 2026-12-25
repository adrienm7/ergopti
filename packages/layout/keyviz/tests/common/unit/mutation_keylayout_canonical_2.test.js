// packages/layout/keyviz/tests/common/unit/mutation_keylayout_canonical_2.test.js

/**
 * The canonical reader against the rules the format and the shared contract
 * state: which XML spellings read as the same tag, what a comment hides, what a
 * stray element is worth, which of two repeated declarations wins, and the
 * exact refusal (code and detail) of each file the reader must not accept.
 */

import { test } from 'node:test';
import { LAYOUTS, file, refuses } from './mutation_keylayout_canonical_helpers.js';

test('a layout whose references lead nowhere is refused', () => {
	refuses(file({ layouts: '' }), 'keylayout_no_layout');
	refuses(file({ layouts: LAYOUTS.replace(' mapSet="s"', '') }), 'keylayout_no_map_set', '');
	refuses(
		file({ layouts: LAYOUTS.replace('mapSet="s"', 'mapSet="x"') }),
		'keylayout_no_map_set',
		'x'
	);
	refuses(
		file({ layouts: LAYOUTS.replace(' modifiers="m"', '') }),
		'keylayout_no_modifier_map',
		''
	);
	refuses(
		file({ layouts: LAYOUTS.replace('modifiers="m"', 'modifiers="x"') }),
		'keylayout_no_modifier_map',
		'x'
	);
});

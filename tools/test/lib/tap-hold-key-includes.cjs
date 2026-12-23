// tools/test/lib/tap-hold-key-includes.cjs

/**
 * ==============================================================================
 * MODULE: Tap-Hold Key Includes
 * DESCRIPTION:
 * What the shared rows of one tap-hold key are made of, in order, as the menu
 * manifest must declare them.
 * ==============================================================================
 */

'use strict';

/**
 * @param {string} head The section of the key's own head.
 * @returns {object[]} The head, the delay, then the tap dance or why there is none.
 */
function tapHoldKeyIncludes(head) {
	return [
		{ type: 'include', section: head },
		{ type: 'include', section: 'tap_hold_key_delay_tail' },
		{
			type: 'include',
			section: 'tap_hold_key_dance_tail',
			present_when: 'tap_hold_key_takes_dance'
		},
		{
			type: 'include',
			section: 'tap_hold_key_no_dance_tail',
			present_when: 'tap_hold_key_lacks_dance'
		}
	];
}

module.exports = { tapHoldKeyIncludes };

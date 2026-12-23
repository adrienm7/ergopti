// _shared/ui/hotstring_palette/script.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Page
 * DESCRIPTION:
 * The quick search over the user's hotstrings, opened from a shortcut, the
 * menu or a « {palette:#category} » hotstring. The host owns the catalogue,
 * the insertion, the clipboard and the writes: the page reads the query
 * through the shared search (search.js) and sends the id chosen, with its
 * session token, for one action (insert, copy, edit, share), a new hotstring,
 * or a timed pause typed as « pause 15 ».
 *
 * FEATURES & RATIONALE:
 * 1. A combobox: the focus stays in the field while the arrows move the active
 *    result (aria-activedescendant), so typing and choosing never fight over
 *    the focus. The list takes the focus too, with the same keys. Enter inserts, → opens the result's actions, the modifier
 *    with 1 to 9 inserts one of the first nine results.
 * 2. The keycaps of the first nine results light up while the modifier is
 *    held, and name the keys of the user's own layout: the host's labels when
 *    it knows the emulated layout, else the browser's layout map, else digits.
 * 3. « # » offers the categories as pills; Tab accepts the first.
 * 4. The up arrow in an empty field recalls the past searches, most recent
 *    first; the host keeps them between openings.
 * 5. A clipboard the host flags as a password manager's is never shown: the
 *    New form then says so and stays empty.
 * 6. Escape steps back: the actions, the pills, the search, then the window.
 *    Leaving the window closes it, as a palette does.
 *
 * Each part of the page is a script of page/; this last one starts it.
 * ==============================================================================
 */
/* global HOTSTRING_PALETTE_PAGE */
HOTSTRING_PALETTE_PAGE.render();
HOTSTRING_PALETTE_PAGE.post('ready');

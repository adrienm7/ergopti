// _shared/ui/clipboard_history/script.js

/**
 * ==============================================================================
 * MODULE: Clipboard History Page
 * DESCRIPTION:
 * What was copied, on the three hosts: found by its words, pasted into the
 * window the user came from, pinned or removed. The host owns the copies and
 * the clipboard; the page searches, recognizes and shows
 * (design page clipboard-history.md).
 *
 * FEATURES & RATIONALE:
 * 1. A combobox: the focus stays in the field while the arrows move the active
 *    copy, whose actions are plain buttons beside the list, so Tab reaches all
 *    of them and nothing hides in a menu.
 * 2. A sensitive copy is masked until the user asks to see that one.
 * 3. Only the first copies are drawn; the list grows as one goes down.
 * 4. Escape steps back: the question, the choice, the search, then the window.
 *    Leaving the window closes it, as the hotstring palette does.
 *
 * Each part of the page is a script of page/; this last one starts it.
 * ==============================================================================
 */
/* global CLIPBOARD_HISTORY_PAGE */
CLIPBOARD_HISTORY_PAGE.render();
CLIPBOARD_HISTORY_PAGE.post('ready');

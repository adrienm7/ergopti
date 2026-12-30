// _shared/ui/emoji_picker/script.js

/**
 * ==============================================================================
 * MODULE: Emoji Picker Page
 * DESCRIPTION:
 * Every emoji of Unicode in one window: by group, by a word of the user's
 * language or of six others, with a skin tone for all or for one. The search
 * ranks as the phone keyboards do (emoji_catalogue.js, the touch-keyboard
 * package). The host types the emoji where the user was and keeps the recent
 * ones and the skin tone; the page sends it « ready », « pick », « tone » and
 * « close ».
 *
 * Each part of the page is a script of page/; this last one starts it. The
 * emojis are read first: a host may answer « ready » at once.
 * ==============================================================================
 */

/* global EMOJI_PICKER_PAGE, EMOJI_CATALOGUE, EMOJI_DATA */
EMOJI_PICKER_PAGE.usual = EMOJI_DATA.usual.split(' ');
EMOJI_PICKER_PAGE.catalogue = EMOJI_CATALOGUE.create(EMOJI_DATA);
EMOJI_PICKER_PAGE.post('ready');

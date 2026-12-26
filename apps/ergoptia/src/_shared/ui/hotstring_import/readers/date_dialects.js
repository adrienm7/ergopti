// _shared/ui/hotstring_import/readers/date_dialects.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import — Date Dialects
 * DESCRIPTION:
 * The date tokens of the source tools and their in-app twins (the design
 * page hotstring-templates.md), longest first. A token marked « approximated »
 * has no exact twin: the preview flags it for the user to check.
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT_PARTS */
HOTSTRING_IMPORT_PARTS.DATE_DIALECTS = {
	// strftime, read by Espanso and TextExpander (%Y), and ICU/Unicode
	// patterns, read by Raycast, Beeftext and PhraseExpress (yyyy).
	strftime: [
		// The unpadded numbers of the C library, which the app has tokens for.
		['%-d', 'D'],
		['%-m', 'M'],
		['%-H', 'H'],
		['%Y', 'YYYY'],
		['%y', 'YY'],
		['%m', 'MM'],
		['%d', 'DD'],
		['%e', 'DD', 'approximated'],
		['%H', 'HH'],
		['%I', 'HH', 'approximated'],
		['%M', 'mm'],
		['%S', 'ss'],
		['%A', 'dddd'],
		['%a', 'ddd'],
		['%B', 'MMMM'],
		['%b', 'MMM'],
		['%h', 'MMM'],
		['%F', 'YYYY[-]MM[-]DD'],
		['%T', 'HH[:]mm[:]ss'],
		['%R', 'HH[:]mm'],
		['%D', 'MM[/]DD[/]YY'],
		// The locale specifiers, written as the C locale writes them: the source
		// tool follows the user's locale, which the app has no token for.
		['%c', 'ddd MMM DD HH[:]mm[:]ss YYYY', 'approximated'],
		['%x', 'MM[/]DD[/]YY', 'approximated'],
		['%X', 'HH[:]mm[:]ss', 'approximated'],
		['%%', '[%]']
	],
	icu: [
		['yyyy', 'YYYY'],
		['yy', 'YY'],
		['y', 'YYYY'],
		['MMMM', 'MMMM'],
		['MMM', 'MMM'],
		['MM', 'MM'],
		['M', 'MM', 'approximated'],
		['dd', 'DD'],
		['d', 'DD', 'approximated'],
		['EEEE', 'dddd'],
		['EEE', 'ddd'],
		['dddd', 'dddd'],
		['ddd', 'ddd'],
		['HH', 'HH'],
		['H', 'HH', 'approximated'],
		['hh', 'HH', 'approximated'],
		['h', 'HH', 'approximated'],
		['mm', 'mm'],
		['m', 'mm', 'approximated'],
		['ss', 'ss'],
		['s', 'ss', 'approximated']
	],
	// Moment.js patterns, read by Text Blaze (YYYY), equal to the app's
	// own tokens where they exist.
	moment: [
		['YYYY', 'YYYY'],
		['YY', 'YY'],
		['MMMM', 'MMMM'],
		['MMM', 'MMM'],
		['MM', 'MM'],
		['M', 'MM', 'approximated'],
		['DD', 'DD'],
		['Do', 'DD', 'approximated'],
		['D', 'DD', 'approximated'],
		['dddd', 'dddd'],
		['ddd', 'ddd'],
		['HH', 'HH'],
		['H', 'HH', 'approximated'],
		['hh', 'HH', 'approximated'],
		['h', 'HH', 'approximated'],
		['mm', 'mm'],
		['m', 'mm', 'approximated'],
		['ss', 'ss'],
		['s', 'ss', 'approximated']
	]
};

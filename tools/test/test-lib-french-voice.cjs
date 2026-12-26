// tools/test/test-lib-french-voice.cjs

/**
 * ==============================================================================
 * MODULE: French Voice Test
 * DESCRIPTION:
 * Finds the words of French sentences that address the reader, and leaves the
 * words that only look like them.
 *
 * ROOT CAUSE ENCODED:
 * The site gates pass when this returns nothing, so a pattern that matched
 * nothing would silence the rule everywhere.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { addressedWords } = require('../lib/text/french-voice.cjs');

for (const [text, words] of [
	['Installer la disposition.', []],
	['Quand vous tapez', ['vous', 'tapez']],
	['Vous et votre clavier, vos touches', ['Vous', 'votre', 'vos']],
	['le vôtre, les vôtres, tu, toi, tes', ['vôtre', 'vôtres', 'tu', 'toi', 'tes']],
	['TU TAPEZ', ['TU', 'TAPEZ']],
	['Ouvrez-vous', ['Ouvrez-vous']],
	['Cliquez, puis validez.', ['Cliquez', 'validez']],
	['élevez été', ['élevez']],
	['assez, chez le nez, rez de jardin, un rendez-vous', []],
	['Assez. CHEZ. Rendez-vous !', []],
	['ez aez abez', ['abez']],
	['tuer, toile, test, votes, voussoir, statut', []],
	['trapèze tapezx tapez2', []],
	["l'tu ’tu -tu 2tu", []],
	['(tu) « tu »', ['tu', 'tu']]
])
	assert.deepEqual(addressedWords(text), words, text);
console.log('[OK] French voice: only the words that address the reader are found.');

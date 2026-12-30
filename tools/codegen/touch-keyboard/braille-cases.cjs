// tools/codegen/touch-keyboard/braille-cases.cjs

/**
 * ==============================================================================
 * MODULE: Words Of Contracted Braille
 * DESCRIPTION:
 * Words with their cells as the two manuals write them, and a few likelihoods. The
 * reader in JavaScript must find each word; the build of the Android application
 * writes what it reads, and the test of BrailleWords.java must read the same.
 *
 * FEATURES & RATIONALE:
 * 1. The cells come from the manuals named in the two files of the catalog, a word for
 *    each rule: they were not computed by the reader they judge.
 * 2. `likely` stands for the words of the phone (tenths of the logarithm of their
 *    frequency): each entry is there for a reading the rules alone leave open.
 * ==============================================================================
 */

'use strict';

module.exports = Object.freeze({
	fr_contracted: {
		likely: {
			moyen: 45,
			moy: 1,
			musicien: 36,
			kilomètre: 33,
			riz: 38,
			riez: 20,
			coq: 34,
			coque: 28,
			vaurien: 25,
			vautour: 22,
			confrère: 30,
			indigne: 32,
			bleu: 45,
			bleue: 38,
			bleus: 38,
			bleues: 35,
			main: 50,
			examen: 38,
			ce: 68,
			rencontrer: 46
		},
		cells: [
			['15 1235 1235 46', 'erreur'],
			['3 2346 12346 14 15', 'ressource'],
			['35 346 145 16', 'inondation'],
			['1246 1 1345', 'plan'],
			['26 124 1456', 'enfant'],
			['134 135 13456 26', 'moyen'],
			['1236 236 234 236', 'verser'],
			['16 135 134 126', 'froment'],
			['14 1 1345 4 145', 'canard'],
			['145 135 134 34 1345 15', 'domaine'],
			['125 135 1345 135 1235 15 1235 146', 'honorerait'],
			['12 1 2345 2345 134', 'battement'],
			['134 1 35', 'main'],
			['1234 135 35 1245', 'poing'],
			['134 4 1235 34 1345 15', 'marraine'],
			['1234 24 1236 23456 1345 15', 'pivoine'],
			['35 1245 123456 1345 6 1235', 'ingénieur'],
			['12 256 1236 15 1345 136 15', 'bienvenue'],
			['234 14 256 14 15', 'science'],
			['1234 6 1236 1235 15', 'pieuvre'],
			['35 1245 123456 1345 6 1346', 'ingénieux'],
			['1234 3456 1345 24 236', 'pionnier'],
			['1 14 2345 3456 1345 236', 'actionner'],
			['145 123456 124 24 14 256 2345', 'déficient'],
			['3 1236 256 2345', 'revient'],
			['24 234', 'ils'],
			['1256 45 24 126', 'oublient'],
			['156 234 34', 'essai'],
			['3 36 134 2 145 236', 'recommander'],
			['3 256 356 24 12 136 236', 'redistribuer'],
			['3 356 25 24 1235 15', 'retranscrire'],
			['35 36 1234 1 2345 24 45 15', 'incompatible'],
			['35 256 1234 26 234 45', 'indispensable'],
			['35 156 1234 123456 1235 123456', 'inespéré'],
			['35 356 1234 56 2345 45', 'intransportable'],
			['36 235 26 1456 15', 'comprendre'],
			['1235 26 25 356 236', 'rencontrer'],
			['134 1 35 256 2356', 'main."'],
			['15 1345 356 236', 'entrer'],
			['12 1235 23 1235 15', 'bruire'],
			['26 14 1 145 1235 1456', 'encadrant'],
			['26 14 236 14 123 146', 'encerclait'],
			['145 1235 1456 123 15', 'drôle'],
			['1234 135 234 234 2346 145 15', 'possède'],
			['134 136 234 24 14 24 26 256', 'musicien.'],
			['14 346 25 15 2345', 'concret'],
			['235 135 235 15', 'propre'],
			['15 1346 1 134 15 1345 26', 'examen?'],
			['45 15 136', 'bleu'],
			['45 5 15', 'bleue'],
			['45 5 156', 'bleues'],
			['45 5 234', 'bleus'],
			['13 24 123 135 134 2346 356 15', 'kilomètre'],
			['34 1245 136 1246', 'aiguë'],
			['2456 1 1245 346', 'wagon'],
			['1235 24 1356', 'riz'],
			['14 135 12345', 'coq'],
			['1246', 'plus'],
			['1 134 1246 15', 'ample'],
			['146', 'cet'],
			['135 12 234 2345 1 146 15', 'obstacle'],
			['1234 4 123 15 134 126', 'parlement'],
			['1236 13 1235 256', 'vaurien'],
			['234 136 1235 134 346 2345 236', 'surmonter'],
			['12 234', 'biens'],
			['1235 234', 'riens'],
			['246 234', 'sons'],
			['25 124 1235', 'confrère'],
			['35 145 2356', 'indigne'],
			['1234 12345 3 24', "puisqu'il"],
			['145 3 13 456 1234', "d'autre part"],
			['56 24 1345 135 136 12456 15', 'inouïe'],
			['125 123456 1235 135 12456 12345', 'héroïque'],
			['12', 'bien'],
			['46 14', 'Ce'],
			['46 46 1235 26 25 356 236', 'RENCONTRER'],
			['6 16 2 156', '1,5'],
			['2356 1246 2356', '"plus"'],
			['236 1246 356', '(plus)'],
			['45 15 6 156', '€5']
		]
	},
	en_contracted: {
		likely: { but: 60, writing: 45, aftercare: 10 },
		cells: [
			['1 23 1235 15 1236 24 1 2345 15', 'abbreviate'],
			['1 25 26 2345', 'accent'],
			['1 25 46 2345', 'account'],
			['1 14 5 13 123 1246 1245 15', 'acknowledge'],
			['1 126 1 34', 'aghast'],
			['1 23 45 34 15', 'abbé'],
			['1 124 14 345 15', 'aftercare'],
			['1 235 5 1235 1246', 'affrighted'],
			['1 1245 1235 15 2 12 123 15', 'agreeable'],
			['1 145 1236 46 15 145', 'advanced'],
			['16 3 234', "child's"],
			['1346 3 123 123', "it'll"],
			['6 134 14 6 14 135 1345 1345 15 123 123', 'McConnell'],
			['6 135 3 6 14 135 1345 1345 135 1235', "O'Connor"],
			['145 3 13456 1256', "d'you"],
			['234 45 34 15 46 15', 'séance'],
			['234 15 45 12456 1345 135 1235', 'señor'],
			['6 12345 13 6 5 2345', 'QuickTime'],
			['134 46 2345 1 35', 'mountain'],
			['125 1 1234 1234 24 56 234', 'happiness'],
			['12 136 23 123 15', 'bubble'],
			['56 6 6 123 123 14', 'LLC'],
			['56 6 6 14 145', 'CD'],
			['12456 6 36', 'er—'],
			['256 2 234 15', 'disease'],
			['6 1234 26 6 124 1235 24 26 145', 'PenFriend'],
			['6 2346', 'The'],
			['6 6 2346', 'THE'],
			['1346 3 234', "it's"],
			['14 145 1345 3 2345', "couldn't"],
			['3456 1 12 256 15', '12.5'],
			['236 6 1245 235 356', '"Go!"'],
			['2456 1235 24 2345 346 256', 'writing.'],
			['12346 456 34 135 1235', 'and/or'],
			['6 134 14 6 145 135 1345 1 123 145', 'McDonald'],
			['56 12', 'b']
		]
	}
});

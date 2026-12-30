// tools/social-preview/languages.cjs

/**
 * ==============================================================================
 * MODULE: Social Preview Languages
 * DESCRIPTION:
 * The picture's words in each language of the website. English is content.cjs;
 * another language changes its words and nothing else, so both pictures are one
 * drawing.
 *
 * FEATURES & RATIONALE:
 * 1. A language maps each English text to its own: a text without one stops the
 *    render, so a new card is never half translated. A name says so itself.
 * 2. The sparkles follow the last word of the title, whose place changes with
 *    its length.
 * ==============================================================================
 */

'use strict';

const content = require('./content.cjs');

/** The language of the README and of GitHub's own copy. */
const DEFAULT_LANGUAGE = 'en';

const WORDS = {
	fr: {
		title: { start: 'Écrire comme par ', magic: 'magie', end: '.' },
		/** An accent stands on its first letter: a little lower and smaller, clear of the logo. */
		style: '.title{font-size:6rem;top:0.3125rem}',
		/** How far the sparkles move, to the end of the title. */
		sparkles: 120,
		texts: {
			'French & English layout': 'Pour le français & l’anglais',
			Comfort: 'Confort',
			'Hand alternation': 'Mains alternées',
			'Max rolls': 'Roulements',
			'Minimal travel': 'Trajets courts',
			'Almost no same-finger bigrams': 'Rarement deux fois le même doigt',
			Code: 'Code',
			'Direct digits': 'Chiffres directs',
			'AltGr symbols': 'Symboles AltGr',
			'Ctrl+ZXCV on left': 'Ctrl+C à gauche',
			'Type less, in any app, with any layout': 'Taper moins, partout, avec tout clavier',
			'Your speed': 'Vitesse',
			btw: 'svp',
			'by the way': 's’il vous plaît',
			recieve: 'acceuil',
			ie: 'eu',
			receive: 'accueil',
			'See you': 'On se voit',
			'tomorrow at noon': 'demain à midi',
			AI: 'IA',
			Tab: 'Tab',
			'to accept': 'accepte',
			Write: 'Écrire',
			Hotstrings: 'Abréviations',
			Autocorrection: 'Corrections',
			'AI predictions': 'Prédictions IA',
			'Form filling': 'Formulaires',
			Control: 'Agir',
			'Tap-holds': 'Tap-holds',
			Layers: 'Couches',
			Shortcuts: 'Raccourcis',
			Gestures: 'Gestes',
			Track: 'Suivre',
			'Typing speed': 'Vitesse',
			'Words you type': 'Mots tapés',
			'Daily progress': 'Progrès du jour',
			'Time per app': 'Temps par appli',
			'Layout Lab': 'Layout Lab',
			'Build your own layout': 'Créer sa disposition',
			'My layout': 'La mienne',
			QWERTY: 'QWERTY',
			'Design & learn': 'Créer & apprendre',
			'Create & modify': 'Créer & modifier',
			'Analyze & compare': 'Mesurer & comparer',
			Optimize: 'Optimiser',
			Practice: 'S’entraîner',
			'Free, open source, no telemetry': 'Gratuit, libre, sans télémétrie'
		}
	}
};

const LANGUAGES = [DEFAULT_LANGUAGE, ...Object.keys(WORDS)];

/** The fields of a card that hold words a reader sees. */
const SEEN = [
	...['name', 'promise', 'curve', 'title', 'words', 'typed', 'replaced', 'wrong', 'corrected'],
	...['offered', 'by', 'key', 'does']
];

/**
 * What the picture says in a language.
 * @param {string} [language]
 * @returns {{TITLE: object, SPARKLES: Array, CARDS: object[], FOOTER: object,
 *   style: string}} style: the rules its words need after preview.css; the rest is of the shape of
 *   content.cjs.
 * @throws {Error} On a language the site does not have, or a text not translated.
 */
function contentIn(language = DEFAULT_LANGUAGE) {
	const { TITLE, SPARKLES, CARDS, FOOTER } = content;
	if (language === DEFAULT_LANGUAGE) return { TITLE, SPARKLES, CARDS, FOOTER, style: '' };
	if (!Object.hasOwn(WORDS, language))
		throw new Error(`social preview: no words in « ${language} »`);
	const { title, style, sparkles, texts } = WORDS[language];
	const names = CARDS.map(({ name }) => name);
	const say = (words) => {
		if (Object.hasOwn(texts, words)) return texts[words];
		// A product keeps its name.
		if (names.includes(words)) return words;
		throw new Error(`social preview: « ${words} » has no words in « ${language} »`);
	};
	const translate = (value, field) => {
		if (field === 'features') return value.map(([icon, words]) => [icon, say(words)]);
		if (Array.isArray(value)) return value.map((entry) => translate(entry));
		if (value && typeof value === 'object')
			return Object.fromEntries(
				Object.entries(value).map(([name, entry]) => [name, translate(entry, name)])
			);
		return SEEN.includes(field) ? say(value) : value;
	};
	return {
		TITLE: title,
		style,
		SPARKLES: SPARKLES.map(([left, ...rest]) => [left + sparkles, ...rest]),
		CARDS: translate(CARDS),
		FOOTER: { ...FOOTER, promise: say(FOOTER.promise) }
	};
}

module.exports = { DEFAULT_LANGUAGE, LANGUAGES, contentIn };

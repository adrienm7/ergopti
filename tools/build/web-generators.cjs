// tools/build/web-generators.cjs

/**
 * ==============================================================================
 * MODULE: Web Engine Generator Entries
 * DESCRIPTION:
 * The part of the generator registry that projects the shared data for the
 * browser engines of the packages: a page reads no TOML and no Lua, so each
 * engine loads a generated script or JSON file instead. generators.cjs splices
 * this list into the registry at the place its order asks for and expands the
 * path templates; every consumer reads the registry, never this file.
 * ==============================================================================
 */

'use strict';

/**
 * The entries, in the order they run; their shape is the registry's.
 * @type {{script: string, precommitInputs?: string[], outputs: string[]}[]}
 */
const WEB_GENERATORS = [
	{
		// The emojis and their search words for the emoji picker's page.
		script: 'codegen/touch-keyboard/codegen-emoji-data.cjs',
		outputs: ['{packages}/features/touch-keyboard/_generated/web/emoji_data.js']
	},
	{
		// The browser keyboard features' CapsWord, magic-key and word-character rules.
		script: 'build/gen-keyboard-web-rules.cjs',
		outputs: [
			'{packages}/features/keyboard-web/_generated/web/keyboard_data.js',
			'{packages}/features/keyboard-web/_generated/web/text_rules.js'
		]
	},
	{
		// The recommended layer file, resolved by the reference layer loader.
		script: 'build/gen-keyboard-web-layers.cjs',
		outputs: ['{packages}/features/keyboard-web/_generated/web/nav_layers.js']
	},
	{
		// The browser tap-hold engine's catalogue, preset and timings.
		script: 'build/gen-tap-hold-web-data.cjs',
		outputs: ['{packages}/features/tap-hold/_generated/web/tap_hold_data.js']
	},
	{
		// The same data for the Java engine of a phone, with the places of the keys and the layer.
		script: 'build/gen-tap-hold-android-data.cjs',
		outputs: ['{packages}/features/tap-hold/_generated/android/engine/TapHoldData.java']
	},
	{
		// The words and the numbers of the search, for its Java and Swift engines.
		script: 'build/gen-search-data.cjs',
		outputs: [
			'{packages}/services/search/_generated/android/engine/SearchData.java',
			'{packages}/services/search/_generated/ios/engine/SearchData.swift'
		]
	},
	{
		// The shipped hotstring catalogue as lazy per-family JSON for the browser.
		script: 'build/gen-hotstrings-web-catalogue.cjs',
		outputs: [
			'{hotstrings}/_generated/web/catalogue/autocorrection.json',
			'{hotstrings}/_generated/web/catalogue/distances_reduction.json',
			'{hotstrings}/_generated/web/catalogue/english_autocorrection.json',
			'{hotstrings}/_generated/web/catalogue/english_magickey.json',
			'{hotstrings}/_generated/web/catalogue/french_autocorrection.json',
			'{hotstrings}/_generated/web/catalogue/french_distancesreduction.json',
			'{hotstrings}/_generated/web/catalogue/french_magickey.json',
			'{hotstrings}/_generated/web/catalogue/index.json',
			'{hotstrings}/_generated/web/catalogue/labels.json',
			'{hotstrings}/_generated/web/catalogue/magic_key.json',
			'{hotstrings}/_generated/web/catalogue/rolls.json',
			'{hotstrings}/_generated/web/catalogue/sfbs_reduction.json'
		]
	},
	{
		// The browser typing recorder's [keystats] timings.
		script: 'build/gen-metrics-web-recorder-timings.cjs',
		outputs: ['{metrics}/_generated/web/recorder_timings.js', '{metrics}/_generated/web/wpm.js']
	},
	{
		// The browser keylayout emulation's tables: keycodes, rows, [layout] defaults, catalogue.
		script: 'build/gen-layouts-web-emulation-data.cjs',
		precommitInputs: [
			'{ergoptia.shared}/layouts/data/mac_keycodes.json',
			'{ergoptia.shared}/layouts/data/keycodes/physical_keys.json',
			'{ergoptia.shared}/settings/data/features/manifest.toml',
			'{layouts}/catalog/common/index.json',
			'{tools}/build/gen-layouts-web-emulation-data.cjs'
		],
		outputs: ['{layouts}/_generated/web/emulation_data.js']
	},
	{
		script: 'codegen/layouts/codegen-layout-analysis-data-js.cjs',
		// 13 s of the 19 s the registry takes: the pre-commit regeneration runs it
		// only when one of its sources is staged.
		precommitInputs: [
			'{ergoptia.shared}/layouts/data/',
			'{analyzer}/catalog/',
			'{corpus}/',
			// textTables() counts the analysers' own skipgrams of each text corpus.
			'{analyzer}/src/common/analyser_scores.js',
			// sourceText() reads each corpus file as the engine counts it.
			'{analyzer}/src/common/shortcut_typing/shortcut_typing.js',
			'{tools}/codegen/layouts/codegen-layout-analysis-data-js.cjs'
		],
		outputs: [
			'{analyzer}/_generated/analysis_data.js',
			'{analyzer}/_generated/corpus_fr_don_quichotte.js',
			'{analyzer}/_generated/corpus_fr_swann.js',
			'{analyzer}/_generated/corpus_en_don_quixote.js',
			'{analyzer}/_generated/corpus_fr_nemolivier.js',
			'{analyzer}/_generated/corpus_fr_autonomy.js',
			'{analyzer}/_generated/corpus_fr_leipzig_news.js',
			'{analyzer}/_generated/corpus_fr_leipzig_wikipedia.js',
			'{analyzer}/_generated/corpus_fr_subtitles_words.js',
			'{analyzer}/_generated/corpus_en_subtitles_words.js',
			'{analyzer}/_generated/corpus_de_subtitles_words.js',
			'{analyzer}/_generated/corpus_es_subtitles_words.js',
			'{analyzer}/_generated/corpus_it_subtitles_words.js',
			'{analyzer}/_generated/corpus_code_javascript.js',
			'{analyzer}/_generated/corpus_code_python.js',
			'{analyzer}/_generated/corpus_code_rust.js',
			'{analyzer}/_generated/corpus_fr_hugo_miserables.js',
			'{analyzer}/_generated/corpus_fr_zola_germinal.js',
			'{analyzer}/_generated/corpus_fr_verne_tour_du_monde.js',
			'{analyzer}/_generated/corpus_en_austen_pride.js',
			'{analyzer}/_generated/corpus_fr_tatoeba.js',
			'{analyzer}/_generated/corpus_en_tatoeba.js',
			'{analyzer}/_generated/corpus_fr_wikipedia.js',
			'{analyzer}/_generated/corpus_en_wikipedia.js',
			'{analyzer}/_generated/corpus_de_fontane_effi_briest.js',
			'{analyzer}/_generated/corpus_de_kafka_verwandlung.js',
			'{analyzer}/_generated/corpus_es_cervantes_quijote.js',
			'{analyzer}/_generated/corpus_es_galdos_marianela.js',
			'{analyzer}/_generated/corpus_it_collodi_pinocchio.js',
			'{analyzer}/_generated/corpus_it_de_amicis_ricordi.js',
			'{analyzer}/_generated/corpus_fr_wikipedia_1m.js',
			'{analyzer}/_generated/corpus_fr_news_1m.js',
			'{analyzer}/_generated/corpus_fr_lexique_words.js',
			'{analyzer}/_generated/corpus_en_wikipedia_1m.js',
			'{analyzer}/_generated/corpus_en_news_1m.js',
			'{analyzer}/_generated/corpus_de_wikipedia_1m.js',
			'{analyzer}/_generated/corpus_es_wikipedia_1m.js',
			'{analyzer}/_generated/corpus_it_wikipedia_1m.js',
			'{analyzer}/_generated/corpus_pt_wikipedia_1m.js',
			'{analyzer}/_generated/corpus_nl_wikipedia_1m.js',
			'{analyzer}/_generated/corpus_de_news_1m.js',
			'{analyzer}/_generated/corpus_es_news_1m.js',
			'{analyzer}/_generated/corpus_it_news_1m.js',
			'{analyzer}/_generated/corpus_fr_books_words.js',
			'{analyzer}/_generated/corpus_en_books_words.js',
			'{analyzer}/_generated/corpus_de_books_words.js',
			'{analyzer}/_generated/corpus_es_books_words.js',
			'{analyzer}/_generated/corpus_it_books_words.js',
			'{analyzer}/_generated/corpus_fr_flaubert_bovary.js',
			'{analyzer}/_generated/corpus_en_carroll_alice.js',
			'{analyzer}/_generated/corpus_en_doyle_sherlock.js',
			'{analyzer}/_generated/corpus_fr_hemon_chapdelaine.js',
			'{analyzer}/_generated/corpus_fr_renard_poil_de_carotte.js',
			'{analyzer}/_generated/corpus_fr_philippe_bubu.js',
			'{analyzer}/_generated/corpus_fr_tatoeba_all.js',
			'{analyzer}/_generated/corpus_en_tatoeba_all.js',
			'{analyzer}/_generated/corpus_de_tatoeba_all.js',
			'{analyzer}/_generated/corpus_es_tatoeba_all.js',
			'{analyzer}/_generated/corpus_it_tatoeba_all.js',
			'{analyzer}/_generated/corpus_en_norvig_words.js',
			'{analyzer}/_generated/corpus_en_taskmaster_chat.js',
			'{analyzer}/_generated/corpus_fr_88milsms_chat.js'
		]
	},
	{
		// The usual layouts the site draws beside Ergopti, from the editor's own table.
		script: 'codegen/layouts/codegen-reference-keylayouts.cjs',
		precommitInputs: [
			'{editor}/src/common/layout_composer/',
			'{editor}/_generated/layout_composer/',
			'{tools}/codegen/layouts/codegen-reference-keylayouts.cjs'
		],
		outputs: ['{layouts.reference}/azerty.keylayout']
	}
];

module.exports = { WEB_GENERATORS };

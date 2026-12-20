<!-- docs/audits/typing-trainer-2026-12-20/competitor-review.md -->

# Typing trainers review, 20 December 2026

Competitor review of typing trainers for Ergotype (provisional name), the web
typing trainer of the Ergopti project. It covers 52 tools: the French
alternative-layout trainers in depth (Bépoète first), then mainstream,
open-source, code, book, game and layout-specific trainers. It ends with a
gap analysis and a prioritized backlog.

## Method and limits

- Research date: 20 December 2026. Sources are cited inline per claim block.
- `bpoet.fr` itself could not be fetched: the host did not resolve from the
  research sandbox and a direct HTTP request got `502 Bad Gateway`. The bépo
  wiki lists the French trainer **Bépoète** at `bépoète.fr`
  (punycode `xn--bpote-6rae.fr`), "lessons based on Dactylotest, careful
  ergonomics, more advanced training"
  (<https://bepo.fr/wiki/Apprentissage>). That is almost certainly the site
  meant by "bpoet". Its page is a client-side Vue/Quasar app, so the
  inventory below was built by downloading the production JavaScript bundle
  served at <https://xn--bpote-6rae.fr/> (entry `js/index-b816050d.js` and
  its lazy chunks) and reading its UI labels and settings store. Labels are
  quoted verbatim in French. This shows what the code ships, not how it
  feels in use; behaviours inferred from code are marked "(from code)".
- `web.archive.org` and `colemak.club` were unreachable from the sandbox.
  Colemak Club is covered from its GitHub mirror and DreymaR's list.
- Scores are this review's own judgement, 0 (absent) to 5 (best in class),
  on: **L** layout flexibility, **E** exercises, **A** adaptivity,
  **S** stats, **U** UX/design, **X** accessibility, **O** offline/open.
  Accessibility was not audited with assistive technology for any tool;
  every **X** score is a desk estimate and should be read as unverified
  unless the note says otherwise. **Overall** weights what matters to us
  (layout flexibility, exercises, adaptivity and stats count double).
- "Unverified" marks claims taken from memory or secondary sources that
  could not be checked against the tool itself on the research date.

## Ranked summary

Sorted by the weighted overall score, which reflects relevance to Ergotype,
not general popularity.

| #   | Tool                       | URL                                                             | L   | E   | A   | S   | U   | X   | O   | Overall |
| --- | -------------------------- | --------------------------------------------------------------- | --- | --- | --- | --- | --- | --- | --- | ------- |
| 1   | Legatino                   | https://legatino.maeker.fr                                      | 4   | 5   | 5   | 4   | 4   | 3   | 5   | 4.4     |
| 2   | Keybr                      | https://www.keybr.com                                           | 5   | 3   | 5   | 5   | 4   | 3   | 4   | 4.3     |
| 3   | Monkeytype                 | https://monkeytype.com                                          | 5   | 4   | 1   | 5   | 5   | 3   | 4   | 3.8     |
| 4   | Amphetype                  | https://gitlab.com/franksh/amphetype                            | 3   | 4   | 4   | 5   | 2   | 2   | 5   | 3.7     |
| 5   | Bépoète                    | https://xn--bpote-6rae.fr                                       | 3   | 5   | 3   | 4   | 4   | 2   | 3   | 3.5     |
| 6   | Tipp10                     | https://www.tipp10.com                                          | 3   | 4   | 4   | 4   | 3   | 2   | 4   | 3.5     |
| 7   | KTouch                     | https://apps.kde.org/ktouch/                                    | 4   | 4   | 2   | 4   | 3   | 2   | 5   | 3.5     |
| 8   | TypingClub / EdClub        | https://www.typingclub.com                                      | 2   | 5   | 2   | 4   | 5   | 4   | 1   | 3.3     |
| 9   | Klavaro                    | https://klavaro.sourceforge.io                                  | 4   | 4   | 2   | 3   | 2   | 2   | 5   | 3.2     |
| 10  | Typing.com / Nitro Type    | https://www.typing.com                                          | 2   | 5   | 2   | 4   | 4   | 4   | 1   | 3.2     |
| 11  | Duck Typist (Ergo-L)       | https://ergol.org/dactylo/                                      | 4   | 2   | 4   | 2   | 4   | 2   | 4   | 3.1     |
| 12  | Typingbolt                 | https://typingbolt.com                                          | 2   | 3   | 4   | 4   | 4   | 2   | 2   | 3.1     |
| 13  | TypingMaster               | https://www.typingmaster.com                                    | 2   | 4   | 3   | 4   | 3   | 2   | 2   | 3.0     |
| 14  | RapidTyping                | https://rapidtyping.com                                         | 3   | 4   | 2   | 3   | 3   | 2   | 3   | 2.9     |
| 15  | ngram-type                 | https://ranelpadon.github.io/ngram-type/                        | 2   | 4   | 3   | 2   | 3   | 2   | 4   | 2.8     |
| 16  | Typecelerate               | https://typecelerate.com                                        | 2   | 3   | 4   | 3   | 3   | 2   | 1   | 2.7     |
| 17  | Typesy                     | https://www.typesy.com                                          | 1   | 4   | 3   | 4   | 3   | 2   | 1   | 2.7     |
| 18  | Colemak Club               | https://gnusenpai.github.io/colemakclub/                        | 3   | 3   | 2   | 1   | 4   | 2   | 4   | 2.5     |
| 19  | Tap'Touche                 | https://www.taptouche.com                                       | 2   | 4   | 2   | 3   | 3   | 2   | 1   | 2.5     |
| 20  | Keyzen / Keyzen-Colemak-DH | https://ranelpadon.github.io/keyzen-colemak-dh/                 | 2   | 2   | 3   | 1   | 4   | 2   | 4   | 2.4     |
| 21  | AgileFingers               | https://agilefingers.com                                        | 2   | 3   | 2   | 3   | 3   | 2   | 1   | 2.4     |
| 22  | Colemak Camp               | https://colemakcamp.github.io                                   | 2   | 3   | 2   | 1   | 3   | 2   | 4   | 2.3     |
| 23  | Dactylotest                | https://tazzon.free.fr/dactylotest/                             | 2   | 3   | 2   | 2   | 2   | 2   | 2   | 2.2     |
| 24  | Cyanophage playground      | https://cyanophage.github.io                                    | 5   | 1   | 0   | 2   | 3   | 1   | 4   | 2.2     |
| 25  | Ratatype                   | https://www.ratatype.com                                        | 1   | 3   | 1   | 3   | 4   | 2   | 1   | 2.1     |
| 26  | Typing Study               | https://www.typingstudy.com                                     | 3   | 3   | 1   | 2   | 2   | 2   | 1   | 2.1     |
| 27  | Sense-Lang                 | https://sense-lang.org                                          | 3   | 3   | 1   | 2   | 2   | 2   | 1   | 2.1     |
| 28  | gtypist                    | https://www.gnu.org/software/gtypist/                           | 2   | 3   | 1   | 1   | 1   | 3   | 5   | 2.1     |
| 29  | ttyper                     | https://github.com/max-niederman/ttyper                         | 1   | 2   | 1   | 2   | 3   | 2   | 5   | 2.0     |
| 30  | typing.io                  | https://typing.io                                               | 1   | 3   | 1   | 3   | 3   | 2   | 1   | 2.0     |
| 31  | The Typing Cat             | https://thetypingcat.com                                        | 2   | 3   | 1   | 2   | 3   | 2   | 1   | 2.0     |
| 32  | TypeLit.io                 | https://www.typelit.io                                          | 1   | 3   | 1   | 2   | 4   | 2   | 1   | 1.9     |
| 33  | EnterTrained               | https://entertrained.app                                        | 1   | 3   | 1   | 2   | 4   | 2   | 1   | 1.9     |
| 34  | Dactylocours               | https://www.dactylocours.com                                    | 2   | 3   | 1   | 2   | 2   | 2   | 1   | 1.9     |
| 35  | TypingGym                  | https://www.typinggym.com                                       | 1   | 2   | 3   | 2   | 2   | 2   | 1   | 1.9     |
| 36  | 10FastFingers              | https://10fastfingers.com                                       | 1   | 3   | 1   | 2   | 3   | 2   | 1   | 1.8     |
| 37  | TypeRacer                  | https://play.typeracer.com                                      | 1   | 2   | 1   | 3   | 3   | 2   | 1   | 1.8     |
| 38  | Burst-Type                 | https://www.burst-type.pro                                      | 1   | 2   | 2   | 2   | 3   | 2   | 1   | 1.8     |
| 39  | CopyType                   | https://github.com/ProfXwing/copytype                           | 1   | 2   | 0   | 2   | 3   | 2   | 5   | 1.8     |
| 40  | Key Hero                   | https://www.keyhero.com                                         | 1   | 2   | 1   | 3   | 2   | 2   | 1   | 1.7     |
| 41  | TypeGG / Keymash (racing)  | https://typegg.io                                               | 1   | 2   | 0   | 3   | 4   | 2   | 1   | 1.7     |
| 42  | Fort Dactylo               | https://outilstice.com/fort-dactylo-jeu-dactylographie-gratuit/ | 2   | 2   | 1   | 1   | 4   | 2   | 1   | 1.7     |
| 43  | SpeedCoder                 | https://www.speedcoder.net                                      | 1   | 2   | 1   | 2   | 3   | 2   | 1   | 1.6     |
| 44  | Bépodactyl                 | https://tazzon.free.fr/dactylotest/bepodactyl/                  | 2   | 2   | 1   | 1   | 1   | 2   | 2   | 1.5     |
| 45  | KAZ                        | https://www.kaz-type.com                                        | 1   | 2   | 1   | 2   | 2   | 2   | 1   | 1.5     |
| 46  | ZType / Epistory (games)   | https://zty.pe                                                  | 1   | 2   | 1   | 1   | 5   | 1   | 1   | 1.5     |
| 47  | Typ.io                     | https://typ.io                                                  | 1   | 2   | 0   | 2   | 3   | 2   | 1   | 1.5     |
| 48  | typings.gg                 | https://typings.gg                                              | 1   | 1   | 0   | 1   | 4   | 2   | 3   | 1.4     |
| 49  | Nonsense                   | https://callumoakley.net/nonsense/                              | 1   | 1   | 0   | 1   | 3   | 2   | 4   | 1.4     |
| 50  | Lecturel                   | https://www.lecturel.com/clavier/mots-par-minute.php            | 1   | 2   | 0   | 2   | 1   | 2   | 1   | 1.3     |
| 51  | bType                      | https://btype.io                                                | 1   | 2   | 0   | 1   | 2   | 2   | 1   | 1.2     |
| 52  | Mobile apps (group)        | see notes                                                       | 0   | 2   | 1   | 2   | 3   | 2   | 1   | 1.3     |

Overall = (2L + 2E + 2A + 2S + U + X + O) / 11, rounded to one decimal.

Two findings matter beyond the scores:

- **Monkeytype and Keybr already ship an `ergopti` layout.** Monkeytype's
  layout schema lists `ergopti`, `ergol`, `optimot`, `bepo`, `bepo_AFNOR`
  and `azerty_AFNOR`
  (<https://raw.githubusercontent.com/monkeytypegame/monkeytype/master/packages/schemas/src/layouts.ts>).
  Keybr lists `FR_BEPO`, `FR_ERGO_L`, `FR_OPTIMOT_ERGO`, `FR_ERGLACE` and
  `FR_ERGOPTI`
  (<https://raw.githubusercontent.com/aradzie/keybr.com/master/packages/keybr-keyboard/lib/layout.ts>).
  Ergotype therefore competes with free, polished tools that already know
  our layout. Our edge has to be the ~800-layout library plus import,
  French-typography correctness, AAA accessibility and 21 UI locales.
- **No trainer found combines** arbitrary layout import, emulation from
  `KeyboardEvent.code`, French typographic options (no-break spaces, `’`,
  `« »`, `…`, accented capitals, `œ`), adaptive drills and an accessibility
  target. Legatino and Bépoète come closest for French; Keybr closest for
  adaptivity; Monkeytype closest for options and stats.

## Bépoète (bépoète.fr), in depth

Source for every row below unless stated otherwise: the production bundle
of <https://xn--bpote-6rae.fr/> (chunks `SettingsPage`, `MetronomeManagement`,
`MainLayout`, `LessonType`, `LessonTrainingWrapper`, `LessonGenerator`,
`WeakCharsTraining`, `KlePage`, `kb`, `metronome`, `CharFavories`),
fetched 20 December 2026. The HTML description is
"Progresser en BÉPO ou Optimot".

### Overview

- **Layouts.** Emulates Bépo and Optimot, each in ISO, ANSI and
  ortholinear variants ("Clavier ISO", "Clavier ANSI", "Clavier
  ortholinéaire"); a "Disposition système" mode trusts the OS layout, and
  "Configurer pour une disposition tierce" lets other layouts be used with
  the system driver. Layout maps are compiled into the app
  (`maps/fr-FR/Bépo (iso)/index.ts`); no user layout import was found.
- **Keyboard drawing.** Two renderers, "Classique" and "Avancé"; the
  advanced one uses KLE (keyboard-layout-editor) geometry with 14 presets:
  ANSI 104, ANSI big Enter, ISO 105, 60 % ANSI/ISO, JD40, ErgoDox, Atreus,
  Planck, Kinesis Advantage, 84-key, Leopold FC660m, Corne, TypeMatrix. A KLE
  page exports JSON v1/v2 and groups keys (Alpha, Chiffres, Symboles,
  Modificateurs, Navigation, Fonctions, Pavé numérique, Média...).
- **Lesson families** (tabs): "Bases", "Trigrammes", "Textes",
  "Citations", "Codes". Lessons are a path "chapter / Section / Étape" with
  saved progress cursors; buttons "Passer aux trigrammes", "Passer aux
  textes". A completion page says "Quel succès ! Félicitations". The admin
  chunk shows lesson fields Keymode, Startmode, Niveau, Catégorie and flags
  "Verrouillé", "Roman", "Sans entraînement".
- **Text sources.** Quotes with a length filter ("Très court", "Court",
  "Moyen", "Normal", "Long", "Très long", "Tous", "Citation aléatoire"),
  favourites ("Ajouter aux favoris"); code snippets highlighted with
  highlight.js (the section says it is still thin); novels flagged
  "Roman"; generated lessons from a custom character set.
- **Lesson generator.** "Personnalisé": pick characters from a
  frequency-ordered list `esanirutolédjèmcyhbpfwgàkqvxzçêîûâôïùœæ`, the
  app
  finds real words using only those ("Mots : 5000+"), with a search box.
- **Weak characters.** "Entraînement personnalisé" (route
  `weak-chars-training`) builds drills from the characters you miss, and an
  optional post-lesson "mode d'entraînement" replays the session's wrong
  words.
- **Stats.** Graphs "Performance", "Erreurs", regularity
  (`graph regularity`), "Manqués" (missed), "Progression Globale",
  "Progression par caractère" (per-letter bar chart, click a bar to train
  that letter), score cards, daily training time and "Objectif quotidien",
  "Durée session". Stats are computed in a Web Worker.
- **Data.** Stored locally in IndexedDB (Dexie); "Mode hors ligne - données
  en cache"; export CSV or JSON; backup and "Restaurer une sauvegarde";
  reset lesson cursors, reset all data, reset keyboard colours.
- **Character table.** "Table des caractères" listing each character with
  Unicode name, code point and the shortcut, plus a favourites list with
  copy-to-clipboard and per-OS availability ("Disponibilité : Mac, Linux").
  A printable layout cheat sheet ("Télécharger l'aide-mémoire en PDF").
- **Rewards.** OpenMoji badges (trophy, medal, star...) on results.
- **Accessibility.** No ARIA work stood out in the bundle; the viewport
  meta disables zoom (`user-scalable=no, maximum-scale=1`), which fails
  WCAG 1.4.4 on mobile. Not audited with a screen reader (unverified).
- **Licence/offline.** No licence or repository link found in the bundle
  (unverified). Works offline from cache once loaded (from code).

### Bépoète option inventory

"Value" is value for Ergotype; "Cheap" is a rough cost estimate for our
codebase (yes = under a day, medium = a few days, no = a week or more).

| Option (verbatim label)                                                                                               | What it does                                                                                                                                                                                                            | Value  | Cheap?     |
| --------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ------ | ---------- |
| Gestion des erreurs: "Poursuivre" / "S'arréter"                                                                       | Continue past an error or stop until the right key is typed (`stopOnError`). We have both as strict/insert modes.                                                                                                       | high   | yes (have) |
| Backspace: "Corriger le caractère" / "Corriger tout le mot" / "Pas de correction"                                     | Backspace deletes one char, the whole word, or is disabled.                                                                                                                                                             | high   | yes        |
| Obfuscation: "Afficher / Cacher les caractères"                                                                       | Hides the characters of the word being typed (blind mode) so you cannot watch your output.                                                                                                                              | medium | yes        |
| Omission de caractères (missed)                                                                                       | Whether skipped characters are corrected/counted (`missedEnabled`).                                                                                                                                                     | medium | medium     |
| Excès de caractères (overtyped)                                                                                       | Whether extra characters are corrected/counted (`overtypedEnabled`).                                                                                                                                                    | medium | medium     |
| Progression "activée / désactivée"                                                                                    | Whether a session is recorded in stats (except where the lesson forces it off).                                                                                                                                         | high   | yes        |
| Post-lesson "Entraînement activé / désactivé"                                                                         | Offers a drill of the session's mistyped words after each lesson.                                                                                                                                                       | high   | yes        |
| Mode fantôme / "Curseur fantôme"                                                                                      | Ghost caret racing at a set speed in MPM (slider and +/−), with a colour picker.                                                                                                                                        | high   | yes        |
| Métronome "activée / désactivé"                                                                                       | Metronome to build regularity; tempo slider 10–100, "Temps par mesure" 0–99 (accent beat).                                                                                                                              | medium | yes        |
| "Son du métronome": Métronome, Cymbale (hi-hat), Machine à écrire, Clavier mécanique                                  | Metronome sound theme.                                                                                                                                                                                                  | medium | yes        |
| "Son de la frappe": "Son activé / désactivé", theme (Machine à écrire, Clavier mécanique), "Volume" %, preview button | Per-keystroke sound with themes and volume (assets `typewriter-fastson.mp3`, `mechanical.mp3`, `mechanical2.mp3`).                                                                                                      | high   | yes        |
| Other sounds                                                                                                          | `success-bell.mp3`, `royal-ping.mp3`, `screenshot.mp3` on events (from code).                                                                                                                                           | medium | yes        |
| "Comportement du curseur": "Animé" / "Non animé"                                                                      | Smooth caret animation on/off.                                                                                                                                                                                          | high   | yes        |
| "Type de curseur": block, side line, underline, outline                                                               | Caret shape.                                                                                                                                                                                                            | medium | yes        |
| "Caractère pour l'espace": none / dot / underline                                                                     | Makes spaces visible in the text.                                                                                                                                                                                       | high   | yes        |
| "Taille de la police d'affichage"                                                                                     | Font size slider for the text.                                                                                                                                                                                          | high   | yes        |
| "Vitesse affichée / cachée"                                                                                           | Hide live speed during typing.                                                                                                                                                                                          | high   | yes        |
| "Durée activée / désactivée"                                                                                          | Show today's training time in the header.                                                                                                                                                                               | medium | yes        |
| "Objectif quotidien", "Durée session", "Remettre à zéro"                                                              | Daily time goal and session timer with reset.                                                                                                                                                                           | medium | yes        |
| Header toggles "Frappe affichée/masquée", "Progression", "Curseur animé", "Clavier affiché/masqué"                    | Quick toggles in the training bar for the same display options.                                                                                                                                                         | high   | yes        |
| "Recommencer", "Réduire / Étendre", "Arrêter / Poursuivre"                                                            | Restart, collapse/expand panel, pause/resume.                                                                                                                                                                           | high   | yes        |
| Text option "Apostrophe typographique"                                                                                | When off, `’` becomes `'` in texts (from code).                                                                                                                                                                         | high   | yes        |
| Text option "Majuscules accentuées"                                                                                   | When off, `À É È Ê Ë Î Ï Ô Û Ù Ü` become unaccented capitals.                                                                                                                                                           | high   | yes        |
| Text option "Ligatures (æ, œ)"                                                                                        | When off, `œ`→`oe`, `æ`→`ae` (and capitals).                                                                                                                                                                            | high   | yes        |
| Text option "Guillemets français « »"                                                                                 | When off, `«`/`»` with their inner spaces become `"`.                                                                                                                                                                   | high   | yes        |
| Text option "Points de suspension « … »"                                                                              | When off, `…` becomes `...`.                                                                                                                                                                                            | high   | yes        |
| Text option "Espaces insécables"                                                                                      | When off, U+00A0 and U+202F become plain spaces; when on, the no-break space must be typed.                                                                                                                             | high   | yes        |
| Per-layout defaults for those six options                                                                             | Bépo defaults all on; Optimot defaults all on except `’` (from code `setDefaultOptions`).                                                                                                                               | high   | yes        |
| Case handling                                                                                                         | No "ignore case" option found: capitals are always required, only accented capitals can be removed.                                                                                                                     | —      | —          |
| Accent handling                                                                                                       | No "ignore accents" option found beyond accented capitals and ligatures.                                                                                                                                                | —      | —          |
| "Émulation <layout>" / "Disposition système"                                                                          | Emulate the layout from key codes, or trust the OS layout. We have both.                                                                                                                                                | high   | yes (have) |
| "Modèle de clavier": ISO / ANSI / ortho; "Classique" / "Avancé"                                                       | Keyboard geometry and renderer; KLE presets for 14 boards.                                                                                                                                                              | high   | medium     |
| "Couleurs du clavier"                                                                                                 | Per-finger colours for each hand (Pouce, Index, Majeur, Annulaire, Auriculaire), colours for "Touche active (prochaine touche)" and "Touche erreur (mauvaise touche)": key top, key border, outline. Reset to defaults. | medium | yes        |
| Lesson families Bases / Trigrammes / Textes / Citations / Codes                                                       | Graded path from key groups to trigram drills, texts, quotes and code.                                                                                                                                                  | high   | medium     |
| Quote length filter and favourites                                                                                    | Pick quotes by length bucket, random quote, star favourites.                                                                                                                                                            | medium | yes        |
| "Personnalisé" lesson generator                                                                                       | Choose a character subset, get real words made only of those letters.                                                                                                                                                   | high   | medium     |
| "Entraînement personnalisé" (weak chars)                                                                              | Drill built from your weakest characters.                                                                                                                                                                               | high   | medium     |
| Per-character progress chart                                                                                          | Click a letter's bar to start training it.                                                                                                                                                                              | high   | medium     |
| Graphs Performance / Erreurs / Régularité / Manqués                                                                   | Time series per session and globally.                                                                                                                                                                                   | high   | medium     |
| "Table des caractères" and favourites                                                                                 | Searchable list of every character with Unicode name and how to type it.                                                                                                                                                | high   | medium     |
| "Télécharger l'aide-mémoire en PDF"                                                                                   | Printable cheat sheet of the layout.                                                                                                                                                                                    | medium | medium     |
| Export CSV / JSON, backup / restore, resets                                                                           | Local data ownership.                                                                                                                                                                                                   | high   | yes        |
| Offline cache                                                                                                         | Lessons cached for offline use.                                                                                                                                                                                         | medium | medium     |
| Badges (OpenMoji)                                                                                                     | Light gamification on results.                                                                                                                                                                                          | low    | yes        |

## Other French alternative-layout trainers

### Legatino

URL <https://legatino.maeker.fr>. Source: its home page
(<https://legatino.maeker.fr/>) and the bépo wiki
(<https://bepo.fr/wiki/Apprentissage>).

- Layouts: AZERTY, bépo, Ergo-L, QWERTY, QWERTZ, Colemak, Dvorak, Spanish,
  with Mac variants, dead keys and AltGr layers; emulates the declared layout
  so nothing needs installing. "Mon clavier n'est pas dans cette liste" uses
  the OS layout for others. Progress is kept per declared keyboard.
- Languages: UI in FR, DE, ES, EN; timed test in five languages; optional
  medical vocabulary lists.
- Exercises: finger warm-ups, a 35-step guided course (key location, letter
  pairs, capitals, punctuation, accents, digits, AltGr, real text,
  endurance), coached sessions, bonus games, timed test. Exercises are
  generated on the fly.
- Errors: classified in seven families (neighbour key, early keystroke,
  word boundary, repeated letter, missed accent, Shift/case, mirrored key)
  plus "autre", each charged to the expected key. Strict mode holds the
  caret; "Clavier borgne" hides feedback until the end.
- Stats: WPM, accuracy, latency in ms, per-key score combining accuracy and
  delay, curves, weak-key reports, plateau detection.
- Adaptivity: per-key scores drive the next exercise; new keys enter via a
  three-rung ladder; mastered keys resist one bad session; spaced review.
  Two coaches, "Prélude" (no speed targets) and "Virtuose".
- Extras: metronome "tic-tac", pacer "Lièvre", posture reminders, enforced
  rests after heavy use, light/dark/system theme, text size, hideable
  keyboard and finger hints.
- Offline: installable PWA, local storage, export/import, optional free
  account for sync and duels. MIT licence, v5.8, by Éric Maeker; layouts from
  Kalamine and Unicode CLDR; corpora from KTouch.

### Duck Typist (Ergo-L)

URL <https://ergol.org/dactylo/>. Source: that page.

- Layouts grouped by language: English (Colemak, Dvorak, Qwerty, Sturdy...),
  French (Azerty, Bépo, Ergo-L), contributed French (Béopy, Kazerty...);
  "Émuler la disposition" toggle; geometry ISO, ANSI, 60 %, 1DF or "Aucun"
  (no keyboard drawing).
- Progression keybr-style: two new letters unlock after four "ducks"; a duck
  needs over 98 % accuracy at 20 WPM; more than two mistakes costs one. You
  can force the letter count by clicking a letter (useful on a new machine).
- Finger colours on the drawing; progress in the browser; credits
  x-keyboard, keyzen, keybr and Monkeytype word data. Open source on GitHub
  (licence not stated on the page, unverified).
- Ergo-L also offers an article on learning a layout
  (<https://ergol.org/articles/apprendre_a_taper/>) and a layout analyser
  (<https://ergol.org/stats/>) (<https://ergol.org/>).

### Dactylotest and Bépodactyl

URLs <https://tazzon.free.fr/dactylotest/> and
<https://tazzon.free.fr/dactylotest/bepodactyl/>. The site returned HTTP 503
on the research date; description from the bépo wiki
(<https://bepo.fr/wiki/Apprentissage>): classic exercises, a trigram method,
a full typing test and a Chrome/ChromeOS extension; Bépodactyl provides bépo
learning exercises. Bépoète's lessons are based on Dactylotest. Other
details unverified.

### Optimot

No dedicated Optimot trainer was found by a web search on the research
date (search not exhaustive, unverified). Optimot is served by Bépoète
(emulation, its own text defaults and a Discord feedback link in the
lesson page), Keybr (`FR_OPTIMOT_ERGO`) and Monkeytype (`optimot`)
(sources above).

### bépo wiki list

The bépo wiki (<https://bepo.fr/wiki/Apprentissage>) also lists Klavaro,
KTouch, Tipp10, TypeFaster, Amphetype, Tap'Touche (paid, any layout but
optimised for AZERTY), Lecturel, 10FastFingers (French mostly verbs),
Typing Test HQ (formerly Key Hero), Dvorak.nl (French exercises), the
hi-games Java applet comparing layouts by finger distance, and the
Epistory game (supports bépo).

## Per-tool notes

Each note: URL; layouts; languages; exercises; errors; stats; adaptivity;
design and accessibility; offline and pricing. Scores are in the summary.

### Monkeytype

<https://monkeytype.com>; GPL-3.0
(<https://github.com/monkeytypegame/monkeytype>).

- Layouts: about 240 layouts including `ergopti`, `ergol`, `optimot`,
  `bepo`, `azerty_AFNOR` (layout schema link above). A `layout` setting
  emulates the chosen layout from physical keys; a keymap can show it
  (`keymapMode`, `keymapStyle` staggered/matrix/split, `keymapLegendStyle`,
  `keymapSize`). Funbox "layoutfluid" rotates layouts (`customLayoutfluid`).
  No user import of an arbitrary layout file (unverified).
- Languages: many, French as `french`, `french_1k`, `french_2k`,
  `french_10k`, `french_600k`, `french_bitoduc`; `customPolyglot` mixes
  languages (<https://raw.githubusercontent.com/monkeytypegame/monkeytype/master/packages/schemas/src/languages.ts>).
- Exercises: time, words, quote (length buckets), zen, custom text, with
  punctuation and numbers toggles; funbox modifiers; code languages.
- Error handling and options (default config,
  <https://raw.githubusercontent.com/monkeytypegame/monkeytype/master/frontend/src/ts/constants/default-config.ts>):
  `stopOnError` off/letter/word, `confidenceMode` off/on/max (Backspace
  limits), `freedomMode`, `strictSpace`, `difficulty` normal/expert/master,
  `blindMode`, `indicateTypos` off/below/replace, `hideExtraLetters`,
  `lazyMode` (accents not required), `oppositeShiftMode`, `minWpm`,
  `minAcc`, `minBurst` (fail the test below a threshold), `quickRestart`
  (Esc/Tab/Enter), `quickEnd`.
- Display: `smoothCaret` speeds, `caretStyle` (default, block, outline,
  underline, novelty), `paceCaret` (average, PB, last, custom, daily),
  `highlightMode` letter/word/next words, `typedEffect` keep/hide/fade/dots,
  `tapeMode`, `showAllLines`, `fontSize`, `fontFamily`, `maxLineWidth`,
  `flipTestColors`, `colorfulMode`, `timerStyle`, live speed/acc/burst
  styles, `capsLockWarning`, `showOutOfFocusWarning`, `typingSpeedUnit`
  wpm/cpm/wps/cps/wph, dozens of themes, custom theme and background,
  auto light/dark.
- Sounds: `playSoundOnClick` with 13+ sound sets, `playSoundOnError`,
  `soundVolume`, `playTimeWarning` (exact set names unverified).
- Stats: WPM, raw, accuracy, consistency, per-second chart, burst heatmap
  (`burstHeatmap`), account history charts, PBs, leaderboards.
- Adaptivity: none built in (no weak-key generation); word filters only.
- Accessibility: keyboard-first command line (Esc/Ctrl+Shift+P), themes with
  high contrast; screen-reader support limited (unverified).
- Offline: works once loaded without an account; self-hostable.

### Keybr

<https://www.keybr.com>; AGPL-3.0, self-hostable with Docker
(<https://github.com/aradzie/keybr.com>).

- Layouts: ~100, including `FR_BEPO`, `FR_ERGO_L`, `FR_OPTIMOT_ERGO`,
  `FR_ERGLACE`, `FR_ERGOPTI`, Colemak-DH variants, Neo, Bone, Graphite...
  (layout file link above). Emulates the selected layout; guide for adding a
  keyboard; geometry choices.
- Languages: 30+ including French
  (<https://raw.githubusercontent.com/aradzie/keybr.com/master/packages/keybr-keyboard/lib/language.ts>).
- Exercises: adaptive guided lessons (pseudo-words from a language model),
  word lists, books, custom text, numbers, typing test, multiplayer.
- Errors: `stopOnError` (default on), `forgiveErrors` (default on),
  `spaceSkipsWords`; caret shape and caret movement style; whitespace style
  (<https://raw.githubusercontent.com/aradzie/keybr.com/master/packages/keybr-textinput/lib/settings.ts>).
- Sounds: none / errors only / keys only / all, volume, themes "Default",
  "Mechanical 1/2", "Typewriter 1/2"
  (<https://raw.githubusercontent.com/aradzie/keybr.com/master/packages/keybr-textinput-sounds/lib/settings.ts>).
- Stats: per-key speed and confidence, learning curves per key, key
  frequency heatmap, daily calendar, progress graphs (project README).
- Adaptivity: best in class; starts with the most frequent letters, adds a
  letter when all current ones reach a target speed, focuses the weakest.
- Weakness: pseudo-words feel unnatural; rare keys unrealistic (DreymaR,
  <https://dreymar.colemak.org/training.html>).

### TypingClub and EdClub

<https://www.typingclub.com>, school version <https://www.edclub.com>.

- QWERTY plus Dvorak, Colemak and some national layouts and languages
  including French (<https://www.typingclub.com/dactylographie>); relies on
  the OS layout (no emulation, unverified).
- 600+ gamified lessons with videos, stars, badges, games; strong teacher
  dashboards; free with ads, school plans paid.
- Accessibility: has options for visually impaired learners with audio
  narration (unverified detail). Online only, account to save
  (<https://outilstice.com/meilleurs-outils-pour-apprendre-a-taper-au-clavier/>).

### Typing.com and Nitro Type

<https://www.typing.com>, <https://www.nitrotype.com>.

- Beginner-to-advanced lessons, tests, games, digital-literacy and coding
  modules; free with ads, ad-free paid; strong K-12 teacher tools.
- Publishes accessibility accommodations (screen-reader, contrast,
  dyslexia-friendly options; unverified details). Nitro Type is the
  car-racing multiplayer game of the same publisher. QWERTY-centred.

### Tipp10

<https://www.tipp10.com>; GPL-2.0, Windows/macOS/Linux, also web
(<https://tipp10.com/en/features>, <https://flathub.org/en/apps/com.gitlab.tipp10.tipp10>).

- Lessons react to errors by repeating mistyped characters more often;
  error rate per character and per finger; virtual keyboard with finger
  hints; open lessons and own lessons; configurable duration and error
  behaviour (<https://www.linuxlinks.com/tipp10-touch-typing-tutor/>).
- Layout set limited to national layouts (French AZERTY available;
  alternative layouts unverified).

### KTouch

<https://apps.kde.org/ktouch/>; GPL, Linux (KDE).

- Course editor and keyboard layout editor; ships many courses including
  French and bépo (bépo wiki page <https://bepo.fr/wiki/Ktouch>, unverified
  current state). Relies on the OS layout (no emulation).
- Per-lesson accuracy and speed charts, lesson unlock thresholds. Legatino
  reuses KTouch corpora (Legatino page above).

### Klavaro

<https://klavaro.sourceforge.io>; GPL, Linux/Windows.

- Courses "Introduction", "Basic course", "Adaptability", "Speed",
  "Fluidity"; custom keyboard layout editor; multilingual; progress charts
  (unverified detail; listed on <https://bepo.fr/wiki/Apprentissage>).

### Amphetype

<https://gitlab.com/franksh/amphetype>; GPL-3.0, Python/Qt, offline.

- Type-reading of Project Gutenberg books; detailed stats per word, trigram
  and key; generates lessons from your slowest/most-missed words and
  n-grams; very configurable, dated UI
  (<https://dreymar.colemak.org/training.html>, <https://bepo.fr/wiki/Apprentissage>).

### gtypist

<https://www.gnu.org/software/gtypist/>; GPL-3.0, terminal.

- Classic drill/speed-test lessons, several languages and Dvorak/Colemak
  lesson files; script format for custom lessons; "fixed errors" vs
  continue modes. Terminal UI works with screen readers in principle
  (unverified).

### ttyper

<https://github.com/max-niederman/ttyper>; MIT, Rust terminal app.

- Random words from bundled word lists in several languages, custom text,
  WPM/accuracy results, per-key miss summary (unverified detail).

### Klavaro, KTouch and Tipp10 compared

All three are mature desktop tutors that rely on the OS layout. They show
that a course editor and per-finger error rates are table stakes for
open-source tutors.

### ngram-type

<https://ranelpadon.github.io/ngram-type/>; source
<https://github.com/ranelpadon/ngram-type>.

- Drills top bigrams, trigrams, tetragrams or words, or custom data; you set
  minimum WPM and accuracy to pass, "Combination" (items per lesson) and
  "Repetition"; rounds reshuffle. English-centred; Colemak-DH oriented;
  licence not shown on the page (unverified).

### Keyzen and Keyzen-Colemak-DH

<https://ranelpadon.github.io/keyzen-colemak-dh/>. Letter-by-letter
progressive unlock, minimal full-screen "mindful" mode
(<https://dreymar.colemak.org/training.html>). Open source.

### Colemak Club and Colemak Camp

<https://gnusenpai.github.io/colemakclub/>, <https://colemakcamp.github.io>.

- Colemak Club: successor to Colemak Academy, levels that introduce a few
  keys at a time, Colemak, Colemak-DH, Tarmak steps, ANSI/ISO/ortho
  geometry, layout emulation from physical keys
  (<https://github.com/xuatz/colemakclub>,
  <https://dreymar.colemak.org/training.html>).
- Colemak Camp: Tarmak(-DH) or Colemak(-DH) as target. The Tarmak idea
  (move only a few keys per step from QWERTY) is documented at
  <https://dreymar.colemak.org/tarmak-intro.html>.

### Typecelerate, TypingGym, Burst-Type

<https://typecelerate.com>, <https://www.typinggym.com>,
<https://www.burst-type.pro>. Typecelerate tests you and then drills your
weak n-grams; TypingGym auto-adjusts difficulty; Burst-Type trains bursts on
common words (<https://dreymar.colemak.org/training.html>). English-centred,
online.

### TypingMaster

<https://www.typingmaster.com>; Windows, free and Pro.

- Adaptive "review" exercises built from your weak keys, games, and the
  "Typing Meter" widget that measures real-world typing outside the app
  (unverified current availability). QWERTY plus a few national layouts.

### Typingbolt

<https://typingbolt.com>; macOS app, paid (unverified).

- Adaptive drills on weak keys and n-grams, offline, polished native UI
  (unverified details).

### RapidTyping

<https://rapidtyping.com>; Windows, free, portable.

- Many national layouts, lesson editor, teacher edition, statistics,
  themes (unverified details).

### Typesy and KAZ

<https://www.typesy.com>, <https://www.kaz-type.com>. Paid commercial
courses: Typesy (adaptive, video lessons, school dashboards), KAZ ("learn in
90 minutes" phrase-based method). QWERTY-centred (unverified details).

### Typing Study, Sense-Lang, The Typing Cat

<https://www.typingstudy.com>, <https://sense-lang.org>,
<https://thetypingcat.com>. Free web courses with many national layouts and
UI languages; Sense-Lang has Colemak lessons but no Colemak-DH; The Typing
Cat is a friendly themed tutor (<https://dreymar.colemak.org/training.html>).
Rely on the OS layout.

### 10FastFingers

<https://10fastfingers.com>. One-minute tests on top-200/1000 words in many
languages including French (mostly verbs per the bépo wiki), advanced mode,
custom tests, competitions; ads; account for history
(<https://bepo.fr/wiki/Apprentissage>).

### TypeRacer, TypeGG, Keymash

<https://play.typeracer.com>, <https://typegg.io>, <https://keymash.io>.
Multiplayer races on quotes; TypeRacer has an "Instant Death" accuracy mode
(<https://dreymar.colemak.org/training.html>). Online only.

### Ratatype

<https://www.ratatype.com>. Free course with daily goal, tests,
certificates, multiplayer; premium paid
(<https://www.blogdumoderateur.com/ratatype-tester-ameliorer-vitesse-frappe-clavier/>).

### Key Hero / Typing Test HQ

<https://www.keyhero.com>. Realistic text tests with speed graph and
averages; French test available (<https://bepo.fr/wiki/Apprentissage>,
<https://dreymar.colemak.org/training.html>).

### typing.io and SpeedCoder

<https://typing.io>, <https://www.speedcoder.net>. Typing real source code;
typing.io auto-indents and reports per-key stats; paid tiers (unverified).

### TypeLit.io, EnterTrained, bType, CopyType

<https://www.typelit.io>: 80+ public-domain classics in nine languages
including French, chapter by chapter, live WPM, 200+ ranks, import of own
texts for subscribers (<https://www.typelit.io/>).
<https://entertrained.app>: polished book typing. <https://btype.io>:
multilingual type-reading. <https://github.com/ProfXwing/copytype>: offline
e-book typing with a Monkeytype-like UI
(<https://dreymar.colemak.org/training.html>).

### typings.gg and Nonsense

<https://typings.gg>, <https://callumoakley.net/nonsense/>. Minimal tests;
Nonsense draws words by Zipf's law (<https://dreymar.colemak.org/training.html>).

### Typ.io

<https://typ.io>. Listed in the brief; could not be identified as a current
typing trainer on the research date (unverified).

### AgileFingers, Dactylocours, Tap'Touche, Tapotons, Tyyp

French-market tutors. AgileFingers <https://agilefingers.com>: free, French
UI, class tracking with an account. Dactylocours: browser course with French
and Belgian AZERTY and BÉPO built in
(<https://www.lafabriquedunet.fr/logiciels/productivite/logiciel-de-dactylographie>).
Tap'Touche <https://www.taptouche.com>: paid (about 30 €/year), detailed
course. Tapotons and Tyyp: paid AZERTY school products
(<https://outilstice.com/meilleurs-outils-pour-apprendre-a-taper-au-clavier/>).

### Lecturel

<https://www.lecturel.com/clavier/mots-par-minute.php>. French speed and
accuracy test with hard texts and a numeric keypad test
(<https://bepo.fr/wiki/Apprentissage>).

### Games: ZType, Epistory, Fort Dactylo

<https://zty.pe> (shooter), <https://epistorygame.com> (paid adventure game,
supports bépo per <https://bepo.fr/wiki/Apprentissage>), Fort Dactylo (free
French game detecting AZERTY/QWERTY/QWERTZ,
<https://outilstice.com/meilleurs-outils-pour-apprendre-a-taper-au-clavier/>).

### Cyanophage layout playground

<https://cyanophage.github.io>. Layout analyser (SFB, effort, rolls,
per-finger usage, hard words) with an editable playground per layout
(<https://cyanophage.github.io/>); a typing mode in the playground is
unverified. Shows how to present layout metrics next to training.

### Mobile apps

Native mobile typing tutors (TypingMaster mobile, "Typing Master"-style
apps, TapTyping on iOS) target touch keyboards or Bluetooth QWERTY; none
found that emulates alternative layouts (unverified). Web trainers on
mobile mostly fail with soft keyboards because `KeyboardEvent.code` is
empty or unreliable there; a hardware keyboard on a tablet works.

## Gap analysis against Ergotype today

| Area              | Ergotype now                                                                    | Best competitors                                                         | Gap                                                               |
| ----------------- | ------------------------------------------------------------------------------- | ------------------------------------------------------------------------ | ----------------------------------------------------------------- |
| Layout choice     | ~800 layouts + import, emulation from `code`, "system already uses this layout" | Monkeytype ~240, Keybr ~100 (both include Ergopti), Bépoète KLE geometry | We lead on breadth; lag on physical geometry (ortho, split, KLE). |
| French typography | French corpus                                                                   | Bépoète's six text options per layout                                    | Missing: per-option typography normalisation.                     |
| Drills            | rows, hands, finger, bigrams, top words, public-domain texts                    | Legatino 35 steps, Bépoète trigrams/quotes/code/custom set               | Missing: trigrams, custom letter-set generator, quotes by length. |
| Adaptivity        | none                                                                            | Keybr, Legatino, Tipp10, Amphetype                                       | Missing: weak-key and weak-n-gram drills, unlock ladder.          |
| Error modes       | strict, insert                                                                  | Monkeytype stop letter/word, confidence, Bépoète backspace modes         | Missing: word-level stop, Backspace policy, blind mode.           |
| Stats             | live/final WPM, raw, accuracy, errors, time, per-char errors table              | Keybr per-key curves, Monkeytype burst heatmap, Legatino latency         | Missing: per-key heatmap on the keyboard, history, latency.       |
| Feedback          | next key and finger                                                             | Pace/ghost caret, metronome, sounds                                      | Missing: sounds, ghost caret, metronome.                          |
| Accessibility     | AAA target, 21 locales                                                          | Typing.com/TypingClub accommodations                                     | Possible lead if delivered; nobody else claims AAA.               |
| Data              | —                                                                               | Bépoète/Legatino local export/import                                     | Missing: local history and export.                                |

## Best ideas to take

Take the features and their reasoning; never copy any look, asset, sound
file, text or code.

1. **Typography options per layout** (Bépoète): six toggles that normalise
   `’`, accented capitals, `œ/æ`, `« »`, `…`, no-break spaces (U+00A0 and
   U+202F), with defaults chosen from what the selected layout can type. For
   us, derive the default from the layout data itself: if the layout cannot
   produce U+202F, default the option off.
2. **Ignore case / ignore accents** (Monkeytype `lazyMode`): accept the base
   letter for accented letters; we should add an explicit ignore-case
   toggle, which no reviewed tool exposes cleanly.
3. **Keystroke sounds with themes and volume, off by default** (Keybr:
   errors only / keys only / all; Bépoète; Monkeytype). Record or license
   our own sounds.
4. **Smooth caret on/off and caret shape** (Bépoète, Monkeytype, Keybr),
   honouring `prefers-reduced-motion`.
5. **Visible space marker** none/dot/underline (Bépoète, Keybr whitespace
   style), essential to see no-break spaces.
6. **Per-key heatmap on the keyboard drawing** from our existing
   errors-per-character table plus per-key latency (Keybr, Monkeytype).
7. **Adaptive weakest-key drill** (Keybr, Legatino, Tipp10): weight
   characters and bigrams by error rate and latency; one-click "train my
   weak keys" after each session, plus "replay my mistyped words"
   (Bépoète).
8. **Letter unlock ladder** for a new layout (Keybr, Duck Typist, Colemak
   Club, Legatino): start with the home row's most frequent letters, unlock
   the next when speed and accuracy thresholds hold; allow forcing the
   count.
9. **Custom letter-set generator** (Bépoète "Personnalisé"): real words
   made only of chosen letters from our corpus.
10. **Ghost/pace caret and metronome** (Bépoète, Monkeytype, Legatino
    "Lièvre"): train regularity at a target speed.
11. **Error taxonomy** (Legatino): neighbour key, early key, word boundary,
    missed accent, Shift, mirrored hand. Cheap to compute from our layout
    model and very useful for alternative-layout learners.
12. **Backspace policy** (Bépoète: char / word / none; Monkeytype
    confidence mode) and **word-level stop on error**.
13. **Thresholds to pass** (ngram-type, Monkeytype `minWpm`/`minAcc`).
14. **Transitional layouts** (Tarmak): for heavy migrations, learn in steps.
    With our layout library we could generate intermediate layouts.
15. **Character table and printable cheat sheet** (Bépoète): every
    character with its Unicode name and how to type it on the chosen layout.
16. **Local history with export/import JSON/CSV** (Bépoète, Legatino); no
    account needed.
17. **Wellbeing** (Legatino): rest reminders after long sessions.
18. **Do not** ship `user-scalable=no` (Bépoète), pseudo-word-only drills
    (Keybr criticism), or ads.

## Prioritized backlog

### P0: cheap and high value (apply to the first version now)

These reuse data we already have (layout model, corpus, errors table) and
each is roughly a day or less.

| Item                                                                                   | Inspired by                  | Note                                                                               |
| -------------------------------------------------------------------------------------- | ---------------------------- | ---------------------------------------------------------------------------------- |
| Sounds on/off, themes (soft click, typewriter, mechanical), volume, "errors only" mode | Keybr, Bépoète, Monkeytype   | Off by default; own or CC0 sounds; respect a reduced-motion/quiet preference.      |
| Ignore case toggle                                                                     | gap in all tools             | Compare with `toLocaleLowerCase('fr')`; count separately in stats.                 |
| Ignore accents toggle                                                                  | Monkeytype `lazyMode`        | Compare NFD base letters; keep `œ/æ` under the ligature option.                    |
| Treat no-break spaces (U+00A0, U+202F) as space                                        | Bépoète "Espaces insécables" | Default from layout capability.                                                    |
| Typographic apostrophe, `« »`, `…`, accented capitals, ligatures toggles               | Bépoète                      | One text-normalisation pipeline, one source of defaults.                           |
| Visible space marker (none/dot/underline)                                              | Bépoète, Keybr               | Distinguish no-break space visually.                                               |
| Smooth caret on/off and caret shape                                                    | Bépoète, Monkeytype          | Off when `prefers-reduced-motion`.                                                 |
| Hide live speed; hide keyboard; font size                                              | Bépoète, Legatino            | Reduces anxiety; helps low vision.                                                 |
| Per-key heatmap on the keyboard drawing                                                | Keybr, Monkeytype            | From the existing errors-per-character table; add a text table equivalent for AAA. |
| "Replay my mistyped words" after a session                                             | Bépoète                      | Uses session data only.                                                            |
| Adaptive weakest-key drill (first version)                                             | Keybr, Tipp10                | Weight words from the corpus by containing the worst-scoring keys.                 |
| Backspace policy: char / word / disabled                                               | Bépoète                      | Fits our insert mode.                                                              |
| Restart shortcut (Esc or Tab) and pause                                                | Monkeytype, Bépoète          | Document it; avoid trapping focus.                                                 |

### P1: medium cost, high value

| Item                                                                         | Inspired by                   |
| ---------------------------------------------------------------------------- | ----------------------------- |
| Letter unlock ladder with speed/accuracy thresholds and manual override      | Keybr, Duck Typist, Legatino  |
| Per-key latency and confidence; history charts; local export/import JSON/CSV | Keybr, Bépoète, Legatino      |
| Error taxonomy (neighbour, mirrored, Shift, accent, early, boundary)         | Legatino                      |
| Trigram and custom letter-set word drills                                    | Bépoète, ngram-type           |
| Ghost/pace caret and metronome with accent beat                              | Bépoète, Monkeytype, Legatino |
| Pass thresholds (min WPM, min accuracy) for drills                           | ngram-type, Monkeytype        |
| Blind/obfuscation mode                                                       | Bépoète, Monkeytype           |
| Keyboard geometry presets (ISO, ANSI, ortho, split, KLE import)              | Bépoète, Duck Typist          |
| Quotes/texts by length bucket and favourites                                 | Bépoète, Monkeytype           |
| Weighted multi-language mix (already planned)                                | Monkeytype `customPolyglot`   |

### P2: larger or lower priority

| Item                                                                        | Inspired by                              |
| --------------------------------------------------------------------------- | ---------------------------------------- |
| Spaced repetition of mastered keys; plateau detection; coach profiles       | Legatino                                 |
| Transitional (Tarmak-style) intermediate layouts generated from our library | Tarmak, Colemak Club                     |
| Character table with Unicode names and printable cheat sheet                | Bépoète                                  |
| Code typing mode                                                            | Bépoète, typing.io                       |
| Book mode with chapter progress                                             | TypeLit, Amphetype                       |
| Daily goal, streaks, light badges                                           | Bépoète, Ratatype                        |
| Rest reminders                                                              | Legatino                                 |
| PWA offline install                                                         | Legatino                                 |
| Multiplayer or races                                                        | TypeRacer, Keybr (low fit for our goals) |

### Recommended for the first version

Apply now, in this order: (1) one text-normalisation pipeline with toggles
for ignore case, ignore accents, no-break space as space, typographic
apostrophe, French quotes, ellipsis, accented capitals and ligatures, with
defaults derived from the selected layout; (2) visible space marker;
(3) sounds off by default with two or three themes, volume and an
errors-only mode; (4) smooth caret toggle and caret shape, honouring
reduced motion; (5) hide speed, hide keyboard, font size; (6) per-key
heatmap on the keyboard drawing with a table alternative; (7) "replay
mistyped words" and a first weakest-key drill; (8) Backspace policy and a
restart shortcut. Each is cheap, testable in isolation and closes a gap
that Bépoète, Keybr or Monkeytype users will notice.

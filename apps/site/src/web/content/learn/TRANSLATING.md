<!-- apps/site/src/web/content/learn/TRANSLATING.md -->

# Translating the Learn content into French

A French page says what its English page says, as a French writer would have
written it. `npm run test:site-learn-content` checks what a machine can: links,
figures, quotations, typography, and that no English word changed since.

## The file

- Same path under `fr/`, same `type` and `slug`, `locale: fr`.
- Only the words: `title`, `summary`, `description`, `keywords`, and for a term
  `term` and `aliases`. Sources, dates, relations, `category`, `pages`
  and `demo` come from the English page: never copy them.
- `translates`: the print of the English words. The gate gives the right one;
  write it after reading the English page again, never before.
- `translates: none`: an article written for French readers instead of translated, with
  its own measures and examples. It then carries its own sources, dates and relations, and
  the voice, the typography and the length of sentences below still hold.
- `aliases`: the names a French reader may meet or search, French ones first,
  then the English name and its abbreviation (`SFB`).
- `keywords`: what a French person types in a search engine, not a translation
  of the English list.
- `title` at most 65 characters, `summary` 320, `description` 50 to 160.

## Voice

- Address nobody (maintainer, 2026-12-23): no « vous », « tu », « votre », « vos »
  and no imperative. The privacy, contact and licenses pages keep « vous »: when a
  page speaks of a person's rights, naming that person is clearer (maintainer,
  2026-12-23). `test-site-design.cjs` names these exceptions.
- Write whole, natural sentences that flow when read aloud, never telegraphic
  ones. The maintainer's example: « Taper « rdv » fait apparaître « rendez-vous ». »,
  and not « Taper « rdv » puis une espace : « rendez-vous » apparaît ».
- The ways to do it, all as freely: an infinitive as the subject (« Taper… fait… »,
  « Maintenir la touche donne… »), a gerund (« En tapant… »), a real subject (« Le
  programme remplace… », « Un appui long donne… »), « il suffit de… », « pour…, le
  plus simple est de… ». An infinitive that commands is for the steps of a list and
  for buttons. « On » is welcome now and then.
- Say the idea as a French writer would, never word for word. Join the short
  English sentences with « donc », « car », « mais », a relative; drop a detail that
  weighs the sentence down and changes no fact (« puis une espace » where it does
  not matter).
- At most 29 words in a sentence, marks of quotations included: past that, make it
  two. French is longer than English, so an English sentence often gives two.
- Read each paragraph aloud before keeping it.
- « Nous » for the project, « je » only where the English says "I".
- Common words, and sentences of an easy length. Prefer a verb to a noun and the active to the passive.
- No « il est important de noter », no « en effet » by habit, no
  « permettre de » where a plain verb does.
- Several of the articles on Ergopti retell the project's first French pages
  (`apps/site/src/web/routes/ergopti/informations/` at commit e258df37b1): take their words and
  examples again when they say the same thing, without their mistakes.
- An example that depends on English (`brb`, "other") becomes a French one that
  shows the same thing, unless it comes from a source or from a measure.

## Facts

- Never change a figure, a name, a date, a source or how sure a claim is:
  « may » is « peut », "suggests" is « laisse penser ».
- A figure in digits stays in digits, a number in words stays in words.
- Nothing added, nothing left out, no opinion.

## Quotations

- A quotation is translated, faithfully, with its original right after the closing
  guillemet: « un roulement rapide »{en: a fast roll}. The site marks it « traduit
  de l’anglais » and lists the originals at the end of the page. The original is
  copied from the English page to the letter; the period of the French sentence
  comes after the brace, unless the quotation has its own.
- When the English page translates a French sentence, give the French original of
  the source, copied from its page or from this repository, followed by {fr: the English words of our
  English page}, which shows nothing. The same mark follows words of our own that
  the English sets in quotation marks: nobody is quoted there.
- An English word used as a word is marked too: <span lang="en">snippet</span>.
  A name (AutoHotkey, Permissive Hold, Angle Mod) and `code` are not.

## Typography

- ’ in words, « » around quotations, … as one character, – never as a hyphen.
- A plain space before : ; ! ? » % and after « : the site makes it unbreakable.
  « 1 500 », « 4,99 $ », « 200 ms ».
- Accents on capitals (É, À). Months and languages in lower case.
- Headings in sentence case; second-level ones are questions when the English title is one. None
  repeats the page title: say what the section adds (« Que fait un hotstring ? »).

## One word per idea

| English                       | French                                                                                                          |
| ----------------------------- | --------------------------------------------------------------------------------------------------------------- |
| layout                        | disposition (de clavier) ; names of ours are feminine: Ergopti est conçue                                       |
| hotstring                     | un hotstring, des hotstrings (the rule); abréviation (what is typed)                                            |
| expansion, expanded text      | développement ; texte développé                                                                                 |
| text expander                 | logiciel d’abréviations                                                                                         |
| snippet                       | extrait                                                                                                         |
| trigger character             | caractère déclencheur ; ending character: caractère de fin                                                      |
| to fire                       | se déclencher                                                                                                   |
| autocorrection                | autocorrection                                                                                                  |
| magic key, repeat key         | touche magique ; touche de répétition                                                                           |
| tap-hold, dual-role key       | tap-hold, touche tap-hold ; at its first use on a page, say « un appui bref et un appui long font deux choses » |
| tap, hold                     | appui bref, appui long ; to hold: maintenir                                                                     |
| mod-tap, layer-tap            | mod-tap, layer-tap (names), explained once                                                                      |
| tapping term                  | délai d’appui                                                                                                   |
| home-row mods                 | modificateurs sur la rangée de repos (home-row mods, once)                                                      |
| one-shot, sticky key          | touche rémanente                                                                                                |
| modifier                      | modificateur, touche de modification                                                                            |
| layer                         | couche ; base layer: couche de base                                                                             |
| combo, chord                  | combinaison de touches                                                                                          |
| dead key                      | touche morte                                                                                                    |
| to remap, remapper            | remapper, remappage ; outil de remappage                                                                        |
| driver                        | pilote                                                                                                          |
| firmware                      | micrologiciel                                                                                                   |
| home row, home position       | rangée de repos ; position de repos                                                                             |
| top, bottom, number row       | rangée du haut, du bas, des chiffres                                                                            |
| bigram, trigram, n-gram       | bigramme, trigramme, n-gramme ; skipgram: skipgramme                                                            |
| same-finger bigram (SFB)      | bigramme de même doigt (SFB)                                                                                    |
| same-finger skipgram (SFS)    | skipgramme de même doigt (SFS)                                                                                  |
| roll, inward, outward         | roulement, vers l’intérieur, vers l’extérieur                                                                   |
| redirect, bad redirect        | redirection, mauvaise redirection                                                                               |
| scissor, half scissor         | ciseau, demi-ciseau                                                                                             |
| lateral stretch               | extension latérale                                                                                              |
| alternation                   | alternance des mains                                                                                            |
| finger load, travel           | charge des doigts ; trajet, distance parcourue                                                                  |
| pinky, ring, middle, index    | auriculaire, annulaire, majeur, index ; thumb: pouce                                                            |
| score, weight                 | note (score of a tool: score) ; poids                                                                           |
| effort model                  | modèle d’effort                                                                                                 |
| analyser, optimiser           | analyseur, optimiseur                                                                                           |
| corpus                        | corpus                                                                                                          |
| keystroke, press              | frappe, appui ; to press: presser, appuyer sur                                                                  |
| touch typing                  | frappe à l’aveugle ; hunt and peck: frappe à deux doigts                                                        |
| typist                        | personne qui tape, or an impersonal turn                                                                        |
| accuracy, wpm                 | précision ; mots par minute (wpm)                                                                               |
| split, ortholinear            | clavier en deux parties ; clavier orthogonal (ortholinear, once)                                                |
| row stagger, columnar stagger | rangées décalées ; colonnes décalées                                                                            |
| thumb cluster                 | touches de pouce                                                                                                |
| open source                   | libre (its code only is public: code ouvert)                                                                    |
| Shift, Caps Lock, Enter       | Maj, Verr. Maj, Entrée ; Backspace: Retour arrière ; Space: Espace                                              |
| article                       | article ; a post of another site: billet ; entry of the glossary: page du glossaire                             |
| default                       | par défaut, d’origine                                                                                           |
| BÉPO                          | bépo in a sentence, « le bépo »                                                                                 |

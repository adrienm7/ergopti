---
type: post
slug: corpora-decide-layouts
locale: fr
translates: 'cb1064e7be41'
title: 'Le corpus fait le classement : quand le texte change les notes'
summary: La note d’une disposition se mesure sur un texte, le corpus. Quand il change, les chiffres changent, et parfois le classement aussi. Beaucoup de résultats publiés ne nomment aucun corpus, ou un corpus introuvable. Ergopti Lab fournit les siens avec leurs licences et montre un même classement sur plusieurs d’entre eux.
description: Pourquoi le texte mesuré change la note d’une disposition de clavier, quels corpus publiés se téléchargent, et un classement refait sur quatre corpus.
keywords:
  - corpus disposition de clavier
  - quel corpus pour comparer des dispositions de clavier
  - pourquoi les analyseurs de clavier donnent des résultats différents
  - corpus monkeyracer
  - corpus français disposition clavier
---

La note d’une disposition ne parle jamais de la disposition seule : elle dit
comment cette disposition tape un texte précis, que l’on appelle un
[corpus](term:corpus). Un roman, des articles de presse, des sous-titres de
films et des messages de discussion n’emploient pas les lettres de la même
façon. Une même disposition obtient donc des chiffres différents sur chacun, et
deux dispositions proches peuvent échanger leurs places. Ce billet regarde quels
textes se cachent derrière les chiffres publiés, puis un même classement mesuré
sur quatre corpus.

## Pourquoi le texte compte autant

Un analyseur ne regarde personne taper. Il compte les lettres, les paires et les
triplets d’un texte, c’est-à-dire ses [n-grammes](term:n-gram), puis il calcule
comment une disposition les taperait. Le billet sur [la mesure des
SFB](post:how-we-measure-sfb), ces paires de touches tapées par un même doigt,
en montre les étapes.

Tout ce qui change ces comptes change donc le résultat. La page des benchmarks
d’Ergopti en donne trois exemples français. Un corpus riche en dialogues
contient beaucoup de « je ». Un corpus plus soutenu contient plus de `z`, à
cause du vouvoiement. Un corpus qui parle de trains contient plus de `w`, à
cause du mot « wagon ». La page en tire la bonne conclusion : les résultats des
benchmarks montrent des tendances générales. Une disposition un peu meilleure
sur un corpus n’est pas meilleure d’autant en général.

## Les corpus derrière les chiffres publiés

Les auteurs de dispositions publient beaucoup de chiffres. Ils sont bien moins
nombreux à dire quel texte ils ont utilisé, et encore moins à le proposer en
téléchargement. Voici un petit tour d’horizon, d’après leurs propres pages :

| Disposition ou outil | Corpus indiqué                                                                                         | Peut-on l’obtenir ?                                     |
| -------------------- | ------------------------------------------------------------------------------------------------------ | ------------------------------------------------------- |
| Colemak              | aucun sur ses pages de statistiques                                                                    | non                                                     |
| Halmak               | « une série d’articles de divers médias en ligne »{en: a series of articles from various online media} | non : l’auteur ne pouvait pas les partager              |
| Workman              | des livres du projet Gutenberg, comme _Don Quichotte_                                                  | oui, mais les éditions exactes ne sont pas précisées    |
| genkey               | `shai-iweb`, réglé par défaut                                                                          | il est livré avec l’outil                               |
| Recurva              | le « corpus Shai »                                                                                     | le README ne dit pas où                                 |
| Gallium              | les listes de mots de Monkeytype, pour la réserve de son README                                        | ce sont les listes de Monkeytype, pas un fichier précis |

Les recherches menées pour ce billet ont montré la même chose pour la plupart
des dispositions étudiées. Pour retrouver un chiffre publié, il faut le même
outil, dans la même version, avec le même fichier de corpus et le même doigté.
La [liste de vérification pour lire un
README](post:reading-a-layout-readme-critically) en fait quatre questions.

## Mots rares et contractions : ce que des créateurs ont remarqué

Deux créateurs de la communauté AKL, celle des dispositions alternatives, ont
écrit noir sur blanc ce que leur corpus cachait.

**Gallium et les mots rares.** Le README de Gallium reconnaît une faiblesse :
elle « s’en sort particulièrement mal avec des mots beaucoup plus complexes,
comme ceux de la liste 450k de Monkeytype. Elle reste cependant correcte jusqu’à
10k »{en: does particularly poorly at much more complex words such as Monkeytype's 450k wordlist setting but
still does fine at 10k and below}. La faute revient aux paires tapées par un
même doigt : `HY`, `PY`, `PH` et `PF` « sont beaucoup plus courantes dans cette
liste de mots »{en: occur much more commonly in that wordlist}. Autrement dit,
une liste des 10 000 mots les plus courants et une liste de 450 000 mots
n’avantagent pas les mêmes dispositions. Pour qui écrit des textes techniques ou
spécialisés, la longue liste est peut-être plus proche de la réalité.

**Recurva et les autres corpus.** Dans le README de Recurva, le même créateur
revient sur la paire `IY`, choisie par Semimak. D’après lui, elle donne
des résultats encore meilleurs sur d’« autres corpus », comme les listes 10k et 450k de Monkeytype.
Il ajoute honnêtement que « l’intérêt pour un usage réel reste à
débattre »{en: relevance to real-world application is up for debate}.

**Semimak et les contractions.** Trois mois après la sortie de Semimak, semilin
est revenu sur des mots anglais comme <span lang="en">you’re</span>,
<span lang="en">you’ll</span> et <span lang="en">I’ll</span>. Dans ce bilan, ils
sont jugés « épouvantables », « parce qu’ils contiennent de mauvais SFB sur
l’annulaire gauche »{en: because they include bad SFBs on the left ring finger}. C’est ce
qui a mené à Semimak JQ, environ deux mois après l’original. Ce retour
d’expérience ne met pas en cause le corpus, mais la leçon est claire pour le
français. Les élisions comme `l'`, `d'` et `qu'` y sont partout, et l’apostrophe
doit donc faire partie des comptes.

## Les corpus d’Ergopti Lab

Le [comparateur d’Ergopti Lab](page:lab-compare) s’appuie sur des corpus
intégrés, dont la licence, la source et l’attribution sont consignées dans un
registre. Un texte absent de ce registre est refusé à la construction du site.
On y trouve notamment :

- **L’encyclopédie et la presse :** un million de phrases de Wikipédia et autant
  de presse, tirées de la Leipzig Corpora Collection, en français, en anglais et
  dans d’autres langues.
- **Les livres :** des romans du domaine public venus du projet Gutenberg et de
  Wikisource en français, chacun reconstruit à partir d’un fichier identifié par
  son empreinte.
- **La langue parlée :** les fréquences de mots des sous-titres du projet
  FrequencyWords, établi à partir d’OpenSubtitles.
- **Les phrases de tous les jours :** toutes les phrases des exports de Tatoeba.
- **Les listes de mots :** les 1-grammes de Google Books et les comptes de mots
  anglais de Peter Norvig.
- **Les discussions et le code :** des dialogues écrits, des SMS français et des
  fichiers JavaScript, Python et Rust.

Un détail compte dans les comparaisons. Une liste de mots se compte mot par
mot : ses paires restent donc à l’intérieur des mots. Un texte, lui, se compte
en continu, et ses paires passent aussi d’un mot au suivant. La page le rappelle
sous le choix du corpus.

Il est également possible de **mélanger** jusqu’à trois corpus, chacun avec son
poids. Chaque partie est ramenée à sa part d’un million de caractères, quelle
que soit sa taille. Un petit corpus de discussions n’est donc pas noyé par un
long roman. L’idée vient des mélanges de corpus du Playground du Layouts
Wiki.

## Un même classement sur quatre corpus

Voici cinq dispositions capables de taper le français, mesurées sur quatre
corpus français par notre analyseur, avec ses réglages par défaut et un clavier
ISO. La valeur est la **note**, un indice où QWERTY vaut 100 sur tous les
corpus : plus elle est haute, mieux c’est. Le billet sur [la note d’une
disposition dans Ergopti](post:how-ergopti-scores-a-layout) l’explique en
détail.

| Disposition | Wikipédia                                      | Presse                                    | Sous-titres (mots)                                | Phrases de Tatoeba                            |
| ----------- | ---------------------------------------------- | ----------------------------------------- | ------------------------------------------------- | --------------------------------------------- |
| AZERTY      | {{data:analysis.azerty.mark.fr_wikipedia_1m}}  | {{data:analysis.azerty.mark.fr_news_1m}}  | {{data:analysis.azerty.mark.fr_subtitles_words}}  | {{data:analysis.azerty.mark.fr_tatoeba_all}}  |
| Bépo        | {{data:analysis.bepo.mark.fr_wikipedia_1m}}    | {{data:analysis.bepo.mark.fr_news_1m}}    | {{data:analysis.bepo.mark.fr_subtitles_words}}    | {{data:analysis.bepo.mark.fr_tatoeba_all}}    |
| Optimot     | {{data:analysis.optimot.mark.fr_wikipedia_1m}} | {{data:analysis.optimot.mark.fr_news_1m}} | {{data:analysis.optimot.mark.fr_subtitles_words}} | {{data:analysis.optimot.mark.fr_tatoeba_all}} |
| Ergo-L      | {{data:analysis.ergol.mark.fr_wikipedia_1m}}   | {{data:analysis.ergol.mark.fr_news_1m}}   | {{data:analysis.ergol.mark.fr_subtitles_words}}   | {{data:analysis.ergol.mark.fr_tatoeba_all}}   |
| Ergopti     | {{data:analysis.ergopti.mark.fr_wikipedia_1m}} | {{data:analysis.ergopti.mark.fr_news_1m}} | {{data:analysis.ergopti.mark.fr_subtitles_words}} | {{data:analysis.ergopti.mark.fr_tatoeba_all}} |

Et voici la même chose pour cinq dispositions anglaises, sur les versions
anglaises de ces corpus :

| Disposition | Wikipédia                                         | Presse                                       | Sous-titres (mots)                                   | Phrases de Tatoeba                               |
| ----------- | ------------------------------------------------- | -------------------------------------------- | ---------------------------------------------------- | ------------------------------------------------ |
| QWERTY      | {{data:analysis.qwerty.mark.en_wikipedia_1m}}     | {{data:analysis.qwerty.mark.en_news_1m}}     | {{data:analysis.qwerty.mark.en_subtitles_words}}     | {{data:analysis.qwerty.mark.en_tatoeba_all}}     |
| Dvorak      | {{data:analysis.dvorak.mark.en_wikipedia_1m}}     | {{data:analysis.dvorak.mark.en_news_1m}}     | {{data:analysis.dvorak.mark.en_subtitles_words}}     | {{data:analysis.dvorak.mark.en_tatoeba_all}}     |
| Colemak     | {{data:analysis.colemak.mark.en_wikipedia_1m}}    | {{data:analysis.colemak.mark.en_news_1m}}    | {{data:analysis.colemak.mark.en_subtitles_words}}    | {{data:analysis.colemak.mark.en_tatoeba_all}}    |
| Colemak-DH  | {{data:analysis.colemak_dh.mark.en_wikipedia_1m}} | {{data:analysis.colemak_dh.mark.en_news_1m}} | {{data:analysis.colemak_dh.mark.en_subtitles_words}} | {{data:analysis.colemak_dh.mark.en_tatoeba_all}} |
| Workman     | {{data:analysis.workman.mark.en_wikipedia_1m}}    | {{data:analysis.workman.mark.en_news_1m}}    | {{data:analysis.workman.mark.en_subtitles_words}}    | {{data:analysis.workman.mark.en_tatoeba_all}}    |

Ces tableaux se lisent de plusieurs façons :

1. **De haut en bas, une colonne** classe les dispositions sur un type de texte.
2. **De gauche à droite, une ligne** montre à quel point une disposition dépend
   du texte. Par construction, la ligne de QWERTY vaut toujours 100.
3. **L’ordre compte autant que les valeurs.** Quand deux dispositions échangent
   leurs places d’une colonne à l’autre, le corpus en est la seule cause.
4. **La liste de mots appelle une réserve.** La colonne des sous-titres ne
   compte que les paires à l’intérieur des mots : ce n’est pas du texte continu.

Ces notes sont les nôtres. Elles ne se comparent pas aux chiffres d’un autre
analyseur, même sur un corpus du même nom. D’un outil à l’autre, on ne divise pas
par les mêmes totaux et on ne prend pas en compte les mêmes touches.

## Ce qu’il faut retenir

- Il n’y a pas de note sans corpus. Un chiffre qui ne nomme pas son texte est
  invérifiable.
- Le bon corpus ressemble à ce que l’on tape : de la prose, des discussions, du
  code ou un mélange.
- Entre deux bonnes dispositions, un petit écart tient souvent plus au texte
  qu’à la disposition.
- Les mots rares et les contractions peuvent cacher les points faibles d’une
  disposition, comme l’ont constaté les créateurs de Gallium et de Semimak.

La page des [benchmarks d’Ergopti](page:ergopti-benchmarks) montre où se situe
Ergopti sur les corpus intégrés, avec les mêmes réserves.

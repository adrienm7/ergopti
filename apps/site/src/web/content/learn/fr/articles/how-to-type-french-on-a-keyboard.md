---
type: article
slug: how-to-type-french-on-a-keyboard
locale: fr
translates: '980e6b8f280f'
title: Comment taper les accents français au clavier ?
summary: 'Sur un clavier AZERTY, é, è, à, ç et ù ont leur touche, et une touche morte ajoute ^ ou ¨. Mais É, Ç, œ et les guillemets « » sont difficiles à taper ou absents de l’ancienne disposition. Une touche morte, AltGr, une touche Compose ou une disposition conçue pour le français comblent ces manques.'
description: 'Taper é, è, ç, œ et « » sur Windows, macOS et Linux : touches mortes, AltGr, Compose, AZERTY de l’AFNOR et dispositions conçues pour le français.'
keywords:
  - é majuscule clavier
  - ç majuscule clavier
  - comment faire œ au clavier
  - guillemets français clavier
  - taper des accents sur un clavier qwerty
  - espace insécable clavier
  - accents sur les majuscules windows
  - accents clavier mac
  - touche compose linux
  - nouveau clavier azerty afnor
---

Le français a besoin d’une douzaine de lettres que l’anglais n’a pas : é, è, ê, à,
ç, ù, œ et leurs majuscules. S’y ajoutent les guillemets « » et une espace un peu
particulière. Sur un clavier AZERTY français, les minuscules accentuées courantes
ont leur propre touche. Pour le reste, il faut passer par une touche morte, la
touche AltGr, une touche Compose ou une disposition conçue pour le français.

## Quelles touches tapent É, œ et « » ?

| Caractère | Mac, disposition « Français »   | Linux, variante « oss » | AZERTY AFNOR (Windows 11, Linux) | Ancien AZERTY sous Windows |
| --------- | ------------------------------- | ----------------------- | -------------------------------- | -------------------------- |
| É         | Verr. Maj, puis é               | AltGr + Maj + é         | AltGr + Maj + é                  | aucune                     |
| È         | Option + K, ou Verr. Maj puis è | AltGr + Maj + è         | AltGr + Maj + è                  | AltGr + è, puis Maj + E    |
| À         | Verr. Maj, puis à               | AltGr + Maj + à         | AltGr + Maj + à                  | AltGr + è, puis Maj + A    |
| Ç         | Option + ç                      | AltGr + Maj + ç         | AltGr + Maj + C                  | aucune                     |
| œ         | Option + O                      | AltGr + O               | AltGr + O                        | aucune                     |
| æ         | Option + A                      | AltGr + A               | AltGr + A                        | aucune                     |
| «         | Option + è                      | AltGr + W               | sa propre touche                 | aucune                     |
| »         | Option + Maj + è                | AltGr + X               | sa propre touche                 | aucune                     |

Chaque touche porte ici le nom imprimé sur ce clavier. « Aucune » veut dire que la disposition n’a pas de
touche pour ce caractère : les moyens décrits plus bas, ou un logiciel, prennent alors le relais.

## Quelles lettres accentuées trouve-t-on en français, et à quelle fréquence ?

Le français met des accents sur les voyelles et une cédille sous le c. Le é est de
loin la plus courante de ces lettres. Dans le corpus tiré de Wikipédia en français
qu’utilise l’analyseur d’Ergopti, voici leur part parmi tous les caractères :

| Caractère | Nom                          | Part des caractères                          |
| --------- | ---------------------------- | -------------------------------------------- |
| e         | e sans accent, pour comparer | {{data:corpus.fr_wikipedia_1m.char_share.e}} |
| é         | e accent aigu                | {{data:corpus.fr_wikipedia_1m.char_share.é}} |
| è         | e accent grave               | {{data:corpus.fr_wikipedia_1m.char_share.è}} |
| à         | a accent grave               | {{data:corpus.fr_wikipedia_1m.char_share.à}} |
| ê         | e accent circonflexe         | {{data:corpus.fr_wikipedia_1m.char_share.ê}} |
| ç         | c cédille                    | {{data:corpus.fr_wikipedia_1m.char_share.ç}} |
| œ         | e dans l’o                   | {{data:corpus.fr_wikipedia_1m.char_share.œ}} |

Ces valeurs viennent d’un [corpus](term:corpus), c’est-à-dire d’un grand échantillon
de textes réels, et changent donc un peu selon le genre de texte. La page sur la
[fréquence des caractères](term:character-frequency) explique comment on les compte.
L’essentiel tient en peu de mots : le é est assez fréquent pour mériter sa propre
touche. Le œ, bien que rare, figure dans des mots de tous les jours comme « œuf » et
« œuvre ».

## Comment taper les accents français sur un clavier QWERTY ?

Il existe quatre grands moyens, qui marchent avec n’importe quelle
[disposition de clavier](term:keyboard-layout), QWERTY compris.

1. **Une touche morte.** Une [touche morte](term:dead-key) n’écrit rien par
   elle-même, mais modifie la lettre suivante. On tape donc l’accent d’abord, la
   lettre ensuite : `^` puis `e` donne ê. Windows la décrit comme une touche
   « utilisée pour ajouter un signe diacritique au caractère produit par la frappe
   suivante »{en: used to add a diacritic to the character produced by the subsequent keystroke}.
2. **AltGr.** Sur beaucoup de claviers européens, [AltGr](term:altgr) est la touche
   Alt de droite. La maintenir donne accès à un troisième et à un quatrième
   caractère sur chaque touche : ce sont les [niveaux](term:shift-level) de la
   disposition.
3. **Une touche Compose.** Sur Linux, une [touche Compose](term:compose-key) ouvre
   une courte séquence. Avec la table standard, Compose puis `o` `e` donne œ,
   Compose `<` `<` donne `«`, et Compose `'` `E` donne É.
4. **Une autre disposition.** Une disposition conçue pour le français place ces
   caractères à portée de doigts, sans détour. Les dernières sections de cet article
   y sont consacrées.

::demo{name="dead-key-demo"}

Sur Windows, la disposition États-Unis-International et la disposition
multilingue standard canadienne ajoutent toutes deux des accents à une base QWERTY.
Le Canada a même sa propre norme nationale de clavier, CAN/CSA Z243.200-92, pour
l’anglais et le français. La disposition multilingue standard canadienne est fournie
avec Windows.

## Que manque-t-il à l’AZERTY classique ?

L’[AZERTY](term:azerty) français classique a des touches pour é, è, ç, à et ù, et
une touche morte pour ^ et ¨. Pourtant, en 2019, l’AFNOR, l’organisme français de
normalisation, a dressé la liste de ce qu’il ne permet toujours pas de taper
facilement. Son dossier de presse cite :

- **Les majuscules accentuées.** Sur Windows, une majuscule avec accent grave demande AltGr + 7,
  puis la lettre. Pour les majuscules avec accent aigu, comme É, le dossier ne voit
  « point de salut » : il n’y a aucun moyen. Sur Mac et Linux, Verr. Maj puis é donne É, mais la plupart des gens
  l’ignorent, note le dossier.
- **Le Ç majuscule.** Il « ne peut pas, lui non plus, être saisi en majuscule ». Une
  phrase qui commence par « Ça » est donc difficile à écrire correctement.
- **Les ligatures œ et æ**, ainsi que leurs majuscules Œ et Æ.
- **Les guillemets français « »**, absents, selon le dossier, de la plupart des
  claviers vendus en France.
- **L’espace insécable**, nécessaire avant ; : ! ? et à l’intérieur des « ».
- **Le Ÿ majuscule**, comme pour la ville de L’Haÿ-les-Roses.

Un autre manque est bien visible, même si le dossier ne le mentionne pas. La touche
apostrophe tape l’apostrophe droite des machines à écrire ' (U+0027), et non
l’apostrophe courbe ’ (U+2019) des textes imprimés en français.

Pour contourner ces manques, on compte sur la correction automatique des traitements de texte, qui
change « Etat » en « État ». Mais cette aide, rappelle l’AFNOR, n’existe pas dans la plupart des
autres logiciels.

## Que prévoit la norme AFNOR de 2019 ?

Le 2 avril 2019, l’AFNOR a publié la norme volontaire **NF Z71-300**,
« Dispositions de clavier bureautique français ». Le ministère de la Culture
l’avait demandée en 2015, par l’intermédiaire de sa délégation à la langue française
(DGLFLF). En 2017, une consultation publique a recueilli plus de 3 000 commentaires.
Des chercheurs de l’université Aalto ont aidé à placer les nouveaux caractères, à
partir de grands corpus de textes français.

La norme propose **deux dispositions**, qui permettent d’écrire les mêmes choses :

- **Un nouvel AZERTY** ([AZERTY AFNOR](term:afnor-azerty)). Les 26 lettres et les
  chiffres ne bougent pas, et l’AFNOR affirme que 93 % des positions connues sont
  conservées. Les changements déplacent certaines voyelles accentuées, la
  ponctuation, @, # et les symboles monétaires, et ajoutent les caractères manquants
  avec AltGr et des touches mortes.
- **Le bépo** ([bépo](term:bepo)), une disposition commencée en 2003. L’AFNOR la dit
  inspirée de la disposition anglaise [Dvorak](term:dvorak). La norme en retient une
  version améliorée, disponible sous licence libre.

Le mot « volontaire » a son importance : aucun fabricant n’est obligé de suivre la
norme, et les anciens claviers restent valables. Les logiciels, eux, la prennent de
mieux en mieux en charge. Windows 11 contient « Français (Standard, AZERTY) » et
« Français (Standard, BÉPO) », et xkeyboard-config, la base de dispositions de Linux,
propose <span lang="en">French (AZERTY, AFNOR)</span> et
<span lang="en">French (BEPO, AFNOR)</span>.

::demo{name="altgr-layer-demo"}

## Comment taper en français sur Windows, macOS et Linux ?

Les mêmes lettres sont accessibles sur les trois systèmes, mais chacun a ses
habitudes.

### Windows

La disposition s’ajoute dans **Paramètres > Heure et langue > Langue et région**, où
il suffit de choisir un clavier français. Le clavier classique s’appelle désormais
« Français (hérité, AZERTY) », <span lang="en">French (Legacy, AZERTY)</span> en
anglais. Windows 11 y ajoute les deux dispositions de l’AFNOR. AltGr est la touche
Alt de droite, et Windows la traite comme Ctrl + Alt.

### macOS

Dans **Réglages Système > Clavier > Saisie de texte > Modifier**, le bouton **+**
sert à ajouter une méthode de saisie française. La disposition française d’Apple
n’est pas celle des PC. La base de dispositions de Linux conserve d’ailleurs une
variante distincte, <span lang="en">French (Macintosh)</span>, où des signes comme !
et § ne sont pas sur les mêmes touches que sur PC. La touche Option joue le rôle
d’AltGr. Apple propose aussi un menu qui s’ouvre quand on maintient une lettre : avec
`e`, il donne le choix entre é, è, ê et ë. Enfin, des combinaisons avec Option servent
de touches mortes, que le Visualiseur de clavier met en évidence.

### Linux

La disposition française se choisit dans les réglages du clavier de l’environnement
de bureau. En coulisses, les dispositions viennent de [XKB](term:xkb) et du projet
xkeyboard-config. Ces mêmes réglages permettent de définir une touche Compose. D’après
le manuel Compose de X.Org, un fichier personnel `~/.XCompose` peut ajouter d’autres
séquences.

::demo{name="compose-key-demo"}

## Comment bien taper les guillemets et les espaces ?

La typographie française a ses propres règles pour les espaces autour de la
ponctuation.

- **Les guillemets** français sont « » ([guillemets](term:guillemets)), avec une
  espace insécable à l’intérieur de chacun : « comme ceci ».
- **Avant ; ! ?**, l’usage est de mettre une
  [espace fine insécable](term:narrow-no-break-space), U+202F en Unicode. Plus étroite
  qu’une espace normale, elle empêche toujours la ligne de se couper avant le signe.
- **Avant le signe :** certaines références typographiques françaises préfèrent une espace
  insécable normale (U+00A0).

Le dossier de presse de l’AFNOR rappelle à quoi servent ces espaces : elles évitent
qu’un « ? » ou un « ! » se retrouve seul au début de la ligne suivante. L’anglais ne
les utilise pas, et elles provoquent des erreurs dans du code, car un compilateur ne
les considère pas comme des espaces normales.

Ergopti s’en occupe dans la disposition elle-même. Avec Maj, les touches ; ! et ?
tapent une espace fine insécable avant le signe, et le : est précédé d’une espace
insécable normale. Avec AltGr, les mêmes touches tapent le signe seul, pour le code et
l’anglais. La règle est celle de la page de présentation d’Ergopti : Maj pour le
français, AltGr pour la programmation.

## Quelles dispositions sont conçues pour le français ?

Plusieurs dispositions gratuites ont été construites à partir de statistiques sur des
textes français, et chacune fait ses propres compromis.

| Disposition             | Pour qui, pour quoi                                      | Façon de gérer les accents                                                               | Source                  |
| ----------------------- | -------------------------------------------------------- | ---------------------------------------------------------------------------------------- | ----------------------- |
| AZERTY AFNOR            | Les habitués de l’AZERTY qui veulent combler ses manques | Les mêmes lettres que l’AZERTY, les nouveaux caractères avec AltGr et des touches mortes | AFNOR, NF Z71-300       |
| [Bépo](term:bepo)       | Le français, puis d’autres langues                       | Lettres accentuées et touches mortes, E sous l’index                                     | bepo.fr, NF Z71-300     |
| [Ergo-L](term:ergo-l)   | Le français, l’anglais et le code                        | Une touche morte pour les accents, toutes les lettres près de la position de repos       | ergol.org               |
| [Optimot](term:optimot) | Le français et l’anglais                                 | Beaucoup de caractères accessibles, y compris sur les claviers orthogonaux à 6 colonnes  | optimot.fr              |
| [Ergopti](term:ergopti) | Le français, l’anglais et le code                        | Lettres accentuées sur leurs propres touches, espaces insécables automatiques            | [Ergopti](page:ergopti) |

Voici comment leurs auteurs les présentent :

- **Le bépo** se dit « basé sur une étude statistique de la langue française » et
  place les lettres les plus fréquentes sur la [rangée de repos](term:home-row). Il a
  le label officiel de l’AFNOR.
- **Ergo-L** se présente comme optimisée « pour le français, l’anglais, le code ». Elle
  conserve les principaux raccourcis et les chiffres en accès direct, et fonctionne sur
  des claviers de 33 à 105 touches. Les accents passent par une seule touche morte.
  Toutes les lettres restent ainsi à une touche au plus de la rangée de repos, mais
  chaque accent coûte un appui de plus.
- **Optimot** est « une disposition optimisée pour le français et l’anglais », dont le
  premier objectif est le confort. Elle offre des milliers de caractères aux écrivains
  et aux scientifiques.
- **Ergopti** met les lettres accentuées du français en accès direct. Sa page
  d’autocritique en explique le prix : avec autant de touches à placer, une disposition
  ne peut pas garder chacune d’elles à un pas de la rangée de repos.

Aucune n’est « la meilleure ». Une disposition qui réduit l’effort pour de la prose
française peut convenir moins bien au code, et inversement. Le
[comparateur d’Ergopti Lab](page:lab-compare) les juge sur le même texte, et l’article
[Quelle disposition de clavier choisir ?](article:how-to-choose-a-keyboard-layout)
aide aussi à y voir clair. Avant d’en installer une, on peut l’essayer dans le navigateur
avec [Ergopti Lab](page:lab-try).

## Un logiciel peut-il aider sans changer de disposition ?

Oui. Un outil de [développement d’abréviations](term:text-expansion) peut taper œ, « »
ou un É majuscule à partir d’un court [hotstring](term:hotstring), une abréviation
remplacée pendant la frappe. [Ergoptia](page:ergoptia), l’application d’Ergopti, le
fait sur Windows, macOS et Linux {{data:platforms.ergoptia.linux.badge}}, et notre
article sur les [hotstrings](article:what-is-a-hotstring) en explique le
fonctionnement. C’est pratique sur un ordinateur partagé ou quand on ne peut pas
installer de disposition. Cela ne remplace pourtant pas une disposition qui contient
ces caractères, car chaque logiciel peut gérer le remplacement un peu différemment.

## Que faut-il retenir ?

- Sur l’AZERTY classique, é è à ç ù sont en accès direct, et ^ ¨ sont des touches
  mortes. Les manques connus sont les majuscules É et Ç, œ, « » et l’espace insécable.
- Les touches mortes, AltGr et la touche Compose donnent accès à ces caractères avec
  n’importe quelle disposition, QWERTY compris.
- En 2019, la norme NF Z71-300 de l’AFNOR a fixé un nouvel AZERTY et le bépo. Windows
  11 et Linux contiennent les deux.
- La typographie française met une espace insécable avant ; : ! ? et à l’intérieur des
  « ».
- Le bépo, Ergo-L, Optimot et Ergopti sont conçus pour le français, et mieux vaut les
  essayer avant de changer. Notre guide pour
  [apprendre une nouvelle disposition](article:how-to-learn-a-new-keyboard-layout) aide
  à faire la transition, et la page
  [Installer Ergopti](page:ergopti-installation) couvre les trois systèmes.

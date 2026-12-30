---
type: article
slug: reproducing-lillian-malts-1977-tables
locale: fr
translates: '26d0549af089'
title: Reproduire les tableaux de Lillian Malt, publiés en 1977
summary: En 1977, Lillian Malt a publié des tableaux qui comparent QWERTY, Dvorak et Maltron sur un grand corpus anglais bien identifié. C’est une des rares références extérieures pour vérifier un analyseur. Cet article lit ces tableaux, explique ce qu’ils comptent et montre où nos chiffres peuvent ou non s’en approcher.
description: Les tableaux de Lillian Malt sur la rangée de repos et les paires de même doigt de QWERTY, Dvorak et Maltron (1977), et comment les reproduire.
keywords:
  - lillian malt
  - disposition maltron
  - clavier maltron
  - maltron lettre e sous le pouce
  - rangée de repos dvorak pourcentage
  - corpus brown clavier
  - vérifier un analyseur de disposition
---

La plupart des statistiques de dispositions que l’on trouve en ligne viennent d’un
outil, d’un texte et d’un réglage que personne n’a notés. L’article de Lillian Malt,
en 1977, fait exception : il nomme son corpus, donne ses comptes et compare trois
dispositions côte à côte. Près de cinquante ans plus tard, ses tableaux restent l’une
des rares références extérieures qu’un [analyseur](term:layout-analyzer) peut essayer
de retrouver. Voici ce qu’ils disent, et ce qu’il faut pour les reproduire.

## L’article et son corpus

Lillian G. Malt a présenté <span lang="en">Keyboard design in the electronic
era</span>, communication n° 6 du PIRA Eurotype Forum, à Londres, les 14 et
15 septembre 1977. Elle travaillait avec Stephen Hobday, de la société PCD, qui a
construit le clavier PCD-Maltron, galbé et en deux parties. L’article décrit à la fois
ce clavier et sa disposition de lettres, alors appelée Maltron Mark II.

La partie sur la méthode est courte mais précise. Tous les chiffres sont « fondés sur la
fréquence des lettres dans 1 013 232 mots »{en: based on letter frequencies in 1013232
words}. Le total est de 5 930 220 frappes « avec les espaces et les signes de
ponctuation les plus utilisés »{en: including spaces and most used punctuation}. La
source est l’ouvrage de Kucera et Francis, <em lang="en">Computational analysis of
present-day American English</em> (1967), c’est-à-dire les comptes de mots connus sous
le nom de corpus Brown. Une seconde série de chiffres ne porte que sur les 100 mots les
plus courants, qui apparaissent 481 200 fois dans ce corpus.

C’est rare. Aujourd’hui, bien des README de dispositions donnent un pourcentage sans
aucun corpus. Lillian Malt, elle, dit quel texte elle a pris, quelle est sa taille et ce
qui a été compté.

## Le E sous le pouce

La disposition Maltron place `E`, la lettre la plus fréquente en anglais, sur une touche
du pouce gauche, et Espace sous le pouce droit. Pour Lillian Malt, les pouces sont les
doigts les plus forts et les plus souples. D’après l’article, le pouce gauche allège la
charge des autres doigts. Il y est décrit comme « le principal responsable »{en: chiefly
responsible} de la baisse des frappes de même doigt et des sauts de rangée.

Ce choix compte quand on veut reproduire les chiffres. Un clavier standard n’a pas de
touche de pouce libre pour une lettre. La plupart des analyseurs ne savent donc même pas
où mettre le `E` de Maltron. Notre bibliothèque contient une version de Maltron avec `E`
sur une touche de pouce à côté de la barre d’espace, ce qui permet au moteur de le
taper. L’article de Precondition sur le `E` sous le pouce montre ce que ce choix coûte
sur les claviers d’aujourd’hui. Il faut renoncer aux longues barres d’espace. Et comme
le note un lecteur qui y est cité, cette touche de pouce n’est plus disponible pour un
modificateur ou un changement de couche.

## Ce que contiennent les tableaux

Les résultats occupent les pages 6:6 et 6:7. Les valeurs ci-dessous sont reprises
telles qu’elles sont imprimées ; toutes viennent de l’article de Lillian Malt et du
corpus Brown.

| Tableau | Ce qu’il compte                                                 | QWERTY        | Dvorak        | Maltron Mark II |
| ------- | --------------------------------------------------------------- | ------------- | ------------- | --------------- |
| 6       | Lettres tapées sur la rangée de repos, ensemble de la langue    | 43,62 %       | 73,31 %       | 77,89 %         |
| 6       | La même chose, pour les 100 mots les plus courants              | 51,88 %       | 86,25 %       | 90,52 %         |
| 7       | Un doigt qui tape deux fois de suite (nombre)                   | 273 450       | 83 700        | 24 826          |
| 7       | Sauts de rangée par un seul doigt (nombre)                      | 82 200        | 3 474         | 321             |
| 8       | Extensions de l’index gauche / droit vers les touches du centre | 12,27 / 13,73 | 9,33 / 7,52   | 4,90 / 5,50     |
| 9       | Main gauche / droite, avec huit doigts seulement                | 57,03 / 42,97 | 44,51 / 55,49 | 48,76 / 51,23   |

Le tableau 10 donne aussi la part des frappes de chaque doigt, pouces compris. Le
pouce gauche de Maltron y prend 10,9 %.

Lillian Malt parle de <span lang="en">hurdle</span>, un saut de rangée, quand un doigt «
doit passer par-dessus la rangée de repos. Il va de la rangée de lettres du haut à celle
du bas, ou de celle du bas à celle du haut »{en: is required to key across the home row,
from top to bottom alpha character row or from bottom to top row}. On parlerait
aujourd’hui d’un [bigramme de même doigt](term:same-finger-bigram) (SFB) sur deux
rangées d’écart. Ce sont pour elle « les mouvements les plus lents, à cause de la
distance entre les touches »{en: the slowest movements because of the distance between
the keys}.

## Notre analyseur peut-il les reproduire ?

Le moteur d’[Ergopti Lab](page:lab) mesure l’[usage de la rangée de
repos](term:home-row-usage), les bigrammes de même doigt et les répétitions de touche
sur n’importe quelle disposition qu’il sait charger. La question est donc simple à
poser. La réponse, elle, comporte quelques écarts qu’il faut reconnaître.

### Écart 1 : nous n’avons pas le corpus Brown

Les tableaux viennent des comptes de Kucera et Francis sur des textes en anglais
américain. Notre dépôt ne distribue que des textes dont la licence a été vérifiée, et
le corpus Brown n’en fait pas partie. Nous mesurons donc sur les corpus les plus
proches que nous distribuons : un échantillon de presse en anglais et un échantillon de
Wikipédia en anglais. Ils sont modernes, et ne mélangent pas les mêmes genres de
textes.

| Usage de la rangée de repos (notre moteur) | Presse en anglais                            | Wikipédia en anglais                              |
| ------------------------------------------ | -------------------------------------------- | ------------------------------------------------- |
| QWERTY                                     | {{data:analysis.qwerty.home_row.en_news_1m}} | {{data:analysis.qwerty.home_row.en_wikipedia_1m}} |
| Dvorak                                     | {{data:analysis.dvorak.home_row.en_news_1m}} | {{data:analysis.dvorak.home_row.en_wikipedia_1m}} |

Ces tableaux ne donnent aucun chiffre pour Maltron. La disposition est cependant dans
la bibliothèque de l’analyseur, et peut être mesurée dans le [Lab](page:lab-compare).

### Écart 2 : qu’est-ce que la rangée de repos quand une lettre est sous le pouce ?

Le tableau 6 compte les « lettres tapées sur la rangée de repos »{en: letters keyed on
the home row}. L’article ne dit pas si le `E` du pouce en fait partie. Notre mesure
`home_row` compte les appuis sur la rangée de repos du clavier, où une touche de pouce
ne se trouve pas. Si Lillian Malt a compté le pouce comme une position de repos, cela
suffit pour que notre moteur donne un chiffre plus bas à Maltron. QWERTY et Dvorak, qui
n’ont pas de lettre sous le pouce, ne changent pas pour autant. C’est la première chose
à vérifier quand les chiffres divergent.

### Écart 3 : qu’est-ce qui est compté, et par rapport à quoi ?

Le tableau 6 donne une part des _lettres_. Notre mesure donne une part des _appuis_, et
notre moteur presse aussi Maj pour les majuscules. Le tableau 7, lui, donne des nombres
bruts et non des pourcentages. L’article ne dit pas si une lettre double (`ll`) y compte
comme une « frappe deux fois de suite »{en: keying twice in succession}. Notre moteur
sépare les deux cas :

| Notre moteur, presse en anglais | Bigramme de même doigt                  | Répétition de touche                       |
| ------------------------------- | --------------------------------------- | ------------------------------------------ |
| QWERTY                          | {{data:analysis.qwerty.sfb.en_news_1m}} | {{data:analysis.qwerty.repeat.en_news_1m}} |
| Dvorak                          | {{data:analysis.dvorak.sfb.en_news_1m}} | {{data:analysis.dvorak.repeat.en_news_1m}} |

En divisant les nombres imprimés par les 5 930 220 frappes, un calcul qui est le nôtre,
on obtient des taux approximatifs. Pour 100 frappes, cela donne environ 4,6 avec QWERTY,
1,4 avec Dvorak et 0,4 avec Maltron. Il faut comparer d’abord l’_ordre_ et les
_rapports_, et non les valeurs exactes.

### Écart 4 : le clavier lui-même

Les chiffres de Lillian Malt pour la main entière comptent les dix doigts sur le clavier
PCD-Maltron. Pour QWERTY et Dvorak, ils n’en comptent que neuf, car le pouce gauche n’y
sert à rien. Les pages que nous avons lues ne disent pas non plus quels sont les «
signes de ponctuation les plus utilisés »{en: most used punctuation}. Ces détails
déplacent un peu les parts : c’est pourquoi un test de reproduction a besoin d’une
tolérance, et non d’une égalité parfaite.

## Ce que prouverait une concordance, et ce qu’elle ne prouverait pas

Sur un texte anglais semblable, nos parts de la rangée de repos pour QWERTY et Dvorak
peuvent tomber près de celles de Lillian Malt. Ce serait alors un bon signe que le
moteur attribue correctement les touches aux rangées et aux doigts. Ces deux
dispositions n’ont pas de lettre sous le pouce, donc l’écart 2 ne les concerne pas. Ce
sont elles qui offrent la vérification la plus nette.

Une concordance ne prouverait _pas_ que Maltron est une meilleure disposition, ni que
la part de la rangée de repos est le bon objectif. Elle montrerait seulement que deux
comptages, faits à cinquante ans d’intervalle, répondent pareil à la même question.
Wikipédia signale d’ailleurs que son article sur Maltron s’appuie sur des sources
proches du sujet. Les tableaux sont ceux de la conceptrice, faits pour défendre sa
disposition, et nous n’avons trouvé aucune étude indépendante qui les ait refaits.

C’est pourquoi le dépôt prévoit d’en faire un test destiné au mainteneur, et non un
argument sur une page de présentation. Ce test télécharge ou lit les données extérieures
au moment où il tourne, et fixe chaque valeur avec l’arrondi imprimé par sa source. La
comparaison peut déjà se faire à la main dans [le comparateur de
dispositions](page:lab-compare). Il suffit de choisir QWERTY, Dvorak et Maltron, de
prendre un corpus anglais et de lire les lignes de la rangée de repos et du même doigt.

::demo{name="row-usage-chart"}

## L’autre leçon de Lillian Malt

L’article énumère aussi six conditions pour taper vite. Il s’agit d’équilibrer les mains
et les doigts, de garder les lettres courantes sous les doigts et d’éviter les sauts de
rangée et les frappes répétées d’un même doigt. Il faut aussi mêler les frappes «
latérales » (avec la même main) et « contralatérales » (en alternant les mains). En
chronométrant des personnes au clavier, Lillian Malt a constaté que certaines suites
tapées d’une seule main étaient aussi rapides que l’alternance. Ce constat, et la façon
dont il s’accorde avec le point de vue de Dvorak, fait l’objet de l’article [Roulements ou
alternance ?](article:rolls-or-alternation).

## Ce qu’il faut retenir

- Les tableaux de 1977 sont rares parce qu’ils nomment leur corpus : le corpus Brown,
  5 930 220 frappes avec les espaces et la ponctuation courante.
- Maltron place `E` sous un pouce. Selon que l’on y voit ou non une position de repos,
  la comparaison change.
- Nous ne distribuons pas le corpus Brown. Nos chiffres viennent donc d’échantillons
  d’anglais moderne et ne tomberont pas exactement sur les mêmes valeurs.
- QWERTY et Dvorak offrent la vérification la plus nette d’un analyseur face à ces
  tableaux.
- Un chiffre reproduit valide l’analyseur, et non la disposition. L’article [Comment
  nous testons un analyseur de dispositions](article:testing-a-layout-analyzer) en dit plus
  sur la vérification des outils.

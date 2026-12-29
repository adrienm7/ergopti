---
type: article
slug: symbol-layers-for-programmers
locale: fr
translates: '09a3c9128650'
title: Les symboles du code méritent une couche conçue pour eux
summary: Parenthèses, opérateurs et guillemets ne s’enchaînent pas comme des lettres. Mieux vaut donc concevoir leur couche comme un problème à part, avec ses textes et ses règles. Cet article montre comment Arensito, la norme française de l’AFNOR et Ergopti ont placé leurs symboles, et comment nous les mesurons sur du code.
description: Comment Arensito, l’AZERTY de l’AFNOR et Ergopti ont placé les symboles de programmation, et pourquoi leur couche demande un corpus et des règles à part.
keywords:
  - disposition de clavier pour programmer
  - clavier pour développeur
  - où placer les parenthèses et accolades au clavier
  - couche de symboles programmation
  - symboles altgr clavier
  - meilleure disposition clavier pour coder
---

Dans la conception d’une disposition, les lettres reçoivent toute l’attention.
Pourtant, quand on écrit du code, on tape `{`, `(`, `=`, `;` et `"` toute la
journée, et la plupart des dispositions les relèguent dans des coins
malcommodes. Bien les placer n’est pas le même travail que placer les lettres :
les textes sont différents, les enchaînements aussi, et les règles empiriques
changent. Trois projets très différents en sont arrivés à la même idée, celle de
traiter la [couche de symboles](term:symbol-layer) comme un problème de
conception à part entière.

## Pourquoi les symboles sont un problème à part

Les symboles ne se comportent pas comme les lettres, car ceux que l’on tape
dépendent beaucoup de ce que l’on écrit. L’auteur d’Arensito, par exemple, a
laissé `,`, `.`, `"` et `'` en accès direct parce qu’ils sont fréquents dans un
texte ordinaire. Les autres symboles, eux, ont été mesurés sur du code. Le
[corpus](term:corpus) choisi pour la mesure pèse donc lourd : une disposition
réglée sur un texte qui n’utilise jamais `{` peut le mettre n’importe où ([le
corpus fait le classement](article:corpora-decide-layouts)).

Sur la plupart des dispositions, les symboles se trouvent aussi sur une autre
[couche](term:layer), derrière Maj ou [AltGr](term:altgr). Il y a donc une série
de touches presque vide à remplir, sous les mêmes doigts que les lettres.
L’article sur les couches [explique leur
fonctionnement](article:what-are-keyboard-layers) ; ici, nous regardons comment
trois projets en ont rempli une.

## Arensito : un corpus de code et la règle de « ce qui vient ensuite »

Håkon Hallingstad a commencé Arensito à l’automne 2000, alors qu’il écrivait en
LaTeX. Il trouvait QWERTY « incroyablement difficile » pour des caractères
spéciaux comme `\`, `^` et `_`, et a voulu y remédier. Sa disposition a trois
parties presque indépendantes : une couche de lettres, une couche AltGr pour les
« caractères de programmation » et une couche de touches spéciales.

Pour la couche de symboles, il a construit un corpus à part. Il a réuni des
fichiers en C/C++, Java, LaTeX, Matlab, Perl, Python et XML, un manuel
d’utilisation de Linux et un gros fichier de nombres. Il en a extrait les
caractères spéciaux, puis a fait la moyenne de leurs fréquences. C’est la
première leçon : la couche de symboles a été mesurée sur des textes où les
symboles comptent.

La seconde leçon est une règle de placement fondée sur ce qui vient ensuite.
Entrée se trouve sous sa main droite. Les caractères souvent suivis d’Entrée,
surtout `{`, `}`, `;` et `:`, sont donc allés à gauche, pour que les deux appuis
changent de main. Voici sa couche AltGr, telle que la publie sa page
principale :

```text
{ } [ ]       _ < > $
; / - 0 :   \ 1 ( ) =
6 7 8 9 +   * 2 3 4 5
```

D’après la page, cela « place les caractères les plus utilisés dans les
programmes sous le bout des doigts. La disposition réussit aussi à rester facile
à retenir »{en: places the most used characters in programs under your fingertips,
and manages to keep the layout easy to remember}. On remarque `(` et `)` côte à
côte sur la rangée de repos, à droite, et la plupart des chiffres sur la rangée
du bas de cette couche.

## AFNOR : des lettres figées, des symboles optimisés

Pour son AZERTY amélioré, la norme française NF Z71-300, publiée par l’AFNOR en
avril 2019, a pris le chemin inverse ([l’histoire
complète](article:the-afnor-2019-azerty-standard)). D’après son dossier de presse,
les 26 lettres et les chiffres gardent leur place habituelle d’AZERTY, et 93 %
des positions connues restent inchangées. Seule la place des autres caractères a
été revue.

Comment ? D’après le dossier de presse, le travail revient à des chercheurs en
interaction homme-machine de l’université Aalto. Inria, l’Institut Max Planck
d’informatique et l’ETH Zurich les ont aidés. Ils ont construit un système pour
évaluer et concevoir des dispositions, sous des contraintes fixées, et souvent
ajustées, par la commission de normalisation. Des machines ont calculé les meilleures
positions des caractères à ajouter, à partir de très grands corpus de textes
français, fournis notamment par ELRA.

On en retient qu’une couche de symboles peut être optimisée même quand les
lettres ne bougent pas. Les lettres deviennent alors des cases fixes, et il ne
reste plus qu’à placer quelques dizaines de caractères autour. En contrepartie,
elles gardent leurs vieux défauts : un [AZERTY de l’AFNOR](term:afnor-azerty)
conserve l’arrangement des lettres d’AZERTY.

## Ergopti : tous les symboles en AltGr, près de la rangée de repos

[Ergopti](page:ergopti) met tous ses symboles sur la couche AltGr, sur les trois
rangées de lettres : parenthèses, guillemets et signes mathématiques tombent
ainsi sous les doigts. Pour leur faire de la place, elle a abandonné la plupart
des caractères rares et des touches mortes du bépo et d’Optimot. Ses chiffres
restent sur la couche de base, sans Maj. Les détails se trouvent dans [un article
qui leur est consacré](article:ergopti-altgr-symbols-and-direct-numbers).

La [version étendue](page:ergopti-plus), que fait tourner l’application
Ergoptia, va un cran plus loin pour le code. D’après
le site d’Ergoptia, elle change les « combinaisons pénibles du code » en
roulements vers l’intérieur sur la rangée de repos d’Ergopti. Dans un tel
roulement, une même main enchaîne les touches en direction de l’index. C’est la même
démarche que la règle d’Arensito pour Entrée : regarder ce qui vient avant et
après un symbole, et pas seulement sa fréquence.

## Comment nous mesurons une couche de symboles

À côté de ses corpus de prose, l’analyseur d’Ergopti est livré avec trois corpus
de code, chacun tiré d’un vrai projet libre sous licence MIT :

| Identifiant       | Langage    | Source                                 |
| ----------------- | ---------- | -------------------------------------- |
| `code_javascript` | JavaScript | lodash 4.17.21, `lodash.js`            |
| `code_python`     | Python     | rich 13.7.1, quatre modules            |
| `code_rust`       | Rust       | ripgrep 14.1.0, trois fichiers sources |

L’analyseur tape chaque caractère d’un corpus avec la disposition, modificateurs
compris. Deux mesures concernent directement la couche de symboles. La
mesure `modifier_usage` est la part des caractères tapés en maintenant Maj ou
AltGr, et `altgr_usage` la part de ceux qui passent par AltGr. Les deux pénalisent une
disposition dans la note globale, car maintenir un modificateur demande un appui
de plus.

N’importe quelle disposition peut être mesurée sur ces trois corpus dans le
[Lab](page:lab-compare). À titre de comparaison, sur la prose de Wikipédia en
français, Ergopti tape {{data:analysis.ergopti.altgr_usage.fr_wikipedia_1m}}
des caractères avec AltGr.

Une telle part ne dit pas si un symbole est bien placé. Pour le savoir, les
mesures de paires servent comme pour les lettres. Si `(` est tapé par le même
doigt que la lettre d’avant, c’est une paire de même doigt comme une autre, et
l’analyseur la compte ainsi.

## Ce qu’il faut retenir

- Une couche de symboles a besoin de son propre corpus, car la prose et le code
  n’emploient pas les mêmes symboles.
- Arensito a mesuré les symboles sur du code, et les a placés selon ce qui les
  suit, comme Entrée.
- L’AFNOR a figé les lettres et n’a optimisé que les autres caractères, sous les
  contraintes d’une commission.
- Ergopti réunit ses symboles en AltGr, près de la rangée de repos, et Ergoptia
  ajoute des roulements pour les enchaînements courants du code.
- Pour comparer des dispositions destinées à la programmation, il faut les
  mesurer sur du code, et regarder l’usage des modificateurs autant que les
  paires de même doigt.

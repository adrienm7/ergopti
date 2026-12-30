---
type: article
slug: why-ergopti-puts-e-where-it-is
locale: fr
translates: 'f3c93bea855a'
title: Pourquoi Ergopti place le E sur le majeur et non sur l’index
summary: Le E est la lettre la plus fréquente en français et en anglais, mais Ergopti le place sous le majeur gauche, pas sous l’index, plus fort. L’auteur donne trois raisons, moins de paires de même doigt, de meilleurs roulements et un index moins chargé, et dit ce qu’il y perd. L’article sépare ce qui est écrit du reste.
description: Pourquoi Ergopti met le E sous le majeur gauche et les voyelles à gauche, d’après les notes de l’auteur et les anciens fichiers de la disposition.
keywords:
  - ergopti pourquoi e sur le majeur
  - où placer le e sur un clavier
  - disposition voyelles à gauche
  - ergopti ou bépo
  - ergopti ou optimot
---

Le E est de loin la lettre la plus fréquente, en français comme en anglais. Dans l’extrait
de Wikipédia en français, il représente {{data:corpus.fr_wikipedia_1m.char_share.e}} des
caractères ; dans l’extrait en anglais, {{data:corpus.en_wikipedia_1m.char_share.e}}. Le site
d’Ergopti dit lui-même que l’index est plus fort que le majeur. Tout invite donc à mettre le E
sous l’index, sur la [rangée de repos](term:home-row), et c’est exactement ce que fait le
[bépo](term:bepo), une disposition française bien connue.

[Ergopti](page:ergopti), non. Dans sa version {{data:layout.ergopti.version}}, le E est sur la
touche de repos du **majeur gauche**, celle du D en QWERTY. Cet article explique pourquoi, en
s’en tenant à ce que le projet a écrit. Quand les archives sont muettes, il le dit.

## La main gauche d’Ergopti

Le fichier source de la disposition, dans le dépôt, donne pour la rangée de repos gauche, de
l’auriculaire à l’index : **A I E U**. Le O est au-dessus du E, sur la rangée du haut. La rangée
de repos droite, de l’index à l’auriculaire, est **S N T R**.

Les pages du projet décrivent ce partage : toutes les voyelles sont à gauche et les
consonnes à droite, sauf W, B, K et J. La suite de l’histoire en dépend.

::demo{name="finger-load-heatmap"}

## Trois rangées de repos côte à côte

Ergopti n’a pas inventé l’ordre A I E U. Voici les rangées de repos du bépo 1.1,
d’[Optimot](term:optimot), de la première version d’Optim7 et d’Ergopti, lues dans les fichiers
de chaque disposition. Le côté gauche va de l’auriculaire à l’index, puis à la touche intérieure
de l’index ; le côté droit part de cette touche intérieure, puis va de l’index à l’auriculaire.
Le fichier d’Optimot est la version ISO conservée dans le dépôt d’Ergopti, qui n’indique pas de
numéro de version.

| Disposition | Rangée de repos gauche | Rangée de repos droite | Le E est sous    |
| ----------- | ---------------------- | ---------------------- | ---------------- |
| Bépo 1.1    | A U I E ,              | C T S R N              | l’index gauche   |
| Optimot     | A I E U ,              | P T S R N              | le majeur gauche |
| Optim7 v1   | A I E U ,              | P S N T R              | le majeur gauche |
| Ergopti     | A I E U .              | V S N T R              | le majeur gauche |

Optimot avait donc déjà fait passer le E de l’index, sa place dans le bépo, au majeur, et
Ergopti a gardé cet ordre dès sa toute première version. C’est d’abord la main droite
qu’Ergopti a changée : TSRN est devenu SNTR dans Optim7 v1.

## Les raisons que donne l’auteur

L’explication la plus complète était sur la page « Autocritiques » de l’ancien site.
L’auteur commence par admettre que le choix peut sembler étrange, tant le E est présent
dans presque tous les textes. Le roman _La Disparition_ réussit pourtant l’exploit de ne
jamais l’utiliser. Cette lettre est si fréquente que le clavier du site qui affiche la
fréquence des lettres a dû passer au logarithme. Sans cela, le E aurait écrasé toutes
les autres touches, et aucun code couleur n’aurait permis de les comparer. La page donne
ensuite trois raisons.

### 1. Moins de bigrammes de même doigt

La raison principale, ce sont les [bigrammes de même doigt](term:same-finger-bigram) (SFB),
c’est-à-dire deux touches de suite pressées par un seul doigt. L’index couvre deux colonnes, donc
six touches de lettres sur les trois rangées principales. Le majeur n’en couvre qu’une, soit
trois touches.

Selon l’auteur, si le E était sur l’index, les six touches de ce doigt pourraient faire des SFB
avec lui. Or le E s’associe avec presque toutes les lettres, et l’index est le pire endroit pour
une lettre qui va avec tout. Le U, au contraire, ne s’associe pas avec beaucoup de lettres, ce qui
le rend bien plus à sa place sous l’index.

Le projet ne publie pas les comptes de paires derrière cet argument. Pour le chiffrer, on peut
comparer la part des paires de lettres qui contiennent un E à celle des paires avec un
U : {{data:corpus.fr_wikipedia_1m.bigram_share_with.e}} contre
{{data:corpus.fr_wikipedia_1m.bigram_share_with.u}} sur l’extrait français. Sur ce même extrait,
Ergopti a au final une part de SFB de {{data:analysis.ergopti.sfb.fr_wikipedia_1m}}. La façon de
les compter est expliquée dans [Comment nous mesurons le SFB](article:how-we-measure-sfb).

### 2. De meilleurs roulements entre voyelles

La deuxième raison est que cet arrangement des voyelles « permet alors de très bons
roulements »{fr: allows very good rolls}. Un [roulement](term:roll), ce sont deux touches d’une
même main, sous deux doigts différents, pressées dans un mouvement fluide. La page du site sur les
roulements énumère les paires de voyelles qu’Ergopti tape ainsi, dont `ai`, `au`, `eu`, `ie`, `oi`,
`ou` et `ue`.

Quelques-unes se vérifient sur la rangée de repos. La paire `eu` va du majeur à l’index : c’est un
[roulement vers l’intérieur](term:inward-roll). De même, `ai` va de l’auriculaire à l’annulaire,
vers l’intérieur aussi, et `ie` de l’annulaire au majeur. Toutes ces paires sont courantes en français.

::demo{name="roll-visualiser"}

### 3. Ne pas surcharger l’index

La troisième raison est la charge. L’index s’occupe déjà de six touches, et lui ajouter la lettre
la plus fréquente risquerait de le surcharger. Il vaut mieux, écrit l’auteur, répartir la charge
avec le majeur.

La même page compte pourtant « E est sur le majeur et non sur
l’index »{fr: E on the middle finger, not the index} parmi les **défauts connus** de la
disposition, côté distances. En théorie, dit-elle, l’index est plus fort et devrait être l’endroit
idéal pour le E. Mais comme l’index se charge déjà de six touches, l’auteur estime que le E sur le
majeur n’est en réalité « pas si grave que cela »{fr: not so bad in practice}. Les autres places que
la page présente comme des compromis sont réunies dans
[Les compromis assumés d’Ergopti dans la place des touches](article:ergopti-known-compromises-in-key-placement).

Quant à la charge de chaque doigt, l’analyseur donne à l’index gauche
{{data:analysis.ergopti.finger_load_li.fr_wikipedia_1m}} des frappes hors pouces, et au majeur
gauche {{data:analysis.ergopti.finger_load_lm.fr_wikipedia_1m}}, sur l’extrait français. La page du
glossaire sur la [charge des doigts](term:finger-load) explique ce que ces parts signifient.

## Pourquoi les voyelles sont à gauche

La place du E ne se comprend qu’avec le partage des voyelles. Ergopti met toutes les voyelles à
gauche, pour l’[alternance des mains](term:alternation), et les consonnes à droite, où un clavier
standard a plus de touches. Les trois étapes de conception derrière ce partage, et ce qu’il coûte
aux raccourcis comme Ctrl+C, sont racontées dans
[Comment la disposition Ergopti a été construite](article:how-the-ergopti-layout-was-built).

## Ce que montrent les anciens fichiers

Ergopti s’est d’abord appelée **Optim7**, un ensemble de variantes
d’[Optimot](https://optimot.fr) (voir [Comment Ergopti est née](article:how-ergopti-began)). Le dépôt
conserve de nombreux fichiers d’Optim7 dans `packages/layout/layouts/docs/history/`. Leurs noms et
leur contenu ajoutent quelques faits :

- Dans les fichiers ISO archivés, le E est sur la touche de repos du majeur gauche dans toutes les
  versions sauf trois. Dans les versions 27 à 29, la rangée de repos gauche est U A I E, avec le E
  sur l’index.
- Le nom des fichiers ErgoDox contient une courte note. La version 27 s’appelle « EO sur l’index »,
  et la version 30 « Retour à AIEU ».
- Le nom de la version 1 garde la trace d’un autre choix des débuts : « TSRN en SNTR ». La rangée
  de repos droite est alors passée de l’ordre du bépo et d’Optimot à celui d’Ergopti.

Les archives montrent donc que le E sur l’index **a été essayé**, puis abandonné. La raison pour
laquelle la rangée de repos droite est devenue SNTR est dans
[Comment Ergopti est née](article:how-ergopti-began).

Une étape plus tardive a aussi touché la main gauche. D’après le site, la touche sous l’index gauche
a changé plusieurs fois, de Q à P puis à W. Elle a fini par devenir la touche spéciale ★, et le É a
été déplacé sur l’annulaire gauche.

## Le coût de chaque étape, mesuré

Les notes de l’auteur donnent des raisons, pas des chiffres. Notre analyseur peut en ajouter.
Le tableau ci-dessous mesure le fichier de chaque disposition sur les mêmes extraits de
Wikipédia, en français et en anglais. Les anciennes versions d’Optim7 ne sont pas dans la
bibliothèque de l’analyseur et n’ont donc pas de chiffres ici. La colonne de charge donne la part de
l’index gauche dans les frappes hors pouces.

| Disposition | SFB, français                                 | SFB, anglais                                  | Roulements vers l’intérieur, français             | Charge de l’index gauche, français                       |
| ----------- | --------------------------------------------- | --------------------------------------------- | ------------------------------------------------- | -------------------------------------------------------- |
| Bépo        | {{data:analysis.bepo.sfb.fr_wikipedia_1m}}    | {{data:analysis.bepo.sfb.en_wikipedia_1m}}    | {{data:analysis.bepo.roll_in.fr_wikipedia_1m}}    | {{data:analysis.bepo.finger_load_li.fr_wikipedia_1m}}    |
| Optimot     | {{data:analysis.optimot.sfb.fr_wikipedia_1m}} | {{data:analysis.optimot.sfb.en_wikipedia_1m}} | {{data:analysis.optimot.roll_in.fr_wikipedia_1m}} | {{data:analysis.optimot.finger_load_li.fr_wikipedia_1m}} |
| Ergopti     | {{data:analysis.ergopti.sfb.fr_wikipedia_1m}} | {{data:analysis.ergopti.sfb.en_wikipedia_1m}} | {{data:analysis.ergopti.roll_in.fr_wikipedia_1m}} | {{data:analysis.ergopti.finger_load_li.fr_wikipedia_1m}} |

Ce tableau demande un peu de prudence. Ce sont les chiffres de notre analyseur sur nos extraits ; un
autre outil, ou un autre texte, en donne d’autres.

## Ce que les analyseurs ne voient pas

Les chiffres ne règlent pas tout, et le journal des versions le reconnaît ouvertement. La version 2.1
a interverti le C et le G, et tous les analyseurs l’ont notée un peu moins bien. Le
[SFB](term:same-finger-bigram) CT, sur l’annulaire, est plus fréquent que l’ancien SC, sur l’index.
L’auteur a tout de même gardé l’échange. Le C est devenu plus accessible, CH est devenu un roulement
vers l’intérieur et `cd` a perdu son SFB. À l’usage, d’après le journal, CT se révèle moins gênant que
SC. Les autres paires qui restent sont dans
[Les compromis assumés d’Ergopti](article:ergopti-known-compromises-in-key-placement).

## Ce que les archives ne disent pas

Il faut être clair sur les limites de ces archives :

- **Le retour à AIEU après la version 29 n’est expliqué nulle part.** Les noms des fichiers disent ce
  qui a changé, pas pourquoi. Les raisons ci-dessus viennent de l’explication générale que le site
  donne de la disposition actuelle. Elles pourraient bien expliquer ce retour, mais rien dans le dépôt
  ne les relie à ce changement précis.
- **Aucune comparaison chiffrée n’a été conservée à l’époque** entre le E sur l’index et le E sur le
  majeur. Les arguments sur les SFB, les roulements et la charge relèvent du raisonnement de l’auteur.
  Le tableau ci-dessus mesure les fichiers des dispositions : ce ne sont pas les données dont il s’est servi.
- **Aucun document de conception ni de décision** dans `docs/` ne porte sur la place des lettres. Les
  notes techniques traitent de l’analyseur, des pilotes et de l’application.
- **Aucune étude de frappe** ne montre que le E sur le majeur soit plus rapide ou plus confortable. Comme
  presque toujours pour les dispositions, les preuves sont les chiffres des analyseurs et l’expérience de
  l’auteur.

## Comment en juger soi-même

Rien n’oblige à croire l’auteur sur parole. Le
[comparateur d’Ergopti Lab](page:lab-compare) permet d’ouvrir Ergopti à côté du bépo, d’Optimot et
d’autres dispositions, sur le même corpus. On y voit ensemble les SFB,
l’[usage de la rangée de repos](term:home-row-usage), les roulements et la charge des doigts. Sur
l’extrait français, la rangée de repos d’Ergopti reçoit
{{data:analysis.ergopti.home_row.fr_wikipedia_1m}} des frappes. On peut aussi modifier une copie
d’Ergopti dans l’éditeur du Lab, échanger le E et le U, et voir ce qui bouge. Le poids de ces
changements dans la note globale est expliqué dans
[Comment Ergopti note une disposition](article:how-ergopti-scores-a-layout).

Un choix différent n’est pas une erreur pour autant. Les concepteurs du bépo ont mis le E sur l’index
pour leurs propres raisons, et [le site du bépo](https://bepo.fr/wiki/Accueil) documente leur
disposition. Toute disposition échange une chose contre une autre.

## Ce qu’il faut retenir

- Dans Ergopti, le E est sur la touche de repos du majeur gauche, et le U sous l’index.
- L’auteur a écrit ses raisons. Le E s’associe avec presque toutes les lettres et causerait donc plus de
  SFB sur l’index et ses six touches. L’ordre des voyelles donne aussi de bons roulements, et il ne faut
  pas surcharger l’index.
- L’auteur range le E hors de l’index parmi les compromis connus, et non parmi les choix parfaits.
- Toutes les voyelles sont à gauche parce que le côté droit a plus de touches pour les consonnes, plus
  nombreuses.
- Les anciens fichiers montrent que le E sur l’index a été essayé dans les versions 27 à 29 d’Optim7, puis
  abandonné ; la raison exacte n’est écrite nulle part.
- L’ordre A I E U lui-même vient d’Optimot ; le bépo a le E sur l’index.
- Les analyseurs ne voient pas tout : la v2.1 a accepté un SFB un peu moins bon pour un C plus confortable.

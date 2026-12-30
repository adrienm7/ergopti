---
type: article
slug: what-are-ortholinear-and-split-keyboards
locale: fr
translates: 'ab20c020300e'
title: Claviers orthogonaux, à colonnes décalées et en deux parties
summary: 'Sur la plupart des claviers, les rangées sont décalées, un héritage des machines à écrire. D’autres alignent les touches en grille, décalent les colonnes selon la longueur des doigts ou séparent les mains. Certains modèles améliorent la posture des poignets, mais les preuves qu’ils évitent la douleur sont limitées.'
description: Rangées décalées, grille ou colonnes décalées, claviers en deux parties et en tente, touches de pouce, QMK et ZMK, apprentissage, et ce que disent les études.
keywords:
  - clavier orthogonal ou décalé
  - clavier ortholinéaire
  - clavier split
  - clavier en deux parties
  - clavier ergonomique poignets
  - clavier corne disposition
  - clavier 40 %
  - tenting clavier
---

Sur un clavier normal, chaque rangée est un peu décalée sur le côté. Un clavier orthogonal range
les touches en une grille bien droite. Un clavier à colonnes décalées monte ou descend chaque
colonne pour suivre la longueur des doigts. Un clavier en deux parties, lui, est coupé en deux pour
que chaque main se place devant son épaule. Ces claviers peuvent être plus agréables, mais ils
demandent un temps d’apprentissage.

## Pourquoi les rangées d’un clavier sont-elles décalées ?

Sur un ordinateur portable AZERTY, la rangée du A commence un peu à gauche de celle du Q, elle-même
à gauche de celle du W. Ces [rangées décalées](term:row-stagger) sont un reste des machines à
écrire. Sur les premières, comme celle de Christopher Latham Sholes, brevetée aux États-Unis en
1878, chaque touche était fixée à un levier. Le décalage laissait les leviers passer les uns à
côté des autres. Les claviers d’ordinateur n’ont plus de leviers, mais la plupart ont gardé cette
forme.

Ce décalage a un effet secondaire. Les doigts bougent surtout de haut en bas, alors que les touches
des rangées voisines sont décalées sur le côté. Sur un [clavier ISO](term:iso-keyboard) standard,
la rangée du bas est la plus décalée. La main gauche doit donc descendre en diagonale pour
atteindre des touches comme W, X et C en AZERTY.

::demo{name="keyboard-geometry-switcher"}

## Qu’est-ce qui distingue un clavier orthogonal ?

Un [clavier orthogonal](term:ortholinear-keyboard) (<span lang="en">ortholinear</span> en anglais)
range les touches en une simple grille : toutes les rangées et toutes les colonnes sont alignées,
comme sur une calculatrice. Chaque doigt monte et descend donc tout droit dans sa colonne.

Ce qui plaît :

- le mouvement est régulier, il est donc facile de prévoir où se trouve une touche ;
- chaque doigt a sa colonne, sans diagonale pour atteindre la rangée du bas.

Ce qui est plus difficile :

- les habitudes sont prises sur des rangées décalées, et il faut parfois réapprendre la place de
  certaines touches ;
- beaucoup de ces claviers sont petits, si bien que certaines touches passent sur des
  [couches](term:layer).

## Qu’est-ce qu’un clavier à colonnes décalées ?

Les doigts n’ont pas tous la même longueur, et le majeur va plus loin que l’auriculaire. Un clavier à
[colonnes décalées](term:columnar-stagger) monte ou descend chaque colonne pour suivre cette courbe,
tandis que les touches d’une même colonne restent alignées.

Le [Corne](term:compact-keyboard) en est un exemple connu. Son créateur le décrit comme « un clavier
en deux parties avec 3x6 touches en colonnes décalées et 3 touches de
pouce »{en: a split keyboard with 3x6 column staggered keys and 3 thumb keys} de chaque côté. Cela
fait 42 touches en tout, bien moins que la centaine d’un clavier complet.

Certains claviers vont plus loin et creusent la zone des touches en forme de bol, comme
le Kinesis Advantage ou le Glove80. L’article sur [les compromis
d’Ergopti](article:ergopti-known-compromises-in-key-placement) cite ces claviers concaves à
propos des touches difficiles à atteindre.

## Qu’est-ce qu’un clavier en deux parties, et qu’est-ce que le tenting ?

Un [clavier en deux parties](term:split-keyboard) sépare les touches de la main gauche de celles de la
main droite. Certains sont d’un seul bloc, avec un écart ou un angle au milieu. D’autres sont faits de
deux moitiés reliées par un câble ou par radio. On peut alors placer chaque moitié devant l’épaule
correspondante, pour que les poignets ne se plient pas vers l’extérieur.

**L’inclinaison en tente** ([tenting](term:tenting)) relève le bord intérieur de chaque moitié, comme
le toit d’une tente. Les mains reposent alors davantage sur le côté, comme pour une poignée de main,
au lieu d’être tout à fait à plat. L’article de Wikipédia en anglais sur les claviers ergonomiques
parle d’« angle de pignon ou de tente »{en: gable or tenting angle}.

Ces idées concernent trois postures du poignet et de l’avant-bras :

- la [déviation ulnaire](term:ulnar-deviation) : le poignet se plie sur le côté, vers le petit doigt ;
- l’[extension du poignet](term:wrist-extension) : le poignet se plie vers le haut ;
- la pronation de l’avant-bras : l’avant-bras tourne et la paume fait face au sol.

## À quoi servent les touches de pouce ?

Sur un clavier standard, les deux pouces se partagent une seule barre d’espace. Beaucoup de claviers en
deux parties donnent à chacun un petit groupe de [touches de pouce](term:thumb-cluster). Comme les
pouces sont forts, on y met souvent Espace, Entrée, Retour arrière, Maj ou une touche de couche. Le
Corne en a trois de chaque côté.

Le fonctionnement d’une disposition s’en trouve changé. L’article sur [les raccourcis à
gauche](article:keeping-shortcuts-on-the-left) explique que, sur un clavier de type
ErgoDox, Maj, Verr. Maj et Tab peuvent aller sous les pouces, ce qui libère des touches
à gauche pour des raccourcis comme Copier, Coller et Couper. Sur un clavier ISO
standard, ces touches sont déjà prises. Ergopti arrive donc au même résultat avec des
touches [tap-hold](term:tap-hold), où un appui bref et un appui long font deux choses
différentes.

## Que veulent dire « 40 % » et « compact » ?

Un [clavier compact](term:compact-keyboard) supprime des touches que l’on peut atteindre autrement. Les
tailles ont leurs surnoms : un « 60 % » n’a ni touches de fonction, ni flèches, ni pavé numérique, et un
« 40 % » se passe en plus de la rangée des chiffres. Avec ses 42 touches, le Corne appartient à cette
famille de petits claviers.

Les touches absentes passent sur des couches. En maintenant une touche, on change les lettres en
chiffres, en symboles ou en flèches, comme Maj les change en majuscules. Notre article sur les
[couches d’un clavier](article:what-are-keyboard-layers) l’explique en détail. Quand on les
maintient, les lettres elles-mêmes peuvent servir de modificateurs, comme le montre l’article sur les
[modificateurs sur la rangée de repos](article:what-are-home-row-mods) (<span lang="en">home row
mods</span> en anglais).

## Comment programme-t-on ces claviers ?

La plupart des claviers personnalisés utilisent un
[micrologiciel de clavier](term:keyboard-firmware) libre :

- **[QMK](term:qmk)** est le choix de longue date pour les claviers filaires. Selon sa documentation,
  les claviers en deux parties « utilisent deux contrôleurs, l’un branché en USB, le second relié par
  une connexion série ou I2C »{en: use two controllers—one plugging into USB, and the second connected by a serial or an I2C connection}.
- **[ZMK](term:zmk)** est pensé « d’abord pour le sans-fil »{en: wireless first}. Dans un clavier en
  deux parties, l’une des moitiés est dite centrale. Elle « reçoit les événements de position des
  touches et des capteurs »{en: receives key position and sensor events} de l’autre et communique avec
  l’ordinateur, souvent en Bluetooth.

Dans les deux cas, on écrit une [keymap](term:keymap), le plan qui donne son rôle à chaque touche, puis
on l’installe dans le clavier. Le micrologiciel décide du code envoyé par chaque touche physique, sur
chaque couche. Mais c’est toujours la disposition de l’ordinateur qui choisit le caractère
correspondant, ce qui compte pour les accents. L’article
[Comment créer sa propre disposition de clavier ?](article:how-to-make-a-custom-keyboard-layout) revient
sur ce point.

## Un clavier en deux parties est-il meilleur pour les poignets ?

Il peut améliorer certaines postures. Savoir s’il évite la douleur est beaucoup moins clair.

> Cette section résume des études et n’est pas un avis médical. En cas de douleur qui dure, il faut
> consulter un professionnel de santé.

**La posture.** Dans une étude de laboratoire menée en 2007 par Rempel et ses collègues, 100 personnes
ont tapé sur six modèles de clavier. Les postures du poignet et de l’avant-bras variaient de l’un à
l’autre. L’un des modèles avait un angle d’ouverture de 12°, une inclinaison en tente de 14° et une pente nulle.
Il « semble offrir la posture la plus neutre »{en: appears to provide the most neutral posture} parmi
ceux testés, et c’est celui que les participants ont préféré.

En 2009, la même équipe a publié une étude avec 24 personnes tapant à l’aveugle. Abaisser un clavier en
deux parties y réduisait l’élévation des épaules, la déviation ulnaire et la pronation. Un angle
d’ouverture moyen, d’environ 15°, « pourrait offrir le meilleur
équilibre »{en: may provide the best balance}.

En 2006, une méta-analyse de Baker et Cidboy a regroupé six études. Un clavier en deux parties à angle
fixe avait un effet important sur la déviation ulnaire. Un clavier en tente réglable avait lui aussi un
effet important, sur la pronation et la déviation ulnaire. Mais « aucun de ces claviers ne s’est révélé avoir un effet significatif sur les
trois postures »{en: none of these keyboards were found to have a significant effect on all three postures}.

**La douleur.** En 1999, un essai de Tittiranonda et ses collègues a suivi pendant six mois 80
utilisateurs d’ordinateur qui souffraient déjà de troubles du bras ou de la main. Certains claviers
alternatifs ont montré « une tendance à l’amélioration de l’intensité de la
douleur »{en: an improving trend in pain severity}, sans amélioration correspondante des résultats
cliniques. Une revue Cochrane de 2018 (Hoe et ses collègues) a étudié la prévention chez les employés de
bureau. Elle n’a trouvé « aucune preuve d’un effet »{en: no evidence of an effect} pour la plupart des
aménagements ergonomiques matériels.

Le résumé de l’OSHA, l’administration américaine de la sécurité et de la santé au travail, va dans le
même sens. Les claviers alternatifs « aident à garder une position neutre du poignet. Mais les études disponibles n’apportent pas de preuve concluante que l’utilisation de ces claviers prévient la gêne et les blessures »{en: help maintain neutral wrist postures, but available research does not provide conclusive evidence that using these keyboards prevents discomfort and injury}.
Notre article sur [l’ergonomie de la frappe et les RSI](article:typing-ergonomics-and-rsi) fait le point
sur l’ensemble des études.

Il faut noter que ces études portaient sur des claviers en deux parties et en tente, et non sur l’effet
propre d’une grille ou de colonnes décalées.

## Un clavier en deux parties ou orthogonal en vaut-il la peine ?

L’essai se justifie quand les mains se sentent à l’étroit côte à côte, ou pour décider du rôle de chaque
touche, à condition d’avoir le temps de s’adapter. Un clavier standard reste le bon choix pour qui passe
d’un ordinateur à l’autre toute la journée. Il l’est aussi pour qui attend un remède à une douleur, car
les études ci-dessus n’en promettent pas.

| Question                      | Rangées décalées (standard)    | Orthogonal ou à colonnes décalées   | En deux parties et en tente                               |
| ----------------------------- | ------------------------------ | ----------------------------------- | --------------------------------------------------------- |
| Apprentissage                 | Aucun si on en utilise déjà un | Certaines touches changent de place | Chaque main doit rester de son côté                       |
| Portables et bureaux partagés | Déjà intégré                   | Un appareil de plus à transporter   | Deux moitiés à transporter et à placer                    |
| Personnalisation              | Par le système d’exploitation  | Micrologiciel souvent programmable  | Micrologiciel souvent programmable                        |
| Études sur la posture         | Point de comparaison           | Non testé dans les études ci-dessus | Quelques gains de posture, effet incertain sur la douleur |

Changer de clavier et de [disposition](article:how-to-learn-a-new-keyboard-layout) en même temps double
l’effort d’apprentissage. Beaucoup de gens changent donc l’un d’abord, l’autre ensuite.

## Une disposition s’adapte-t-elle à tous ces claviers ?

Une disposition faite pour un clavier standard ne convient pas toujours à un plus petit.
Ergopti a été conçue pour un clavier standard complet, avec six colonnes à gauche et
sept à droite. L’article sur [ses limites](article:what-ergopti-is-not-built-for) dit
qu’elle n’est pas adaptée aux claviers très compacts, qui n’ont que cinq ou six colonnes
par main. Sa septième colonne ne contient que les touches mortes ^ et ¨, également
disponibles sur la couche Maj + AltGr. Mais les notes d’analyse d’Ergopti ne cachent
rien. Sur un clavier où il manque des touches, leurs caractères manquent aussi, et «
Ergopti n’a pas de “z” sur un Corne »{en: Ergopti has no « z » on a Corne}. Il faut
alors déplacer les caractères absents vers une couche du micrologiciel.

C’est pourquoi l’analyseur d’Ergopti mesure les dispositions sur plusieurs claviers. On
y trouve des ISO, ANSI, JIS et ABNT à rangées décalées et une simple grille orthogonale.
S’y ajoutent des modèles comme le Corne, le Planck, l’ErgoDox, le Moonlander et le
Kinesis Advantage. Comparer une disposition ISO à une disposition ErgoDox serait
injuste, car la seconde aura une meilleure note du seul fait de distances plus courtes.
Pour une comparaison juste, il faut choisir le même clavier pour toutes les dispositions
dans le [comparateur d’Ergopti Lab](page:lab-compare). On peut aussi commencer par
[essayer une disposition](page:lab-try) sur le clavier dessiné à l’écran.

## Que faut-il retenir ?

- Le décalage des rangées vient des leviers des machines à écrire.
- Un clavier orthogonal est une grille droite, et des colonnes décalées suivent la longueur des doigts.
  Un clavier en deux parties place chaque main devant son épaule, et le tenting incline les deux moitiés.
- Les touches de pouce et les couches remplacent beaucoup de touches sur les claviers compacts comme le
  Corne.
- QMK et ZMK programment ces claviers, mais c’est toujours la disposition de l’ordinateur qui produit les
  caractères.
- Dans les études, les modèles en deux parties et en tente améliorent certaines postures du poignet, mais
  les preuves qu’un clavier, quel qu’il soit, évite la douleur sont limitées.
- Mieux vaut vérifier que la disposition convient au clavier : [Ergopti](page:ergopti) a besoin de plus
  de colonnes que n’en a un Corne.

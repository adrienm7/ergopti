---
type: article
slug: what-are-home-row-mods
locale: fr
translates: '9a357b21848c'
title: Que sont les modificateurs sur la rangée de repos ?
summary: 'Les modificateurs sur la rangée de repos (home-row mods) donnent un second rôle aux lettres sous les doigts. Un appui bref sur A tape « a », un appui long donne Ctrl, Maj, Alt ou la touche système. Les mains ne bougent plus, mais taper vite peut déclencher un modificateur par erreur : les délais comptent donc.'
description: 'Les home-row mods expliqués : touches tap-hold, mod-tap, ordres GACS et CAGS, déclenchements par erreur, et réglages dans QMK, ZMK, kanata et Karabiner.'
keywords:
  - home row mods définition
  - home row mods en français
  - modificateurs sur la rangée de repos
  - home row mods qmk
  - home row mods zmk
  - home row mods kanata
  - home row mods karabiner
  - touche tap hold
  - mod tap
  - tapping term
  - permissive hold
  - GACS ou CAGS
  - touche à double fonction clavier
---

Ctrl, Maj, Alt et la touche Windows ou Commande se trouvent sur les bords d’un
clavier ordinaire. Pour faire Ctrl+C, il faut tendre l’auriculaire vers un coin ou
déplacer toute la main. Les modificateurs sur la rangée de repos (en anglais,
<span lang="en">home row mods</span>) amènent ces touches sous les doigts, sur les
lettres où ils reposent déjà. Cet article explique comment cela marche, pourquoi cela
peut mal tourner et quels réglages rendent l’ensemble fiable.

## Qu’est-ce qu’une touche tap-hold ?

Une touche [tap-hold](term:tap-hold) a deux rôles : un appui bref et un appui long
font deux choses différentes. L’appui bref s’appelle <span lang="en">tap</span> en
anglais, et l’appui long <span lang="en">hold</span>. C’est le clavier ou un programme
qui devine lequel des deux est voulu, d’après la durée de l’appui et les autres touches
pressées autour.

La plus courante est le [mod-tap](term:mod-tap) : une touche qui tape un caractère
normal sur un appui bref et sert de [touche de modification](term:modifier-key) quand
on la maintient. D’après la documentation du micrologiciel QMK, elle « agit comme un modificateur quand elle est maintenue, et comme une touche
ordinaire sur un appui bref »{en: acts like a modifier when held, and a regular
keycode when tapped}. Dans QMK, elle s’écrit `MT(MOD_LCTL, KC_A)`, ou, avec un
raccourci, `LCTL_T(KC_A)`. ZMK, un autre micrologiciel de clavier, appelle la même
idée « hold-tap » et fournit un comportement tout prêt, `&mt`, qui s’écrit par exemple
`&mt LSHIFT A`.

Le [layer-tap](term:layer-tap) est un proche cousin : le maintenir fait passer à une
autre [couche](term:layer). Les couches ont leur propre article,
[Que sont les couches d’un clavier ?](article:what-are-keyboard-layers).

::demo{name="tap-hold-timeline"}

## Comment les modificateurs se placent-ils sur les lettres ?

Les [modificateurs sur la rangée de repos](term:home-row-mods) sont des mod-taps
placés sur les huit lettres de la [rangée de repos](term:home-row). C’est là que les
doigts se posent dans la [frappe à l’aveugle](term:touch-typing). Chaque doigt reçoit
un modificateur, en miroir d’une main à l’autre. Sur un clavier
[QWERTY](term:qwerty), ce sont donc A, S, D et F à gauche, et J, K, L et ; à droite.

Un appui bref sur ces touches tape les lettres comme d’habitude. En maintenir une et
en presser une autre donne un raccourci : F maintenue avec un appui sur C peut ainsi
faire Maj+C ou Ctrl+C, selon l’ordre choisi.

::demo{name="home-row-mods-demo"}

### Que veulent dire GACS et CAGS ?

Les quatre lettres donnent le modificateur de chaque doigt, de l’auriculaire à
l’index :

- **GACS** : GUI (la touche Windows ou Commande) sur l’auriculaire, Alt sur
  l’annulaire, Ctrl sur le majeur, Maj (<span lang="en">Shift</span>) sur l’index. En
  QWERTY, cela donne A = GUI, S = Alt, D = Ctrl, F = Maj, et la même chose en miroir
  sur ; L K J.
- **CAGS** : Ctrl sur l’auriculaire, Alt sur l’annulaire, GUI sur le majeur, Maj sur
  l’index.

Le guide de precondition, très lu sur le sujet, recommande GACS pour Windows et Linux.
Il ajoute que « CAGS est à macOS ce que GACS est à Windows/Linux/BSD »{en: CAGS is to
MacOS as GACS is to Windows/Linux/BSD}. Sur un Mac, la touche Commande fait le travail
que Ctrl fait ailleurs, et mérite donc un doigt fort comme le majeur. Le guide parle
aussi de GASC. En revanche, l’auteur juge mauvais l’ordre habituel de la rangée du bas,
repris tel quel (Maj, Ctrl, GUI, Alt), car il surcharge l’auriculaire. Ce sont des
conventions, pas des règles : le bon ordre est celui qui met les modificateurs les
plus utilisés sous les doigts les plus sûrs.

## En valent-ils la peine ?

L’essai en vaut la peine quand les raccourcis occupent une grande part de la journée, quand le clavier
a peu de touches ou quand ses coins semblent trop loin. Ils conviennent moins à qui tape vite, surtout
de la prose, ou cherche un réglage qui marche du premier coup. Ceux qui les gardent donnent trois raisons.

- **Moins d’étirements.** Un raccourci ne demande plus de tendre l’auriculaire vers un
  coin, et les deux mains restent sur la rangée de repos.
- **Un travail partagé entre les deux mains.** Comme chaque modificateur existe des
  deux côtés, une main peut le maintenir pendant que l’autre tape la lettre.
- **Des claviers plus petits.** Un [clavier compact](term:compact-keyboard) ou un
  [clavier en deux parties](term:split-keyboard) avec peu de touches n’a pas toujours
  la place pour huit modificateurs à part. Voir
  [Claviers orthogonaux, à colonnes décalées et en deux parties](article:what-are-ortholinear-and-split-keyboards).

Certains les choisissent pour leur confort. Aucune étude solide ne montre qu’ils
évitent une douleur ou une blessure : le confort annoncé relève donc de l’expérience
personnelle, pas du conseil médical. Si taper fait mal, il faut voir un professionnel
de santé. L’article
[sur l’ergonomie du clavier et les lésions dues aux gestes répétitifs](article:typing-ergonomics-and-rsi)
résume ce que disent les sources médicales.

## Pourquoi se déclenchent-ils par erreur ?

Toute la difficulté est dans la durée des appuis. Une lettre de la rangée de repos est
pressée des milliers de fois par jour. Or les gens qui tapent vite n’attendent pas
d’avoir relâché une touche pour presser la suivante. Leurs doigts _roulent_ : la touche suivante
s’enfonce alors que la précédente est encore maintenue pour quelques millisecondes. Au
moment où elle est pressée, une touche tap-hold ne peut pas savoir si elle commence un
mot ou un raccourci. Elle doit donc attendre, et deviner.

Il en résulte trois problèmes courants :

1. **Les déclenchements par erreur.** Dans « as » tapé rapidement, S s’enfonce avant que
   A ne remonte. Le clavier comprend « A maintenue (un modificateur) + S »{fr: hold A (a modifier) + S}, un raccourci
   que personne n’a voulu.
2. **Les lettres en retard.** Tant que la touche hésite, rien n’apparaît. Si l’attente est
   longue, les lettres semblent lentes ou arrivent en retard.
3. **Les appuis longs manqués.** Un raccourci était voulu, mais la touche a été relâchée
   trop vite, et c’est une lettre qui sort.

Le guide de precondition cite d’autres pièges. Une touche tapée puis aussitôt maintenue
peut répéter sa lettre toute seule (il donne l’exemple de `camelllll`). Certains réglages
s’entendent mal avec les clics de la souris. Au bout du compte, chacun règle ces touches
selon sa propre vitesse.

## Quels réglages les rendent fiables ?

Chaque outil a ses propres noms. Voici les grandes idées, avec ceux de QMK et de ZMK.

### Le délai d’appui

Le [délai d’appui](term:tapping-term) (<span lang="en">tapping term</span>) est la durée
au bout de laquelle un appui compte comme un appui long. QMK l’appelle `TAPPING_TERM`, et
ZMK `tapping-term-ms` ; les deux documentations donnent 200 ms par défaut. Pour le guide
de precondition, c’est le réglage essentiel. La plupart des gens choisissent une valeur
entre 150 et 220 ms, en la baissant petit à petit plutôt qu’en partant de trop bas. Un
délai plus long évite des appuis longs involontaires, mais rend le modificateur plus lent
à venir ; un délai plus court fait l’inverse. QMK sait aussi régler ce délai touche par
touche (`TAPPING_TERM_PER_KEY`), ce qui est utile, car un auriculaire est plus lent qu’un
index.

### Permissive Hold

Avec [Permissive Hold](term:permissive-hold), QMK choisit l’appui long dès qu’une autre
touche est pressée _et relâchée_ pendant que la touche tap-hold est encore enfoncée. Il
n’attend même pas la fin du délai d’appui. C’est bien ce qui se passe dans un vrai raccourci : F est
maintenue, C est tapée, puis F est relâchée. Dans un roulement, au contraire, la première
touche est en général relâchée d’abord, et reste donc un appui bref. L’équivalent le plus
proche est la variante `balanced` dans ZMK, et `tap-hold-release` dans kanata. D’après le
guide, Permissive Hold aide avec un délai d’appui long, mais peut provoquer des
déclenchements par erreur avec un délai court.

### Hold On Other Key Press

[Hold On Other Key Press](term:hold-on-other-key-press) choisit l’appui long dès qu’une
autre touche s’enfonce. Les raccourcis deviennent instantanés, ce qui convient à une touche
de pouce ou à un modificateur dédié. Sur des lettres, en revanche, chaque roulement se
transforme en raccourci. Pour les modificateurs sur la rangée de repos, le guide juge donc
ce réglage « fortement déconseillé »{en: strongly discouraged}. QMK l’appelle
`HOLD_ON_OTHER_KEY_PRESS` ; la variante `hold-preferred` de ZMK et `tap-hold-press` de
kanata se comportent de la même façon.

### L’appui répété

Presser de nouveau une touche que l’on vient de taper sert probablement à répéter la lettre,
et non à maintenir un modificateur. Le délai où cela s’applique se règle avec
`QUICK_TAP_TERM` dans QMK et `quick-tap-ms` dans ZMK. Pour les modificateurs sur la rangée de repos, le
guide suggère une valeur faible ou nulle, qui empêche une lettre de se répéter alors qu’un
appui long était voulu.

### Ignorer les appuis longs pendant une frappe rapide

En pleine rafale de frappe, on ne veut presque jamais de modificateur. Avec
`require-prior-idle-ms`, dans ZMK, une touche pressée peu après une autre donne toujours un
appui bref. L’option **Flow Tap** (`FLOW_TAP_TERM`), plus récente, fait la même chose dans
QMK. À lui seul, ce réglage supprime beaucoup de déclenchements par erreur.

### Les règles de la main opposée

La plupart des vrais raccourcis se font à deux mains : la gauche maintient un modificateur,
la droite tape une lettre. La plupart des déclenchements par erreur, eux, se produisent sur
une seule main, pendant un roulement. Plusieurs outils en tirent parti :

- **Chordal Hold** (`CHORDAL_HOLD`), dans QMK, tranche pour l’appui bref quand la touche
  suivante est du même côté.
- Dans ZMK, `hold-trigger-key-positions` énumère les touches qui peuvent déclencher l’appui
  long ; les autres donnent un appui bref. L’option `hold-trigger-on-release` laisse quand
  même les modificateurs d’une même main se combiner.
- `tap-hold-opposite-hand`, dans kanata, tranche pour l’appui long quand une touche de l’autre
  main est pressée. Un bloc `defhands` y dit à quelle main appartient chaque touche.
- Le guide de precondition décrit les <span lang="en">bilateral combinations</span>, un ajout
  de la communauté créé par Manna Harbour sur la même idée.

Kanata reprend aussi l’idée de l’inactivité préalable avec `require-prior-idle`, que son guide
de configuration présente comme l’équivalent de celle de ZMK.

La page de ZMK donne enfin un exemple de « modificateurs sur la rangée de repos
affranchis du temps »{en: timeless home row mods}. On y trouve à la fois la variante
`balanced`, `require-prior-idle-ms` et les règles de position.

## Quels autres problèmes peut-on rencontrer ?

La durée des appuis est le principal problème, mais pas le seul.

- **Les clics de la souris.** Un mod-tap n’envoie son modificateur qu’une fois l’appui long
  reconnu, et Maj+clic peut donc arriver en retard. L’option **Speculative Hold** de QMK est
  faite pour supprimer ce retard. Le guide de precondition ajoute que le micrologiciel d’un
  clavier ne voit pas les clics de la souris.
- **Les menus qui s’ouvrent tout seuls.** Un appui sur Alt ou sur la touche Windows seule peut
  ouvrir un menu. Le guide de precondition met en garde contre cet effet avec le réglage
  <span lang="en">retro tap</span> de QMK.
- **La répétition des touches.** Dans Karabiner-Elements, une touche `to_if_alone` envoie son
  appui et son relâchement en même temps, et ne peut donc pas se répéter.

D’après la documentation de QMK, il n’existe pas de configuration parfaite pour tout le monde.
Elle propose comme point de départ un délai d’appui de 250 ms, avec Permissive Hold et les
règles de la main opposée.

## Peut-on s’en servir sous Windows ou sur un Mac sans clavier spécial ?

Oui, avec un programme comme kanata ou Karabiner-Elements, mais un clavier programmable aide. Ces modificateurs peuvent se trouver à deux endroits.

### Dans le micrologiciel du clavier

Le [micrologiciel](term:keyboard-firmware) est le programme qui tourne dans le clavier.
[QMK](term:qmk) et [ZMK](term:zmk) équipent beaucoup de claviers sur mesure ou de passionnés.
C’est le clavier lui-même qui envoie « Ctrl » ou « a » : tout fonctionne donc avec n’importe
quel système d’exploitation, sans aucun logiciel, et sur tous les ordinateurs où on le
branche. Encore faut-il que le clavier accepte ce micrologiciel.

### Dans un logiciel sur l’ordinateur

Un logiciel peut lire les touches et les réécrire avant que les applications ne les voient. Il
fonctionne donc avec le clavier ordinaire d’un ordinateur portable.

- [kanata](term:kanata) tourne sur Windows, macOS et Linux et possède toute une famille
  d’actions tap-hold : `tap-hold`, `tap-hold-press`, `tap-hold-release`,
  `tap-hold-release-keys`, `tap-hold-except-keys` et `tap-hold-opposite-hand`.
- [Karabiner-Elements](term:karabiner-elements), sur macOS, construit une touche tap-hold avec
  deux parties d’une règle. La partie `to_if_alone` dit quoi envoyer quand la touche est pressée seule,
  et `to_if_held_down` quoi envoyer quand elle est maintenue.
- [AutoHotkey](term:autohotkey), sur Windows, peut reproduire ce comportement dans un script,
  mais il faut écrire soi-même la gestion des délais.

Un logiciel intervient un cran après le micrologiciel et doit donc veiller à ne pas ajouter de
retard. De plus, il ne fonctionne que sur les ordinateurs où il est installé.

### Que fait Ergoptia ?

[Ergoptia](page:ergoptia), l’application gratuite qui accompagne la disposition
[Ergopti](term:ergopti), a son propre moteur de tap-hold sur Windows, macOS et
Linux {{data:platforms.ergoptia.linux.badge}}. Voici
précisément ce qu’il fait :

- **Des modificateurs sur la rangée de repos, à activer.** Ils sont désactivés par défaut, car faire
  attendre une lettre doit rester un choix. Une fenêtre les règle : l’ordre est d’abord GACS sur Windows et Linux, et CAGS
  sur macOS. D’autres ordres, comme GASC, sont prêts à l’emploi, et chaque touche peut aussi recevoir un
  modificateur au choix.
- **Des protections contre les erreurs.** Par défaut, un modificateur n’agit que sur les touches de l’autre main.
  Une lettre tapée juste après une autre reste toujours une lettre, de même qu’une touche tapée puis aussitôt
  pressée de nouveau. Sinon, la lettre attend. Elle devient un modificateur si une touche de l’autre main est tapée
  pendant ce temps, ou si l’appui dure assez longtemps. Chaque délai se change, et la fenêtre a un
  champ d’essai qui dit, pour chaque lettre, ce qu’elle est devenue et pourquoi.
- **Les Callum mods, pour ne jamais attendre.** Les lettres restent de simples lettres, et la rangée de repos donne
  des [modificateurs rémanents](term:callum-mods) tant qu’une touche de couche est maintenue.
- **Des tap-holds autour des lettres.** Ils ont leurs propres réglages, et se trouvent au bord du bloc des
  lettres : Verr. Maj, Tab, Échap, Maj, Ctrl, Alt, AltGr, Espace, Entrée, Retour
  arrière et Suppr. Selon le système, les touches Windows, Commande, Option ou Fn s’y ajoutent. D’origine, Verr. Maj donne Entrée sur un appui bref et Ctrl quand
  on la maintient (Commande sur macOS). La touche Alt gauche (Commande gauche sur macOS) donne
  Retour arrière sur un appui bref et une couche de navigation quand on la maintient. Chaque
  touche, chaque action et chaque délai se change depuis le menu.
- **Un seul délai pour ces touches-là.** Le même seuil y sépare l’appui bref de l’appui long, {{data:tap_hold.ergoptia.default_activation_ms}} ms par défaut, tant qu’une touche
  n’a pas reçu le sien.
- **Windows et Linux.** Pour la plupart des touches, le moteur d’Ergoptia choisit l’appui long
  dès que la touche s’enfonce, si bien qu’un raccourci ou un clic marche tout de suite. Le
  relâchement ne compte comme un appui bref que s’il arrive avant le seuil, sans autre touche
  entre-temps. Pour les touches prises dans le fil du texte, comme Espace, Entrée ou Retour
  arrière, c’est l’ordre des relâchements qui décide. L’appui est bref si la touche remonte la
  première, ou si l’on roule déjà vers une deuxième touche. Il est long si c’est la touche
  pressée pendant ce temps qui remonte la première. C’est la même idée que Permissive Hold. Sur
  Windows, le moteur est construit avec AutoHotkey ; sur Linux
  {{data:platforms.ergoptia.linux.badge}}, il lit le clavier par l’interface evdev du noyau et
  écrit par uinput.
- **macOS.** Ergoptia écrit des règles pour Karabiner-Elements, qui traite les touches en dessous
  du niveau des applications. Pour les touches qui entourent les lettres, ces règles ne tiennent pas compte de l’ordre des
  relâchements. Les combinaisons très rapides sur les touches de frappe deviennent donc des appuis brefs.

La [page des fonctions d’Ergoptia](page:ergoptia-features) montre les réglages d’origine de
chaque système. Si le clavier utilise QMK ou ZMK, les modificateurs de son micrologiciel gardent un avantage sur tout logiciel : ils suivent le clavier
sur chaque ordinateur.

## Par où commencer ?

1. **Choisir un outil.** Si le clavier fonctionne avec QMK ou ZMK, autant se servir de son
   micrologiciel. Sinon, un logiciel fait l’affaire : Ergoptia, kanata, ou
   Karabiner-Elements sur un Mac.
2. **Choisir un ordre.** GACS sur Windows et Linux, CAGS sur macOS : c’est un point de départ
   courant, à reproduire en miroir sur les deux mains.
3. **Partir de réglages prudents.** Le délai d’appui d’origine, ou un peu plus, convient pour
   débuter. On y ajoute les options qui favorisent l’appui bref pendant la frappe (Flow Tap ou
   inactivité préalable, règles de la main opposée). Sur les lettres, mieux vaut éviter Hold On
   Other Key Press.
4. **Se servir de l’autre main.** Maintenir le modificateur d’une main et presser la touche de
   l’autre est l’habitude qui rend les déclenchements par erreur rares.
5. **Changer un seul réglage à la fois.** Après quelques jours de frappe normale, en notant quand
   se produit une erreur, on ne corrige que le réglage qui l’explique.
6. **Prévoir un temps d’apprentissage.** Il faut du temps aux doigts pour relâcher les touches
   nettement. Certains gardent un ou deux modificateurs ordinaires en plus, souvent Maj sur une
   touche de pouce.

## Que faut-il retenir ?

- Une touche tap-hold tape une chose sur un appui bref et une autre sur un appui long ; pour un
  mod-tap, l’appui long est un modificateur.
- Les modificateurs sur la rangée de repos mettent Ctrl, Maj, Alt et la touche système sur les
  huit lettres de cette rangée, dans un ordre comme GACS ou CAGS.
- Leur point faible est la frappe rapide, car un roulement peut ressembler à un raccourci.
- Le délai d’appui, Permissive Hold, l’appui répété, l’inactivité préalable ou Flow Tap, et les
  règles de la main opposée sont les réglages qui corrigent la plupart des erreurs.
- Un micrologiciel (QMK, ZMK) fonctionne partout, avec un clavier compatible ; un logiciel
  (kanata, Karabiner-Elements) fonctionne avec n’importe quel clavier, sur l’ordinateur où il est
  installé.
- [Ergoptia](page:ergoptia) propose ces modificateurs sur Windows, macOS et Linux
  {{data:platforms.ergoptia.linux.badge}}, désactivés par défaut, et les [Callum mods](term:callum-mods) pour ne
  jamais attendre.

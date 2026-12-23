---
type: article
slug: how-to-make-a-custom-keyboard-layout
locale: fr
translates: '5e8a9dd8bc24'
title: Comment créer sa propre disposition de clavier ?
summary: 'Chaque système a son format : une DLL sur Windows, souvent tirée d’un fichier KLC, un fichier XML .keylayout sur macOS, des fichiers de symboles XKB sur Linux. On peut aussi remapper les touches avec un programme comme AutoHotkey ou kanata, ou dans le micrologiciel du clavier avec QMK ou ZMK.'
description: 'Créer une disposition de clavier sur Windows, macOS et Linux : KLC et MSKLC, .keylayout et Ukelele, XKB, outils de remappage, micrologiciels QMK et ZMK.'
keywords:
  - créer une disposition de clavier
  - personnaliser la disposition du clavier Windows
  - créer une disposition de clavier Mac
  - disposition de clavier personnalisée Linux
  - éditeur de disposition de clavier
  - fichier KLC
  - fichier keylayout
  - disposition xkb personnalisée
  - alternative à MSKLC
---

Créer une disposition de clavier, c’est décrire quel caractère tape chaque
touche, puis installer cette description sur le système. Windows utilise une DLL
de disposition, en général construite à partir d’un fichier KLC ; macOS lit un
fichier XML .keylayout, et Linux des fichiers de symboles XKB. Les programmes de
remappage et le micrologiciel du clavier offrent deux autres voies.

## Que se passe-t-il quand on appuie sur une touche ?

Un clavier n’envoie pas de lettres. Il envoie un numéro qui désigne la touche
physique, le [scancode](term:scancode). La documentation de Microsoft décrit la
suite sur Windows : le pilote du clavier convertit ce scancode en
[code de touche virtuelle](term:virtual-key-code). La disposition de clavier décide
ensuite du caractère à produire, « en tenant compte de l’état des touches Maj et
Verr. Maj »{en: taking into account the state of the Shift and Caps Lock keys}.
macOS et Linux suivent la même idée avec leurs propres noms : un code de touche,
puis un [keysym](term:keysym) ou un caractère.

Une [disposition de clavier](term:keyboard-layout) est donc un tableau. À chaque
touche et à chaque [niveau](term:shift-level) (seule, avec Maj, avec
[AltGr](term:altgr), avec Maj + AltGr) correspond un caractère ou une
[touche morte](term:dead-key). Il suffit de changer le tableau pour que le même
clavier tape d’autres lettres.

::demo{name="keycode-inspector"}

Ce tableau peut être modifié à trois endroits :

| Où                          | Exemples                            | Fonctionne sans autre logiciel ouvert ? | Suit le clavier sur un autre ordinateur ?                   |
| --------------------------- | ----------------------------------- | --------------------------------------- | ----------------------------------------------------------- |
| Le système d’exploitation   | KLC/DLL, .keylayout, XKB            | Oui                                     | Non                                                         |
| Un programme de remappage   | AutoHotkey, Karabiner, kanata, keyd | Non, le programme doit tourner          | Non                                                         |
| Le micrologiciel du clavier | QMK, ZMK                            | Oui                                     | Oui, mais il envoie des codes de touche, pas des caractères |

## Comment créer une disposition sur Windows ?

Une disposition Windows est une petite DLL placée dans le dossier du système. On
l’écrit rarement à la main : on décrit plutôt la disposition dans un fichier
texte, qu’un outil se charge de compiler.

### Le fichier KLC et MSKLC

L’outil classique est le [Keyboard Layout Creator](term:msklc) (MSKLC) de
Microsoft. Il enregistre un [fichier KLC](term:klc-file), une simple description
en texte des touches, des niveaux et des touches mortes, puis construit la DLL et
son programme d’installation. La version proposée au téléchargement est la 1.4.
Sa page cite Windows 10, XP, 2000 et Server 2003 parmi les systèmes pris en
charge, ce qui montre l’âge de l’outil.

Il a deux grandes limites :

1. **Son âge.** Sa page de téléchargement ne cite que Windows 10 et des systèmes
   plus anciens.
2. **Les touches mortes enchaînées.** Windows sait enchaîner les touches mortes,
   l’une menant à une autre. Mais comme l’écrivait Michael S. Kaplan en 2004 sur
   son blog Sorting It All Out, « cette fonction n’est pas prise en charge par
   MSKLC pour le moment »{en: this feature is not currently supported by MSKLC}.

### Les autres outils pour Windows

Des éditeurs commerciaux comme KbdEdit vont plus loin que MSKLC. C’est avec
KbdEdit qu’est actuellement construit l’installateur Windows d’Ergopti, comme
l’indique sa [page d’installation](page:ergopti-installation). Le dépôt d’Ergopti
a aussi son propre compilateur, qui se passe de MSKLC, du Windows Driver Kit et de
KbdEdit. À partir d’un fichier KLC, il écrit la DLL de la disposition pour les
systèmes 32 bits, 64 bits et ARM64. Il produit aussi la copie 32 bits que garde un
Windows 64 bits, puis relit chaque fichier pour vérifier qu’il correspond bien à la
disposition.

Une fois installée, la disposition s’ajoute parmi les options de la langue, dans
**Paramètres > Heure et langue > Langue et région**.

## Comment créer une disposition sur un Mac ?

macOS lit des [fichiers .keylayout](term:keylayout-file). La note technique TN2056
d’Apple en décrit le format : un « fichier texte XML
valide »{en: valid text XML file} d’extension `.keylayout`, dont l’élément racine
est `<keyboard>`. Chaque code de touche y mène à un caractère, à peu près ainsi :

```xml
<key code="0" output="a"/>
```

### Où placer le fichier

TN2056 donne les dossiers : `/Library/Keyboard Layouts/` pour tous les
utilisateurs du Mac, ou `~/Library/Keyboard Layouts/` pour un seul. Plusieurs
dispositions et leurs icônes peuvent voyager ensemble dans un dossier `.bundle`,
qui accepte aussi des noms traduits. D’après la note, il faut fermer puis rouvrir
sa session avant de voir apparaître la disposition. TN2056 est archivée (sa
dernière révision date de 2009), mais le format qu’elle décrit est toujours celui
qu’Ukelele, présenté plus bas, enregistre pour les versions actuelles de macOS.

Il reste à ouvrir **Réglages Système > Clavier > Saisie de texte > Modifier**, à
cliquer sur **+** et à choisir la disposition. Une disposition personnelle apparaît
souvent sous la langue qu’elle déclare, ou sous « Autres ».

### Ukelele

Modifier du XML à la main expose aux erreurs. [Ukelele](term:ukelele), de John
Brownie, du SIL, est « un éditeur de dispositions de clavier Unicode facile à
utiliser pour macOS »{en: a user-friendly Unicode Keyboard Layout Editor for macOS}.
On y glisse des caractères sur le dessin d’un clavier, et le fichier .keylayout
s’écrit tout seul. Le logiciel est gratuit, et sa dernière version
fonctionne avec macOS 12 et les suivantes.

## Comment créer une disposition sur Linux ?

Les environnements de bureau de Linux utilisent [XKB](term:xkb), l’extension
clavier de X. Les dispositions livrées avec le système viennent du projet
xkeyboard-config, où chaque langue a son fichier de symboles. Une variante y
énumère des touches et leurs niveaux :

```text
xkb_symbols "myvariant" {
    include "fr(basic)"
    name[Group1] = "French (my variant)";
    key <AE02> { [ eacute, 2, asciitilde, Eacute ] };
};
```

Ici, `<AE02>` est la touche physique située deux places à droite de celle du coin
supérieur gauche, et les quatre noms sont ses quatre niveaux. La documentation de
xkbcommon décrit le format en entier.

### X11 et Wayland

La façon de charger une disposition dépend de la session :

- **X11 (Xorg).** `setxkbmap` « configure le clavier pour qu’il utilise la
  disposition définie par les options données sur la ligne de
  commande »{en: maps the keyboard to use the layout determined by the options
  specified on the command line}, par exemple `setxkbmap fr myvariant`. Le serveur
  X compile la disposition à partir de `/usr/share/X11/xkb`.
- **Wayland.** Chaque compositeur lit la disposition grâce à libxkbcommon, « une
  bibliothèque qui met en œuvre la spécification
  XKB »{en: a library implementing the XKB specification}. Dans GNOME et KDE
  Plasma, la disposition se choisit dans les réglages ; des compositeurs comme Sway
  ou Hyprland prennent son nom dans leur propre fichier de configuration.

L’installateur Linux d’Ergopti montre bien ce qu’il faut arbitrer. La méthode
qu’il recommande place la disposition dans un dossier d’extension,
`/usr/share/xkeyboard-config.d/ergopti/`, sans toucher aux fichiers du système.
Elle demande libxkbcommon 1.13.0 ou plus récent, xkeyboard-config 2.45 ou plus
récent, et une session Wayland. Xorg compile en effet les dispositions avec son
propre outil et ne lit jamais ce dossier. L’ancienne méthode modifie directement
`/usr/share/X11/xkb/`, avec une sauvegarde numérotée de chaque fichier ; elle
fonctionne avec toutes les versions, et avec X11.

Le fichier de la [touche Compose](term:compose-key), `~/.XCompose`, est un tableau
à part, consacré aux suites de plusieurs touches. Les dispositions Linux s’en
servent souvent pour des caractères supplémentaires.

::demo{name="layout-format-viewer"}

## Peut-on remapper des touches sans créer de disposition ?

Oui. Un programme de [remappage](term:key-remapping) intercepte les touches
pressées et en envoie d’autres. Il est plus rapide à mettre en place qu’une vraie
disposition et fait des choses qui lui sont impossibles. Il peut par exemple ajouter
des [couches](term:layer) ou des touches [tap-hold](term:tap-hold), où un appui bref
et un appui long font deux choses. En contrepartie, le programme doit rester ouvert,
et certains logiciels ou jeux voient les touches d’origine.

- **[AutoHotkey](term:autohotkey)** (Windows). Une ligne comme `a::b` suffit pour
  que A se comporte comme B. Sa documentation prévient que cette méthode n’est
  « généralement pas aussi pure et efficace qu’un remappage fait directement dans le
  registre de Windows »{en: generally not as pure and effective as remapping
  directly via the Windows registry}. Elle rappelle aussi que le script doit rester
  ouvert.
- **[Karabiner-Elements](term:karabiner-elements)** (macOS), « un outil puissant et
  stable pour personnaliser le clavier sur macOS »{en: a powerful and stable
  keyboard customizer for macOS}. Il est gratuit.
- **[kanata](term:kanata)** (Windows, macOS, Linux), « un outil de remappage du
  clavier multiplateforme »{en: a cross-platform software keyboard remapper}, avec
  des couches, des touches tap-hold et des macros.
- **keyd** (Linux), un service qui agit sur tout le système, au niveau des entrées
  du noyau (evdev et uinput). Il ne dépend donc ni de X11 ni de Wayland.

[Ergoptia](page:ergoptia), l’application d’Ergopti, procède de cette façon, par-dessus
la disposition installée. Elle ajoute des touches tap-hold, des couches et des
[hotstrings](term:hotstring), avec AutoHotkey sur Windows, Hammerspoon sur macOS et
un moteur evdev sur Linux.

## Peut-on mettre la disposition dans le clavier lui-même ?

Sur un clavier programmable, oui. [QMK](term:qmk) et [ZMK](term:zmk) sont des
[micrologiciels de clavier](term:keyboard-firmware) libres. On écrit un
[plan de touches](term:keymap) (<span lang="en">keymap</span>), que l’on installe
ensuite dans le clavier. ZMK se présente comme un « micrologiciel de clavier moderne
et libre »{en: modern, open source keyboard firmware}, « pensé d’abord pour le sans
fil »{en: wireless first} et sous licence MIT.

Cette solution a une grande limite pour des langues comme le français. Le clavier
continue d’envoyer des codes de touche, et c’est la disposition de l’ordinateur qui
en fait des caractères. Le micrologiciel sait donc déplacer des touches et ajouter
des couches. Mais pour taper é, il faut en général encore une disposition du système
qui contienne é, ou une touche morte du côté de l’ordinateur. QMK peut aussi envoyer
des caractères Unicode. D’après sa documentation, cependant, chaque système
d’exploitation demande alors son propre réglage, ce qui ne marche donc pas sur
n’importe quel ordinateur où l’on branche le clavier. Notre article sur les
[claviers orthogonaux et en deux parties](article:what-are-ortholinear-and-split-keyboards)
présente ces claviers.

## Comment Ergopti publie-t-elle sa disposition pour trois systèmes ?

Ergopti part d’une source unique, d’où sont tirés les fichiers de chaque système :

| Système | Ce que l’on installe                                                      | Comment c’est construit                                                          |
| ------- | ------------------------------------------------------------------------- | -------------------------------------------------------------------------------- |
| Windows | Un installateur (`Ergopti_windows.exe`) qui déclare la DLL                | KbdEdit aujourd’hui ; le générateur de KLC et de DLL du dépôt est prêt lui aussi |
| macOS   | Un `.bundle` avec des fichiers `.keylayout` ISO et ANSI                   | Un générateur en Python, qui écrit et vérifie chaque `.keylayout`                |
| Linux   | Des fichiers XKB (symboles et types) et XCompose, installés par un script | Un convertisseur du `.keylayout` vers XKB                                        |

La [page d’installation](page:ergopti-installation) donne les étapes pour chaque
système.

## Peut-on créer sa disposition dans le navigateur ?

Oui, avec [Ergopti Lab](page:lab). Son éditeur ouvre une disposition, permet d’en
modifier les touches et les niveaux, et enregistre le résultat dans des fichiers.
D’après ses notes de conception, on peut télécharger :

1. la source de la disposition, dans un fichier TOML d’Ergopti ;
2. un `.keylayout` pour chaque variante (ISO, ANSI) et, sur le site, un bundle macOS
   dans une archive ZIP ;
3. les fichiers XKB pour Linux dans une archive ZIP (symboles, XCompose et types) ;
4. un fichier `.klc` pour Windows, une fois remplies les options de Windows
   (étiquette de langue, LCID et nom de la DLL).

Les fichiers s’ouvrent avec le sélecteur du navigateur et s’enregistrent comme des
téléchargements : rien ne quitte donc l’ordinateur. Les fichiers XKB et KLC sont
construits par le même code que les outils du dépôt. Avant d’installer quoi que ce
soit, on peut mesurer sa disposition avec le [comparateur](page:lab-compare).

## Que faut-il retenir ?

- Une disposition est un tableau qui mène des touches physiques aux caractères, pour
  chaque niveau.
- Sur Windows, un fichier KLC est compilé en DLL ; MSKLC fonctionne encore, mais il
  est ancien et ne sait pas enchaîner les touches mortes.
- Sur macOS, c’est un fichier XML .keylayout dans `Library/Keyboard Layouts`, et
  Ukelele est le moyen le plus simple de le construire.
- Sur Linux, ce sont des fichiers de symboles XKB, chargés différemment par X11 et
  par Wayland.
- Les outils de remappage (AutoHotkey, Karabiner-Elements, kanata, keyd) doivent
  rester ouverts ; un micrologiciel (QMK, ZMK) déplace les touches, mais dépend
  toujours de la disposition de l’ordinateur pour les caractères.
- [Ergopti Lab](page:lab) sait produire les fichiers des trois systèmes à partir
  d’une seule source.

---
type: article
slug: how-to-move-from-karabiner-elements
locale: fr
translates: '802b580e4a99'
title: Que deviennent les règles Karabiner avec Ergoptia ?
summary: 'Sur Mac, Ergoptia se sert de Karabiner-Elements pour ses propres tap-holds : il reste donc installé. Ergoptia lit les règles et indique celles que ses réglages peuvent reproduire. Les autres restent dans Karabiner-Elements, sur des touches qu’Ergoptia n’utilise pas.'
description: 'Ergoptia avec Karabiner-Elements : les règles que ses réglages reproduisent, celles qui restent dans Karabiner, et comment éviter deux règles sur une touche.'
keywords:
  - alternative à karabiner
  - karabiner verr maj contrôle échap
  - importer ses règles karabiner
---

Karabiner-Elements est l’[outil de remappage](term:key-remapping) le plus connu sur Mac.
Ergoptia ne l’y remplace pas : elle s’appuie sur lui pour ses propres
[tap-holds](term:tap-hold), ces touches dont un appui bref et un appui long font deux
choses. Reste à savoir qui règle quelle touche.

## Quel fichier Ergoptia lit-elle ?

Le fichier à déposer dans la fenêtre d’import est `~/.config/karabiner/karabiner.json`,
ou un fichier de règles du dossier `~/.config/karabiner/assets/complex_modifications`.
Ergoptia énumère toutes les règles et ne change rien d’elle-même. Le rapport est décrit
dans [l’article sur l’import des remappages](article:how-to-import-key-remaps).

## Quelles règles Ergoptia peut-elle reproduire ?

- Les changements simples, comme Verr. Maj qui devient Échap.
- Les tap-holds, comme Verr. Maj qui donne Échap sur un appui bref et Contrôle sur un
  appui long.

Le rapport ne porte que sur les touches qu’Ergoptia règle pour tous les claviers : Verr.
Maj, Espace, Entrée, les modificateurs et quelques autres. Il laisse les lettres de côté,
et le menu Tap-Holds leur réserve deux endroits. Le premier met des
[modificateurs sur la rangée de repos](article:what-are-home-row-mods), avec une règle pour
chaque main. Le second change n’importe quelle touche d’un clavier choisi.

## Quelles règles restent dans Karabiner ?

- Les règles propres à une application ou à un clavier.
- Les touches pressées en même temps.
- Les raccourcis qui demandent un modificateur, les commandes shell et les boutons de la
  souris.

Elles continuent d’y fonctionner. Rien n’oblige à y renoncer.

## Comment éviter deux règles sur une même touche ?

Chaque touche se règle à un seul endroit. Une fois une règle copiée dans les réglages
d’Ergoptia, mieux vaut la retirer de Karabiner-Elements : deux séries de règles sur la
même touche se gênent.

## Quand mieux vaut-il écrire ses propres règles ?

Pour changer seulement quelques touches, ou pour des règles propres à une application,
Karabiner-Elements suffit très bien, et il est gratuit. Y ajouter Ergoptia devient
intéressant pour des réglages faits depuis un menu, pour les abréviations, ou pour
retrouver les mêmes réglages sur Windows et Linux
{{data:platforms.ergoptia.linux.badge}}.

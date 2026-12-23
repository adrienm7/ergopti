---
type: term
slug: jis-keyboard
locale: fr
translates: 'b1908934089c'
title: Clavier JIS
term: Clavier JIS
aliases: [clavier japonais, format JIS, clavier 106 touches, clavier 109 touches, JIS keyboard]
summary: Un clavier JIS a l’arrangement de touches utilisé au Japon. Sa barre d’espace est plus courte, et des touches supplémentaires servent à changer de mode de saisie du japonais.
description: Ce qui distingue un clavier japonais JIS des claviers ISO et ANSI, et les touches supplémentaires qu’il apporte.
---

JIS est le sigle de <span lang="en">Japanese Industrial Standards</span>, les
normes industrielles japonaises, et celle du clavier est JIS X 6002-1980. Comme
un texte japonais mêle kanas et kanjis, la frappe passe en général par une
méthode de saisie, qui convertit ce que l’on tape. Le clavier ajoute des touches
pour la commander.

Voici ce qui change par rapport à un clavier [ANSI](term:ansi-keyboard) ou
[ISO](term:iso-keyboard) :

- **La barre d’espace est plus courte**, tout comme Retour arrière, pour faire
  de la place à quatre touches de plus.
- **C’est la touche Maj de droite qui est plus courte**, et non celle de gauche.
- **Des touches supplémentaires** entourent la barre d’espace et occupent
  d’autres emplacements. L’USB définit des codes pour les touches Katakana,
  Hiragana et Zenkaku/Hankaku des claviers japonais, et Windows a des
  [codes de touches virtuelles](term:virtual-key-code) pour <span lang="en">IME
  convert</span> et <span lang="en">IME nonconvert</span>. La table des
  [scancodes](term:scancode) de Microsoft signale plusieurs touches
  <span lang="en">International</span> comme présentes sur les claviers
  japonais.

Comme l’ISO et l’ANSI, un clavier JIS garde les
[rangées décalées](term:row-stagger) classiques. Pour une autre disposition, les
touches supplémentaires proches des pouces peuvent être utiles. Des outils comme
[kanata](term:kanata) ou [AutoHotkey](term:autohotkey) savent les remapper en
Maj, en Retour arrière ou en touche de [couche](term:layer), pourvu que le
système leur attribue un code.

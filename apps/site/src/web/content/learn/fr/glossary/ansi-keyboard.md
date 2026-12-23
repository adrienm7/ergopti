---
type: term
slug: ansi-keyboard
locale: fr
translates: 'a748c11eaf7f'
title: Clavier ANSI
term: Clavier ANSI
aliases: [clavier américain, format ANSI, clavier ANSI 104 touches, ANSI keyboard]
summary: Un clavier ANSI a l’arrangement de touches courant aux États-Unis, avec une large touche Maj à gauche et une touche Entrée sur une seule rangée.
description: Ce qui distingue un clavier ANSI d’un clavier ISO, la norme qui le décrit et ce que cela change pour une disposition de clavier.
---

ANSI est le sigle de l’<span lang="en">American National Standards
Institute</span>, l’institut américain de normalisation. La norme américaine à
l’origine de cette forme est en général citée sous le nom d’ANSI-INCITS
154-1988. Un clavier américain complet a le plus souvent 104 touches, une de
moins que les 105 habituelles d’un clavier ISO.

Par rapport à un [clavier ISO](term:iso-keyboard), les différences se voient
tout de suite :

- **La touche Maj de gauche est large.** Aucune touche ne la sépare de Z. Dans
  la grille d’ISO/IEC 9995, la disposition américaine utilise cet emplacement,
  B00, pour allonger Maj.
- **La touche Entrée tient sur une seule rangée** : elle est large et plate
  plutôt que haute.

La plupart des touches sont identiques, et les deux claviers ont le même
[décalage entre les rangées](term:row-stagger). Dans sa liste des
[codes de touches virtuelles](term:virtual-key-code), Microsoft décrit souvent
les touches de ponctuation « pour le clavier ANSI américain »{en: for the US
ANSI keyboard}. Leur sens varie en effet sur les autres claviers.

Pour qui conçoit une disposition, une touche de moins, c’est un emplacement de
moins pour une lettre ou un symbole. Une disposition faite pour l’ISO, comme
l’[AZERTY](term:azerty) ou [Ergopti](term:ergopti), a besoin d’une version ANSI
qui place ailleurs le caractère de la touche manquante. C’est pour cette raison
qu’Ergopti a son propre [fichier .keylayout](term:keylayout-file) ANSI pour
macOS, présenté sur la
[page d’installation d’Ergopti](page:ergopti-installation).

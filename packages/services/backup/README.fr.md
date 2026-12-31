<!-- packages/services/backup/README.fr.md -->

# @ergopti/backup

<!-- translates: 9c4a71339472 -->

Sauvegarde les réglages, les raccourcis de texte, les dispositions, les mots appris et les statistiques dans un
seul fichier chiffré, et les restaure sur un autre ordinateur.

## Rôle

<!-- translates: 92db2dc98fe8 -->

Un seul fichier emporte vers un nouvel ordinateur ce qu’une personne a fait et ce que le programme a appris. Il va
de Windows, macOS ou Linux vers n’importe lequel des trois. Le module possède le format du fichier et l’ordre du
travail. Les réglages eux-mêmes sont copiés et remis par la sauvegarde de configuration des mises à jour.
Les mots appris sont réunis par le dictionnaire, et les statistiques voyagent par les étapes du paquet des statistiques.

## API publique

<!-- translates: 4f12c472f1a2 -->

- `src/common/backup_job.lua` (macOS et Linux) : `new(ports)` donne `save`, `open` et `restore`.
  `src/windows/backup_job.ahk` donne `Backup_Save`, `Backup_Open` et `Backup_Restore`.
- `src/common/backup_commands.lua` et `src/windows/backup_commands.ahk` : les questions des trois lignes du menu
  Configuration, leur ordre et la phrase de chaque refus.
- `src/common/backup_file.lua` et `src/windows/backup_file.ahk` : l’en-tête seul. Le format et ses raisons sont
  écrits en haut du premier.

Le mot de passe choisi pour un fichier et le code de secours des statistiques l’ouvrent chacun. Sans l’un des
deux, personne ne peut l’ouvrir.

## Un fichier qui vient de quelqu’un d’autre

<!-- translates: c383176b0e3b -->

Une sauvegarde peut contenir des fichiers `.ahk`, que le programme exécute sous Windows, et des
fichiers `.lua`, qu’il exécute sous macOS et Linux. Elle peut
aussi contenir des workflows, qui peuvent lancer une commande, et des touches liées à une action
qui lance un programme.
Une restauration :

- lit donc la liste de l’archive avant de l’ouvrir, et refuse une entrée qui sort de son
  dossier ou qui est un lien ;
- pose une question avant d’apporter du code qui n’est pas déjà là, à l’octet près. Sans
  réponse, `restore` ne change rien et renvoie `asks_code` (y a-t-il du code que cet
  ordinateur exécute, quels autres systèmes exécutent le reste, et combien de ces touches) ;
- pose la question pour le code de tous les systèmes, et dit lequel l’exécute : un dossier de
  réglages partagé avec un PC Windows y porterait un fichier `.ahk` restauré ;
- sans le code, laisse de côté le code de tous les systèmes, et retire de `config.toml` la valeur de ces touches : une telle touche ne lance
  alors rien. Celle dont la valeur est déjà ici ne fait l’objet d’aucune question ;
- sans le code, laisse éteints les réglages de `config.toml` qui l’exécutent, sauf s’ils
  étaient déjà allumés ici.

Les sortes de fichiers et ces réglages sont dans `config_backup.personal_code` de
`packages/services/updater/catalog/common/defaults.json`. Les actions qui lancent un programme
sont celles marquées `launches` dans `packages/features/actions/catalog/common/actions.toml`.

## Une restauration coupée

<!-- translates: d9dd1ad9626f -->

- Ce qu’une restauration remplace est d’abord gardé, dans le dossier `backups` des réglages,
  et le dernier message dit dans quel dossier.
- `backups/restore-unfinished.json` existe depuis l’instant avant le premier fichier écrit
  jusqu’à l’instant après le dernier. Une écriture qui échoue remet tout en place aussitôt.
  Après une coupure de courant, le démarrage suivant remet tout en place avant de lire les
  réglages, puis le dit une fois. Les réglages sont alors tous les anciens ou tous les
  nouveaux.
- Les mots et les statistiques sont seulement ajoutés, avant les réglages : une coupure peut
  les laisser ajoutés, et une nouvelle restauration n’ajoute rien deux fois. C’est accepté.
- Quand le disque refuse d’effacer ce fichier alors que tout est revenu, l’erreur est dans les
  logs et le démarrage suivant remet tout en place une nouvelle fois. C’est accepté aussi : ce
  qui a changé depuis est perdu, mais les réglages restent entiers.

`packages/services/updater/src/common/engine/config_backup/unfinished.lua` s’en charge, et
`src/windows/engine/config_backup_unfinished.ahk` sous Windows.

## Données

<!-- translates: e5d98c8acab0 -->

`catalog/common/backup.json` contient les constantes du format. Elles sont déjà sur les disques des
gens, donc en changer une demande une nouvelle version. `npm run gen` les projette dans `_generated/backup_data.lua` et dans le
pilote Windows.

## Tests

<!-- translates: a860dc00142d -->

Les mêmes cas tournent sur les trois ordinateurs, avec le vrai shell, tar et openssl sous macOS et Linux, et avec
CNG et tar sous Windows. Tous ouvrent le fichier de
`apps/ergoptia/src/common/tests/corpus/backup/backup_vectors.json`.

- `tests/linux/` et `tests/macos/` exécutent le contrat partagé
  `apps/ergoptia/src/common/tests/lua/backup/backup_job_contract.lua`.
- `tests/windows/` contient les cas de Windows.

## Comment ajouter…

<!-- translates: 989a746b991b -->

- Comment sauvegarder quelque chose de nouveau : l’ajouter au dossier que `gather` remplit dans
  `src/common/backup_job.lua` et `_Backup_Gather` dans `src/windows/backup_job.ahk`, le remettre dans les deux
  restaurations, puis l’ajouter au vecteur partagé.

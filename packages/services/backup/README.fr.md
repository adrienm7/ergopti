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

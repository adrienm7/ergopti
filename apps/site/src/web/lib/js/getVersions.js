export function getLatestVersion(name, versionPrefix = null) {
	let extractedVersions = getFilteredFileVersions(name, versionPrefix);
	// Si aucun résultat pour le préfixe demandé, essayer des fallback
	if ((!extractedVersions || extractedVersions.length === 0) && versionPrefix) {
		let prefix = versionPrefix;
		while (prefix.indexOf('.') !== -1) {
			prefix = prefix.substring(0, prefix.lastIndexOf('.'));
			extractedVersions = getFilteredFileVersions(name, prefix);
			if (extractedVersions && extractedVersions.length > 0) break;
		}
		// Enfin, si toujours rien, récupérer toutes les versions disponibles
		if (!extractedVersions || extractedVersions.length === 0) {
			extractedVersions = getFilteredFileVersions(name, null);
		}
	}
	// Trier les versions
	const sortedVersions = sortVersions(extractedVersions || []);
	// Retourner la dernière version (la plus élevée) ou null si aucune
	return sortedVersions.length ? sortedVersions[sortedVersions.length - 1] : null;
}

export function getFilteredFileVersions(name, versionPrefix = null) {
	let files;
	// On ne peut pas utiliser de variable path dans import.meta.glob, donc on doit utiliser des conditions

	switch (name) {
		case 'kbdedit_exe':
			files = import.meta.glob('/packages/layout/layouts/catalog/platforms/windows/*.exe', {
				query: '?url',
				import: 'default'
			});
			break;
		case 'kbdedit_kbe':
			files = import.meta.glob('/packages/layout/layouts/catalog/platforms/windows/*.kbe', {
				query: '?url',
				import: 'default'
			});
			break;
		case 'macos_keylayout':
			files = import.meta.glob(
				'/packages/layout/layouts/catalog/platforms/macos/bundles/zipped_bundles/*.zip',
				{
					query: '?url',
					import: 'default'
				}
			);
			break;
		case 'autohotkey':
			files = import.meta.glob('/apps/ergoptia/src/windows/*.ahk', {
				query: '?url',
				import: 'default'
			});
			break;
		case 'autohotkey_exe':
			files = import.meta.glob('/apps/ergoptia/src/windows/compiled/*.exe', {
				query: '?url',
				import: 'default'
			});
			break;
		case 'kla_iso':
			files = import.meta.glob('/packages/layout/layouts/catalog/platforms/web/kla_iso/*.json');
			break;
		case 'kla_iso_plus':
			files = import.meta.glob('/packages/layout/layouts/catalog/platforms/web/kla_iso/*+.json');
			break;
		case 'kla_ergodox':
			files = import.meta.glob('/packages/layout/layouts/catalog/platforms/web/kla_ergodox/*.json');
			break;
		case 'kalamine_1dk':
			files = import.meta.glob('/packages/layout/layouts/docs/history/kalamine/1dk/*.toml');
			break;
		case 'kalamine_analyse':
			files = import.meta.glob(
				'/packages/layout/layouts/docs/history/kalamine/standard/*_analyse.toml'
			);
			break;
		case 'kalamine_standard':
			files = import.meta.glob('/packages/layout/layouts/docs/history/kalamine/standard/*.toml', {
				query: '?url',
				import: 'default'
			});
			files = Object.fromEntries(
				Object.entries(files).filter(([key]) => !key.endsWith('_analyse.toml'))
			);
			break;
		default:
			files = import.meta.glob('/packages/layout/layouts/catalog/platforms/web/kla_ergodox/*.json'); // Valeur par défaut
			break;
	}

	// Récupérer les noms des fichiers
	const fileNames = Object.keys(files).map((filePath) => filePath.split('/').pop());

	// Extraire les versions des noms de fichiers
	const extractedVersions = extractVersions(fileNames);

	// Filtrer les versions par préfixe si spécifié
	return filterVersions(extractedVersions, versionPrefix);
}

function extractVersions(fileNames) {
	const versionPattern = /v(\d+\.\d+\.\d+)/; // Capture la version sans le 'v'
	return fileNames
		.map((file) => {
			const match = file.match(versionPattern);
			return match ? match[1] : null; // Utilise match[1] pour extraire uniquement la version sans 'v'
		})
		.filter(Boolean); // Supprime les valeurs nulles
}

function filterVersions(versions, versionPrefix) {
	if (!versionPrefix) {
		return versions; // Si le préfixe est nul, retourner toutes les versions
	}
	// Whole parts only: « 2.1 » does not name 2.10.x.
	return versions.filter(
		(version) => version === versionPrefix || version.startsWith(versionPrefix + '.')
	);
}

function sortVersions(versions) {
	// Convertir les versions en tableaux de nombres pour un tri numérique
	return versions.sort((a, b) => {
		const aParts = a.split('.').map(Number);
		const bParts = b.split('.').map(Number);

		// Comparer version par version (major, minor, patch)
		for (let i = 0; i < Math.max(aParts.length, bParts.length); i++) {
			if ((aParts[i] || 0) !== (bParts[i] || 0)) {
				return (aParts[i] || 0) - (bParts[i] || 0);
			}
		}

		return 0; // Les versions sont égales
	});
}

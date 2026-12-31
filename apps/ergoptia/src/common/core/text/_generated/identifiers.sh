#!/bin/sh
# common/core/text/_generated/identifiers.sh
# AUTO-GENERATED from common/core/text/data/identifiers.json.
# DO NOT EDIT BY HAND — run `npm run codegen:identifiers` to refresh.

# Application names, bundle ids, service labels, external hosts and the field
# report names, for the shell tools and installers that source this file. Hosts
# are bare names: build a URL as "https://${ERGOPTI_HOST_GITHUB}/...".
ERGOPTI_APP_NAME="Ergoptia"
ERGOPTI_APP_AHK="Ergoptia.ahk"
ERGOPTI_APP_EXE="Ergoptia.exe"
ERGOPTI_APP_BUNDLE="Ergoptia.app"
ERGOPTI_APP_ENGINE_BUNDLE="ErgoptiaEngine.app"
ERGOPTI_APP_ENGINE_EXECUTABLE="ErgoptiaEngine"
ERGOPTI_APP_DISPLAY_NAME="Ergoptia"
ERGOPTI_BUNDLE_ID_LAUNCHER="fr.ergopti.ergoptia"
ERGOPTI_BUNDLE_ID_HAMMERSPOON="fr.ergopti.ergoptia.hammerspoon"
ERGOPTI_SIGNING_ID_RUNTIME_INSTALLER="fr.ergopti.ergoptia.runtime-installer"
ERGOPTI_SIGNING_ID_INSTALLED_PHYSICAL_SOURCE="fr.ergopti.ergoptia.installed-physical-source"
ERGOPTI_SIGNING_ID_REMAP_CORE="fr.ergopti.ergoptia.remap.core"
ERGOPTI_SIGNING_ID_REMAP_CONSOLE="fr.ergopti.ergoptia.remap.console"
ERGOPTI_SIGNING_ID_REMAP_CLI="fr.ergopti.ergoptia.remap.cli"
ERGOPTI_SERVICE_LABEL_MACOS_CORE="fr.ergopti.ergoptia.runtime.core"
ERGOPTI_SERVICE_LABEL_MACOS_REMAP_GUARDIAN="fr.ergopti.ergoptia.remap-guardian"
ERGOPTI_SERVICE_LABEL_MACOS_VIRTUAL_HID="fr.ergopti.ergoptia.runtime.vhid"
ERGOPTI_HOST_GITHUB="github.com"
ERGOPTI_HOST_GITHUB_API="api.github.com"
ERGOPTI_HOST_HUGGINGFACE="huggingface.co"
ERGOPTI_HOST_OLLAMA="ollama.com"
ERGOPTI_HOST_OLLAMA_REGISTRY="registry.ollama.ai"
ERGOPTI_DEV_SOURCE_PLIST_KEY="ErgoptiDevSourceRoot"
ERGOPTI_DEV_SOURCE_ENVIRONMENT="ERGOPTI_DEV_SOURCE_ROOT"
ERGOPTI_FIELD_REPORT_BRANCH_PREFIX="field/"
ERGOPTI_FIELD_REPORT_FOLDER="docs/field-reports"
ERGOPTI_FIELD_REPORT_BASE_CONFIG_KEY="ergoptiFieldBase"
ERGOPTI_FIELD_REPORT_ENVIRONMENT="ERGOPTI_FIELD_RUN_ROOT"
ERGOPTI_PRODUCT_NAME_APP="Ergoptia"
ERGOPTI_PRODUCT_NAME_APP_FILE="Ergoptia"
ERGOPTI_PRODUCT_NAME_LAYOUT="Ergopti"
ERGOPTI_PRODUCT_NAME_LAYOUT_PLUS="Ergopti+"
ERGOPTI_PRODUCT_NAME_LAB="Ergopti Lab"
ERGOPTI_PRODUCT_NAME_TRAINER="Ergotype"

# Fills every {@name} product placeholder of the text read on stdin: a locale
# value a script read without a JSON parser.
ergopti_product_fill() {
	sed -e 's/{@app}/Ergoptia/g' -e 's/{@app_file}/Ergoptia/g' -e 's/{@layout}/Ergopti/g' -e 's/{@layout_plus}/Ergopti+/g' -e 's/{@lab}/Ergopti Lab/g' -e 's/{@trainer}/Ergotype/g'
}

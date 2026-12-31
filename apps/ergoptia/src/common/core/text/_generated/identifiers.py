# common/core/text/_generated/identifiers.py
# AUTO-GENERATED from common/core/text/data/identifiers.json.
# DO NOT EDIT BY HAND — run `npm run codegen:identifiers` to refresh.
"""Application names, bundle ids, service labels and external hosts.

Hosts are bare names: build a URL as f"https://{HOSTS['github']}/...".
"""

APP = {
    "name": "Ergoptia",
    "ahk": "Ergoptia.ahk",
    "exe": "Ergoptia.exe",
    "bundle": "Ergoptia.app",
    "engine_bundle": "ErgoptiaEngine.app",
    "engine_executable": "ErgoptiaEngine",
    "display_name": "Ergoptia",
}

BUNDLE_IDS = {
    "launcher": "fr.ergopti.ergoptia",
    "hammerspoon": "fr.ergopti.ergoptia.hammerspoon",
}

SIGNING_IDS = {
    "runtime_installer": "fr.ergopti.ergoptia.runtime-installer",
    "installed_physical_source": "fr.ergopti.ergoptia.installed-physical-source",
    "remap_core": "fr.ergopti.ergoptia.remap.core",
    "remap_console": "fr.ergopti.ergoptia.remap.console",
    "remap_cli": "fr.ergopti.ergoptia.remap.cli",
}

SERVICE_LABELS = {
    "macos_core": "fr.ergopti.ergoptia.runtime.core",
    "macos_remap_guardian": "fr.ergopti.ergoptia.remap-guardian",
    "macos_virtual_hid": "fr.ergopti.ergoptia.runtime.vhid",
}

HOSTS = {
    "github": "github.com",
    "github_api": "api.github.com",
    "huggingface": "huggingface.co",
    "ollama": "ollama.com",
    "ollama_registry": "registry.ollama.ai",
}

DEV_SOURCE = {
    "plist_key": "ErgoptiDevSourceRoot",
    "environment": "ERGOPTI_DEV_SOURCE_ROOT",
}

FIELD_REPORT = {
    "branch_prefix": "field/",
    "folder": "docs/field-reports",
    "base_config_key": "ergoptiFieldBase",
    "environment": "ERGOPTI_FIELD_RUN_ROOT",
}

PRODUCT_NAMES = {
    "app": "Ergoptia",
    "app_file": "Ergoptia",
    "layout": "Ergopti",
    "layout_plus": "Ergopti+",
    "lab": "Ergopti Lab",
    "trainer": "Ergotype",
}

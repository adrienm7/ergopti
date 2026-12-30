# core/fs/engine/common_folder.sh
# shellcheck shell=bash

# ==============================================================================
# MODULE: Common Folder Name
# DESCRIPTION:
# The name of the folder holding the shared tree, in the checkout and in every
# Linux package, for the shell scripts; common_folder.lua beside it holds
# the same two names for Lua and a gate keeps them equal. Every Linux package
# keeps the old name: the installed 1.x updaters accept only a tarball whose top
# level is exactly linux, _shared, bin and install.sh.
# ==============================================================================

# The folder's name in the repository checkout.
ERGOPTI_COMMON_CHECKOUT='_shared'
# The folder's name in every Linux package, beside or inside the driver.
ERGOPTI_COMMON_PACKAGE='_shared'

--- tests/unit/updater/engine/installer/test_install_resolve.lua

--- ==============================================================================
--- MODULE: Installation Origin Edges
--- DESCRIPTION:
--- Which tree may replace itself: a path that is relative, packaged, unsafe or
--- incomplete is never treated as a standalone installation.
--- ==============================================================================

local helpers = require("tests.helpers")
local Installer = helpers.load_module("updater.engine.installer")
local Errors = require("diagnostics._generated.adapter_errors")
local PublicNames = require("updater.engine.public_names")
local CommonFolder = require("core.fs.engine.common_folder")

local SOURCE = "/home/u/.local/lib/ergopti/linux/updater/engine/manager.lua"
local ROOT = "/home/u/.local/lib/ergopti"
local WRAPPER = "/home/u/.local/bin/" .. PublicNames.COMMAND
local FORMER = "/home/u/.local/bin/" .. PublicNames.FORMER_COMMAND
local MOUNT = "/tmp/.mount_x"

local function all() return true end
local function none() return nil end

local function resolve(source, probe, values)
	return Installer.resolve(source, probe or all, function(name) return (values or {})[name] end)
end

local function refusal(context) return { context.kind, context.reason } end

helpers.describe("installation origin edges", function()
	helpers.it("(install-origin-path) reads a source path whatever its spelling", function()
		for _, source in ipairs({ "@" .. SOURCE, "/home//u/./.local/lib/x/../ergopti/linux/updater/engine/manager.lua" }) do
			local context = resolve(source)
			helpers.assert_eq({ context.kind, context.install_root, context.parent, context.wrapper, context.launcher },
				{ "standalone", ROOT, "/home/u/.local/lib", WRAPPER, WRAPPER }, source)
		end
		local Paths = require("core.fs.engine.paths")
		local real, cwd = Paths.current_directory, "/home/u/.local/lib//"
		Paths.current_directory = function() return cwd end
		local ok, err = pcall(function()
			helpers.assert_eq(resolve("ergopti/linux/updater/engine/manager.lua").install_root, ROOT)
			for _, bad in ipairs({ "", false }) do
				cwd = bad or nil
				helpers.assert_eq(refusal(resolve("a/b.lua")), { "unmanaged", Errors.UPDATER_SOURCE_PATH_RELATIVE })
			end
		end)
		Paths.current_directory = real
		if not ok then error(err, 0) end
		for _, source in ipairs({ "", "@", "/a" .. ("/.."):rep(8) .. "/b/updater", false }) do
			helpers.assert_eq(refusal(resolve(source or nil)), { "unmanaged", Errors.UPDATER_SOURCE_PATH_RELATIVE })
		end
	end)

	helpers.it("(install-origin-appimage) names why the AppImage cannot be restarted", function()
		local source = MOUNT .. "/usr/lib/ergopti/x.lua"
		local image = "/home/u/E.AppImage"
		local function context(value, probe) return resolve(source, probe, { APPDIR = MOUNT, APPIMAGE = value }) end
		helpers.assert_eq(context(image), { kind = "appimage", reason = Errors.UPDATER_APPIMAGE_OWNED,
			appdir = MOUNT, launcher = image, appimage = image })
		local none_named = "the AppImage runtime named no absolute APPIMAGE file"
		helpers.assert_eq(context(nil).launcher_refusal, none_named)
		helpers.assert_eq(context("E.AppImage").launcher_refusal, none_named)
		for _, inside in ipairs({ MOUNT, MOUNT .. "/AppRun" }) do
			helpers.assert_eq(context(inside).launcher_refusal, "APPIMAGE names a path inside the mounted AppDir")
		end
		helpers.assert_eq(context(image, function(_, kind) return kind ~= "file" end).launcher_refusal,
			"the AppImage file " .. image .. " is absent")
		-- An APPDIR of "/" names no mount: the tree keeps its own origin.
		helpers.assert_eq(resolve(SOURCE, nil, { APPDIR = "/", APPIMAGE = image }).kind, "standalone")
	end)

	helpers.it("(install-origin-flatpak) recognizes Flatpak by its variable or its file", function()
		local source = "/app/lib/ergopti/x.lua"
		local function only(found) return function(path, kind) return kind == "file" and found[path] == true end end
		local launcher = Installer.FLATPAK_LAUNCHER
		local expected = { kind = "flatpak", reason = Errors.UPDATER_FLATPAK_OWNED, sandbox = "flatpak", launcher = launcher }
		helpers.assert_eq(resolve(source, only({ [launcher] = true }), { FLATPAK_ID = "x" }), expected)
		helpers.assert_eq(resolve(source, only({ [launcher] = true, ["/.flatpak-info"] = true })), expected)
		helpers.assert_eq(resolve(source, only({}), { FLATPAK_ID = "x" }).launcher_refusal, launcher .. " is absent")
		helpers.assert_eq(resolve(source, only({ [launcher] = true })), { kind = "package",
			reason = Errors.UPDATER_PACKAGE_OWNED, launcher_refusal = "no launcher is known for an /app tree outside Flatpak" })
	end)

end)

helpers.describe("installation origin kinds", function()
	helpers.it("(install-origin-package) names the packaged owners", function()
		local launcher = Installer.PACKAGE_LAUNCHER
		local function only(path, kind) return path == launcher and kind == "file" end
		helpers.assert_eq(resolve("/usr/lib/ergopti/x.lua", only),
			{ kind = "package", reason = Errors.UPDATER_PACKAGE_OWNED, launcher = launcher })
		helpers.assert_eq(resolve("/usr/lib/ergopti/x.lua", none).launcher_refusal, launcher .. " is absent")
		helpers.assert_eq(resolve("/nix/store/abc/lib/x.lua"), { kind = "package", reason = Errors.UPDATER_PACKAGE_OWNED,
			launcher_refusal = "a Nix store tree names no launcher this daemon can find" })
	end)

	helpers.it("(install-origin-standalone) refuses a tree that is not a complete standalone one", function()
		local layout = { "package", Errors.UPDATER_LAYOUT_NOT_STANDALONE }
		for _, source in ipairs({ "/x.lua", "/opt/ergopti/macos/updater/engine/manager.lua", "/linux/a.lua" }) do
			helpers.assert_eq(refusal(resolve(source)), layout, source)
		end
		-- An installation swaps its whole tree, so a tree directly under / is
		-- refused. macOS swaps one .app and its swap script names / as that
		-- bundle's parent; Windows replaces a single executable: neither swaps a
		-- tree, so neither has this case.
		local unsafe = { "unmanaged", Errors.UPDATER_INSTALL_ROOT_UNSAFE }
		for _, source in ipairs({ "/linux/updater/engine/manager.lua", "/a/linux/updater/engine/manager.lua",
			"/a/b/linux/updater/engine/manager.lua" }) do
			helpers.assert_eq(refusal(resolve(source)), unsafe, source)
		end
		local absent = { "unmanaged", Errors.UPDATER_STANDALONE_FILES_ABSENT }
		helpers.assert_eq(refusal(resolve(SOURCE, function(path)
			return not path:find("/" .. CommonFolder.PACKAGE .. "/", 1, true) and not path:find("/" .. CommonFolder.CHECKOUT .. "/", 1, true)
		end)), absent)
		helpers.assert_eq(refusal(resolve(SOURCE, function(_, kind) return kind ~= "dir" end)), absent)
		helpers.assert_eq(refusal(resolve(SOURCE, function(path) return path ~= WRAPPER and path ~= FORMER end)), absent)
		helpers.assert_eq(resolve(SOURCE, function(path) return path ~= WRAPPER end).wrapper, FORMER)
	end)
end)

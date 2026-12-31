--- tests/unit/apps/test_bundled_apps_write_close.lua

--- ==============================================================================
--- MODULE: Bundled App Drop Target On A Full Disk
--- DESCRIPTION:
--- Opening the Encryptor writes its launcher through the module's own file
--- port. A disk that refuses the bytes, at the write or at the close, must be
--- reported like a folder that cannot be made.
--- ==============================================================================

local helpers = require("tests.helpers")
local quote = require("core.text.engine.utils_core").shell_quote
local APP_FOLDER = require("core.fs._generated.app_dirs").linux.folder_name

local WARNING = "The desktop entry of 'Encryptor' could not be written."

--- Opens the Encryptor over the default ports, its launcher on a full disk.
--- @param padding string Text added to the launcher through a module path.
--- @return table warnings Every warning logged.
local function open_on_full_disk(padding)
	local pipe = assert(io.popen(helpers.program("mktemp") .. " -d"))
	local data_home = pipe:read("*l")
	pipe:close()
	local warnings, spawned = {}, 0
	local real_paths = require("core.fs.engine.paths")
	local silent = function() end
	local doubles = {
		["core.logger.engine.shim"] = { start = silent, success = silent, error = silent,
			warn = function(_, message, ...) warnings[#warnings + 1] = string.format(message, ...) end },
		luv = {
			exepath = function() return "/the/luajit" end,
			os_environ = function() return {} end,
			spawn = function() spawned = spawned + 1; return { is_closing = function() return false end, close = silent } end,
			unref = silent,
		},
		["core.fs.engine.paths"] = { driver_root = function() return "/the/driver" .. padding end, shared = real_paths.shared },
		["core.i18n.engine.i18n"] = { get_locale = function() return "fr" end, get = function(key) return key end },
		["settings.engine.paths"] = { data_home = function() return data_home end },
	}
	local saved = {}
	for name, double in pairs(doubles) do
		saved[name] = package.loaded[name] or false
		package.loaded[name] = double
	end
	local ok, err = pcall(function()
		local launcher = data_home .. "/" .. APP_FOLDER .. "/apps/ergopti-encryptor.sh"
		assert(os.execute("mkdir -p " .. quote(launcher:match("^(.*)/"))))
		assert(os.execute("ln -s /dev/full " .. quote(launcher)))
		local Apps = helpers.fresh_module("apps.ui.bundled_apps")
		helpers.with_available_programs({ ["update-mime-database"] = false, ["xdg-mime"] = false }, function()
			helpers.assert_eq(Apps.launch(Apps.APPS[2]), true, "the app opens without its drop target")
		end)
	end)
	for name, module in pairs(saved) do package.loaded[name] = module or nil end
	package.loaded["apps.ui.bundled_apps"] = nil
	os.execute("rm -rf " .. quote(data_home))
	if not ok then error(err, 0) end
	helpers.assert_eq(spawned, 1)
	return warnings
end

helpers.describe("Bundled app drop target on a full disk (bundled-apps-close-result)", function()
	helpers.it("reports a launcher whose close is refused", function()
		helpers.assert_eq(open_on_full_disk(""), { WARNING })
	end)

	helpers.it("reports a launcher whose write is refused", function()
		-- Larger than the stream buffer, so the write itself fails.
		helpers.assert_eq(open_on_full_disk(string.rep("x", 1048576)), { WARNING })
	end)
end)

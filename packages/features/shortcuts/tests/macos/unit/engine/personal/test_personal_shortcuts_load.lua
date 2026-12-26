--- tests/unit/shortcuts/engine/personal/test_personal_shortcuts_load.lua

--- ==============================================================================
--- MODULE: Personal Shortcuts Load And Open
--- DESCRIPTION:
--- The user's own Lua file: created from the starter file only when absent,
--- never overwritten, run at boot, opened in the editor on request. Every
--- refusal answers false and leaves one error line that withholds the private
--- failure text of the file system.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = {
	"core.fs.adapters.file_system", "settings.engine.paths", "core.logger.engine.logger",
	"core.timing.engine.deferred_work", "shortcuts.engine.personal_shortcuts",
}
local TAG = "personal_shortcuts"

--- Runs `scenario` against the real module over a real scratch directory.
--- @param options table|nil { file_system, defer_result, execute }
--- @param scenario function(subject, ctx)
local function with_subject(options, scenario)
	options = options or {}
	local prior_hs = _G.hs
	helpers.with_fresh_modules(MODULES, function()
		local ctx = { logs = {}, commands = {}, deferred = {} }
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "info", "success", "warn", "error" }) do
			logger[level] = function(tag, template, ...)
				ctx.logs[#ctx.logs + 1] = { level = level, tag = tag, text = string.format(template, ...) }
			end
		end
		package.loaded["core.logger.engine.logger"] = logger
		-- A name with a space and a quote: the launch command must survive both.
		local scratch = os.tmpname()
		os.remove(scratch)
		ctx.path = scratch .. " it's personal.lua"
		package.loaded["settings.engine.paths"] = {
			get = function(key)
				ctx.path_key = key
				return ctx.path
			end,
		}
		package.loaded["core.timing.engine.deferred_work"] = {
			after = function(delay, callback, label)
				ctx.deferred[#ctx.deferred + 1] = { delay = delay, callback = callback, label = label }
				if options.defer_result ~= nil then return options.defer_result end
				return true
			end,
		}
		package.loaded["core.fs.adapters.file_system"] = options.file_system
		local hs_stub = require("tests.stubs.hs")
		local prior_execute = hs_stub.execute
		hs_stub.execute = function(command)
			ctx.commands[#ctx.commands + 1] = command
			if options.execute then return options.execute(command) end
			return "", true, "exit", 0
		end
		_G.hs = hs_stub
		local ok, err = xpcall(function()
			scenario(require("shortcuts.engine.personal_shortcuts"), ctx)
		end, debug.traceback)
		hs_stub.execute = prior_execute
		os.remove(ctx.path)
		if not ok then error(err, 0) end
	end)
	_G.hs = prior_hs
end

local function write(path, content)
	local file = assert(io.open(path, "w"))
	file:write(content)
	file:close()
end

local function read(path)
	local file = io.open(path, "r")
	if not file then return nil end
	local content = file:read("a")
	file:close()
	return content
end

--- The single log line of a level, checked to carry the module's tag.
local function only(ctx, level)
	local found = {}
	for _, line in ipairs(ctx.logs) do
		if line.level == level then found[#found + 1] = line end
	end
	helpers.assert_eq(#found, 1, "exactly one " .. level .. " line, got " .. #found)
	helpers.assert_eq(found[1].tag, TAG)
	return found[1].text
end

local function contains(text, needle)
	helpers.assert_true(text:find(needle, 1, true) ~= nil,
		"expected '" .. needle .. "' in: " .. text)
end





-- ===============================================
-- ===============================================
-- ======= 1/ The file that is on the disk =======
-- ===============================================
-- ===============================================

helpers.describe("personal shortcuts: the user's file", function()
	helpers.it("creates the starter file on a first launch, then loads it", function()
		with_subject(nil, function(subject, ctx)
			helpers.assert_eq(subject.load(), true)
			helpers.assert_eq(ctx.path_key, "PersonalShortcutsLuaPath")
			local content = read(ctx.path)
			helpers.assert_true(content ~= nil, "the starter file is written")
			contains(content, "MODULE: Personal Shortcuts (User)")
			contains(content, "-- personal.register(\"open_console\"")
			contains(only(ctx, "info"), "template created at '" .. ctx.path .. "'")
			contains(only(ctx, "success"), "Loaded personal_shortcuts.lua")
		end)
	end)

	helpers.it("ships an example that binds a working switch once uncommented", function()
		with_subject(nil, function(subject, ctx)
			helpers.assert_eq(subject.load(), true)
			local example = read(ctx.path):match("(\n%-%- local personal.*)$")
			local code = example:gsub("\n%-%- ([^=%s])", "\n%1"):gsub("\n%-%- \t", "\n\t")
				:gsub("\n%-%- end%)", "\nend)")
			local registered, bound, opened = {}, {}, 0
			local env = setmetatable({
				require = function()
					return {
						register = function(name, text) registered[name] = text end,
						enabled = function(name) return registered[name] ~= nil end,
					}
				end,
				hs = {
					hotkey = { bind = function(mods, key, fn) bound[#bound + 1] = { mods, key, fn } end },
					openConsole = function() opened = opened + 1 end,
				},
			}, { __index = _G })
			assert(load(code, "example", "t", env))()
			helpers.assert_true(registered.open_console ~= nil)
			helpers.assert_eq(bound[1][2], "H")
			helpers.assert_eq(bound[1][1], { "alt", "cmd" })
			bound[1][3]()
			helpers.assert_eq(opened, 1)
		end)
	end)

	helpers.it("runs an existing file and leaves its bytes alone", function()
		with_subject(nil, function(subject, ctx)
			local body = "_G.__personal_ran = (_G.__personal_ran or 0) + 1\n"
			write(ctx.path, body)
			_G.__personal_ran = nil
			helpers.assert_eq(subject.load(), true)
			helpers.assert_eq(_G.__personal_ran, 1)
			_G.__personal_ran = nil
			helpers.assert_eq(read(ctx.path), body)
		end)
	end)

	helpers.it("reports a file that fails to load, and keeps it", function()
		for _, body in ipairs({ "this is not lua(", "error('boom-from-user')" }) do
			with_subject(nil, function(subject, ctx)
				write(ctx.path, body)
				helpers.assert_eq(subject.load(), false)
				contains(only(ctx, "error"), "Error in personal_shortcuts.lua:")
				if body:find("boom", 1, true) then contains(only(ctx, "error"), "boom-from-user") end
				helpers.assert_eq(read(ctx.path), body)
			end)
		end
	end)

	helpers.it("answers the configured path", function()
		with_subject(nil, function(subject, ctx)
			helpers.assert_eq(subject.get_path(), ctx.path)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 2/ Open in editor =======
-- =================================
-- =================================

helpers.describe("personal shortcuts: open in the editor", function()
	helpers.it("creates the file and opens exactly that path, quoted", function()
		with_subject(nil, function(subject, ctx)
			helpers.assert_eq(subject.open(), true)
			helpers.assert_true(read(ctx.path) ~= nil)
			helpers.assert_eq(#ctx.commands, 0, "nothing launches inside the menu callback")
			helpers.assert_eq(ctx.deferred[1].delay, 0)
			helpers.assert_eq(ctx.deferred[1].label, "personal_shortcuts.open")
			ctx.deferred[1].callback()
			local quoted = "'" .. ctx.path:gsub("'", "'\\''") .. "'"
			helpers.assert_eq(ctx.commands, { "/usr/bin/open " .. quoted })
			for _, line in ipairs(ctx.logs) do helpers.assert_true(line.level ~= "error") end
		end)
	end)

	helpers.it("reports a launch the system refused, with its exit code", function()
		with_subject({ execute = function() return "", nil, "exit", 7 end }, function(subject, ctx)
			helpers.assert_eq(subject.open(), true)
			ctx.deferred[1].callback()
			contains(only(ctx, "error"), "editor launch failed (exit type: number)")
		end)
	end)

	helpers.it("reports a launch that raised without repeating its private text", function()
		with_subject({ execute = function() error("/Users/private detail") end }, function(subject, ctx)
			subject.open()
			ctx.deferred[1].callback()
			local text = only(ctx, "error")
			contains(text, "editor launch failed (exit type: nil)")
			helpers.assert_true(text:find("private detail", 1, true) == nil)
		end)
	end)

	helpers.it("answers false when the launch cannot be scheduled", function()
		with_subject({ defer_result = false }, function(subject, ctx)
			helpers.assert_eq(subject.open(), false)
			contains(only(ctx, "error"), "launch could not be scheduled")
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 3/ Refused ownership =======
-- ====================================
-- ====================================

local SECRET = "/Users/private detail"
local OWNERSHIP = "ownership could not be established; operation refused (failure content withheld; terminal type: "
local PUBLICATION = "template publication failed (failure content withheld; terminal type: "

local function refused(label, file_system, expected)
	helpers.it(label, function()
		with_subject({ file_system = file_system }, function(subject, ctx)
			write(ctx.path, "_G.__personal_ran = true\n")
			_G.__personal_ran = nil
			helpers.assert_eq(subject.load(), false)
			helpers.assert_nil(_G.__personal_ran, "a refused file is never run")
			local text = only(ctx, "error")
			contains(text, expected)
			helpers.assert_true(text:find(SECRET, 1, true) == nil, "private failure text withheld")
			helpers.assert_eq(subject.open(), false)
			helpers.assert_eq(#ctx.deferred, 0)
		end)
	end)
end

local function absent() return nil, "absent" end

helpers.describe("personal shortcuts: refused ownership", function()
	helpers.it("loads the file another writer published first", function()
		local file_system = { read_with_status = absent,
			create_if_absent = function() return false, "exists" end }
		with_subject({ file_system = file_system }, function(subject, ctx)
			write(ctx.path, "_G.__personal_ran = true\n")
			_G.__personal_ran = nil
			helpers.assert_eq(subject.load(), true)
			helpers.assert_true(_G.__personal_ran == true)
			_G.__personal_ran = nil
		end)
	end)

	refused("refuses a reader that reports an error",
		{ read_with_status = function() return nil, "error", SECRET end }, OWNERSHIP .. "string).")
	refused("refuses a reader error without detail",
		{ read_with_status = function() return nil, "error" end }, OWNERSHIP .. "string).")
	refused("refuses a reader that raises",
		{ read_with_status = function() error({ SECRET }) end }, OWNERSHIP .. "nil).")
	refused("refuses an unknown reader status",
		{ read_with_status = function() return nil, "later" end,
			create_if_absent = function() error("an unknown status authorizes no write") end },
		"reader returned an unknown status; operation refused.")
	refused("refuses a publication that raises",
		{ read_with_status = absent, create_if_absent = function() error(SECRET) end },
		PUBLICATION .. "string).")
	refused("refuses a publication that reports an error",
		{ read_with_status = absent, create_if_absent = function() return false, "error", { SECRET } end },
		PUBLICATION .. "table).")
	for _, case in ipairs({ { true, "exists" }, { false, "created" }, { true, "later" }, { false, "later" },
		{ nil, "exists" }, { nil, "created" } }) do
		refused("refuses the publication answer " .. tostring(case[1]) .. "/" .. case[2],
			{ read_with_status = absent, create_if_absent = function() return case[1], case[2] end },
			"create transaction returned an unknown status; operation refused.")
	end
end)

return true

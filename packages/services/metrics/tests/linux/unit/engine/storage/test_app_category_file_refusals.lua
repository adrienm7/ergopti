--- tests/unit/metrics/engine/storage/test_app_category_file_refusals.lua

--- ==============================================================================
--- MODULE: App Category File Refusal Tests (Linux)
--- DESCRIPTION:
--- The category file holds what the user chose for each application. Every way
--- a read, a write or a rename can be refused must leave those bytes alone, say
--- so to the caller, and leave a log line a diagnostics report can show.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Store = require("metrics.engine.apps.category_store")
local Reader = require("core.fs.engine.regular_file_reader")
local Writer = require("core.fs.engine.regular_file_writer")

local LOG_TAG = "keystats.app_category_file"

local function read(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local text = handle:read("*a")
	handle:close()
	return text
end

local function write(path, text)
	local handle = assert(io.open(path, "wb"))
	assert(handle:write(text))
	assert(handle:close())
end

--- Runs a body over a scratch config folder and a recording logger.
--- @param body function Receives a world { file, path, dir, logs, move }.
local function with_world(body)
	local root = os.tmpname()
	os.remove(root)
	local world = { dir = root .. "/a", logs = {} }
	assert(os.execute("mkdir -p '" .. root .. "/a' '" .. root .. "/b'"))
	world.path = world.dir .. "/" .. Store.FILE_NAME
	world.other = root .. "/b/" .. Store.FILE_NAME
	local recorder = setmetatable({}, { __index = function(_, level)
		return function(tag, format, ...)
			world.logs[#world.logs + 1] = { level = level, tag = tag, text = string.format(format, ...) }
		end
	end })
	local names = { "settings.engine.paths", "core.logger.engine.shim", "metrics.engine.apps.category_file" }
	local previous = {}
	for _, name in ipairs(names) do previous[name] = package.loaded[name] end
	-- The folder of each successive question, so a case can move it mid-save.
	world.folders = {}
	package.loaded[names[1]] = { config = function(rel)
		return (table.remove(world.folders, 1) or world.dir) .. "/" .. rel
	end }
	world.folder_b = root .. "/b"
	package.loaded[names[2]] = recorder
	package.loaded[names[3]] = nil
	local ok, err = xpcall(function()
		world.file = require(names[3])
		body(world)
	end, debug.traceback)
	for _, name in ipairs(names) do package.loaded[name] = previous[name] end
	os.execute("rm -rf '" .. root .. "'")
	if not ok then error(err, 0) end
end

--- The log lines of one level, each filed under the module's own tag.
local function logged(world, level)
	local found = {}
	for _, entry in ipairs(world.logs) do
		if entry.level == level then
			helpers.assert_eq(entry.tag, LOG_TAG)
			found[#found + 1] = entry.text
		end
	end
	return found
end

--- Replaces one field of a module for the duration of a call.
local function with_field(object, key, value, body)
	local original = object[key]
	object[key] = value
	local results = { pcall(body, original) }
	object[key] = original
	if not results[1] then error(results[2], 0) end
	return results[2], results[3], results[4]
end

local ORIGINAL = '{"Other":{"type":"Work","score":2}}'

--- Loads the stored file and adds one application to the model.
local function edit(world)
	write(world.path, ORIGINAL)
	local model, _, source = world.file.load()
	assert(Store.set(model, "Firefox", "Browsers", 1))
	return model, source
end

helpers.describe("app category file: a source that cannot be read is never empty", function()
	helpers.it("app-category-refusal: a permission refusal is unreadable, not absent", function()
		with_world(function(world)
			write(world.path, ORIGINAL)
			local model, reason = with_field(Reader, "open_source", function() return nil, "denied", 13 end,
				world.file.load)
			helpers.assert_nil(model)
			helpers.assert_eq(reason, "unreadable")
			helpers.assert_eq(#logged(world, "error"), 1)
		end)
	end)

	local faults = {
		["a raising read"] = { read = function() error("io") end, close = function() return true end },
		["a read that answers nothing"] = { read = function() return nil end, close = function() return true end },
		["a raising close"] = { read = function() return ORIGINAL end, close = function() error("io") end },
		["a refused close"] = { read = function() return ORIGINAL end, close = function() return nil end },
	}
	for label, stream in pairs(faults) do
		helpers.it("app-category-refusal: " .. label .. " is unreadable and the edit is not offered", function()
			with_world(function(world)
				local model, reason, source = with_field(Reader, "open_source", function() return stream end,
					world.file.load)
				helpers.assert_nil(model)
				helpers.assert_eq(reason, "unreadable")
				helpers.assert_nil(source)
				helpers.assert_eq(#logged(world, "error"), 1)
			end)
		end)
	end

	helpers.it("app-category-refusal: an invalid document is reported as an error", function()
		with_world(function(world)
			write(world.path, "{BROKEN")
			local model, reason = world.file.load()
			helpers.assert_nil(model)
			helpers.assert_eq(reason, "invalid")
			helpers.assert_eq(#logged(world, "error"), 1)
		end)
	end)
end)

helpers.describe("app category file: the receipt of an interactive edit", function()
	local uv = require("luv")

	--- Runs a body with another luv answer.
	local function with_luv(fake, body)
		local previous = package.loaded.luv
		package.loaded.luv = fake
		local results = { pcall(body) }
		package.loaded.luv = previous
		if not results[1] then error(results[2], 0) end
		return results[2], results[3], results[4]
	end

	--- A luv whose stat of the store is rewritten by `alter(call, stat)`.
	local function stat_luv(world, alter)
		local calls = 0
		return setmetatable({ fs_stat = function(target)
			local stat = uv.fs_stat(target)
			if target ~= world.path then return stat end
			calls = calls + 1
			return alter(calls, stat)
		end }, { __index = uv })
	end

	helpers.it("app-category-refusal: without a native stat no edit is offered", function()
		with_world(function(world)
			write(world.path, ORIGINAL)
			local model, reason = with_luv({}, world.file.load_owned)
			helpers.assert_nil(model)
			helpers.assert_eq(reason, "source identity unavailable")
		end)
	end)

	helpers.it("app-category-refusal: without luv no edit is offered", function()
		with_world(function(world)
			write(world.path, ORIGINAL)
			local searcher = package.preload.luv
			package.preload.luv = function() error("no luv") end
			local ok, model, reason = pcall(with_luv, nil, world.file.load_owned)
			package.preload.luv = searcher
			helpers.assert_true(ok, tostring(model))
			helpers.assert_nil(model)
			helpers.assert_eq(reason, "source identity unavailable")
		end)
	end)

	helpers.it("app-category-refusal: an invalid file is refused with its own reason", function()
		with_world(function(world)
			write(world.path, "{BROKEN")
			local model, reason = world.file.load_owned()
			helpers.assert_nil(model)
			helpers.assert_eq(reason, "invalid")
		end)
	end)

	helpers.it("app-category-refusal: a folder that moves during the capture offers no edit", function()
		with_world(function(world)
			write(world.path, ORIGINAL)
			write(world.other, ORIGINAL)
			world.folders = { world.dir, world.folder_b }
			local model, _, source = world.file.load_owned()
			helpers.assert_nil(model)
			helpers.assert_nil(source)
		end)
	end)

	helpers.it("app-category-refusal: a file replaced during the capture offers no edit", function()
		with_world(function(world)
			write(world.path, ORIGINAL)
			local fake = stat_luv(world, function(call, stat)
				if call > 1 then stat.ino = stat.ino + 1 end
				return stat
			end)
			local model, reason = with_luv(fake, world.file.load_owned)
			helpers.assert_nil(model)
			helpers.assert_eq(reason, "source identity unavailable or changed")
		end)
	end)

	for label, seen in pairs({ ["before"] = 1, ["after"] = 2 }) do
		helpers.it("app-category-refusal: a file seen only " .. label .. " reading an absent store is refused", function()
			with_world(function(world)
				local fake = stat_luv(world, function(call)
					if call == seen then return { type = "file", dev = 1, ino = 2 } end
					return nil
				end)
				local model, reason = with_luv(fake, world.file.load_owned)
				helpers.assert_nil(model)
				helpers.assert_eq(reason, "source identity changed")
			end)
		end)
	end

	helpers.it("app-category-refusal: device and inode zero identify a file, and the edit is saved", function()
		with_world(function(world)
			write(world.path, ORIGINAL)
			local fake = stat_luv(world, function(_, stat)
				stat.dev, stat.ino = 0, 0
				return stat
			end)
			with_luv(fake, function()
				local model, _, source = world.file.load_owned()
				assert(model, "a zero identity is an identity")
				assert(Store.set(model, "Firefox", "Browsers", 1))
				helpers.assert_true(world.file.save(model, source))
			end)
		end)
	end)

	helpers.it("app-category-refusal: an untouched file accepts the edit of its receipt", function()
		with_world(function(world)
			write(world.path, ORIGINAL)
			local model, _, source = world.file.load_owned()
			assert(Store.set(model, "Firefox", "Browsers", 1))
			helpers.assert_true(world.file.save(model, source))
			helpers.assert_not_nil(assert(Store.decode(read(world.path), Json.decode)).apps.Firefox)
		end)
	end)

	helpers.it("app-category-refusal: a save whose native stat is gone is refused without raising", function()
		with_world(function(world)
			write(world.path, ORIGINAL)
			local model, _, source = world.file.load_owned()
			helpers.assert_eq(with_luv({}, function() return world.file.save(model, source) end), false)
			helpers.assert_eq(read(world.path), ORIGINAL)
		end)
	end)
end)

helpers.describe("app category file: a save that cannot be trusted changes nothing", function()
	--- Asserts a refused save: the old bytes stay and no staging file is left.
	local function refused(world, saved, level)
		helpers.assert_eq(saved, false)
		helpers.assert_eq(read(world.path), ORIGINAL)
		helpers.assert_nil(read(world.path .. ".tmp"))
		if level then helpers.assert_eq(#logged(world, level), 1) end
	end

	helpers.it("app-category-refusal: a missing or foreign receipt is an error", function()
		with_world(function(world)
			local model, source = edit(world)
			refused(world, world.file.save(model), "error")
			world.logs = {}
			refused(world, world.file.save(model, { path = source.path, status = "unreadable" }), "error")
		end)
	end)

	helpers.it("app-category-refusal: a receipt of the previous folder is stale", function()
		with_world(function(world)
			local model, source = edit(world)
			write(world.other, ORIGINAL)
			world.dir, world.path = world.folder_b, world.other
			refused(world, world.file.save(model, source), "error")
		end)
	end)

	helpers.it("app-category-refusal: a folder that moves during the save gets nothing", function()
		with_world(function(world)
			local model, source = edit(world)
			world.folders = { world.dir, world.folder_b }
			refused(world, world.file.save(model, source))
		end)
	end)

	helpers.it("app-category-refusal: a stale source opens no staging file at all", function()
		with_world(function(world)
			local model, source = edit(world)
			write(world.path, "{}")
			local opened = 0
			local saved = with_field(Writer, "open", function() opened = opened + 1 end,
				function() return world.file.save(model, source) end)
			helpers.assert_eq(saved, false)
			helpers.assert_eq(opened, 0)
		end)
	end)

	helpers.it("app-category-refusal: a leftover staging file is kept and reported", function()
		with_world(function(world)
			local model, source = edit(world)
			write(world.path .. ".tmp", "leftover")
			helpers.assert_eq(world.file.save(model, source), false)
			helpers.assert_eq(read(world.path), ORIGINAL)
			helpers.assert_eq(read(world.path .. ".tmp"), "leftover")
			helpers.assert_eq(#logged(world, "error"), 1)
		end)
	end)

	helpers.it("app-category-refusal: a raising writer is reported", function()
		with_world(function(world)
			local model, source = edit(world)
			local saved = with_field(Writer, "open", function() error("no writer") end,
				function() return world.file.save(model, source) end)
			refused(world, saved, "error")
		end)
	end)

	-- Each fault still does the real work, so only the answer tells the failure.
	local faults = {
		["a raising write"] = { write = function(real, ...) real:write(...); error("io") end },
		["a refused write"] = { write = function(real, ...) real:write(...); return nil end },
		["a raising close"] = { close = function(real) real:close(); error("io") end },
		["a refused close"] = { close = function(real) real:close(); return nil end },
	}
	for label, fault in pairs(faults) do
		helpers.it("app-category-refusal: " .. label .. " never replaces the file", function()
			with_world(function(world)
				local model, source = edit(world)
				local original = Writer.open
				local saved = with_field(Writer, "open", function(...)
					local stream, detail, errno, cleanup, current = original(...)
					local faulty = {
						write = function(_, ...)
							if fault.write then return fault.write(stream, ...) end
							return stream:write(...)
						end,
						close = function()
							if fault.close then return fault.close(stream) end
							return stream:close()
						end,
					}
					return faulty, detail, errno, cleanup, current
				end, function() return world.file.save(model, source) end)
				refused(world, saved, "error")
			end)
		end)
	end

	helpers.it("app-category-refusal: a source that changes during staging is a warning", function()
		with_world(function(world)
			local model, source = edit(world)
			local original = Writer.open
			local saved = with_field(Writer, "open", function(...)
				local stream, detail, errno, cleanup, current = original(...)
				return stream, detail, errno, cleanup, function(text)
					write(world.path, "{}")
					return current(text)
				end
			end, function() return world.file.save(model, source) end)
			helpers.assert_eq(saved, false)
			helpers.assert_eq(read(world.path), "{}")
			helpers.assert_nil(read(world.path .. ".tmp"))
			helpers.assert_eq(#logged(world, "warn"), 1)
		end)
	end)

	for label, rename in pairs({
		["a refused rename"] = function() return nil, "read-only folder" end,
		["a raising rename"] = function() error("read-only folder") end,
	}) do
		helpers.it("app-category-refusal: " .. label .. " keeps the file and names the cause", function()
			with_world(function(world)
				local model, source = edit(world)
				local saved = with_field(os, "rename", rename,
					function() return world.file.save(model, source) end)
				refused(world, saved, "error")
				helpers.assert_contains(logged(world, "error")[1], "read-only folder")
			end)
		end)
	end
end)

helpers.describe("app category file: what the import of the SQLite store reports", function()
	helpers.it("app-category-refusal: an unusable file keeps the old store and says why", function()
		with_world(function(world)
			write(world.path, "{BROKEN")
			helpers.assert_eq(world.file.import_legacy({ Xcode = { type = "Work", score = 1 } }), false)
			local errors = logged(world, "error")
			helpers.assert_contains(errors[#errors], "invalid")
			helpers.assert_eq(#errors, 2)
		end)
	end)

	helpers.it("app-category-refusal: only an out of range score is warned about", function()
		with_world(function(world)
			helpers.assert_true(world.file.import_legacy({ Xcode = { type = "Work", score = 1 } }))
			helpers.assert_eq(#logged(world, "warn"), 0)
			helpers.assert_eq(#logged(world, "info"), 1)
			helpers.assert_contains(logged(world, "info")[1], "1")
			helpers.assert_true(world.file.import_legacy({ Vim = { type = "Work", score = 9 } }))
			helpers.assert_eq(#logged(world, "warn"), 1)
			helpers.assert_contains(logged(world, "warn")[1], "9")
		end)
	end)

	helpers.it("app-category-refusal: an entry the store refuses imports nothing", function()
		with_world(function(world)
			write(world.path, ORIGINAL)
			helpers.assert_eq(world.file.import_legacy({ Xcode = { type = "", score = 1 } }), false)
			helpers.assert_eq(read(world.path), ORIGINAL)
			helpers.assert_eq(#logged(world, "error"), 1)
			helpers.assert_eq(#logged(world, "info"), 0)
		end)
	end)

	helpers.it("app-category-refusal: nothing new leaves the file's bytes as they are", function()
		with_world(function(world)
			write(world.path, ORIGINAL)
			helpers.assert_true(world.file.import_legacy({ Other = { type = "Games", score = 0 } }))
			helpers.assert_eq(read(world.path), ORIGINAL)
			helpers.assert_eq(#logged(world, "info"), 0)
		end)
	end)

	helpers.it("app-category-refusal: a save the import cannot make is a refusal", function()
		with_world(function(world)
			write(world.path .. ".tmp", "leftover")
			helpers.assert_eq(world.file.import_legacy({ Xcode = { type = "Work", score = 1 } }), false)
			helpers.assert_nil(read(world.path))
			helpers.assert_eq(#logged(world, "info"), 0)
		end)
	end)
end)

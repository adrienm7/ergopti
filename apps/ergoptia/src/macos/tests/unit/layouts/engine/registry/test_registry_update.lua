--- tests/unit/layouts/engine/registry/test_registry_update.lua

--- ==============================================================================
--- MODULE: Layout Registry: Replacing an Installed Layout (macOS)
--- DESCRIPTION:
--- An update rewrites three files the user may have touched. It starts only over
--- the exact copies and record it left, undoes what it wrote when a step refuses,
--- and keeps its undo for later when anything it relies on was replaced while it
--- ran.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Fixture = require("tests.support.layouts.registry_fixture")
local call = Fixture.call

local COPY, LOCAL_COPY = Fixture.INSTALLED .. "demo.keylayout", Fixture.LOCAL .. "demo.keylayout"
local INVERSE, WRITER = "settings.engine.migration.file_inverse", "core.text.engine.toml_codec.writer"
local NEW = "<keyboard version='2'/>"

--- Runs a case over an installed layout.
--- @param body function body(update, deps, mac, registry); update() installs version 2.
local function with_installed(body, options)
	options = options or {}
	options.installed = true
	Fixture.run(options, function(registry, deps, mac)
		local entry = Fixture.entry(NEW, { version = "2.0.0" })
		body(function() return call(registry.install_local, entry, NEW, deps) end, deps, mac, registry)
	end)
end

--- The three files of the installed layout.
local function files_of(mac) return { mac.files[LOCAL_COPY], mac.files[COPY], mac.files[Fixture.RECORD] } end

--- Changes the installed record's demo entry.
local function edit_record(mac, field, value)
	local record = Json.decode(mac.files[Fixture.RECORD])
	record.layouts.demo[field] = value
	mac.files[Fixture.RECORD] = Json.encode(record)
end

local function precondition_cases()
	helpers.it("replaces both copies and the record of the layout it installed", function()
		with_installed(function(update, _, mac)
			helpers.assert_eq(update()[1], true)
			helpers.assert_eq({ mac.files[LOCAL_COPY], mac.files[COPY] }, { NEW, NEW })
			local entry = Json.decode(mac.files[Fixture.RECORD]).layouts.demo
			helpers.assert_eq({ entry.version, entry.sha256 }, { "2.0.0", Fixture.digest(NEW) })
		end)
	end)

	helpers.it("starts nothing without each conditional file operation", function()
		for _, name in ipairs({ "replace_exact", "remove_exact", "inspect_file", "read_status" }) do
			with_installed(function(update, deps, mac)
				local before = files_of(mac)
				deps[name] = nil
				local answer = update()
				helpers.assert_eq({ answer[1], answer[2] }, { false, "write_failed" }, name)
				helpers.assert_contains(answer[3], "unavailable", name)
				helpers.assert_eq(files_of(mac), before, name)
			end)
		end
		with_installed(function(update, deps)
			deps.digest = nil
			local answer = update()
			helpers.assert_eq({ answer[1], answer[2] }, { false, "foreign_file" })
			helpers.assert_contains(answer[3], "verification is unavailable")
		end)
	end)
end

local function changed_file_cases()
	helpers.it("starts nothing over a record or a copy that is not what it left", function()
		local function inspected(path, attributes, status)
			return function(deps)
				local inspect = deps.inspect_file
				deps.inspect_file = function(target)
					if target == path then return attributes, status end
					return inspect(target)
				end
			end
		end
		local function unread(path, content, status)
			return function(deps)
				local read = deps.read_status
				deps.read_status = function(target)
					if target == path then return content, status end
					return read(target)
				end
			end
		end
		for index, case in ipairs({
			{ "record_failed", "regular file", inspected(Fixture.RECORD, { mode = "file" }, "error") },
			{ "record_failed", "regular file", inspected(Fixture.RECORD, nil, "ok") },
			{ "record_failed", "regular file", inspected(Fixture.RECORD, { mode = "link" }, "ok") },
			{ "record_failed", "cannot be read", unread(Fixture.RECORD, "{}", "error") },
			{ "record_failed", "cannot be read", unread(Fixture.RECORD, nil, "ok") },
			{ "record_failed", "JSON", unread(Fixture.RECORD, "{", "ok") },
			{ "record_failed", "changed", unread(Fixture.RECORD, '{"schema_version":1,"layouts":{}}', "ok") },
			{ "record_failed", "encode", function(deps) deps.encode_json = function() error("no encoder") end end },
			{ "record_failed", "encode", function(deps) deps.encode_json = function() return nil end end },
			{ "foreign_file", "not an inspectable regular file: " .. LOCAL_COPY, inspected(LOCAL_COPY, { mode = "link" }, "ok") },
			{ "foreign_file", COPY, inspected(COPY, nil, "ok") },
			{ "foreign_file", COPY, inspected(COPY, { mode = "file" }, "error") },
			{ "foreign_file", COPY, unread(COPY, "<keyboard/>", "error") },
			{ "foreign_file", "was changed or cannot be read: " .. COPY, unread(COPY, nil, "ok") },
			{ "foreign_file", COPY, function(deps) deps.digest = function() return nil end end },
			{ "foreign_file", LOCAL_COPY, function(_, mac) mac.files[LOCAL_COPY] = "edited" end },
		}) do
			with_installed(function(update, deps, mac)
				case[3](deps, mac)
				local before = files_of(mac)
				local answer = update()
				helpers.assert_eq({ answer[1], answer[2] }, { false, case[1] }, "case " .. index)
				if index ~= 15 then helpers.assert_contains(answer[3], case[2], "case " .. index) end
				helpers.assert_eq(files_of(mac), before, "case " .. index)
			end)
		end
	end)
end

local function trusted_copy_cases()
	helpers.it("refuses a record whose layout changed since the operation began", function()
		for field, value in pairs({ version = "1.5.0", sha256 = string.rep("a", 64) }) do
			with_installed(function(update, deps, mac)
				local sha256 = deps.transport.sha256
				deps.transport.sha256 = function(text, done) edit_record(mac, field, value); sha256(text, done) end
				local answer = update()
				helpers.assert_eq({ answer[1], answer[2] }, { false, "record_failed" }, field)
				helpers.assert_contains(answer[3], "changed", field)
			end)
		end
	end)

	helpers.it("trusts no copy without a whole checksum, unless it already holds the new text", function()
		for _, checksum in ipairs({ "abc", string.rep("z", 64), string.rep("a", 63) .. "\n" }) do
			with_installed(function(update, _, mac)
				edit_record(mac, "sha256", checksum)
				local answer = update()
				helpers.assert_eq({ answer[1], answer[2] }, { false, "foreign_file" }, checksum)
				helpers.assert_contains(answer[3], "no usable checksum", checksum)
				mac.files[LOCAL_COPY], mac.files[COPY] = NEW, NEW
				helpers.assert_eq(update()[1], true, checksum)
			end)
		end
	end)

	helpers.it("accepts a digest in capitals and a copy already holding the new text", function()
		with_installed(function(update, deps, mac)
			deps.digest = function(text) return Fixture.digest(text):upper() end
			mac.files[LOCAL_COPY] = NEW
			helpers.assert_eq(update()[1], true)
		end)
		with_installed(function(update, _, mac)
			mac.files[LOCAL_COPY] = nil
			helpers.assert_eq(update()[1], true, "an absent copy is written again")
			helpers.assert_eq(mac.files[LOCAL_COPY], NEW)
		end)
	end)
end

--- The real compensation module and writer with one function replaced.
local function without(module_name, name)
	return setmetatable({ [name] = false }, { __index = require(module_name) })
end

local function owner_cases()
	helpers.it("starts nothing without the module that undoes it", function()
		local Real = require(INVERSE)
		local function factory(change)
			return { for_current_writer = function()
				local inverse, writer = Real.for_current_writer()
				return change(inverse, writer)
			end }
		end
		local broken = { text = "text", none = {}, raises = factory(function() error("no writer") end),
			no_inverse = factory(function(_, writer) return nil, writer end),
			no_writer = factory(function(inverse) return inverse, nil end) }
		for _, name in ipairs({ "restore", "settle_publication" }) do
			broken[name] = factory(function(inverse, writer) inverse[name] = nil; return inverse, writer end)
		end
		for _, name in ipairs({ "publish_if_unchanged", "read_classified", "remove_if_unchanged", "retry_publication_cleanup" }) do
			broken[name] = factory(function(inverse) return inverse, without(WRITER, name) end)
		end
		for label, module in pairs(broken) do
			with_installed(function(update, _, mac)
				local before, saved = files_of(mac), package.loaded[INVERSE]
				package.loaded[INVERSE] = module
				local answer = update()
				package.loaded[INVERSE] = saved
				helpers.assert_eq({ answer[1], answer[2] }, { false, "write_failed" }, label)
				helpers.assert_contains(answer[3], "compensation owner", label)
				helpers.assert_eq(files_of(mac), before, label)
			end)
		end
	end)

	helpers.it("stops and keeps its undo when any part it relies on is replaced while it runs", function()
		local Real, Writer = require(INVERSE), require(WRITER)
		local inverse
		local swaps = {
			module = function() return package.loaded, INVERSE end, writer = function() return package.loaded, WRITER end,
			factory = function(_, module) return module, "for_current_writer" end,
			restore = function() return inverse, "restore" end, settle = function() return inverse, "settle_publication" end,
		}
		for _, name in ipairs({ "publish_if_unchanged", "read_classified", "remove_if_unchanged", "retry_publication_cleanup" }) do
			swaps[name] = function() return Writer, name end
		end
		for _, name in ipairs({ "inspect_file", "read_status", "remove_exact", "replace_exact" }) do
			swaps[name] = function(deps) return deps, name end
		end
		for label, swap in pairs(swaps) do
			local module = { for_current_writer = function()
				local writer
				inverse, writer = Real.for_current_writer()
				return inverse, writer
			end }
			with_installed(function(update, deps, mac)
				local before, undo = files_of(mac), nil
				local replace = deps.replace_exact
				deps.replace_exact = function(path, text, expected)
					local ok, detail = replace(path, text, expected)
					if path == LOCAL_COPY and undo == nil then
						local owner, key = swap(deps, module)
						local original = owner[key]
						local stand_in = type(original) == "table" and setmetatable({}, { __index = original })
							or function(...) return original(...) end
						owner[key], undo = stand_in, function() owner[key] = original end
					end
					return ok, detail
				end
				local answer = update()
				undo()
				helpers.assert_eq({ answer[1], answer[2] }, { false, "write_failed" }, label)
				helpers.assert_eq(answer[3], "layout publication owner changed; conditional rollback remains pending", label)
				helpers.assert_eq(files_of(mac), { NEW, before[2], before[3] }, label)
				helpers.assert_eq(update()[1], true, label .. ": undone, then done again")
			end, { scope = { [INVERSE] = module } })
		end
	end)
end

--- Refuses the write of one path, once.
local function refuse(deps, path, answer)
	local replace, refusals = deps.replace_exact, 0
	deps.replace_exact = function(target, text, expected)
		if target == path and refusals == 0 then
			refusals = 1
			return answer(target, text)
		end
		return replace(target, text, expected)
	end
end

local function rollback_cases()
	helpers.it("undoes the steps before the one that refused and answers its code", function()
		for path, code in pairs({ [LOCAL_COPY] = "write_failed", [COPY] = "write_failed", [Fixture.RECORD] = "record_failed" }) do
			for _, missing in ipairs({ false, true }) do
				with_installed(function(update, deps, mac)
					if missing then mac.files[LOCAL_COPY] = nil end
					local before = files_of(mac)
					refuse(deps, path, function() return false, "read-only" end)
					local answer = update()
					helpers.assert_eq({ answer[1], answer[2], answer[3] }, { false, code, "read-only" }, path)
					helpers.assert_eq({ files_of(mac)[1], files_of(mac)[2], files_of(mac)[3] }, before, path)
					helpers.assert_eq(update()[1], true, path)
				end)
			end
		end
	end)

	helpers.it("leaves what it wrote and names both copies when a refused write may have happened", function()
		for label, change in pairs({
			["other bytes"] = function(mac) mac.files[COPY] = "half" end,
			["no file"] = function(mac) mac.files[COPY] = nil end,
			["an unreadable file"] = function(_, deps) deps.unreadable = "error" end,
			["a link"] = function(_, deps) deps.link = true end,
			["no attributes"] = function(_, deps) deps.link = "none" end,
			["a refused look"] = function(_, deps) deps.link = "error" end,
			["a raise"] = function(_, deps) deps.unreadable = "raise" end,
		}) do
			with_installed(function(update, deps, mac)
				local inspect, read = deps.inspect_file, deps.read_status
				deps.inspect_file = function(path)
					if path == COPY and deps.link == "error" then return { mode = "file" }, "error" end
					if path == COPY and deps.link then return deps.link == true and { mode = "link" } or nil, "ok" end
					return inspect(path)
				end
				deps.read_status = function(path)
					if path == COPY and deps.unreadable == "raise" then error("read raised") end
					if path == COPY and deps.unreadable then return mac.files[path], deps.unreadable end
					return read(path)
				end
				refuse(deps, COPY, function() change(mac, deps); return false, "unknown outcome" end)
				local answer = update()
				helpers.assert_eq({ answer[1], answer[2] }, { false, "write_failed" }, label)
				helpers.assert_eq(answer[3], "unknown outcome; publication was not confirmed at " .. COPY
					.. "; inspect retained layout copies at " .. LOCAL_COPY .. " and " .. COPY, label)
				helpers.assert_eq(mac.files[LOCAL_COPY], NEW, label .. ": the verified candidate is kept")
			end)
		end
	end)
end

local function late_change_cases()
	helpers.it("sees a copy that appeared where there was none", function()
		with_installed(function(update, deps, mac)
			mac.files[LOCAL_COPY] = nil
			refuse(deps, LOCAL_COPY, function(path) mac.files[path] = "someone else's"; return false, "exists" end)
			helpers.assert_contains(update()[3], "not confirmed")
			helpers.assert_eq(mac.files[LOCAL_COPY], "someone else's")
		end)
	end)

	helpers.it("checks the file again just before each write", function()
		for label, case in pairs({
			["a link in its place"] = { false, function() return { mode = "link" }, "ok" end },
			["an unreadable file"] = { false, function() return { mode = "file" }, "error" end },
			["no attributes"] = { false, function() return nil, "ok" end },
			["a file where there was none"] = { true, function() return { mode = "file" }, "ok" end },
		}) do
			with_installed(function(update, deps, mac)
				if case[1] then mac.files[LOCAL_COPY] = nil end
				local inspect, seen, writes = deps.inspect_file, 0, 0
				deps.inspect_file = function(path)
					if path == LOCAL_COPY then
						seen = seen + 1
						if seen == 2 then return case[2]() end
					end
					return inspect(path)
				end
				deps.replace_exact = function() writes = writes + 1; return true end
				local answer = update()
				helpers.assert_eq({ answer[1], answer[2], writes }, { false, "write_failed", 0 }, label)
				helpers.assert_contains(answer[3], "no longer", label)
			end)
		end
	end)
end

helpers.describe("layout registry (macOS): what an update may start over", precondition_cases)
helpers.describe("layout registry (macOS): files changed since the installation", changed_file_cases)
helpers.describe("layout registry (macOS): the copies an update trusts", trusted_copy_cases)
helpers.describe("layout registry (macOS): the owner of an update's undo", owner_cases)
helpers.describe("layout registry (macOS): undoing an update", rollback_cases)
helpers.describe("layout registry (macOS): files changed during an update", late_change_cases)

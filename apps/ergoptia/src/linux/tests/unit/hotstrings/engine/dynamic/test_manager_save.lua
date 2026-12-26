--- tests/unit/hotstrings/engine/dynamic/test_manager_save.lua

--- ==============================================================================
--- MODULE: Personal Information Editing (Linux)
--- DESCRIPTION:
--- The fields an editor captures and saves: what a save writes, when a stale or
--- refused one writes nothing, the diagnostics, and the receipt given for the
--- next save.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local World = require("tests.support.hotstrings.dynamic_manager_world")
local Writer = require("core.text.engine.toml_codec.writer")
local Codec = require("core.text.engine.toml_codec")

local FILE = '[info]\nfirst_name = "Ada"\nlast_name = "Byron"\ncity = "Lyon"\nzip = "1"\nbic = "B"\n'
	.. 'iban = "I"\n[letters]\np = "first_name"\n'

--- Replaces one field of a module for the length of `body`.
local function with_field(owner, name, value, body)
	local original = owner[name]
	owner[name] = value
	local ok, failure = pcall(body)
	owner[name] = original
	if not ok then error(failure, 0) end
end

--- Saves and returns the answers with the error lines.
local function save(manager, ...)
	local arguments, count = { ... }, select("#", ...)
	local answers
	local lines = Seams.logs(function() answers = { manager.save_info(unpack(arguments, 1, count)) } end)
	return answers[1], answers[2], Seams.level(lines, "error"), lines
end

local function ready(body) World.ready({ personal = FILE }, body) end

helpers.describe("personal information editing", function()
	helpers.it("captures the fields, the aliases and the magic key, detached", function()
		ready(function(manager)
			local receipt, info, letters, key = manager.capture_info_edit()
			helpers.assert_eq(type(receipt), "table")
			helpers.assert_eq(info, Codec.decode(FILE).info)
			helpers.assert_eq(letters, { p = "first_name" })
			helpers.assert_eq(key, "*")
			info.first_name = "changed"
			helpers.assert_eq(manager.get_info().first_name, "Ada")
		end)
		World.ready({ personal = '[info]\nx = "1"\n' }, function(manager)
			local _, _, letters = manager.capture_info_edit()
			helpers.assert_eq(letters, {})
		end)
	end)

	helpers.it("captures nothing before the start or from a file it cannot trust", function()
		World.with({}, function(manager)
			helpers.assert_eq({ manager.capture_info_edit() }, {})
		end)
		ready(function(manager, world)
			for _, content in ipairs({ "[info\n", "x = 1\n", 'info = 3\n' }) do
				World.write(world.path, content)
				helpers.assert_eq({ manager.capture_info_edit() }, {}, content)
			end
			os.remove(world.path)
			helpers.assert_eq({ manager.capture_info_edit() }, {})
			for _, read in ipairs({ function() error("x") end, function() return FILE, "error" end,
				function() return nil, "ok" end }) do
				with_field(Writer, "read_classified", read, function()
					helpers.assert_eq({ manager.capture_info_edit() }, {})
				end)
			end
			World.write(world.path, FILE)
			for _, decode in ipairs({ function() error("x") end, function() return nil end }) do
				with_field(Codec, "decode", decode, function()
					helpers.assert_eq({ manager.capture_info_edit() }, {})
				end)
			end
		end)
	end)

	helpers.it("captures nothing when the manager restarts while it reads", function()
		for _, options in ipairs({ { trigger_char = "*" }, { trigger_char = "+" } }) do
			ready(function(manager, world)
				local decode, once = Codec.decode, false
				with_field(Codec, "decode", function(content)
					local decoded = decode(content)
					if not once then
						once = true
						manager.init({ trigger_char = options.trigger_char, personal_info_path = world.path })
					end
					return decoded
				end, function()
					helpers.assert_eq({ manager.capture_info_edit() }, {}, options.trigger_char)
				end)
			end)
		end
	end)
end)

helpers.describe("personal information saving", function()
	helpers.it("writes the edited fields, refreshes the rules and hands the next receipt", function()
		ready(function(manager, world)
			local values = { first_name = "Grace", zip = "2", bic = "C", city = "Nice", iban = "J", last_name = "H" }
			local order, batch = {}, Writer.batch_write
			local committed, receipt, errors, lines
			with_field(Writer, "batch_write", function(path, updates, ...)
				for _, update in ipairs(updates) do order[#order + 1] = update.section .. "." .. update.key end
				return batch(path, updates, ...)
			end, function() committed, receipt, errors, lines = save(manager, values) end)
			helpers.assert_eq({ committed, errors }, { true, {} })
			helpers.assert_eq(order, { "info.bic", "info.city", "info.first_name", "info.iban", "info.last_name", "info.zip" })
			helpers.assert_eq(Codec.decode(World.read(world.path)).info, values)
			helpers.assert_eq(manager.resolve_combo_values("P"), { "GRACE" })
			local info = Seams.level(lines, "info")
			helpers.assert_eq(info[#info], "Personal information saved and live rules refreshed.")
			helpers.assert_eq(world.sets, {}, "a running module is left as it is")
			helpers.assert_eq(type(receipt), "table")
			helpers.assert_eq((save(manager, { city = "Paris" }, receipt)), true)
		end)
	end)

	helpers.it("requires fields, a started manager and a function for the admission", function()
		World.with({}, function(manager)
			local committed, _, errors = save(manager, { first_name = "x" })
			helpers.assert_eq({ committed, errors }, { false,
				{ "Personal-info save refused before its source path was initialized." } })
		end)
		ready(function(manager, world)
			for _, values in ipairs({ {}, "x" }) do
				local committed, _, errors = save(manager, values)
				helpers.assert_eq({ committed, errors },
					{ false, { "Personal-info save requires at least one edited field." } })
			end
			helpers.assert_eq((save(manager, { city = "x" }, nil, true)), false)
			helpers.assert_eq(World.read(world.path), FILE)
		end)
	end)

	helpers.it("refuses a field the captured file does not hold, or a value that is no text", function()
		ready(function(manager, world)
			for _, case in ipairs({
				{ { other = "x" }, "Personal-info save refused an unknown field 'other'." },
				{ { [1] = "x" }, "Personal-info save refused an unknown field '1'." },
				{ { city = 3 }, "Personal-info field 'city' must be a string." },
			}) do
				local committed, _, errors = save(manager, case[1])
				helpers.assert_eq({ committed, errors }, { false, { case[2] } })
			end
			helpers.assert_eq(World.read(world.path), FILE)
		end)
	end)
end)

helpers.describe("personal information admission", function()
	helpers.it("writes nothing from a receipt it did not give or that a restart outdated", function()
		for _, key in ipairs({ "*", "+" }) do
			ready(function(manager, world)
				local receipt = manager.capture_info_edit()
				manager.init({ trigger_char = key, personal_info_path = world.path })
				helpers.assert_eq((save(manager, { city = "x" }, receipt)), false, key)
				helpers.assert_eq((save(manager, { city = "x" }, {})), false)
				helpers.assert_eq((save(manager, { city = "x" }, "receipt")), false)
				helpers.assert_eq(World.read(world.path), FILE)
			end)
		end
	end)

	helpers.it("writes only while the page still admits it", function()
		local refusals = { function() return false end, function() return "yes" end, function() error("x") end }
		for index, admission in ipairs(refusals) do
			ready(function(manager, world)
				helpers.assert_eq((save(manager, { city = "x" }, nil, admission)), false, "case " .. index)
				helpers.assert_eq(World.read(world.path), FILE)
			end)
		end
		for _, key in ipairs({ "*", "+" }) do
			ready(function(manager, world)
				local receipt = manager.capture_info_edit()
				local calls = 0
				local committed = save(manager, { other = "x" }, receipt, function()
					calls = calls + 1
					manager.init({ trigger_char = key, personal_info_path = world.path })
					return true
				end)
				helpers.assert_eq({ committed, calls }, { false, 1 })
			end)
		end
	end)

	helpers.it("asks the page again at the last moment of the write", function()
		ready(function(manager, world)
			local calls = 0
			local committed, _, errors = save(manager, { city = "x" }, nil, function()
				calls = calls + 1
				return calls == 1
			end)
			helpers.assert_eq(committed, false)
			helpers.assert_eq(errors[#errors]:find("Personal-info publication failed: ", 1, true), 1)
			helpers.assert_eq(World.read(world.path), FILE)
		end)
	end)

	helpers.it("gives no next receipt once the page stops admitting", function()
		ready(function(manager)
			local admitted, batch = true, Writer.batch_write
			local committed, receipt
			with_field(Writer, "batch_write", function(...)
				local answers = { batch(...) }
				admitted = false
				return unpack(answers, 1, 3)
			end, function() committed, receipt = save(manager, { city = "x" }, nil, function() return admitted end) end)
			helpers.assert_eq({ committed, receipt }, { true })
		end)
		ready(function(manager)
			local committed, receipt = save(manager, { city = "x" }, nil, function() return true end)
			helpers.assert_eq({ committed, type(receipt) }, { true, "table" })
		end)
	end)
end)

helpers.describe("personal information after the commit", function()
	helpers.it("gives no next receipt for bytes it did not commit", function()
		ready(function(manager, world)
			local batch = Writer.batch_write
			local committed, receipt
			with_field(Writer, "batch_write", function(...)
				local answers = { batch(...) }
				World.write(world.path, World.read(world.path) .. "# someone else\n")
				return unpack(answers, 1, 3)
			end, function() committed, receipt = save(manager, { city = "x" }) end)
			helpers.assert_eq({ committed, receipt }, { true })
		end)
		ready(function(manager)
			local batch = Writer.batch_write
			local committed, receipt
			with_field(Writer, "batch_write", function(...)
				batch(...)
				return true
			end, function() committed, receipt = save(manager, { city = "x" }) end)
			helpers.assert_eq({ committed, receipt }, { true })
		end)
	end)

	helpers.it("reports a save whose rules could not be refreshed", function()
		ready(function(manager, world)
			local batch = Writer.batch_write
			local committed, errors, _
			with_field(Writer, "batch_write", function(...)
				local answers = { batch(...) }
				world.user_answers.invalidate = false
				return unpack(answers, 1, 3)
			end, function() committed, _, errors = save(manager, { city = "Nice" }) end)
			helpers.assert_eq(committed, false)
			helpers.assert_eq(errors[#errors], "Personal-info source committed but live rule refresh failed.")
			helpers.assert_contains(World.read(world.path), "Nice")
		end)
	end)

	helpers.it("keeps a module that was off switched off", function()
		World.ready({ personal = FILE, prefs = { [World.MASTER] = false } }, function(manager, world)
			world.prefs[World.MASTER] = true
			helpers.assert_eq((save(manager, { city = "x" })), true)
			helpers.assert_eq(world.sets, { { World.MASTER, false } })
			helpers.assert_eq(manager.is_enabled(), false)
		end)
	end)
end)

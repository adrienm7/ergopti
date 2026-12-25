--- tests/unit/ai/engine/settings/entries/test_api_entries_changes_behaviour.lua

--- ==============================================================================
--- MODULE: API Entries Changes Behaviour
--- DESCRIPTION:
--- Adding, selecting, changing and removing entries: what is published, which
--- entry predictions then use, and the rollback of every refused change.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.api_entries_world")

local case, row, unchanged = World.case, World.row, World.unchanged
local CEREBRAS = { provider = "cerebras", token = "key", label = "label", model = "m", base_url = "https://example.test" }

--- A world holding "a", "b" and "c", "b" selected.
--- @param world table
--- @return table entries
local function three(world)
	world.secrets = { ["secret-service:a"] = "key-a", ["secret-service:b"] = "key-b", ["secret-service:c"] = "key-c" }
	local rows = {}
	for index, id in ipairs({ "a", "b", "c" }) do rows[index] = row(id, { token = "secret-service:" .. id }) end
	world.store(rows, { active_id = "b" })
	return world.open()
end

--- Refuses every rename of the case.
local function refuse_publication() os.rename = function() return nil, "rename refused" end end

helpers.describe("api_entries: adding an entry", function()
	case("publishes, selects and prewarms it", function(world)
		local entries = three(world)
		local entry, reason, settled, receipt = entries.add(CEREBRAS)
		helpers.assert_eq(entry, { id = "cerebras-" .. World.NOW .. "-1", provider = "cerebras", label = "label", token = "key",
			model = "m", base_url = "https://example.test" })
		helpers.assert_eq({ reason == nil, settled, entries.source_is_current(receipt) }, { true, true, true })
		helpers.assert_eq(world.stored_ids(), { "a", "b", "c", entry.id })
		helpers.assert_eq({ world.decoded().active_id, entries.active().id, world.prewarmed }, { entry.id, entry.id, { entry.id } })
		helpers.assert_eq(world.logged("info", "(cerebras) added; selected=true."), 1)
		helpers.assert_eq(world.logged("error", "prewarm"), 0)
		helpers.assert_eq(entries.add(CEREBRAS).id, "cerebras-" .. World.NOW .. "-2")
	end)

	case("leaves the selection alone when asked to", function(world)
		local entries = three(world)
		local entry = entries.add(CEREBRAS, false)
		helpers.assert_eq({ world.decoded().active_id, entries.active().id, world.prewarmed }, { "b", "b", {} })
		helpers.assert_eq(world.logged("info", "'" .. entry.id .. "' (cerebras) added; selected=false."), 1)
	end)

	for label, select in pairs({ ["by default"] = "default", ["when asked"] = true }) do
		case("ends a selection no entry had " .. label, function(world)
			world.store({ row("a") }, { active_id = "gone" })
			local entries = world.open()
			local entry = entries.add(CEREBRAS, select == true or nil)
			helpers.assert_eq(world.decoded().active_id, entry.id)
			entries.remove(entry.id)
			helpers.assert_eq(world.decoded().active_id, "")
		end)
	end

	case("keeps a selection no entry had when it does not select", function(world)
		world.store({ row("a") }, { active_id = "gone" })
		local entries = world.open()
		entries.add(CEREBRAS, false)
		helpers.assert_eq(world.decoded().active_id, "gone")
		entries.remove("a")
		helpers.assert_eq(world.decoded().active_id, "gone")
	end)

	case("refuses a keyless cloud entry even while the catalogues are unavailable", function(world)
		world.receipt = { published = false, ids = {} }
		helpers.assert_nil(world.open().add({ provider = "cerebras", token = "", label = "label" }))
		helpers.assert_nil(world.read())
	end)

	for label, vector in pairs({
		["a selection that is not a boolean"] = { CEREBRAS, "yes", nil, "selection must be a boolean" },
		["an admission that is not a function"] = { CEREBRAS, true, "yes", "API entry admission changed" },
		["a refused admission"] = { CEREBRAS, true, function() return "yes" end, "API entry admission changed" },
		["an admission that raises"] = { CEREBRAS, true, function() error("closed") end, "API entry admission changed" },
		["an entry without a key"] = { { provider = "cerebras", token = "", label = "l" }, true, nil, "provider, label and key are required" },
	}) do
		case("refuses " .. label, function(world)
			local entries = three(world)
			helpers.assert_eq({ unchanged(world, entries, function() return select(2, entries.add(vector[1], vector[2], vector[3])) end) },
				{ vector[4], true })
			helpers.assert_eq({ world.stores, world.prewarmed }, { {}, {} })
		end)
	end

	case("a prewarm that raises does not undo the addition", function(world)
		world.on_prewarm = function() error("exchange down") end
		local entry = world.open().add(CEREBRAS)
		helpers.assert_eq(world.stored_ids(), { entry.id })
		helpers.assert_eq(world.logged("error", "Access-token prewarm of API entry '" .. entry.id .. "' raised"), 1)
	end)
end)

helpers.describe("api_entries: an admission withdrawn during the addition", function()
	--- An admission that turns false at its nth question.
	local function until_question(limit)
		local asked = 0
		return function() asked = asked + 1; return asked < limit end, function() return asked end
	end

	for question, reason in ipairs({ "API entry admission changed", "API entry admission changed",
		"the entry could not be saved", "the entry could not be saved" }) do
		case("refuses at question " .. question, function(world)
			local entries = three(world)
			local admit, asked = until_question(question)
			helpers.assert_eq({ unchanged(world, entries, function() return select(2, entries.add(CEREBRAS, true, admit)) end) },
				{ reason, true })
			helpers.assert_eq(asked(), question)
			helpers.assert_not_nil(entries.add(CEREBRAS), "the refusal releases the publication")
		end)
	end

	case("refuses when the admission itself changed the entries", function(world)
		local entries, asked = three(world), 0
		local entry, reason = entries.add(CEREBRAS, true, function()
			asked = asked + 1
			if asked == 2 then entries.set_active("c") end
			return true
		end)
		helpers.assert_eq({ entry == nil, reason }, { true, "API entry admission changed" })
		helpers.assert_eq({ world.stored_ids(), world.decoded().active_id }, { { "a", "b", "c" }, "c" })
	end)

	case("reports a refused addition once, without the writer's detail", function(world)
		local entries = three(world)
		refuse_publication()
		helpers.assert_nil(entries.add(CEREBRAS))
		helpers.assert_eq({ world.logged("error", "The API entry could not be saved."), world.logged("error", "rename refused") }, { 1, 0 })
	end)

	case("refuses when the admission moved the store to another file", function(world)
		local entries, asked = three(world), 0
		local _, reason = entries.add(CEREBRAS, true, function()
			asked = asked + 1
			if asked == 2 then entries._set_path_for_test(world.folder .. "/other.json") end
			return true
		end)
		helpers.assert_eq({ reason, world.stores, world.read(world.folder .. "/other.json") }, { "API entry admission changed", {} })
	end)
end)

helpers.describe("api_entries: another change during the addition", function()
	--- Adds an entry whose admission runs `change` at its nth question.
	local function add_during(entries, question, change)
		local asked = 0
		return entries.add(CEREBRAS, true, function()
			asked = asked + 1
			if asked == question then change() end
			return true
		end)
	end

	case("a selection cannot publish the entry being added", function(world)
		local entries, selected = three(world), nil
		local entry = add_during(entries, 3, function() selected = entries.set_active("c") end)
		helpers.assert_eq(selected, false)
		helpers.assert_eq({ world.decoded().active_id, #world.stores }, { entry.id, 1 })
	end)

	case("an unacknowledged addition refuses the one around it", function(world)
		local entries = three(world)
		local rename = os.rename
		local _, reason = add_during(entries, 2, function()
			os.rename = function() error("interrupted") end
			entries.add(CEREBRAS)
			os.rename = rename
		end)
		helpers.assert_eq({ reason, #entries.list() }, { "API entry admission changed", 4 })
	end)

	case("a removal by the listener of the addition leaves nothing to prewarm", function(world)
		local entries
		world.replace("core.logger.engine.shim", setmetatable({}, { __index = function(_, level)
			return function(_, message, id)
				if level == "info" and message:find("added", 1, true) then entries.remove(id) end
			end
		end }))
		entries = world.open()
		helpers.assert_not_nil(entries.add(CEREBRAS))
		helpers.assert_eq({ world.stored_ids(), world.prewarmed }, { {}, {} })
	end)
end)

helpers.describe("api_entries: a configuration folder that moves", function()
	--- Opens the store in the default folder, which `world.home` names.
	local function at_home(world)
		local name = "settings.engine.paths"
		world.home = world.folder
		world.replace(name, setmetatable({ default_config_dir = function() return world.home end }, { __index = require(name) }))
		local entries = world.open()
		entries._set_path_for_test(nil)
		helpers.assert_eq(entries.path(), world.path)
		return entries
	end

	case("refuses an addition admitted for the previous folder", function(world)
		local entries, asked = at_home(world), 0
		local _, reason = entries.add(CEREBRAS, true, function()
			asked = asked + 1
			if asked == 2 then world.home = world.folder .. "/moved" end
			return true
		end)
		helpers.assert_eq({ reason, world.stores }, { "API entry admission changed", {} })
	end)

	case("ends the receipt of the previous file", function(world)
		world.store({ row("a") })
		local entries = at_home(world)
		local receipt = entries.capture_source()
		world.home = world.folder .. "/moved"
		helpers.assert_eq(entries.source_is_current(receipt), false)
		world.home = world.folder
		helpers.assert_eq(entries.source_is_current(receipt), true)
	end)
end)

helpers.describe("api_entries: selecting an entry", function()
	case("publishes the choice and prewarms the entry", function(world)
		local entries = three(world)
		helpers.assert_eq(entries.set_active("c"), true)
		helpers.assert_eq({ entries.active().id, world.decoded().active_id, world.prewarmed }, { "c", "c", { "c" } })
	end)

	case("refuses an unknown entry and a refused publication", function(world)
		local entries = three(world)
		helpers.assert_eq(unchanged(world, entries, function() return entries.set_active("unknown") end), false)
		refuse_publication()
		helpers.assert_eq(unchanged(world, entries, function() return entries.set_active("c") end), false)
		helpers.assert_eq(world.prewarmed, {})
	end)
end)

helpers.describe("api_entries: giving an entry a model", function()
	case("changes that entry only, and selects it", function(world)
		local entries = three(world)
		helpers.assert_eq(entries.set_model("c", "new"), true)
		helpers.assert_eq({ entries.get("a").model, entries.get("b").model, entries.get("c").model }, { "model-a", "model-b", "new" })
		helpers.assert_eq({ entries.get("c").label, entries.get("c").token }, { "label-c", "key-c" })
		helpers.assert_eq({ world.decoded().entries[3].model, world.decoded().active_id, world.prewarmed }, { "new", "c", { "c" } })
		helpers.assert_eq(world.logged("info", "API entry 'c' model set to 'new'."), 1)
	end)

	case("ends a selection no entry had", function(world)
		world.store({ row("a") }, { active_id = "gone" })
		local entries = world.open()
		helpers.assert_eq(entries.set_model("a", "new"), true)
		entries.remove("a")
		helpers.assert_eq(world.decoded().active_id, "")
	end)

	case("refuses a cloud entry that has no key", function(world)
		world.receipt = { published = false, ids = {} }
		world.store({ row("a", { token = "" }) })
		local entries = world.open()
		helpers.assert_eq(unchanged(world, entries, function() return entries.set_model("a", "new") end), false)
		helpers.assert_eq(#entries.list(), 1)
	end)

	case("refuses an invalid model, an unknown entry and a refused publication", function(world)
		local entries = three(world)
		helpers.assert_eq(unchanged(world, entries, function() return entries.set_model("a", "two words") end), false)
		helpers.assert_eq(unchanged(world, entries, function() return entries.set_model("unknown", "new") end), false)
		refuse_publication()
		helpers.assert_eq(unchanged(world, entries, function() return entries.set_model("a", "new") end), false)
		helpers.assert_eq(world.prewarmed, {})
	end)
end)

helpers.describe("api_entries: removing an entry", function()
	case("keeps the selection of another entry", function(world)
		local entries = three(world)
		helpers.assert_eq(entries.remove("a"), true)
		helpers.assert_eq({ world.stored_ids(), world.decoded().active_id, entries.active().id }, { { "b", "c" }, "b", "b" })
		helpers.assert_eq(world.logged("info", "API entry 'a' removed."), 1)
	end)

	case("leaves nothing selected after the selected one", function(world)
		local entries = three(world)
		helpers.assert_eq(entries.remove("b"), true)
		helpers.assert_nil(entries.active())
		helpers.assert_eq(world.decoded().active_id, "")
	end)

	case("puts the entry back in its place when refused", function(world)
		local entries = three(world)
		helpers.assert_eq(unchanged(world, entries, function() return entries.remove("unknown") end), false)
		refuse_publication()
		helpers.assert_eq(unchanged(world, entries, function() return entries.remove("b") end), false)
	end)
end)

helpers.describe("api_entries: the receipt of a source", function()
	case("holds until the file or the memory changes", function(world)
		local entries = three(world)
		local receipt = entries.capture_source()
		helpers.assert_eq(entries.source_is_current(receipt), true)
		helpers.assert_eq({ entries.source_is_current({}), entries.source_is_current("receipt"), entries.source_is_current(nil) },
			{ false, false, false })
		local text = world.read()
		world.write(text .. " ")
		helpers.assert_eq(entries.source_is_current(receipt), false)
		helpers.assert_nil(entries.capture_source(), "the memory no longer describes the file")
		world.write(text)
		helpers.assert_eq(entries.source_is_current(receipt), true)
		entries.set_active("a")
		helpers.assert_eq(entries.source_is_current(receipt), false)
		helpers.assert_eq(entries.source_is_current(entries.capture_source()), true)
	end)

	case("ends with a save, even one that writes the same bytes", function(world)
		local entries = three(world)
		entries.set_active("b")
		local receipt, text = entries.capture_source(), world.read()
		entries.set_active("b")
		helpers.assert_eq(world.read(), text)
		helpers.assert_eq(entries.source_is_current(receipt), false)
	end)

	case("an absent file stays current until one appears", function(world)
		local entries = world.open()
		local receipt = entries.capture_source()
		helpers.assert_eq(entries.source_is_current(receipt), true)
		world.write("")
		helpers.assert_eq(entries.source_is_current(receipt), false)
	end)

	case("does not survive a reload or another path", function(world)
		local entries = three(world)
		local receipt = entries.capture_source()
		entries._set_path_for_test(world.path)
		helpers.assert_eq(entries.source_is_current(receipt), false)
	end)
end)

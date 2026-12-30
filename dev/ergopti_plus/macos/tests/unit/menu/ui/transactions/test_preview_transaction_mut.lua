--- tests/unit/menu/ui/transactions/test_preview_transaction_mut.lua

--- ==============================================================================
--- MODULE: Preview Toggle Transaction
--- DESCRIPTION:
--- Drives the preview owner through every refusal with journaling ports, so the
--- exact order of native, state and disk effects is what each case asserts.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.menu.ui.transaction_world_mut")

local Preview, logs = World.load("menu.ui.transactions.preview_transaction")

local KEY = "preview_star_enabled"
local REFUSED = "warn|menu.preview_transaction|Preview runtime mutation was not acknowledged: %s."

--- Builds one owner over journaling ports; `world` fields script the replies.
local function build(world)
	world = world or {}
	World.take(logs)
	world.journal = {}
	world.state = world.state or { [KEY] = true }
	local function log(entry) world.journal[#world.journal + 1] = entry end
	world.keymap = world.keymap or {
		set_preview_star_enabled = function(value)
			log("set:" .. tostring(value))
			local reply = table.remove(world.replies or {}, 1)
			if reply == nil then return true end
			if reply == "raise" then error("setter raised", 0) end
			if reply == "raise true" then error(true) end
			return reply.value
		end,
	}
	world.admission, world.claims = World.admission(world.journal)
	world.owner = Preview.new({
		state = world.state,
		keymap = world.keymap,
		admission = world.admission,
		paused = function() log("paused"); return world.paused == true end,
		save_prefs = function()
			log("save:" .. tostring(world.state[KEY]))
			if world.save == "raise" then error("disk raised", 0) end
			if world.save == "raise true" then error(true) end
			if world.save == nil then return true end
			return world.save.value
		end,
	})
	return world
end

helpers.describe("preview toggle transaction", function()
	helpers.it("requires its state and each port by name", function()
		World.assert_ports_required(Preview.new, "preview")
	end)

	helpers.it("publishes a toggle natively, then in state, then on disk", function()
		local world = build()
		helpers.assert_eq(world.owner.toggle(KEY), true)
		helpers.assert_eq(world.journal,
			{ "admit:Preview preference: preview_star_enabled", "paused", "set:false", "save:false" })
		helpers.assert_eq(world.state, { [KEY] = false })
		helpers.assert_eq(world.owner.pending(), false)
		helpers.assert_eq(logs, {})
		helpers.assert_eq(world.owner.toggle(KEY), true)
		helpers.assert_eq(world.state, { [KEY] = true })
	end)

	helpers.it("owns the six preview flags and refuses any other key", function()
		for _, key in ipairs({ "preview_star_enabled", "preview_autocorrect_enabled", "preview_ai_enabled",
			"preview_colored_tooltips", "preview_category_glyphs", "preview_announcements" }) do
			local received
			local world = build({ state = { [key] = false },
				keymap = { ["set_" .. key] = function(value) received = value; return true end } })
			helpers.assert_eq(world.owner.toggle(key), true, key)
			helpers.assert_eq(received, true, key)
			helpers.assert_eq(world.state[key], true, key)
		end
		local world = build({ state = { keymap = true } })
		helpers.assert_eq(world.owner.toggle("keymap"), false)
		helpers.assert_eq(world.journal, {}, "a foreign key never enters the writer fence")
	end)

	helpers.it("refuses a pause, a malformed value and a missing setter before mutating", function()
		local world = build({ paused = true })
		helpers.assert_eq(world.owner.toggle(KEY), false)
		helpers.assert_eq(world.journal, { "admit:Preview preference: preview_star_enabled", "paused" })
		world = build({ state = { [KEY] = "true" } })
		helpers.assert_eq(world.owner.toggle(KEY), false)
		helpers.assert_eq(world.journal, { "admit:Preview preference: preview_star_enabled", "paused" })
		for _, keymap in ipairs({ {}, 12 }) do
			world = build({ keymap = keymap })
			helpers.assert_eq(world.owner.toggle(KEY), false)
			helpers.assert_eq(world.state, { [KEY] = true })
			helpers.assert_eq(world.owner.pending(), false)
		end
		helpers.assert_eq(logs, {})
	end)
end)

helpers.describe("preview toggle compensation", function()
	helpers.it("undoes a native refusal without reaching the disk", function()
		local world = build({ replies = { { value = 1 } } })
		helpers.assert_eq(world.owner.toggle(KEY), false)
		helpers.assert_eq(world.journal,
			{ "admit:Preview preference: preview_star_enabled", "paused", "set:false", "set:true" })
		helpers.assert_eq(world.state, { [KEY] = true })
		helpers.assert_eq(world.owner.pending(), false)
		helpers.assert_eq(logs, { REFUSED:format("1") })
	end)

	helpers.it("undoes a raising setter and reports its traceback", function()
		local world = build({ replies = { "raise" } })
		helpers.assert_eq(world.owner.toggle(KEY), false)
		helpers.assert_eq(world.journal[4], "set:true")
		helpers.assert_eq(logs,
			{ "warn|menu.preview_transaction|Preview runtime mutation was not acknowledged: setter raised <traceback>" })
		world = build({ replies = { "raise true" } })
		helpers.assert_eq(world.owner.toggle(KEY), false, "a raised true is no acknowledgement")
		helpers.assert_eq(logs, { REFUSED:format("true") })
	end)

	helpers.it("undoes a disk refusal, a truthy receipt and a raising save", function()
		for _, save in ipairs({ { value = false }, { value = 1 }, "raise", "raise true" }) do
			local world = build({ save = save })
			helpers.assert_eq(world.owner.toggle(KEY), false)
			helpers.assert_eq(world.journal, { "admit:Preview preference: preview_star_enabled", "paused",
				"set:false", "save:false", "set:true" })
			helpers.assert_eq(world.state, { [KEY] = true })
			helpers.assert_eq(world.owner.pending(), false)
		end
	end)

	helpers.it("retains a refused inverse and settles it before the next toggle", function()
		local world = build({ save = { value = false }, replies = { { value = true }, { value = false } } })
		helpers.assert_eq(world.owner.toggle(KEY), false)
		helpers.assert_eq(world.owner.pending(), true)
		helpers.assert_eq(world.claims[1].pending(), true, "the writer fence keeps the owner")
		helpers.assert_eq(logs, { REFUSED:format("false") })
		world.state[KEY] = false
		world.replies = { { value = false } }
		World.take(world.journal)
		helpers.assert_eq(world.owner.toggle(KEY), false, "a refused retry admits no new toggle")
		helpers.assert_eq(world.journal,
			{ "admit:Preview preference: preview_star_enabled", "paused", "set:true" })
		helpers.assert_eq(world.state, { [KEY] = true })
		world.save = nil
		World.take(world.journal)
		helpers.assert_eq(world.owner.toggle(KEY), true)
		helpers.assert_eq(world.journal,
			{ "admit:Preview preference: preview_star_enabled", "paused", "set:true", "set:false", "save:false" })
		helpers.assert_eq(world.owner.pending(), false)
	end)

	helpers.it("retries the retained inverse under its own admission label", function()
		local world = build({ save = { value = false }, replies = { { value = true }, { value = false }, { value = false } } })
		world.owner.toggle(KEY)
		World.take(world.journal)
		helpers.assert_eq(world.owner.retry_restore(), false)
		helpers.assert_eq(world.owner.pending(), true)
		helpers.assert_eq(world.owner.retry_restore(), true)
		helpers.assert_eq(world.owner.pending(), false)
		helpers.assert_eq(world.journal, { "admit:Preview preference recovery", "set:true",
			"admit:Preview preference recovery", "set:true" })
		helpers.assert_true(rawequal(world.claims[1], world.claims[2]), "both entries present the same claim")
		helpers.assert_eq(world.owner.retry_restore(), true, "nothing left to restore is a settled state")
		helpers.assert_eq(#world.journal, 5)
	end)
end)

return true

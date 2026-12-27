--- tests/unit/updater/engine/test_update_channel_owner_refusals.lua

--- ==============================================================================
--- MODULE: Update Channel Owner Refusals (macOS)
--- DESCRIPTION:
--- The channel owner refuses incomplete construction and subscribers, warns once
--- per unknown persisted value, restores the previous channel only over its own
--- uncommitted write, and logs every refusal and raising subscriber.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.unit.updater.engine.updater_log_fixture")

--- Loads a fresh owner over a two-channel registry and a recording launcher.
local function with_owner(case)
	Log.with_recorded_log({ "updater.engine", "updater.engine.channel", "updater.adapters.update_launcher" },
		function(lines)
			local selected = {}
			local known = { main = true, dev = true }
			package.loaded["updater.engine"] = {
				channels = function()
					return {
						resolve = function(value) return known[value] and value or nil end,
						channel = function(id) return known[id] and { id = id } or nil end,
					}
				end,
				installed_channel = function() return "main" end,
				is_local_source = function() return false end,
			}
			package.loaded["updater.adapters.update_launcher"] = {
				select_channel = function(id) selected[#selected + 1] = id end,
			}
			case(require("updater.engine.channel"), lines, selected)
		end)
end

--- Asserts that a call raises with a message.
local function refuses(fn, message)
	local ok, err = pcall(fn)
	helpers.assert_eq(ok, false)
	helpers.assert_true(tostring(err):find(message, 1, true) ~= nil, tostring(err))
end

helpers.describe("updater channel owner refusals", function()
	helpers.it("needs the menu state and its transactional save", function()
		with_owner(function(Owner)
			local save = function() return true end
			local message = "the update channel owner needs the menu state and its transactional save"
			helpers.assert_eq(Owner.STATE_KEY, "update_channel")
			for _, opts in ipairs({ false, "opts", { save = save }, { state = {} },
				{ state = "s", save = save }, { state = {}, save = "s" } }) do
				refuses(function() Owner.new(opts or nil) end, message)
			end
			-- The error names the caller's line, not the owner's.
			refuses(function() Owner.new({}) end, "test_update_channel_owner_refusals.lua")
		end)
	end)

	helpers.it("needs a key and a function from a subscriber", function()
		with_owner(function(Owner)
			local owner = Owner.new({ state = {}, save = function() return true end })
			local message = "an update channel subscriber needs a key and a function"
			for _, pair in ipairs({ { 7, print }, { "", print }, { "menu", "fn" }, { "menu" } }) do
				refuses(function() owner.subscribe(pair[1], pair[2]) end, message)
			end
			refuses(function() owner.subscribe("", print) end, "test_update_channel_owner_refusals.lua")
		end)
	end)

	helpers.it("replaces a subscriber registered again under its key", function()
		with_owner(function(Owner)
			local owner = Owner.new({ state = {}, save = function() return true end })
			local heard = {}
			owner.subscribe("menu", function() heard[#heard + 1] = "old" end)
			owner.subscribe("menu", function(id) heard[#heard + 1] = "new:" .. id end)
			helpers.assert_eq(owner.set("dev"), true)
			helpers.assert_eq(heard, { "new:dev" })
		end)
	end)

	helpers.it("follows the installed channel without a word when none is persisted", function()
		with_owner(function(Owner, lines)
			local owner = Owner.new({ state = {}, save = function() return true end })
			helpers.assert_eq(owner.get(), "main")
			helpers.assert_eq(#lines, 0)
		end)
	end)

	helpers.it("warns once for each unknown persisted value", function()
		with_owner(function(Owner, lines)
			local state = { update_channel = "beta" }
			local owner = Owner.new({ state = state, save = function() return true end })
			helpers.assert_eq(owner.get(), "main")
			helpers.assert_eq(owner.get(), "main")
			state.update_channel = "nightly"
			owner.get()
			helpers.assert_eq(Log.texts(lines, "warn"), {
				"config.toml names an unknown update channel 'beta'; following the installed channel.",
				"config.toml names an unknown update channel 'nightly'; following the installed channel.",
			})
			helpers.assert_eq(lines[1].tag, "updater.channel")
		end)
	end)
end)

helpers.describe("updater channel owner save refusals", function()
	helpers.it("logs a refused id, a committed change and a raising subscriber", function()
		with_owner(function(Owner, lines, selected)
			local owner = Owner.new({ state = {}, save = function() return true end })
			local heard = 0
			owner.subscribe("broken", function() error("menu gone", 0) end)
			owner.subscribe("page", function() heard = heard + 1 end)
			helpers.assert_eq(owner.set("beta"), false)
			helpers.assert_eq(owner.set("dev"), true)
			helpers.assert_eq(heard, 1, "a raising subscriber does not stop the next one")
			helpers.assert_eq(selected, { "dev" })
			helpers.assert_eq(Log.texts(lines, "info"), { "Update channel set to 'dev'." })
			helpers.assert_eq(Log.texts(lines, "error"), {
				"Update channel change refused: 'beta' is not a registry channel.",
				"Update channel subscriber 'broken' raised: menu gone.",
			})
		end)
	end)

	for _, case in ipairs({
		{ label = "refused", save = function() return false end, detail = "save refused" },
		{ label = "raised", save = function() error("disk full", 0) end, detail = "disk full" },
		{ label = "answered nothing", save = function() end, detail = "save refused" },
	}) do
		helpers.it("says why the channel was not saved (" .. case.label .. ")", function()
			with_owner(function(Owner, lines, selected)
				local state = { update_channel = "main" }
				local owner = Owner.new({ state = state, save = case.save })
				helpers.assert_eq(owner.set("dev"), false)
				helpers.assert_eq(state.update_channel, "main")
				helpers.assert_eq(selected, {})
				helpers.assert_eq(Log.texts(lines, "error"),
					{ "Update channel 'dev' could not be saved; keeping 'main' (" .. case.detail .. ")." })
			end)
		end)
	end

	helpers.it("leaves a value the refusing save wrote itself", function()
		with_owner(function(Owner)
			local state = { update_channel = "main" }
			local owner = Owner.new({ state = state, save = function()
				state.update_channel = "reloaded"
				return false
			end })
			helpers.assert_eq(owner.set("dev"), false)
			helpers.assert_eq(state.update_channel, "reloaded", "the transaction's own restore is not overwritten")
		end)
	end)
end)

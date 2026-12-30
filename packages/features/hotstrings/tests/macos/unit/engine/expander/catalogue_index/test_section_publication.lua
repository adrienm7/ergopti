--- tests/unit/hotstrings/engine/expander/catalogue_index/test_section_publication.lua

--- ==============================================================================
--- MODULE: Section Publication Refusals
--- DESCRIPTION:
--- When a section change is refused before anything is written, what it names
--- its backup, and what stays held until a refused cleanup goes through.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.section_store_world")

local function switch(w, enabled) return w.registry.set_sections_enabled("g", { "one" }, enabled) end

--- Runs body over a group of one section.
local function with_group(body)
	World.with(nil, function(w, s)
		s.group("g", "one")
		body(w, s)
	end)
end

--- Asserts a change refused with nothing written and the choice unchanged.
local function assert_refused(w, s, label)
	helpers.assert_eq(switch(w, true), false, label)
	helpers.assert_eq(#s.backups, 0, label)
	helpers.assert_nil(s.values[s.key("g", "one")], label)
end

helpers.describe("section publication", function()
	helpers.it("names its backups after the configuration, the time and a counter", function()
		with_group(function(w, s)
			helpers.assert_eq(switch(w, true), true)
			helpers.assert_eq(switch(w, false), true)
			helpers.assert_eq(s.backups, { "/cfg/config.toml.section-settings-7-1",
				"/cfg/config.toml.section-settings-7-2" })
		end)
	end)

	helpers.it("is refused by a store that lacks an owned operation", function()
		with_group(function(w, s)
			s.store.forget_owned = nil
			assert_refused(w, s, "no way to forget a receipt")
			helpers.assert_nil(s.done.acquire_owned)
		end)
	end)

	helpers.it("is refused when the keys cannot be held, with nothing to release", function()
		with_group(function(w, s)
			s.answer.acquire_owned = function() return false end
			assert_refused(w, s, "not acquired")
			helpers.assert_nil(s.done.capture_owned)
			helpers.assert_nil(s.done.release_owned)
		end)
	end)

end)

helpers.describe("section capture refusals", function()
	for label, capture in pairs({
		["raises"] = function() error("unreadable") end,
		["gives no cells"] = function() return {} end,
		["omits a key"] = function() return {}, {} end,
		["claims a value that was absent"] = function(s)
			return {}, { [s.key("g", "one")] = { present = true, value = true } }
		end,
	}) do
		helpers.it("is refused without failing when the capture " .. label, function()
			with_group(function(w, s)
				s.answer.capture_owned = function() return capture(s) end
				assert_refused(w, s, label)
				helpers.assert_eq(s.done.release_owned, 1, "the held keys are given back")
				if label == "raises" then
					helpers.assert_eq({ s.done.validate_owned_capture, s.done.restore_owned, s.done.forget_owned },
						{}, "no receipt, so nothing to check, restore or forget")
				end
			end)
		end)
	end

	helpers.it("is refused when the captured value differs from the one read", function()
		with_group(function(w, s)
			local key = s.key("g", "one")
			s.values[key] = false
			s.answer.capture_owned = function() return {}, { [key] = { present = true, value = true } } end
			helpers.assert_eq(switch(w, true), false)
			helpers.assert_eq(#s.backups, 0)
		end)
	end)

end)

helpers.describe("section write refusals", function()
	helpers.it("is refused when a value that was read is captured as absent", function()
		with_group(function(w, s)
			local key = s.key("g", "one")
			s.values[key] = true
			s.answer.capture_owned = function() return {}, { [key] = { present = false } } end
			helpers.assert_eq(switch(w, false), false)
			helpers.assert_eq(#s.backups, 0)
		end)
	end)

	helpers.it("neither restores nor forgets a capture that gave no receipt", function()
		with_group(function(w, s)
			s.answer.capture_owned = function() return "receipt", {} end
			assert_refused(w, s, "a word is not a receipt")
			helpers.assert_eq({ s.done.restore_owned, s.done.forget_owned }, {})
		end)
	end)

	helpers.it("spends no backup number on a change refused at capture", function()
		with_group(function(w, s)
			s.answer.capture_owned = function() return {}, {} end
			assert_refused(w, s, "empty capture")
			s.answer.capture_owned = nil
			helpers.assert_eq(switch(w, true), true)
			helpers.assert_eq(s.backups, { "/cfg/config.toml.section-settings-7-1" })
		end)
	end)

	for label, config in pairs({
		["is unset"] = function() return nil end,
		["is empty"] = function() return "" end,
		["cannot be resolved"] = function() error("no home") end,
	}) do
		helpers.it("is refused when the configuration path " .. label, function()
			with_group(function(w, s)
				s.config = config
				assert_refused(w, s, label)
				helpers.assert_eq(s.done.release_owned, 1)
			end)
		end)
	end

	helpers.it("is refused and restored when the store refuses the write", function()
		with_group(function(w, s)
			s.answer.publish_owned = function() return false end
			assert_refused(w, s, "write refused")
			helpers.assert_eq({ s.done.restore_owned, s.done.release_owned, s.done.forget_owned }, { 1, 1, 1 })
		end)
	end)
end)

helpers.describe("section cleanup", function()
	helpers.it("reports a refused release and holds further changes until it goes through", function()
		with_group(function(w, s)
			s.answer.release_owned = function() return false end
			helpers.assert_eq(switch(w, true), true)
			helpers.assert_eq(s.logged("error Section settings transaction cleanup remains pending: false."), 1)
			helpers.assert_eq(s.logged("error Section settings committed; exact cleanup is retained."), 1)
			helpers.assert_eq(switch(w, false), false)
			helpers.assert_eq(s.values[s.key("g", "one")], true)
			s.answer.release_owned = nil
			helpers.assert_eq(switch(w, false), true)
			helpers.assert_eq(s.done.forget_owned, 2)
		end)
	end)

	helpers.it("says a refused change is still waiting for its rollback", function()
		with_group(function(w, s)
			s.answer.release_owned = function() return false end
			helpers.assert_eq(w.registry.set_groups_sections_enabled({ { name = "g", sections = { "one" } } },
				true, function() return false end), false)
			helpers.assert_eq(s.logged("error Section settings rollback is pending; exact cleanup is retained."), 1)
		end)
	end)

	helpers.it("says nothing about cleanup when it goes through", function()
		with_group(function(w, s)
			helpers.assert_eq(switch(w, true), true)
			helpers.assert_eq(s.logged("cleanup"), 0)
			s.store.release_owned = function() return false end
			helpers.assert_eq(switch(w, false), true, "a settled change holds no store operation")
		end)
	end)

	for label, swap in pairs({
		["an operation was replaced"] = function(s) s.store.release_owned = function() return true end end,
		["the store module was replaced"] = function()
			package.loaded["core.fs.adapters.storage"] = {}
		end,
	}) do
		helpers.it("is not run through a store after " .. label, function()
			with_group(function(w, s)
				s.answer.release_owned = function() return false end
				helpers.assert_eq(switch(w, true), true)
				local releases = s.done.release_owned
				s.answer.release_owned = nil
				swap(s)
				helpers.assert_eq(switch(w, false), false)
				helpers.assert_eq(s.done.release_owned, releases)
			end)
		end)
	end

	helpers.it("refuses another change asked for while one is being published", function()
		with_group(function(w, s)
			local nested
			helpers.assert_eq(w.registry.set_groups_sections_enabled({ { name = "g", sections = { "one" } } },
				true, function()
					nested = switch(w, false)
					return true
				end), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(s.values[s.key("g", "one")], true)
		end)
	end)
end)

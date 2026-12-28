--- tests/unit/updater/engine/test_auto_check_owner_ports.lua

--- ==============================================================================
--- MODULE: Automatic Check Ports And Stored State (macOS)
--- DESCRIPTION:
--- The owner refuses a missing port by name, reads the stored interval and check
--- record once, keeps only a usable copy of the release list, and says what it
--- dropped or could not save.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.engine.auto_check_world")

local with_world, wrote, texts = World.with_world, World.wrote, World.texts

local HERE = "test_auto_check_owner_ports.lua"

--- Asserts that a call raises this sentence at the caller's line.
local function refuses(fn, sentence)
	local ok, err = pcall(fn)
	helpers.assert_eq(ok, false, sentence)
	helpers.assert_true(tostring(err):find(sentence, 1, true) ~= nil, tostring(err))
	helpers.assert_true(tostring(err):find(HERE, 1, true) ~= nil, "names the caller: " .. tostring(err))
end

local PORTS = "the automatic update-check owner needs its state, save, channel, pause, callback and distinct transport ports"

helpers.describe("automatic check: construction", function()
	for _, port in ipairs({ "state", "save", "channel", "is_paused", "on_available", "timer", "storage", "http",
		"manual_http", "now" }) do
		helpers.it("refuses a missing or mistyped " .. port, function()
			with_world(function(world)
				for _, value in ipairs({ false, "text" }) do
					local opts = world.options(function(o) o[port] = value or nil end)
					refuses(function() world.AutoCheck.new(opts) end, PORTS)
				end
			end)
		end)
	end

	helpers.it("refuses options that are no table and one transport for both checks", function()
		with_world(function(world)
			refuses(function() world.AutoCheck.new(nil) end, PORTS)
			refuses(function() world.AutoCheck.new("options") end, PORTS)
			local opts = world.options(function(o) o.manual_http = o.http end)
			refuses(function() world.AutoCheck.new(opts) end, PORTS)
		end)
	end)

	local CONTRACT = "the automatic update-check owner needs the managed-network failure contract"
	local FEED = "the automatic update-check owner needs the releases Atom feed URL"
	local PREDICATES = "the automatic update-check owner needs the platform and minimum-system predicates"
	for label, case in pairs({
		exact_read = { "the automatic update-check owner needs an exact storage read",
			function(o) o.storage.read_exact = nil end },
		no_contract = { CONTRACT, function(o) o.failure_contract = nil end },
		text_contract = { CONTRACT, function(o) o.failure_contract = "contract" end },
		no_classify = { CONTRACT, function(o) o.failure_contract = {} end },
		no_feed = { FEED, function(o) o.config.feed_url = nil end },
		empty_feed = { FEED, function(o) o.config.feed_url = "" end },
		number_feed = { FEED, function(o) o.config.feed_url = 7 end },
		carries = { PREDICATES, function(o) o.carries = "carries" end },
		refusal = { PREDICATES, function(o) o.system_refusal = "refusal" end },
	}) do
		helpers.it("refuses an unusable dependency (" .. label .. ")", function()
			with_world(function(world)
				local opts = world.options(case[2])
				refuses(function() world.AutoCheck.new(opts) end, case[1])
			end)
		end)
	end
end)

helpers.describe("automatic check: the stored interval", function()
	helpers.it("snaps the menu state's value and names its preset without an owner", function()
		with_world(function(world)
			local config = world.options().config
			local AutoCheck = world.AutoCheck
			helpers.assert_eq(AutoCheck.stored_interval({}, config), world.timing.default_check_interval_sec)
			helpers.assert_eq(AutoCheck.stored_interval({ update_check_interval_seconds = 3500 }, config), 3600)
			helpers.assert_eq(AutoCheck.stored_interval_code({ update_check_interval_seconds = 3500 }, config), "1h")
			helpers.assert_eq(AutoCheck.stored_interval_code({ update_check_interval_seconds = 0 }, config), "never")
		end)
	end)

	helpers.it("reads the shared defaults when no configuration is given", function()
		with_world(function(world)
			helpers.assert_eq(world.AutoCheck.stored_interval({}), 86400)
			helpers.assert_eq(world.AutoCheck.stored_interval_code({}), "1d")
		end)
	end)

	helpers.it("needs the menu state", function()
		with_world(function(world)
			local sentence = "the stored check interval needs the menu state"
			refuses(function() world.AutoCheck.stored_interval(nil) end, sentence)
			refuses(function() world.AutoCheck.stored_interval("state") end, sentence)
			refuses(function() world.AutoCheck.stored_interval_code(nil) end, sentence)
		end)
	end)

	helpers.it("keeps the default for a refused value and says why", function()
		with_world(function(world, lines)
			local config = world.options().config
			helpers.assert_eq(world.AutoCheck.stored_interval({ update_check_interval_seconds = -5 }, config), 86400)
			local warning = texts(lines, "warn")[1]
			helpers.assert_true(warning:find("config.toml check_interval_seconds '-5' is refused (", 1, true) == 1,
				warning)
			helpers.assert_eq(lines[#lines].tag, "updater.auto_check")
		end)
	end)

	helpers.it("answers the owner's interval, preset code and menu presets", function()
		with_world(function(world)
			world.state.update_check_interval_seconds = 1800
			local owner = world.new()
			helpers.assert_eq(owner.interval(), 1800)
			helpers.assert_eq(owner.interval_code(), "30m")
			helpers.assert_true(owner.presets() == world.options().config.timing.check_interval_presets
				or #owner.presets() == #world.timing.check_interval_presets)
			helpers.assert_eq(owner.presets()[1].code, "5m")
		end)
	end)
end)

helpers.describe("automatic check: the check record", function()
	helpers.it("is read once, copied out for the About row, and seeded when new", function()
		with_world(function(world)
			local owner = world.new()
			local first = owner.check_record()
			owner.check_record()
			helpers.assert_eq(world.reads, 1)
			helpers.assert_eq(first, { failures = nil })
			local seed = world.record().seed
			helpers.assert_eq(seed:sub(1, 8), string.format("%08x", World.T0 % 4294967296))
			helpers.assert_true(seed:match("^%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x%x$") ~= nil, seed)
		end)
	end)

	helpers.it("copies the three fields the About row shows", function()
		with_world(function(world)
			world.values["updater.check_state"] = { seed = "s", last_check_at = 5, last_success_at = 4, failures = 2,
				last_notified_tag = "v1.0.0" }
			local owner = world.new()
			helpers.assert_eq(owner.check_record(), { last_check_at = 5, last_success_at = 4, failures = 2 })
			helpers.assert_eq(#world.writes, 0, "a seeded record is not written again")
		end)
	end)

	for label, read in pairs({
		refused = function() return false end,
		raised = function() error("storage gone") end,
		truthy = function() return 1, {} end,
	}) do
		helpers.it("answers nothing for an unreadable record and says so (" .. label .. ")", function()
			with_world(function(world, lines)
				world.read = read
				local owner = world.new()
				helpers.assert_nil(owner.check_record())
				wrote(lines, "error", "The update-check record could not be read; retrying without overwriting it.")
				helpers.assert_eq(#world.writes, 0)
			end)
		end)
	end

	helpers.it("names each invalid field it dropped", function()
		with_world(function(world, lines)
			world.values["updater.check_state"] = { seed = "s", failures = -1 }
			world.new().check_record()
			wrote(lines, "warn", "Dropped the invalid 'failures' of the stored update-check record.")
		end)
	end)

	helpers.it("says when the new record could not be saved", function()
		with_world(function(world, lines)
			world.refuse_write = function() return true end
			world.new().check_record()
			helpers.assert_eq(texts(lines, "error"), { "The new update-check record could not be saved." })
		end)
	end)

	helpers.it("says nothing when every write is accepted", function()
		with_world(function(world, lines)
			world.due()
			world.requests[1].callback(World.answer())
			helpers.assert_eq(texts(lines, "error"), {})
		end)
	end)

	helpers.it("keeps its copy for this session when a check cannot be saved", function()
		with_world(function(world, lines)
			local owner = world.due()
			world.refuse_write = function(key) return key == world.state_key end
			world.requests[1].callback(World.answer())
			wrote(lines, "error", "The update-check record could not be saved; this session keeps its copy.")
			helpers.assert_eq(owner.check_record().last_check_at, world.now)
		end)
	end)
end)

helpers.describe("automatic check: the stored copy of the release list", function()
	local function copy(fields)
		local stored = { url = World.URL, etag = '"abc"', body = '[{"tag_name":"v1.0.1-dev.150"}]' }
		for key, value in pairs(fields or {}) do stored[key] = value end
		return stored
	end

	--- The validator header of the first request over one stored copy.
	local function conditional(stored, expected_warning)
		with_world(function(world, lines)
			world.values["updater.release_list"] = stored
			world.due()
			helpers.assert_eq(world.requests[1].headers["If-None-Match"],
				not expected_warning and stored and stored.etag or nil)
			local warnings = texts(lines, "warn")
			if not expected_warning then
				helpers.assert_eq(warnings, {})
			else
				helpers.assert_eq(warnings[1]:sub(1, #expected_warning), expected_warning)
			end
		end)
	end

	helpers.it("sends a stored validator, strong or weak", function()
		conditional(copy())
		conditional(copy({ etag = 'W/"abc"' }))
		conditional(nil)
	end)

	helpers.it("drops another list's copy and an invalid validator", function()
		conditional(copy({ url = "https://other" }), "Dropped the unusable stored copy of the release list: ")
		for _, etag in ipairs({ "abc", 'W/abc', '"a"b"', '"abc', 'x"abc"', '"abc"x' }) do
			conditional(copy({ etag = etag }), "Dropped the stored release list with an invalid ETag.")
		end
	end)

	helpers.it("drops a malformed body", function()
		for _, body in ipairs({ "[{", "[ nonsense" }) do
			conditional(copy({ body = body }), "Dropped the malformed stored copy of the release list.")
		end
	end)

	helpers.it("drops a copy with an entry that names no tag", function()
		for _, body in ipairs({ "[1]", "[{}]", '[{"tag_name":7}]', '[{"tag_name":""}]' }) do
			conditional(copy({ body = body }), "Dropped the stored release list containing an invalid entry.")
		end
	end)
end)

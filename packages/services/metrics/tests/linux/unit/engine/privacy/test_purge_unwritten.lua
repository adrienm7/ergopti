--- tests/unit/metrics/engine/privacy/test_purge_unwritten.lua

--- ==============================================================================
--- MODULE: A Purge Forgets What Was Not Written Yet (Linux)
--- DESCRIPTION:
--- The keystats keeps the last keys in memory until a flush writes them. A purge
--- of the history covers them too: neither the store nor a dashboard may show a
--- word typed before it, whether it was still in the buffers, in the walk of an
--- open word, or counted in the running session.
--- A real sqlite3 and the real writer run behind the collector.
--- ==============================================================================

local helpers = require("tests.helpers")
local Home = require("tests.support.metrics.home_fixture")
local Native = require("tests.support.metrics.native_fixture")
local Purge = require("tests.support.metrics.purge_run")

--- The words and characters a dashboard would be given.
--- @param collector table
--- @return table words Sorted words, historical and today's.
--- @return integer chars Character count of the manifest.
local function shown(collector)
	local payload = assert(collector.get_dashboard_payload())
	local words = {}
	local function collect(group)
		for word in pairs(group and group.w or {}) do words[#words + 1] = word end
	end
	collect(payload._prefetch_data.historical)
	for _, app in pairs(payload._prefetch_data.today) do collect(app) end
	table.sort(words)
	local chars = 0
	for _, apps in pairs(payload.metrics_manifest) do
		for _, entry in pairs(apps) do chars = chars + (entry.chars or 0) end
	end
	return words, chars
end

--- Types a text into the collector, one key every 100 ms.
--- @param collector table
--- @param text string
local function type_text(collector, text)
	local now = require("core.logger.engine.monotonic").now_ms()
	local index = 0
	for char in text:gmatch(".") do
		index = index + 1
		collector.on_keydown(char, now - (#text - index) * 100, "editor")
	end
end

--- Runs a scenario over a collector with its own store.
--- @param body function(collector)
local function with_store(body)
	Native.with(function(collector)
		assert(collector.init(Home.options({ sqlite_path = Home.fresh_db(), metrics_dir = Home.path("metrics") })))
		require("tests.support.metrics.consent_fixture").enable(collector)
		body(collector)
	end)
end

helpers.describe("a purge of the typing history (Linux)", function()

	Home.it("forgets the words typed since the last flush (purge-unwritten)", function()
		with_store(function(collector)
			type_text(collector, "written ")
			Native.flush(collector)
			type_text(collector, "secret ")
			Purge.run(collector)
			helpers.assert_eq({ shown(collector) }, { {}, 0 }, "right after the purge")
			Native.flush(collector)
			helpers.assert_eq({ shown(collector) }, { {}, 0 }, "after the next flush")
		end)
	end)

	Home.it("reports a recorded purge whose saved read could not be removed (purge-recorded)", function()
		with_store(function(collector)
			type_text(collector, "secret ")
			Native.flush(collector)
			local views = require("metrics.engine.view.studio_ngrams")
			local saved = views.snapshot_path(Home.path("metrics.sqlite"))
			-- A directory in the file's place: the removal is refused
			assert(os.execute("mkdir -p '" .. saved .. "/held'"))
			local generation = collector.purge_generation()
			local reply = Purge.run(collector)
			assert(os.execute("rm -rf '" .. saved .. "'"))
			helpers.assert_eq({ reply.success, reply.recorded }, { false, true })
			helpers.assert_true(collector.purge_generation() > generation, "readers under way start over")
			helpers.assert_eq({ shown(collector) }, { {}, 0 })
		end)
	end)

	Home.it("says no when its write cannot start, and keeps nothing for later (purge-not-started)", function()
		with_store(function(collector)
			type_text(collector, "written ")
			Native.flush(collector)
			-- The key store of the system has not answered: no row can be sealed
			local cipher = require("metrics.engine.privacy.text_cipher")
			local waiting = cipher.is_waiting
			cipher.is_waiting = function() return true end
			local ok, reply = pcall(Purge.run, collector)
			cipher.is_waiting = waiting
			assert(ok, reply)
			helpers.assert_eq(reply.success, false, "nothing was written, so nothing was deleted")
			type_text(collector, "later ")
			Native.flush(collector)
			helpers.assert_eq((shown(collector)), { "later", "written" }, "the refused purge never applies later")
		end)
	end)

	Home.it("does not finish a word begun before it (purge-open-word)", function()
		with_store(function(collector)
			type_text(collector, "passw")
			Native.flush(collector)
			Purge.run(collector)
			type_text(collector, "ord ")
			Native.flush(collector)
			local words, chars = shown(collector)
			helpers.assert_eq(words, { "ord" }, "only what was typed after the purge")
			helpers.assert_eq(chars, 4)
		end)
	end)

end)

--- tests/unit/layouts/engine/registry/test_sources_cache_watchers.lua

--- ==============================================================================
--- MODULE: Keyboard Layout Sources Cache: Watchers and Ownership (macOS)
--- DESCRIPTION:
--- A cached answer is only as good as the watchers behind it: anything that is
--- not a running watcher on a real folder leaves every read fresh and stops the
--- ones already started, a watcher that will not stop keeps the slot, and a
--- former owner no longer touches the cache of the one after it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Scope = require("tests.support.layouts.registry_engine_scope")

local MODULE = "layouts.engine.registry.sources_cache"
local DIRS = { "/system/", "/user/" }

--- Runs a case over watched folders.
--- @param options table { classify = fn(path), started = fn(watcher) what start() returns }
--- @param body function body(cache, watchers, lines)
local function with_cache(options, body)
	local watchers = {}
	local hs_stub = { pathwatcher = { new = function(path, callback)
		local watcher = { path = path, callback = callback, stops = 0 }
		function watcher:start()
			if options.started then return options.started(self, #watchers) end
			return self
		end
		function watcher:stop()
			self.stops = self.stops + 1
			if self.refuse_stop == "raise" then error("FSEvents refused") end
			if self.refuse_stop then return false end
			return self
		end
		watchers[#watchers + 1] = watcher
		return watcher
	end } }
	Scope.run(MODULE, { ["core.fs.adapters.file_system"] = {
		classify_no_follow = options.classify or function() return { mode = "directory" }, "ok" end,
	} }, function(cache, lines) body(cache, watchers, lines) end, hs_stub)
end

--- Whether the cache serves its last answer.
local function serves(cache)
	local reads = 0
	local function read() reads = reads + 1; return {} end
	cache.read(read)
	cache.read(read)
	return reads < 2
end

local function arming_cases()
	helpers.it("reads fresh when the second folder is no watchable folder, its first watcher stopped", function()
		for label, answer in pairs({
			["a file"] = { { mode = "file" }, "ok" }, ["no attributes"] = { nil, "ok" },
			["a refused read"] = { { mode = "directory" }, "error" },
		}) do
			with_cache({ classify = function(path)
				if path == "/user" then return answer[1], answer[2] end
				return { mode = "directory" }, "ok"
			end }, function(cache, watchers, lines)
				helpers.assert_not_nil(cache.start(DIRS), label)
				helpers.assert_eq(Scope.count(lines, "info"), 1, label .. ": said once")
				helpers.assert_eq(cache.is_armed(), false, label)
				helpers.assert_eq(serves(cache), false, label)
				helpers.assert_eq({ #watchers, watchers[1].stops }, { 1, 1 }, label)
			end)
		end
	end)

	helpers.it("takes nothing but a watcher that can be stopped for a running watcher", function()
		for label, started in pairs({
			["a string"] = function() return "running" end, ["nothing"] = function() return nil end,
			["an object without stop"] = function() return {} end,
			["an object whose stop is no function"] = function() return { stop = true } end,
			["a refusal"] = function() error("FSEvents refused") end,
		}) do
			with_cache({ started = function(watcher, index)
				if index == 1 then return watcher end
				return started()
			end }, function(cache, watchers, lines)
				cache.start(DIRS)
				helpers.assert_eq(cache.is_armed(), false, label)
				helpers.assert_eq(watchers[1].stops, 1, label .. ": the first watcher is stopped")
				helpers.assert_eq(Scope.count(lines, "warn"), 1, label)
				helpers.assert_eq(lines[1][2], "menu.keyboard_layout", "filed with the layout menu's lines")
			end)
		end
	end)

	helpers.it("needs its folders, and a refused start leaves the slot free", function()
		with_cache({}, function(cache)
			helpers.assert_eq(cache.is_armed(), false, "nothing is cached before a start")
			for _, dirs in ipairs({ {}, "/system" }) do Scope.refuses_caller(function() cache.start(dirs) end, "scope folders") end
			helpers.assert_not_nil(cache.start({ "/system" }), "one folder is enough")
			helpers.assert_eq(cache.is_armed(), true)
		end)
	end)

	helpers.it("serves nothing after a start that raised", function()
		with_cache({ classify = function() error("stat raised") end }, function(cache)
			helpers.assert_throws(function() cache.start(DIRS) end)
			helpers.assert_eq(cache.is_armed(), false)
		end)
	end)

	helpers.it("refuses a disk read that answers no table", function()
		with_cache({}, function(cache)
			Scope.refuses_caller(function() cache.read(function() return "text" end) end, "must return a table")
		end)
	end)
end

local function ownership_cases()
	helpers.it("keeps the slot until every watcher stopped, stopping again only the ones left", function()
		for _, refusal in ipairs({ "raise", "false" }) do
			with_cache({}, function(cache, watchers, lines)
				local owner = cache.start(DIRS)
				watchers[1].refuse_stop = refusal
				helpers.assert_eq(owner:stop(), false, refusal)
				helpers.assert_eq(cache.is_armed(), false, "a half-watched cache serves nothing")
				helpers.assert_eq(Scope.count(lines, "error"), 1)
				helpers.assert_nil(cache.start(DIRS), "the slot is still taken")
				helpers.assert_eq(Scope.count(lines, "error"), 2, "and the refusal is said")
				watchers[1].refuse_stop = nil
				helpers.assert_eq(owner:stop(), true)
				helpers.assert_eq({ watchers[1].stops, watchers[2].stops }, { 2, 1 }, refusal)
				helpers.assert_not_nil(cache.start(DIRS), "and free once all stopped")
			end)
		end
	end)

	helpers.it("ignores a former owner's stop and its watchers' late events", function()
		with_cache({}, function(cache, watchers)
			local former = cache.start(DIRS)
			former:stop()
			local owner = cache.start(DIRS)
			local answer = cache.read(function() return {} end)
			watchers[1].callback({})
			helpers.assert_eq(former:stop(), true)
			helpers.assert_eq(cache.is_armed(), true)
			helpers.assert_true(cache.read(function() return {} end) == answer, "the new owner's answer is still served")
			watchers[3].callback({})
			helpers.assert_true(cache.read(function() return {} end) ~= answer, "its own watcher still clears it")
			helpers.assert_eq(owner:stop(), true)
		end)
	end)

	helpers.it("frees the slot of a cache that serves nothing, once", function()
		local folder = nil
		with_cache({ classify = function() return folder, folder and "ok" or "absent" end }, function(cache)
			local unarmed = cache.start(DIRS)
			helpers.assert_nil(cache.start(DIRS), "an unarmed cache has an owner too")
			helpers.assert_eq(unarmed:stop(), true)
			folder = { mode = "directory" }
			helpers.assert_not_nil(cache.start(DIRS))
			helpers.assert_eq(unarmed:stop(), true)
			helpers.assert_nil(cache.start(DIRS), "a second stop does not free the next owner's slot")
		end)
	end)

	helpers.it("says a cached answer was cleared only when there was one", function()
		with_cache({}, function(cache, _, lines)
			cache.read(function() return {} end)
			cache.invalidate("install")
			helpers.assert_eq(#lines, 0, "an unwatched read is not kept")
			cache.start(DIRS)
			helpers.assert_eq(Scope.count(lines, "debug"), 1, "the start is logged")
			cache.read(function() return {} end)
			local before = #lines
			cache.invalidate("install")
			cache.invalidate("install")
			helpers.assert_eq(#lines, before + 1)
		end)
	end)
end

helpers.describe("layout sources cache: what arms it", arming_cases)
helpers.describe("layout sources cache: who owns it", ownership_cases)

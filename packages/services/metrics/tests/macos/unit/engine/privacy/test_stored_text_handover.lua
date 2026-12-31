--- tests/unit/metrics/engine/privacy/test_stored_text_handover.lua

--- ==============================================================================
--- MODULE: What The Clean-Up Of Stored Private Text Hands Over (macOS)
--- DESCRIPTION:
--- Two passes rewrite private text that an older version stored: the names of
--- the Wi-Fi networks, and the typed words that the vault seals. These cases
--- state what each hands to the module that does the writing, and that a pass
--- that cannot be prepared says why instead of leaving the text in clear unseen.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local OpenVault = require("tests.lua.metrics.open_vault")

local PREFIX = "metrics.engine."
local CLEANUP, MIGRATION = PREFIX .. "privacy.network_name_cleanup", PREFIX .. "privacy.text_migration"
local CIPHER, DRIVER = PREFIX .. "privacy.text_cipher", PREFIX .. "privacy.text_migration_driver"
local WRITER, SCHEDULER = PREFIX .. "journal.sqlite_writer", "core.events.timer_scheduler"
local NETWORK = "Home Network"

--- Runs the Wi-Fi name clean-up over one stored event, and answers what each
--- database would hold afterwards.
local function cleaned(stored)
	local written, slices = {}, {}
	helpers.with_fresh_modules({ CLEANUP, PREFIX .. "privacy.stored_rows_cleanup", WRITER, SCHEDULER, MIGRATION, "core.crypto.crypto",
		PREFIX .. "journal.log_manager", PREFIX .. "journal.ledger_rewrite", "core.fs.adapters.ledger_rewrite_files",
		"core.logger.engine.logger" }, function()
		local loaded = package.loaded
		loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
		loaded["core.crypto.crypto"] = { sha256 = function(name) return "hash of " .. #name end }
		loaded[SCHEDULER] = { now_ns = function() return 0 end,
			after = function(_, fn) slices[#slices + 1] = fn return {}, true end, cancel = function() return true end }
		loaded[WRITER] = { get_db = function() return {} end, get_meta = function() return nil end,
			replace_event_metadata = function(_, convert, target)
				written[target.path or "cache"] = convert(stored) or stored
				return 1
			end }
		local function no() return false end
		loaded[MIGRATION] = { is_running = no, is_rewriting = no }
		loaded[PREFIX .. "journal.log_manager"] = { kept_cache_copies = function() return { "/kept" } end,
			ledger_for_rewrite = function() return { path = "/ledger", is_idle = function() return true end } end }
		loaded["core.fs.adapters.ledger_rewrite_files"] = { identity = function() return "1:1" end,
			new = function() return { discard = function() end } end }
		loaded[PREFIX .. "journal.ledger_rewrite"] = { new = function()
			return { step = function() return "done" end, state = function() return { changed = 0 } end }
		end }
		require(CLEANUP).start()
		local index = 1
		while slices[index] do slices[index]() index = index + 1 end
	end)
	return written
end

helpers.describe("the stored names of the Wi-Fi networks", function()
	helpers.it("are replaced by their hash in the cache and in every kept copy", function()
		local written = cleaned(Json.encode({ ssid = NETWORK }))
		for _, place in ipairs({ "cache", "/kept" }) do
			helpers.assert_eq(Json.decode(written[place]), { ssid_hash = "hash of " .. #NETWORK }, place)
		end
	end)
end)

helpers.describe("a word that was open at a restart", function()
	helpers.it("stays marked as cut for 63 erasures, longer than any word that is counted", function()
		local SavedContext = require("metrics.adapters.saved_context")
		local word = SavedContext.restore({ Notes = { cut = true } }).Notes.cur_word
		helpers.assert_eq(SavedContext.is_cut(word:sub(1, #word - 63)), true)
		helpers.assert_eq(SavedContext.is_cut(word:sub(1, #word - 64)), false)
	end)
end)

helpers.describe("the vaults whose text this Mac can read", function()
	helpers.it("are named by the cipher, so that the history is read again after another one opens", function()
		helpers.with_fresh_modules({ CIPHER }, function()
			local cipher = require(CIPHER)
			helpers.assert_eq(cipher.readable_keys(), "")
			OpenVault.attach(cipher)
			helpers.assert_eq(cipher.readable_keys(), OpenVault.ID)
		end)
	end)
end)

helpers.describe("the pass that seals the typed words", function()
	--- Loads the pass over a driver that answers `new`.
	local function load(new)
		local answer
		local used = { MIGRATION, DRIVER, WRITER, SCHEDULER, CIPHER, PREFIX .. "journal.ledger_rewrite",
			"core.fs.adapters.ledger_rewrite_files" }
		helpers.with_fresh_modules(used, function()
			for index = 3, #used do package.loaded[used[index]] = {} end
			package.loaded[DRIVER] = { new = new }
			answer = { pcall(require, MIGRATION) }
		end)
		return answer
	end

	helpers.it("gives the keyboard the thread back for 50 ms between two pieces", function()
		local given
		load(function(options) given = options return {} end)
		helpers.assert_eq(given.scheduler.gap_sec, 0.05)
	end)

	helpers.it("names why it cannot be prepared", function()
		local answer = load(function() return nil, "no cipher for the pass" end)
		helpers.assert_eq(answer[1], false)
		helpers.assert_true(answer[2]:find("no cipher for the pass", 1, true) ~= nil, answer[2])
	end)
end)

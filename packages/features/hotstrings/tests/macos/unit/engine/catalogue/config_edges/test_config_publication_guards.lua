--- tests/unit/hotstrings/engine/catalogue/config_edges/test_config_publication_guards.lua

--- ==============================================================================
--- MODULE: Hotstrings Config, Admission During A Publication
--- DESCRIPTION:
--- What the configuration refuses while its own write is under way, while the
--- override path moved under it, and once a controlled quit holds admission.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.worlds.override_config_world")

local eq = helpers.assert_eq
local FILE = "[rolls]\ncolor = \"#000000\"\n"
local REFUSED = "error 'set_override' refused: native override publication recovery retains admission."

local function color(w) return (w.config.get_user_override("rolls") or {}).color end

helpers.describe("hotstrings config: during its own publication", function()
	helpers.it("holds every other change and reports the gate closed", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			local during
			w.write = function(path, content, expected)
				w.write = nil
				during = {
					nested = w.config.set_override("rolls", nil, "color", "#222222"),
					admitted = w.config.common_autocorrection_admitted(),
					snapshot = w.config.scope_snapshot(),
					pending = w.config.publication_pending(),
				}
				return require("tests.support.file_system_write_stub").write_if_unchanged(path, content, expected)
			end
			eq(w.config.set_override("rolls", nil, "color", "#111111"), true)
			eq(during, { nested = false, admitted = false, pending = true })
			eq(w.logged(REFUSED), 1)
			eq(w.logged("error Override save refused"), 0)
			eq(w.writes, 1)
			eq(w.config.common_autocorrection_admitted(), true)
			eq(color(w), "#111111")
		end)
	end)

	helpers.it("reports the native refusal the adapter announces", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			w.write = function(_, _, _, on_error)
				on_error()
				return false
			end
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.logged("error Conditional override publication reported a native refusal."), 1)
		end)
	end)
end)

helpers.describe("hotstrings config: a publication it cannot settle", function()
	--- A writer that changes the file and then reports failure leaves a debt no
	--- native receipt can release.
	local function write_then_refuse(w)
		w.write = function(path, content)
			local handle = assert(io.open(path, "w"))
			handle:write(content)
			handle:close()
			return false
		end
	end

	helpers.it("keeps refusing changes and reads nothing until it is settled", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			write_then_refuse(w)
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.config.has_pending_publication(), true)
			local reads = 0
			w.read = function(path)
				reads = reads + 1
				return require("tests.support.file_system_write_stub").read_with_status(path)
			end
			eq(w.config.set_override("rolls", nil, "color", "#222222"), false)
			eq(w.logged(REFUSED), 1)
			eq(w.writes, 1)
			eq(w.config.reload(), false)
			eq(reads, 0)
			eq(color(w), "#000000")
			eq(w.config.acquire({}), false)
			eq(w.config.capture_terminal_admission(), nil)
		end)
	end)
end)

helpers.describe("hotstrings config: the override path moved", function()
	helpers.it("publishes nothing, keeps its values and writes again once back", function()
		World.with(FILE, function(w)
			local current = w.path
			eq(w.init({ current_override_path = function() return current end }), true)
			current = w.path .. ".elsewhere"
			local reads = 0
			w.read = function(path)
				reads = reads + 1
				return require("tests.support.file_system_write_stub").read_with_status(path)
			end
			eq(w.config.set_override("rolls", nil, "color", "#111111"), false)
			eq(w.config.reload(), false)
			eq(reads, 0)
			eq(w.writes, 0)
			eq(color(w), "#000000")
			eq(w.config.publication_pending(), false)
			current = w.path
			w.read = nil
			eq(w.config.reload(), true)
			eq(w.config.set_override("rolls", nil, "color", "#111111"), true)
		end)
	end)
end)

helpers.describe("hotstrings config: a scope capture", function()
	helpers.it("does not ask the path again once its owner left", function()
		World.with(FILE, function(w)
			local asked = 0
			eq(w.init({ current_override_path = function()
				asked = asked + 1
				return w.path
			end }), true)
			eq(w.config.capture_scope_owner(nil), nil)
			local owner = {}
			eq(w.config.acquire(owner), true)
			local current = w.config.capture_scope_owner(owner)
			eq(type(current), "function")
			eq(current(), true)
			local before = asked
			eq(w.config.release(owner), true)
			eq(current(), false)
			eq(asked, before)
		end)
	end)

	helpers.it("names the change it refuses while the file is held", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			local owner = {}
			eq(w.config.acquire(owner), true)
			eq(w.config.clear_override("rolls", nil, "color"), false)
			eq(w.logged("error 'clear_override' refused: a hotstrings scope holds the override file."), 1)
			eq(color(w), "#000000")
		end)
	end)
end)

helpers.describe("hotstrings config: a quit taken while a change is prepared", function()
	--- Starts the configuration with a base delay that takes the quit admission
	--- the first time it is read after `w.quit_now` is set.
	local function init_with_quit(w)
		eq(w.init({ base_delay = function()
			if w.quit_now then
				w.quit_now = false
				w.token = w.config.capture_terminal_admission()
			end
			return 0.25
		end }), true)
	end

	helpers.it("writes nothing and admits the change again once the quit is aborted", function()
		World.with(FILE, function(w)
			init_with_quit(w)
			w.quit_now = true
			eq(w.config.set_override("rolls", nil, "delay", 0.5), false)
			eq(type(w.token), "table")
			eq(w.writes, 0)
			eq(w.bytes(), FILE)
			eq(w.logged("error "), 0)
			eq(w.config.get_user_override("rolls"), { color = "#000000" })
			eq(w.token.abort(), true)
			eq(w.config.set_override("rolls", nil, "delay", 0.5), true)
			eq(w.writes, 1)
		end)
	end)

	helpers.it("blocks writes and common activation when its revalidation cannot start", function()
		-- The comment after the header makes the change refuse, so the source is read again.
		World.with("[rolls] # mine\ncolor = \"#000000\"\n", function(w)
			init_with_quit(w)
			eq(w.config.common_autocorrection_admitted(), true)
			w.quit_now = true
			eq(w.config.set_override("rolls", nil, "delay", 0.5), false)
			eq(w.logged("error Override source preparation refused: override header is not reader-owned."), 1)
			eq(w.logged("error Override publication failed and source revalidation did not commit; writes blocked."), 1)
			eq(w.config.common_autocorrection_admitted(), false)
			eq(w.token.abort(), true)
			eq(w.config.set_override("magickey", nil, "color", "#111111"), false)
			eq(w.logged("error Override save refused because the source read did not commit."), 1)
			eq(w.writes, 0)
		end)
	end)
end)

helpers.describe("hotstrings config: a controlled quit holds admission", function()
	helpers.it("stops being current once it is aborted", function()
		World.with(FILE, function(w)
			eq(w.init(), true)
			local token = w.config.capture_terminal_admission()
			eq(token.current(), true)
			eq(token.abort(), true)
			eq(token.current(), false)
			eq(token.abort(), false)
		end)
	end)
end)

helpers.describe("hotstrings config: a delay owner that reloads, then refuses", function()
	local SAVE_REFUSED = "error Override save refused because the source read did not commit."

	--- Starts the configuration with a delay owner that, once armed, reloads the
	--- file itself (that inner reload succeeds) and then refuses the outer
	--- projection: the refusal must win over what the inner reload opened.
	local function init_reloading_owner(w)
		return w.init({ delay_transaction = function(_, publish)
			if not w.armed then return publish() end
			w.armed = false
			w.inner = w.config.reload()
			return false
		end })
	end

	--- Proves the outer refusal left writes closed.
	local function assert_writes_closed(w)
		eq(w.inner, true)
		local writes = w.writes
		eq(w.config.set_override("magickey", nil, "color", "#111111"), false)
		eq(w.logged(SAVE_REFUSED), 1)
		eq(w.writes, writes)
	end

	--- Proves the outer refusal left writes and common activation closed.
	local function assert_closed(w)
		eq(w.config.common_autocorrection_admitted(), false)
		assert_writes_closed(w)
	end

	helpers.it("keeps a refused reload closed", function()
		World.with(FILE, function(w)
			eq(init_reloading_owner(w), true)
			eq(w.config.common_autocorrection_admitted(), true)
			w.armed = true
			eq(w.config.reload(), false)
			assert_closed(w)
		end)
	end)

	helpers.it("keeps a refused start closed", function()
		World.with(FILE, function(w)
			w.armed = true
			eq(init_reloading_owner(w), false)
			eq(w.logged("error Override delay owner initialization was refused."), 1)
			assert_writes_closed(w)
		end)
	end)

	helpers.it("keeps a refused adoption after a lost race closed", function()
		World.with(FILE, function(w)
			eq(init_reloading_owner(w), true)
			w.write = function(path, content, expected)
				w.write = nil
				local handle = assert(io.open(path, "w"))
				handle:write("[rolls]\ncolor = \"#333333\"\n")
				handle:close()
				w.armed = true
				return require("tests.support.file_system_write_stub").write_if_unchanged(path, content, expected)
			end
			eq(w.config.set_override("rolls", nil, "color", "#222222"), false)
			eq(w.config.has_pending_publication(), false)
			eq(w.logged("error Override source adoption refused by the delay owner."), 1)
			assert_closed(w)
		end)
	end)
end)

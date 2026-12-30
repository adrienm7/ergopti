--- _shared/tests/lua/settings_migration/migrate_admission/adapter_part.lua

--- ==============================================================================
--- MODULE: Migration Admission: The Driver's File Adapter
--- DESCRIPTION:
--- Which file adapter the boot admits, and through which it reads.
--- ==============================================================================

local function register_issued_methods(fx)
	local helpers, Engine, ADAPTER, UNAVAILABLE, CURRENT = fx.helpers, fx.Engine, fx.ADAPTER, fx.UNAVAILABLE, fx.CURRENT
	local METHODS, with_file, with_field, quiet, boot = fx.METHODS, fx.with_file, fx.with_field, fx.quiet, fx.boot
	local refused, read_check, native_owner = fx.refused, fx.read_check, fx.native_owner

	helpers.it("sits beside the shared tree in a checkout and above it in a package", function()
		local inside = Engine._native_adapter_in_layout
		local suffix = "/_shared/settings/engine/migration/migrate.lua"
		for _, folder in ipairs({ "linux", "macos" }) do
			helpers.assert_eq(inside("@/r/" .. folder .. "/core/fs/adapters/file_system.lua", "@/r" .. suffix, folder), true)
			helpers.assert_eq(inside("@/r/core/fs/adapters/file_system.lua", "@/r" .. suffix, folder), true)
			helpers.assert_eq(inside("@/r/other/core/fs/adapters/file_system.lua", "@/r" .. suffix, folder), false)
			helpers.assert_eq(inside("@/q/core/fs/adapters/file_system.lua", "@/r" .. suffix, folder), false)
			helpers.assert_eq(inside("@/r/core/fs/adapters/other.lua", "@/r" .. suffix, folder), false)
		end
	end)

	helpers.it("sits beside the shared tree whatever that folder is named", function()
		local inside = Engine._native_adapter_in_layout
		for _, name in ipairs({ "checkout_name", "package_name" }) do
			local own = "@/r/" .. name .. "/settings/engine/migration/migrate.lua"
			helpers.assert_eq(inside("@/r/linux/core/fs/adapters/file_system.lua", own, "linux"), true, name)
			helpers.assert_eq(inside("@/r/core/fs/adapters/file_system.lua", own, "linux"), true, name)
			helpers.assert_eq(inside("@/q/core/fs/adapters/file_system.lua", own, "linux"), false, name)
		end
		helpers.assert_eq(inside("@/r/core/fs/adapters/file_system.lua", "@/r/tree/settings/other.lua", "linux"), false)
		helpers.assert_eq(inside("@/r/core/fs/adapters/file_system.lua", nil, "linux"), false)
	end)

	helpers.it("is admitted with every method it issues, the removers being optional", function()
		local owner, slots = native_owner()
		with_field(package.loaded, ADAPTER, owner, function()
			with_file(nil, function(path) helpers.assert_eq(boot(path).status, "absent") end)
			for _, name in ipairs({ "remove_if_unchanged", "remove_if_unchanged_admitted", "remove_exact" }) do
				for index, method in ipairs(METHODS) do if method == name then slots[index + 1] = nil end end
				owner[name] = nil
				with_file(nil, function(path) helpers.assert_eq(boot(path).status, "absent", name) end)
			end
		end)
	end)

	helpers.it("is loaded when nothing loaded it yet", function()
		with_field(package.loaded, ADAPTER, nil, function()
			with_file(nil, function(path) helpers.assert_eq(boot(path).status, "absent") end)
		end)
	end)

	helpers.it("is refused when a method is missing, not a function, or not the one it issued", function()
		local function assert_unavailable(change, label)
			local owner, slots, calls = native_owner()
			change(owner, slots)
			with_field(package.loaded, ADAPTER, owner, function()
				with_file(CURRENT, function(path)
					refused(boot(path), UNAVAILABLE)
					helpers.assert_eq(read_check(path), false, label)
				end)
			end)
			helpers.assert_eq(calls, {}, label)
		end
		for index, name in ipairs(METHODS) do
			-- Issued and exposed alike, but no function.
			assert_unavailable(function(owner, slots) slots[index + 1], owner[name] = "text", "text" end, name .. " as text")
			assert_unavailable(function(owner) owner[name] = quiet end, name .. " replaced")
			assert_unavailable(function(owner) owner[name] = nil end, name .. " withdrawn")
		end
		for index, name in ipairs({ "read_with_status", "write_if_unchanged", "write_if_unchanged_admitted" }) do
			assert_unavailable(function(owner, slots) slots[index + 1], owner[name] = nil, nil end, name .. " missing")
		end
		assert_unavailable(function(owner, slots) slots[8], owner.delete = nil, nil end, "delete missing")
		assert_unavailable(function(_, slots) slots[1] = {} end, "another owner")
		assert_unavailable(function(_, slots) slots.raise = true end, "raising")
		assert_unavailable(function(owner) owner.configuration_ports = nil end, "no issuer")
		assert_unavailable(function(owner) owner.configuration_ports = "text" end, "issuer as text")
	end)
end

local function register_adapter_origin(fx)
	local helpers, driver, ADAPTER, UNAVAILABLE, CURRENT = fx.helpers, fx.driver, fx.ADAPTER, fx.UNAVAILABLE, fx.CURRENT
	local with_file, with_field, boot, refused, read_check = fx.with_file, fx.with_field, fx.boot, fx.refused, fx.read_check
	local native_owner = fx.native_owner

	helpers.it("is refused from any other file", function()
		local owner = native_owner("@/elsewhere/core/fs/adapters/file_system.lua")
		for _, value in ipairs({ owner, true, false }) do
			with_field(package.loaded, ADAPTER, value, function()
				with_file(CURRENT, function(path) refused(boot(path), UNAVAILABLE) end)
			end)
		end
		-- A foreign adapter is no native one, even beside the native owner.
		with_file(CURRENT, function(path) refused(boot(path, { file_adapter = native_owner() }), UNAVAILABLE) end)
	end)

	helpers.it("reads the boot file through the adapter it was given", function()
		local owner, _, calls = native_owner()
		with_field(package.loaded, ADAPTER, owner, function()
			with_file(CURRENT, function(path)
				local result = boot(path, { file_adapter = owner })
				if driver == "linux" then
					-- Linux's adapter is the shared writer itself: it is not asked again.
					helpers.assert_eq(result.status, "current")
					helpers.assert_eq(calls, {})
					helpers.assert_eq(type(read_check(path)), "function")
				else
					helpers.assert_eq(result.status, "absent")
					helpers.assert_eq(calls, { { "read_with_status", path }, { "read_with_status", path } })
					helpers.assert_eq(read_check(path), false)
				end
				helpers.assert_eq(type(read_check(path, owner)), "function")
				helpers.assert_eq(read_check(path, native_owner()), false)
			end)
		end)
	end)
end

local function register_foreign_reader(fx)
	local helpers, driver, ADAPTER, CURRENT, NEWER = fx.helpers, fx.driver, fx.ADAPTER, fx.CURRENT, fx.NEWER
	local with_file, with_field, boot, read_check, native_owner = fx.with_file, fx.with_field, fx.boot, fx.read_check, fx.native_owner

-- On Linux an admitted adapter is bypassed for the shared writer, so its
-- reader must come from the adapter's own file too.
if driver == "linux" then
	helpers.describe("migration admission: a reader from another file", function()
		helpers.it("answers the boot but earns no later access", function()
			local owner, slots = native_owner()
			local asked = {}
			local function reader(path) asked[#asked + 1] = path; return CURRENT, "ok" end
			slots[2], owner.read_with_status = reader, reader
			with_field(package.loaded, ADAPTER, owner, function()
				with_file(NEWER, function(path)
					helpers.assert_eq(boot(path, { file_adapter = owner }).status, "current")
					helpers.assert_eq(asked, { path })
					helpers.assert_eq(read_check(path, owner), false)
				end)
			end)
		end)
	end)
end
end

--- Registers the vectors in a driver suite.
--- @param fx table See fixture.lua.
return function(fx)
	fx.helpers.describe("migration admission: the driver's file adapter", function()
		register_issued_methods(fx)
		register_adapter_origin(fx)
	end)
	register_foreign_reader(fx)
end

local addonName, ns = ...

ns.Config = ns.Config or {}

-- Значения по умолчанию: при ADDON_LOADED заполняем только отсутствующие ключи.
ns.Config.defaults = {
	schemaVersion = 1,
	window = {
		point = "CENTER",
		x = 0,
		y = 0,
		width = 520,
		height = 420,
	},
	activeTab = "buffs", -- buffs | consumables | settings
	-- Ситуационные бафы выключены по умолчанию (как в brief).
	situational = {
		divineSpirit = false,
		shadowProtection = false,
		trueshotAura = false,
		bloodPact = false,
		thorns = false,
		dampenMagic = false,
		amplifyMagic = false,
	},
	consumables = {
		requireFlaskOrElixir = true,
		requireFood = true,
		requireWeaponEnhancement = true, -- oil / stone для melee/tank
	},
	debug = false,
}

--- Глубокое слияние: не затирает уже сохранённые пользовательские значения.
function ns.Config.MergeDefaults(dest, src)
	if type(dest) ~= "table" then
		dest = {}
	end
	for k, v in pairs(src) do
		if type(v) == "table" then
			dest[k] = ns.Config.MergeDefaults(dest[k], v)
		elseif dest[k] == nil then
			dest[k] = v
		end
	end
	return dest
end

function ns.Config.EnsureDB()
	RaidBuffCheckerDB = ns.Config.MergeDefaults(RaidBuffCheckerDB, ns.Config.defaults)
	ns.db = RaidBuffCheckerDB
	return ns.db
end

function ns.Config.IsSituationalEnabled(key)
	local sit = ns.db and ns.db.situational
	return sit and sit[key] == true
end

local addonName, ns = ...

ns.Buffs = ns.Buffs or {}

--[[
  Классовые рейд-бафы в стиле Classic-контента Forever.
  Каталог описывает «семьи» баффов: достаточно любого совпадения по имени.
  Не копируем чужой код — собственная таблица правил и сканер.
]]

local CLASS_FILE = {
	WARRIOR = "WARRIOR",
	PALADIN = "PALADIN",
	HUNTER = "HUNTER",
	ROGUE = "ROGUE",
	PRIEST = "PRIEST",
	SHAMAN = "SHAMAN",
	MAGE = "MAGE",
	WARLOCK = "WARLOCK",
	DRUID = "DRUID",
}

-- Базовые (обязательные при наличии класса-источника) семейства.
local CORE_BUFF_DEFS = {
	{
		id = "fortitude",
		label = "Power Word: Fortitude",
		providers = { PRIEST = true },
		-- Имена аур (EN); Forever может локализовать — сверяем и по spell ID, если доступен.
		names = {
			"Power Word: Fortitude",
			"Prayer of Fortitude",
		},
		spellIds = { 1243, 1244, 1245, 2791, 10937, 10938, 21562, 21564 },
	},
	{
		id = "arcaneIntellect",
		label = "Arcane Intellect",
		providers = { MAGE = true },
		names = {
			"Arcane Intellect",
			"Arcane Brilliance",
		},
		spellIds = { 1459, 1460, 1461, 10156, 10157, 23028 },
	},
	{
		id = "markOfTheWild",
		label = "Mark of the Wild",
		providers = { DRUID = true },
		names = {
			"Mark of the Wild",
			"Gift of the Wild",
		},
		spellIds = { 1126, 5232, 6756, 5234, 8907, 9884, 9885, 21849, 21850 },
	},
	{
		-- Семья благословений: достаточно любого валидного blessing.
		id = "paladinBlessing",
		label = "Paladin Blessing",
		providers = { PALADIN = true },
		isFamily = true,
		names = {
			"Blessing of Might",
			"Blessing of Wisdom",
			"Blessing of Kings",
			"Blessing of Salvation",
			"Blessing of Light",
			"Blessing of Sanctuary",
			"Blessing of Protection",
			"Greater Blessing of Might",
			"Greater Blessing of Wisdom",
			"Greater Blessing of Kings",
			"Greater Blessing of Salvation",
			"Greater Blessing of Light",
			"Greater Blessing of Sanctuary",
		},
		-- Classic spell IDs; Forever может отличаться — имена остаются основным критерием.
		spellIds = {
			19740, 19834, 19835, 19836, 19837, 19838, 25291,
			19742, 19850, 19852, 19853, 19854, 25290,
			20217, 25898,
			1038, 25895,
			19977, 19978, 19979, 25890,
			20911, 20912, 20913, 20914, 25899,
			25782, 25916, 25894, 25918,
		},
	},
	{
		id = "battleShout",
		label = "Battle Shout",
		providers = { WARRIOR = true },
		names = {
			"Battle Shout",
		},
		spellIds = { 6673, 5242, 6192, 11549, 11550, 11551, 25289 },
	},
}

-- Ситуационные: включаются только тумблерами в Settings.
local SITUATIONAL_BUFF_DEFS = {
	{
		id = "divineSpirit",
		situationalKey = "divineSpirit",
		label = "Divine Spirit",
		providers = { PRIEST = true },
		names = { "Divine Spirit", "Prayer of Spirit" },
		spellIds = { 14752, 14818, 14819, 27841, 27681 },
	},
	{
		id = "shadowProtection",
		situationalKey = "shadowProtection",
		label = "Shadow Protection",
		providers = { PRIEST = true },
		names = { "Shadow Protection", "Prayer of Shadow Protection" },
		spellIds = { 976, 10957, 10958, 27683 },
	},
	{
		id = "trueshotAura",
		situationalKey = "trueshotAura",
		label = "Trueshot Aura",
		providers = { HUNTER = true },
		names = { "Trueshot Aura" },
		spellIds = { 19506, 20905, 20906 },
	},
	{
		id = "bloodPact",
		situationalKey = "bloodPact",
		label = "Blood Pact",
		providers = { WARLOCK = true },
		names = { "Blood Pact" },
		spellIds = { 6307, 7804, 7805, 11766, 11767 },
	},
	{
		id = "thorns",
		situationalKey = "thorns",
		label = "Thorns",
		providers = { DRUID = true },
		names = { "Thorns" },
		spellIds = { 467, 782, 1075, 8914, 9756, 9910 },
	},
	{
		id = "dampenMagic",
		situationalKey = "dampenMagic",
		label = "Dampen Magic",
		providers = { MAGE = true },
		names = { "Dampen Magic" },
		spellIds = { 604, 8450, 8451, 10173, 10174 },
	},
	{
		id = "amplifyMagic",
		situationalKey = "amplifyMagic",
		label = "Amplify Magic",
		providers = { MAGE = true },
		names = { "Amplify Magic" },
		spellIds = { 1008, 8455, 10169, 10170 },
	},
}

local function lower(s)
	return s and string.lower(s) or ""
end

local function buildNameSet(names)
	local set = {}
	for _, n in ipairs(names or {}) do
		set[lower(n)] = true
	end
	return set
end

local function buildIdSet(ids)
	local set = {}
	for _, id in ipairs(ids or {}) do
		set[id] = true
	end
	return set
end

--- Классы, присутствующие в текущей группе (по UnitClass).
function ns.Buffs.CollectPresentClasses(members)
	local present = {}
	for _, m in ipairs(members) do
		if m.classFile then
			present[m.classFile] = true
		end
	end
	return present
end

--- Активный набор проверок с учётом состава группы и тумблеров.
function ns.Buffs.GetActiveDefs(presentClasses)
	local out = {}
	local function maybeAdd(def)
		local hasProvider = false
		for classFile in pairs(def.providers) do
			if presentClasses[classFile] then
				hasProvider = true
				break
			end
		end
		if not hasProvider then
			return
		end
		if def.situationalKey and not ns.Config.IsSituationalEnabled(def.situationalKey) then
			return
		end
		out[#out + 1] = {
			id = def.id,
			label = def.label,
			isFamily = def.isFamily,
			nameSet = buildNameSet(def.names),
			idSet = buildIdSet(def.spellIds),
			providers = def.providers,
		}
	end
	for _, def in ipairs(CORE_BUFF_DEFS) do
		maybeAdd(def)
	end
	for _, def in ipairs(SITUATIONAL_BUFF_DEFS) do
		maybeAdd(def)
	end
	return out
end

--- Есть ли у игрока бафф из семейства.
function ns.Buffs.UnitHasBuffFamily(auraIndex, def)
	if not auraIndex then
		return false
	end
	for spellId in pairs(auraIndex.bySpellId) do
		if def.idSet[spellId] then
			return true
		end
	end
	for nameLower in pairs(auraIndex.byName) do
		if def.nameSet[nameLower] then
			return true
		end
	end
	return false
end

--- Статус игрока по классовым бафам: ready | notready | incomplete
function ns.Buffs.EvaluateMember(member, activeDefs)
	if member.scanState == "incomplete" then
		return {
			status = "incomplete",
			missing = {},
		}
	end
	local missing = {}
	for _, def in ipairs(activeDefs) do
		if not ns.Buffs.UnitHasBuffFamily(member.auras, def) then
			missing[#missing + 1] = {
				id = def.id,
				label = def.label,
			}
		end
	end
	if #missing == 0 then
		return { status = "ready", missing = missing }
	end
	return { status = "notready", missing = missing }
end

--- Сводка по каждому активному баффу: кто его не имеет.
function ns.Buffs.BuildMissingByBuff(members, activeDefs)
	local byBuff = {}
	for _, def in ipairs(activeDefs) do
		byBuff[def.id] = {
			id = def.id,
			label = def.label,
			missingNames = {},
			incompleteNames = {},
		}
	end
	for _, m in ipairs(members) do
		if m.scanState == "incomplete" then
			for _, def in ipairs(activeDefs) do
				local row = byBuff[def.id]
				row.incompleteNames[#row.incompleteNames + 1] = m.name
			end
		else
			for _, def in ipairs(activeDefs) do
				if not ns.Buffs.UnitHasBuffFamily(m.auras, def) then
					local row = byBuff[def.id]
					row.missingNames[#row.missingNames + 1] = m.name
				end
			end
		end
	end
	local list = {}
	for _, def in ipairs(activeDefs) do
		list[#list + 1] = byBuff[def.id]
	end
	return list
end

ns.Buffs.CLASS_FILE = CLASS_FILE

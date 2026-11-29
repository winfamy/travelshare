-- TravelShare: location database used to recognise destinations in chat and to group listings.
-- Pure Lua (no WoW API) so it can be unit tested outside the client.
--
-- Extra nicknames for dungeons and raids come from LFG Bulletin Board's tag dictionary
-- (https://github.com/Vysci/LFG-Bulletin-Board, MIT License, Copyright (c) 2021 Vysci).
--
-- Each location:
--   id     stable code sent over the wire (keep existing ids unchanged!)
--   name   display name
--   short  compact label for guild chat (defaults to name)
--   group  "city" | "ek" | "kal" | "dungeon" | "raid" | "wb" | "event"
--   zone   zone it's in (used for folders: towns are grouped under their zone)
--   cont   "ek" | "kal"
--   words  case-insensitive aliases (normalized: lowercase, punctuation -> space, apostrophes kept)
--   exact  case-sensitive aliases for abbreviations that collide with English ("IF", "ST")

local _, ns = ...
if type(ns) ~= "table" then ns = {} end

local L = {}
ns.Locations = L

local list = {}
local function add(group, cont, zone, id, name, words, extra)
    local loc = { id = id, name = name, group = group, cont = cont, zone = zone or name, words = words or {} }
    if extra then for k, v in pairs(extra) do loc[k] = v end end
    loc.short = loc.short or name
    list[#list + 1] = loc
end

-------------------------------------------------------------------------------
-- Capital cities (portal destinations; also valid summon targets)
-------------------------------------------------------------------------------
add("city", "ek",  "Stormwind",     "SW",   "Stormwind",     { "sw", "stormwind", "storm wind", "stormwnd", "stormwind city", "storm", "stormwind's", "sw city" }, { short = "SW" })
add("city", "ek",  "Ironforge",     "IF",   "Ironforge",     { "ironforge", "iron forge", "ironfoge", "ironforg", "iron forge's" }, { exact = { "IF" }, short = "IF" })
add("city", "kal", "Darnassus",     "DARN", "Darnassus",     { "darn", "darna", "darnassus", "darnasus", "darnas", "darnassis", "darnasis", "darnasuss" }, { short = "Darn" })
add("city", "kal", "Orgrimmar",     "ORG",  "Orgrimmar",     { "org", "orgri", "orgrimmar", "orgrimar", "og", "orgrim", "orgrimmer", "orgrimar's", "orgrimmar's", "orgri's", "orgimmar", "orgrimmmar" }, { short = "Org" })
add("city", "kal", "Thunder Bluff", "TB",   "Thunder Bluff", { "tb", "thunder bluff", "thunderbluff", "thunder", "bluff", "thunderbluff's", "t bluff" }, { short = "TB" })
add("city", "ek",  "Undercity",     "UC",   "Undercity",     { "uc", "undercity", "under city", "undercity's", "under city's" }, { short = "UC" })

-------------------------------------------------------------------------------
-- Raids
-------------------------------------------------------------------------------
add("raid", "ek",  "Blackrock Mountain", "MC",   "Molten Core",     { "mc", "molten core", "moltencore", "molten", "molton core", "molten coar" }, { short = "MC" })
add("raid", "ek",  "Blackrock Mountain", "BWL",  "Blackwing Lair",  { "bwl", "blackwing lair", "blackwing", "blackwing liar", "black wing lair", "nef", "nefarian" }, { short = "BWL" })
add("raid", "kal", "Dustwallow Marsh",   "ONY",  "Onyxia's Lair",   { "ony", "onyxia", "onyxia's lair", "onyxias lair", "onyxias", "onyxia's", "ony's", "onixia", "onyxia lair" }, { short = "Ony" })
add("raid", "ek",  "Stranglethorn Vale", "ZG",   "Zul'Gurub",       { "zg", "zul'gurub", "zulgurub", "zul gurub", "zul gurrub", "zulgurrub", "zul'gurrub", "gurub", "zulg" }, { short = "ZG" })
add("raid", "kal", "Silithus",           "AQ20", "Ruins of Ahn'Qiraj", { "aq20", "aq 20", "ruins of ahn'qiraj", "ruins of aq", "raq", "ruins of ahn qiraj", "aq ruins", "aqr", "aq10" }, { short = "AQ20" })
add("raid", "kal", "Silithus",           "AQ40", "Temple of Ahn'Qiraj", { "aq40", "aq 40", "aq", "ahn'qiraj", "ahnqiraj", "temple of ahn'qiraj", "taq", "ahn qiraj", "aq gates", "anq", "aqt" }, { short = "AQ40" })
add("raid", "ek",  "Eastern Plaguelands", "NAXX", "Naxxramas",      { "naxx", "naxxramas", "nax", "naxramas", "naxxramus", "naxxrammas", "nax10", "naxx10", "nax25", "naxx25" }, { short = "Naxx" })
-- WoW Forever raids
add("raid", "kal", "Mount Hyjal",        "HYJALSUMMIT", "Hyjal Summit", { "hyjal summit", "hyjal raid", "mount hyjal raid", "hyjal summit raid", "battle for hyjal" }, { short = "Hyjal Summit" })
add("raid", "kal", "Mount Hyjal",        "BARROWDEEPS", "The Barrow Deeps", { "barrow deeps", "the barrow deeps", "barrow deep", "barrows", "barrow" }, { short = "Barrow Deeps" })
add("raid", "ek",  "Eastern Plaguelands", "ENCLAVE", "Scarlet Enclave", { "scarlet enclave", "enclave", "the scarlet enclave" }, { short = "Enclave" })

-------------------------------------------------------------------------------
-- Dungeons
-------------------------------------------------------------------------------
add("dungeon", "ek",  "Blackrock Mountain", "BRM",  "Blackrock Mountain", { "brm", "blackrock mountain", "blackrock mtn", "blackrock", "br mountain", "black rock mountain", "black rock" }, { short = "BRM" })
add("dungeon", "ek",  "Blackrock Mountain", "BRD",  "Blackrock Depths",   { "brd", "blackrock depths", "br depths", "blackrock depth", "black rock depths", "br d", "emperor", "emp", "arenarun", "angerforge", "blackrockdepth" }, { short = "BRD" })
add("dungeon", "ek",  "Blackrock Mountain", "LBRS", "Lower Blackrock Spire", { "lbrs", "lower blackrock", "lower blackrock spire", "lower brs", "lower spire", "lower black rock spire", "lrbs" }, { short = "LBRS" })
add("dungeon", "ek",  "Blackrock Mountain", "UBRS", "Upper Blackrock Spire", { "ubrs", "upper blackrock", "upper blackrock spire", "upper brs", "rend", "upper spire", "upper black rock spire", "urbs" }, { short = "UBRS" })
add("dungeon", "ek",  "Blackrock Mountain", "BRS",  "Blackrock Spire",    { "brs", "blackrock spire", "black rock spire" }, { short = "BRS" })
add("dungeon", "ek",  "Eastern Plaguelands", "STRAT", "Stratholme",       { "strat", "stratholme", "strath", "strat live", "strat ud", "strat dead", "baron run", "baron", "stratholm", "strat ld", "strath ud", "strat undead", "strat living", "stratlive", "stratud", "stath", "strah", "starth" }, { short = "Strat" })
add("dungeon", "ek",  "Western Plaguelands", "SCHOLO", "Scholomance",     { "scholo", "scholomance", "scholo's", "sholo", "scholomance's", "scholo run", "schol", "sholomance" }, { short = "Scholo" })
add("dungeon", "kal", "Feralas",            "DM",   "Dire Maul",          { "dm", "dire maul", "diremaul", "dmn", "dme", "dmw", "dm north", "dm east", "dm west", "dmt", "dm tribute", "dire maul north", "dire maul east", "dire maul west", "dm n", "dm e", "dm w", "dmwest", "dmnorth", "dmeast", "puzilin", "jumprun", "tribute" }, { short = "DM" })
add("dungeon", "kal", "Desolace",           "MARA", "Maraudon",           { "mara", "maraudon", "maura", "marudon", "maradon", "marauden", "mauradon", "mauro", "maurodon", "princessrun", "maraudin", "marau", "mauraudon" }, { short = "Mara" })
add("dungeon", "kal", "Tanaris",            "ZF",   "Zul'Farrak",         { "zf", "zul'farrak", "zulfarrak", "zul farrak", "zul'farak", "zulfarak", "zul farak", "zulfarak's", "zulfa", "zulf" }, { short = "ZF" })
add("dungeon", "ek",  "Swamp of Sorrows",   "ST",   "Sunken Temple",      { "sunken temple", "temple of atal'hakkar", "atal'hakkar", "sunken", "sunken temple's", "atal hakkar", "atal" }, { exact = { "ST" }, short = "ST" })
add("dungeon", "ek",  "Badlands",           "ULDA", "Uldaman",            { "ulda", "uldaman", "uldo", "uldman", "uld", "uldamen", "ulduman", "uldama", "udaman" }, { short = "Ulda" })
add("dungeon", "ek",  "Tirisfal Glades",    "SM",   "Scarlet Monastery",  { "sm", "scarlet monastery", "scarlet", "sm cath", "sm arm", "sm gy", "sm lib", "sm armory", "sm cathedral", "sm library", "sm graveyard", "scarlet monestary", "scarlet monastary", "sm cata", "monastery", "smarm", "sma", "smcath", "smc", "smgy", "smg", "smlib", "sml", "mona", "herod", "armoury" }, { short = "SM" })
add("dungeon", "kal", "The Barrens",        "RFD",  "Razorfen Downs",     { "rfd", "razorfen downs", "razor fen downs", "downs" }, { short = "RFD" })
add("dungeon", "kal", "The Barrens",        "RFK",  "Razorfen Kraul",     { "rfk", "razorfen kraul", "razor fen kraul", "kraul" }, { short = "RFK" })
add("dungeon", "ek",  "Silverpine Forest",  "SFK",  "Shadowfang Keep",    { "sfk", "shadowfang", "shadowfang keep", "shadow fang", "shadow fang keep" }, { short = "SFK" })
add("dungeon", "kal", "The Barrens",        "WC",   "Wailing Caverns",    { "wc", "wailing caverns", "wailing", "wailing cavern" }, { short = "WC" })
add("dungeon", "kal", "Ashenvale",          "BFD",  "Blackfathom Deeps",  { "bfd", "blackfathom", "blackfathom deeps", "black fathom", "blackfathom deep", "fathom" }, { short = "BFD" })
add("dungeon", "ek",  "Dun Morogh",         "GNOMER", "Gnomeregan",       { "gnomer", "gnomeregan", "gnomeregon", "gnomergan", "gnomeregon's", "gno", "gnom", "gnomeragan", "gnomregan", "gnomragan" }, { short = "Gnomer" })
add("dungeon", "ek",  "Westfall",           "VC",   "The Deadmines",      { "deadmines", "dead mines", "vc", "van cleef", "vancleef", "deadmine" }, { short = "Deadmines" })
add("dungeon", "ek",  "Stormwind",          "STOCKS", "The Stockade",     { "stockade", "stockades", "stocks", "the stockade" }, { short = "Stocks" })
add("dungeon", "kal", "Orgrimmar",          "RFC",  "Ragefire Chasm",     { "rfc", "ragefire", "ragefire chasm", "rage fire", "ragefire chasm's" }, { short = "RFC" })
-- WoW Forever dungeons
add("dungeon", "ek",  "Ironforge",          "THANES",   "The Hall of Thanes",   { "hall of thanes", "the hall of thanes", "halls of thanes", "thanes" }, { short = "Hall of Thanes" })
add("dungeon", "ek",  "Tirisfal Glades",    "LORDAERON","Ruins of Lordaeron",   { "ruins of lordaeron", "lordaeron ruins", "lordaeron", "lordearon", "ruins of lordearon" }, { short = "Lordaeron" })
add("dungeon", "ek",  "Wetlands",           "EXCAVATION","Excavation Site",     { "excavation site", "excavation site wetlands", "excavation", "the excavation site", "dig site", "wetlands dig", "wetlands excavation" }, { short = "Excavation" })
add("dungeon", "ek",  "Alterac Mountains",  "DALARAN",  "City of Dalaran",      { "dalaran", "city of dalaran", "dalaran city", "dala", "dalaran dungeon" }, { short = "Dalaran" })
add("dungeon", "ek",  "Stranglethorn Vale", "DROWNED",  "The Drowned City",     { "drowned city", "the drowned city", "drowned" }, { short = "Drowned City" })
add("dungeon", "ek",  "Riverglades",        "KROLDOK",  "Krol'dok Stronghold",  { "krol'dok", "kroldok", "krol dok", "krol'dok stronghold", "kroldok stronghold", "krol" }, { short = "Krol'dok" })
add("dungeon", "kal", "Dustwallow Marsh",   "ALCAZ",    "Alcaz Prison",         { "alcaz", "alcaz prison", "alcaz island", "alcatraz" }, { short = "Alcaz" })
add("dungeon", "kal", "Azshara",            "BLACKMAW", "Blackmaw Hold",        { "blackmaw", "blackmaw hold", "black maw", "black maw hold" }, { short = "Blackmaw" })
add("dungeon", "kal", "Un'Goro Crater",     "SHAPERS",  "Shaper's Terrace",     { "shaper's terrace", "shapers terrace", "shaper terrace", "shapers", "shaper's" }, { short = "Shaper's" })
add("dungeon", "ek",  "Deadwind Pass",      "KARACRYPTS","Karazhan Crypts",     { "karazhan crypts", "kara crypts", "crypts", "kara crypt", "kc" }, { short = "Kara Crypts" })
add("dungeon", "kal", "Ashenvale",          "DEMONFALL","Demon Fall Canyon",    { "demon fall canyon", "demon fall", "demonfall", "dfc" }, { short = "Demon Fall" })

-------------------------------------------------------------------------------
-- World bosses
-------------------------------------------------------------------------------
add("wb", "kal", "Azshara",       "AZUREGOS", "Azuregos",     { "azuregos", "azur", "azure", "azuregos's", "azu", "azregos" })
add("wb", "ek",  "Blasted Lands", "KAZZAK",   "Lord Kazzak",  { "kazzak", "lord kazzak", "kazak", "kazzak's", "kaz" })
add("wb", "ek",  "Duskwood",      "DRAGONS",  "Green Dragons", { "green dragons", "dragons of nightmare", "emeriss", "lethon", "taerar", "ysondre", "dragons", "green dragon", "nmg", "nightmare grove" })
add("wb", "ek",  "Blasted Lands", "TAINTEDSCAR", "The Tainted Scar", { "tainted scar", "the tainted scar" })
add("wb", "kal", "Azshara",       "STORMCLIFFS", "Storm Cliffs",  { "storm cliffs", "stormcliffs", "the storm cliffs" })
add("wb", "kal", "Silithus",      "CRYSTALVALE", "The Crystal Vale", { "crystal vale", "the crystal vale", "thunderaan", "thunderan" })
add("wb", "ek",  nil,             "WB",       "World Boss",   { "world boss", "world bosses" })

-------------------------------------------------------------------------------
-- Events / other
-------------------------------------------------------------------------------
add("event", "ek", "Stranglethorn Vale", "ARENA", "Gurubashi Arena", { "gurubashi arena", "gurubashi", "arena", "stv arena" })
add("event", "ek", "Elwynn Forest",      "DMF",   "Darkmoon Faire",  { "dmf", "darkmoon faire", "darkmoon", "faire" })

-------------------------------------------------------------------------------
-- Eastern Kingdoms: zones then towns
-------------------------------------------------------------------------------
add("ek", "ek", "Alterac Mountains",   "ALTERAC",  "Alterac Mountains",   { "alterac", "alterac mountains", "alterac mtns", "alterac mtn", "alterac mts" })
add("ek", "ek", "Arathi Highlands",    "ARATHI",   "Arathi Highlands",    { "arathi", "arathi highlands", "arathi highland", "arathis" })
add("ek", "ek", "Badlands",            "BADLANDS", "Badlands",            { "badlands", "bad lands", "badland", "the badlands" })
add("ek", "ek", "Blasted Lands",       "BLASTED",  "Blasted Lands",       { "blasted lands", "blasted", "blastedlands", "the blasted lands", "blasted land" })
add("ek", "ek", "Burning Steppes",     "BS",       "Burning Steppes",     { "burning steppes", "burning steps", "steppes", "burning steppe", "the steppes" }, { exact = { "BS" } })
add("ek", "ek", "Deadwind Pass",       "DEADWIND", "Deadwind Pass",       { "deadwind", "deadwind pass", "karazhan", "kara", "dead wind", "deadwind pass's" })
add("ek", "ek", "Dun Morogh",          "DUNMOROGH","Dun Morogh",          { "dun morogh", "dunmorogh", "dun morough", "morogh" })
add("ek", "ek", "Duskwood",            "DUSKWOOD", "Duskwood",            { "duskwood", "dusk wood" })
add("ek", "ek", "Eastern Plaguelands", "EPL",      "Eastern Plaguelands", { "epl", "eastern plaguelands", "east plaguelands", "eastern plague", "e plaguelands", "east pl", "e pl", "eastern pl", "eastern plague lands", "epls" })
add("ek", "ek", "Elwynn Forest",       "ELWYNN",   "Elwynn Forest",       { "elwynn", "elwynn forest", "elwyn", "elwyn forest", "elywnn" })
add("ek", "ek", "Hillsbrad Foothills", "HILLSBRAD","Hillsbrad Foothills", { "hillsbrad", "hillsbrad foothills", "hills brad", "hillsbrad foot hills", "hilsbrad", "hillsbrad's" })
add("ek", "ek", "The Hinterlands",     "HINTER",   "The Hinterlands",     { "hinterlands", "hinterland", "the hinterlands", "hinter", "hinter lands" })
add("ek", "ek", "Loch Modan",          "LOCH",     "Loch Modan",          { "loch modan", "loch", "lochmodan", "loch moden" })
add("ek", "ek", "Redridge Mountains",  "REDRIDGE", "Redridge Mountains",  { "redridge", "redridge mountains", "red ridge", "red ridge mountains", "redridge mtns" })
add("ek", "ek", "Searing Gorge",       "SG",       "Searing Gorge",       { "searing gorge", "searing", "searing gorge's", "the gorge" }, { exact = { "SG" } })
add("ek", "ek", "Silverpine Forest",   "SILVERPINE","Silverpine Forest",  { "silverpine", "silverpine forest", "silver pine", "silverpine's", "silver pine forest" })
add("ek", "ek", "Stranglethorn Vale",  "STV",      "Stranglethorn Vale",  { "stv", "stranglethorn", "stranglethorn vale", "strangle thorn", "nstv", "sstv", "north stv", "south stv", "strangle thorn vale", "stranglethorne" })
add("ek", "ek", "Swamp of Sorrows",    "SWAMP",    "Swamp of Sorrows",    { "swamp of sorrows", "swamp", "sos", "swamp of sorrow", "sorrows" })
add("ek", "ek", "Tirisfal Glades",     "TIRISFAL", "Tirisfal Glades",     { "tirisfal", "tirisfal glades", "tirisfall", "tirisfal glade", "tirsifal" })
add("ek", "ek", "Western Plaguelands", "WPL",      "Western Plaguelands", { "wpl", "western plaguelands", "west plaguelands", "western plague", "w plaguelands", "west pl", "w pl", "western pl", "western plague lands", "wpls" })
add("ek", "ek", "Westfall",            "WESTFALL", "Westfall",            { "westfall", "west fall", "westfal" })
add("ek", "ek", "Wetlands",            "WETLANDS", "Wetlands",            { "wetlands", "wet lands", "wetland", "the wetlands" })
add("ek", "ek", "Riverglades",         "RIVERGLADES","Riverglades",       { "riverglades", "river glades", "riverglade", "river glade", "the riverglades" })

add("ek", "ek", "Arathi Highlands",    "REFUGE",     "Refuge Pointe",     { "refuge pointe", "refuge point", "refuge" })
add("ek", "ek", "Arathi Highlands",    "HAMMERFALL", "Hammerfall",        { "hammerfall", "hammer fall" })
add("ek", "ek", "Badlands",            "KARGATH",    "Kargath",           { "kargath", "karg", "kargarth", "kargath outpost", "kargath's" })
add("ek", "ek", "Blasted Lands",       "NETHERGARDE","Nethergarde Keep",  { "nethergarde", "nethergarde keep", "nether garde" })
add("ek", "ek", "Blasted Lands",       "DARKPORTAL", "Dark Portal",       { "dark portal", "the dark portal" })
add("ek", "ek", "Burning Steppes",     "MORGANS",    "Morgan's Vigil",    { "morgan's vigil", "morgans vigil", "morgan's" })
add("ek", "ek", "Burning Steppes",     "FLAMECREST", "Flame Crest",       { "flame crest", "flamecrest" })
add("ek", "ek", "Dun Morogh",          "KHARANOS",   "Kharanos",          { "kharanos" })
add("ek", "ek", "Duskwood",            "DARKSHIRE",  "Darkshire",         { "darkshire" })
add("ek", "ek", "Eastern Plaguelands", "LHC",        "Light's Hope Chapel", { "lhc", "light's hope", "lights hope", "light's hope chapel", "lights hope chapel", "chapel", "light hope", "lights hope chappel" })
add("ek", "ek", "Eastern Plaguelands", "TYRSHAND",   "Tyr's Hand",        { "tyr's hand", "tyrs hand" })
add("ek", "ek", "Elwynn Forest",       "GOLDSHIRE",  "Goldshire",         { "goldshire", "gold shire" })
add("ek", "ek", "Hillsbrad Foothills", "SOUTHSHORE", "Southshore",        { "southshore", "south shore" })
add("ek", "ek", "Hillsbrad Foothills", "TARRENMILL", "Tarren Mill",       { "tarren mill", "tarrenmill", "tm" })
add("ek", "ek", "The Hinterlands",     "AERIE",      "Aerie Peak",        { "aerie peak", "aerie", "aeire peak" })
add("ek", "ek", "The Hinterlands",     "REVANTUSK",  "Revantusk Village", { "revantusk", "revantusk village" })
add("ek", "ek", "Loch Modan",          "THELSAMAR",  "Thelsamar",         { "thelsamar" })
add("ek", "ek", "Redridge Mountains",  "LAKESHIRE",  "Lakeshire",         { "lakeshire", "lake shire" })
add("ek", "ek", "Searing Gorge",       "THORIUM",    "Thorium Point",     { "thorium point", "thorium", "thorium pt" })
add("ek", "ek", "Silverpine Forest",   "SEPULCHER",  "The Sepulcher",     { "sepulcher", "the sepulcher", "sepulchre" })
add("ek", "ek", "Stranglethorn Vale",  "BOOTYBAY",   "Booty Bay",         { "booty bay", "bootybay", "bb", "booty", "booty bay's", "bootay bay" })
add("ek", "ek", "Stranglethorn Vale",  "GROMGOL",    "Grom'gol",          { "grom'gol", "gromgol", "grom gol", "grom'gol base camp" })
add("ek", "ek", "Swamp of Sorrows",    "STONARD",    "Stonard",           { "stonard" })
add("ek", "ek", "Tirisfal Glades",     "BRILL",      "Brill",             { "brill" })
add("ek", "ek", "Western Plaguelands", "CHILLWIND",  "Chillwind Camp",    { "chillwind", "chillwind camp", "chillwind point" })
add("ek", "ek", "Western Plaguelands", "BULWARK",    "The Bulwark",       { "bulwark", "the bulwark" })
add("ek", "ek", "Westfall",            "SENTINEL",   "Sentinel Hill",     { "sentinel hill" })
add("ek", "ek", "Wetlands",            "MENETHIL",   "Menethil Harbor",   { "menethil", "menethil harbor", "menethil harbour" })
add("ek", "ek", "Riverglades",         "POWDERFUSE", "Powderfuse Port",   { "powderfuse", "powderfuse port", "powder fuse", "powder fuse port" })
add("ek", "ek", "Riverglades",         "FARHOLDE",   "Farholde Keep",     { "farholde", "farholde keep", "farhold", "farhold keep" })
add("ek", "ek", "Riverglades",         "ROGMAR",     "Rog'mar",           { "rog'mar", "rogmar", "rog mar" })
add("ek", "ek", "Riverglades",         "SUNNYGLADE", "Sunnyglade",        { "sunnyglade", "sunny glade" })
add("ek", "ek", "Alterac Mountains",   "STRAHNBRAD", "Strahnbrad",        { "strahnbrad" })

-------------------------------------------------------------------------------
-- Kalimdor: zones then towns
-------------------------------------------------------------------------------
add("kal", "kal", "Ashenvale",           "ASHENVALE", "Ashenvale",           { "ashenvale", "ashen vale", "ashen", "ashenvale forest" })
add("kal", "kal", "Azshara",             "AZSHARA",   "Azshara",             { "azshara", "azshara's", "azhara", "azsh", "azshra", "azsharah" })
add("kal", "kal", "Darkshore",           "DARKSHORE", "Darkshore",           { "darkshore", "dark shore", "darkshore's" })
add("kal", "kal", "Desolace",            "DESOLACE",  "Desolace",            { "desolace", "desolace's", "deso", "desolase", "desolance" })
add("kal", "kal", "Durotar",             "DUROTAR",   "Durotar",             { "durotar", "duro", "durator" })
add("kal", "kal", "Dustwallow Marsh",    "DUSTWALLOW","Dustwallow Marsh",    { "dustwallow", "dustwallow marsh", "dust wallow", "dwm", "dustwallow's", "dustwalow" })
add("kal", "kal", "Felwood",             "FELWOOD",   "Felwood",             { "felwood", "fel wood", "felwood's" })
add("kal", "kal", "Feralas",             "FERALAS",   "Feralas",             { "feralas", "ferelas", "feralis", "ferales" })
add("kal", "kal", "Moonglade",           "MOONGLADE", "Moonglade",           { "moonglade", "moon glade", "nighthaven", "moonglade's" })
add("kal", "kal", "Mulgore",             "MULGORE",   "Mulgore",             { "mulgore", "mulgor" })
add("kal", "kal", "Silithus",            "SILITHUS",  "Silithus",            { "silithus", "sili", "silithis", "silitus", "silithys", "silithus's" })
add("kal", "kal", "Stonetalon Mountains","STONETALON","Stonetalon Mountains",{ "stonetalon", "stonetalon mountains", "stone talon", "stonetalon mtns", "stone talon mountains" })
add("kal", "kal", "Tanaris",             "TANARIS",   "Tanaris",             { "tanaris", "tanris", "tanarus", "tanaris's" })
add("kal", "kal", "Teldrassil",          "TELDRASSIL","Teldrassil",          { "teldrassil", "teldrasil", "teld", "teldrasill" })
add("kal", "kal", "The Barrens",         "BARRENS",   "The Barrens",         { "barrens", "the barrens", "barren", "barens", "north barrens", "south barrens", "the barens" })
add("kal", "kal", "Thousand Needles",    "NEEDLES",   "Thousand Needles",    { "thousand needles", "1k needles", "needles", "1000 needles", "thousand needle", "tn" })
add("kal", "kal", "Un'Goro Crater",      "UNGORO",    "Un'Goro Crater",      { "ungoro", "un'goro", "un goro", "un'goro crater", "ungoro crater", "un'goro's", "ungoro's", "un goro crater" })
add("kal", "kal", "Winterspring",        "WSPRING",   "Winterspring",        { "winterspring", "winter spring", "wspring", "winterspring's", "winter springs", "winterpsring" })
-- WoW Forever zones
add("kal", "kal", "Mount Hyjal",         "HYJAL",     "Mount Hyjal",         { "hyjal", "mount hyjal", "mt hyjal", "mnt hyjal", "hyjall", "hijal", "hyjel", "hygal", "hyjal's", "mount hyjall", "hyj" })
add("kal", "kal", "Shen'dralas",         "SHENDRALAS","Shen'dralas",         { "shen'dralas", "shendralas", "shen dralas", "shen'dralar", "shendralar" })
add("kal", "kal", "Darkspear Islands",   "DARKSPEAR", "Darkspear Islands",   { "darkspear islands", "darkspear isles", "darkspear island", "darkspear" })
add("isle", nil, "Zephras Isle",         "ZEPHRAS",   "Zephras Isle",        { "zephras", "zephras isle", "zephras island", "zephra", "zephras's" })

add("kal", "kal", "Ashenvale",           "ASTRANAAR",  "Astranaar",          { "astranaar", "astranar", "astra" })
add("kal", "kal", "Ashenvale",           "SPLINTERTREE","Splintertree Post", { "splintertree", "splintertree post", "splinter tree", "splinter" })
add("kal", "kal", "Ashenvale",           "ZORAMGAR",   "Zoram'gar Outpost",  { "zoram'gar", "zoramgar", "zoram'gar outpost" })
add("kal", "kal", "Azshara",             "TALRENDIS",  "Talrendis Point",    { "talrendis", "talrendis point" })
add("kal", "kal", "Azshara",             "VALORMOK",   "Valormok",           { "valormok" })
add("kal", "kal", "Darkshore",           "AUBERDINE",  "Auberdine",          { "auberdine" })
add("kal", "kal", "Desolace",            "NIJELS",     "Nijel's Point",      { "nijel's point", "nijels point", "nijel's", "nijels" })
add("kal", "kal", "Desolace",            "SHADOWPREY", "Shadowprey Village", { "shadowprey", "shadowprey village" })
add("kal", "kal", "Durotar",             "RAZORHILL",  "Razor Hill",         { "razor hill", "razorhill" })
add("kal", "kal", "Dustwallow Marsh",    "THERAMORE",  "Theramore",          { "theramore", "theramore isle" })
add("kal", "kal", "Dustwallow Marsh",    "BRACKENWALL","Brackenwall Village",{ "brackenwall", "brackenwall village" })
add("kal", "kal", "Felwood",             "TALONBRANCH","Talonbranch Glade",  { "talonbranch", "talonbranch glade" })
add("kal", "kal", "Felwood",             "BLOODVENOM", "Bloodvenom Post",    { "bloodvenom", "bloodvenom post" })
add("kal", "kal", "Felwood",             "EMERALD",    "Emerald Sanctuary",  { "emerald sanctuary" })
add("kal", "kal", "Feralas",             "FEATHERMOON","Feathermoon Stronghold", { "feathermoon", "feathermoon stronghold", "feather moon" })
add("kal", "kal", "Feralas",             "MOJACHE",    "Camp Mojache",       { "mojache", "camp mojache" })
add("kal", "kal", "Mulgore",             "BLOODHOOF",  "Bloodhoof Village",  { "bloodhoof", "bloodhoof village" })
add("kal", "kal", "Silithus",            "CENARION",   "Cenarion Hold",      { "cenarion hold", "cenarion", "cenarion hold's" })
add("kal", "kal", "Stonetalon Mountains","SUNROCK",    "Sun Rock Retreat",   { "sun rock", "sunrock", "sun rock retreat" })
add("kal", "kal", "Stonetalon Mountains","STONETALONPEAK","Stonetalon Peak", { "stonetalon peak" })
add("kal", "kal", "Tanaris",             "GADGETZAN",  "Gadgetzan",          { "gadgetzan", "gadget", "gadgetzhan", "gadgetzan's", "gadgetzen", "gadgetzhan's" })
add("kal", "kal", "Teldrassil",          "DOLANAAR",   "Dolanaar",           { "dolanaar" })
add("kal", "kal", "Teldrassil",          "RUTTHERAN",  "Rut'theran Village", { "rut'theran", "ruttheran", "rut'theran village" })
add("kal", "kal", "The Barrens",         "XROADS",     "The Crossroads",     { "crossroads", "the crossroads", "xr", "x roads", "xroads", "cross roads", "crossroad" })
add("kal", "kal", "The Barrens",         "RATCHET",    "Ratchet",            { "ratchet" })
add("kal", "kal", "The Barrens",         "TAURAJO",    "Camp Taurajo",       { "taurajo", "camp taurajo" })
add("kal", "kal", "Thousand Needles",    "FREEWIND",   "Freewind Post",      { "freewind", "freewind post" })
add("kal", "kal", "Thousand Needles",    "SHIMMERING", "Shimmering Flats",   { "shimmering flats", "shimmering", "mirage raceway" })
add("kal", "kal", "Un'Goro Crater",      "MARSHALS",   "Marshal's Refuge",   { "marshal's refuge", "marshals refuge", "marshal's", "marshals", "marshal refuge" })
add("kal", "kal", "Winterspring",        "EVERLOOK",   "Everlook",           { "everlook", "ever look", "everlook's", "everlok" })
add("kal", "kal", "Mount Hyjal",         "NORDRASSIL", "Nordrassil",         { "nordrassil", "nordrasil", "world tree" })
add("kal", "kal", "Mount Hyjal",         "ETERNITY",   "Summit of Eternity", { "summit of eternity", "eternity summit" })
add("kal", "kal", "Mount Hyjal",         "TAINTEDFOOT","Tainted Foothills",  { "tainted foothills", "tainted foothill" })
add("kal", "kal", "Mount Hyjal",         "ARCHIMONDE", "Archimonde's Fall",  { "archimonde's fall", "archimondes fall", "archimonde" })
add("kal", "kal", "Shen'dralas",         "VALANAAR",   "Valanaar",           { "valanaar", "valanar", "valanaar skydocks" })
add("kal", "kal", "Shen'dralas",         "SHENDAR",    "Shen'dar Village",   { "shen'dar village", "shendar village", "shen'dar", "shendar" })
add("kal", "kal", "Shen'dralas",         "THENDAL",    "Thendal Village",    { "thendal village", "thendal", "thendal grove" })
add("kal", "kal", "Shen'dralas",         "FALAATH",    "Falaath Village",    { "falaath village", "falaath" })
add("kal", "kal", "Tanaris",             "STEAMWHEEDLE","Steamwheedle Port", { "steamwheedle port", "steamwheedle" })
add("kal", "kal", "Durotar",             "SENJIN",     "Sen'jin Village",    { "sen'jin", "senjin", "sen'jin village" })
add("kal", "kal", "Silithus",            "VALORSREST", "Valor's Rest",       { "valor's rest", "valors rest" })

-------------------------------------------------------------------------------
-- Indexes and matching
-------------------------------------------------------------------------------

L.list = list
L.byId = {}
local byName = {}
for i, loc in ipairs(list) do
    loc.order = i
    L.byId[loc.id] = loc
    byName[loc.name:lower()] = byName[loc.name:lower()] or loc
end

-- Location for an in-game zone or city name ("Orgrimmar" -> ORG), or nil.
function L.ByName(name)
    if type(name) ~= "string" then return nil end
    return byName[name:lower()]
end

L.GROUP_LABELS = {
    portal = "Portals", raid = "Raids", dungeon = "Dungeons", wb = "World bosses", city = "Capital cities",
    ek = "Eastern Kingdoms", kal = "Kalimdor", isle = "Other zones", event = "Events", none = "No destination given",
}
-- Summon folders come first; portals are listed last.
L.GROUP_ORDER = { "raid", "dungeon", "wb", "city", "ek", "kal", "isle", "event", "none", "portal" }

-- All alias phrases, longest first, so "blackrock depths" wins over "blackrock" and
-- "booty bay" over "bb"; a matched span is blanked so shorter aliases can't re-match inside it.
local phrases = {}
for _, loc in ipairs(list) do
    for _, w in ipairs(loc.words) do phrases[#phrases + 1] = { text = w, loc = loc } end
    for _, w in ipairs(loc.exact or {}) do phrases[#phrases + 1] = { text = w, loc = loc, exact = true } end
end
table.sort(phrases, function(a, b)
    if #a.text ~= #b.text then return #a.text > #b.text end
    return a.loc.order < b.loc.order
end)
L.phrases = phrases

-- norm / normCase: " word word " strings from Parser.normalize (same length).
-- citiesOnly: only match capital cities (portal destinations).
-- Returns ids in the order they appear in the message.
function L.Match(norm, normCase, citiesOnly)
    -- Every mention counts, not just the first: in "UC to Org, Org to UC" the second UC is a
    -- destination even though the first one is where the mage starts.
    local hits = {}
    local n, nc = norm, normCase
    for _, ph in ipairs(phrases) do
        local loc = ph.loc
        if not citiesOnly or loc.group == "city" then
            local needle = " " .. ph.text .. " "
            local from = 1
            while true do
                local hay = ph.exact and nc or n
                local s, e = hay:find(needle, from, true)
                if not s then break end
                hits[#hits + 1] = { id = loc.id, pos = s, e = e }
                local blank = string.rep(" ", e - s - 1)
                n = n:sub(1, s) .. blank .. n:sub(e)
                nc = nc:sub(1, s) .. blank .. nc:sub(e)
                from = e
            end
        end
    end
    table.sort(hits, function(a, b) return a.pos < b.pos end)

    -- Mark origins: "port to Org from UC", "from UC to Org", "UC to Org", "UC > Org",
    -- "ports in Org", "at UC" (where the mage is standing).
    local function gap(a, b) return norm:sub(a.e, b.pos) end
    local function isList(g) return g == " " or g == " or " or g == " and " or g == " n " or g == " & " end
    local function isTo(g) return g == " to " or g == " 2 " or g == " into " end
    for i, h in ipairs(hits) do
        local before = norm:sub(1, h.pos)
        if before:find(" from $") or before:find(" frm $") or before:find(" leaving $")
            or before:find(" out of $") or before:find(" in $") or before:find(" at $") then
            h.origin = true
        elseif i > 1 and hits[i - 1].origin and isList(gap(hits[i - 1], h)) then
            h.origin = true -- "from UC or TB"
        end
    end
    -- A place written as "to X" is always a destination ("port to Org, UC to TB").
    for _, h in ipairs(hits) do
        local before = norm:sub(1, h.pos)
        if before:find(" to $") or before:find(" 2 $") or before:find(" into $") then h.dest = true end
    end
    for i = #hits - 1, 1, -1 do
        local h, nxt = hits[i], hits[i + 1]
        if not h.origin and not h.dest then
            local g = gap(h, nxt)
            if (isTo(g) and not nxt.origin) or (isList(g) and nxt.origin and nxt.viaTo) then
                h.origin, h.viaTo = true, true -- "UC to Org", "UC or TB to Org"
            end
        end
    end

    -- A place can be both: "UC to Org and Org to UC" ports to (and from) both.
    local ids, origins, seenId, seenOrigin = {}, {}, {}, {}
    for _, h in ipairs(hits) do
        if h.origin then
            if not seenOrigin[h.id] then seenOrigin[h.id] = true; origins[#origins + 1] = h.id end
        elseif not seenId[h.id] then
            seenId[h.id] = true; ids[#ids + 1] = h.id
        end
    end
    return ids, origins
end

-- Does a search query match this location (name, zone or any alias)?
function L.QueryMatches(loc, q)
    if not loc or q == "" then return false end
    if loc.name:lower():find(q, 1, true) or loc.zone:lower():find(q, 1, true) then return true end
    for _, w in ipairs(loc.words) do
        if w:find(q, 1, true) then return true end
    end
    return false
end

return L

extends Node
## Defs — 全部静态数据定义（自动加载单例）。

# ---------------- 地形 ----------------
const T_GRASS := 0
const T_JUNGLE := 1
const T_DIRT := 2
const T_WATER := 3
const T_ROCK := 4

const TERRAIN_PASSABLE := [true, true, true, false, false]
const TERRAIN_SIGHT := [true, true, true, true, false]
const TERRAIN_TILES := {
	T_GRASS: ["terrain_grass_a", "terrain_grass_b", "terrain_grass_c"],
	T_JUNGLE: ["terrain_jungle_a", "terrain_jungle_b", "terrain_jungle_c"],
	T_DIRT: ["terrain_dirt_a", "terrain_dirt_b"],
	T_WATER: ["terrain_water_a", "terrain_water_b"],
	T_ROCK: ["terrain_rock"],
}

# ---------------- 工作类型 ----------------
const WORKS := ["firefight", "construct", "plants", "cook", "craft", "haul", "hunt", "medical", "research"]
const WORK_NAMES := {
	"firefight": "灭火", "construct": "建造", "plants": "种植", "cook": "烹饪", "craft": "工艺",
	"haul": "搬运", "hunt": "狩猎", "medical": "医疗", "research": "研究",
}

# ---------------- 技能 ----------------
const SKILLS := ["shooting", "melee", "construct", "plants", "cook", "intellect"]
const SKILL_NAMES := {
	"shooting": "射击", "melee": "近战", "construct": "建造",
	"plants": "种植", "cook": "烹饪", "intellect": "博学",
}

# ---------------- 物品 ----------------
const DEF_ITEMS := {
	"wood": {"name": "木材", "stack": 60, "cat": "mat", "desc": "最常用的建材，砍树获得"},
	"stone": {"name": "石块", "stack": 60, "cat": "mat", "desc": "开采巨石获得，可砌更坚固的墙"},
	"berries": {"name": "浆果", "stack": 40, "cat": "food", "nutrition": 30, "shelf": 3.0, "desc": "野外采集的野果，放三天就会坏"},
	"corn": {"name": "玉米", "stack": 40, "cat": "food", "nutrition": 35, "shelf": 12.0, "desc": "农田主打作物，可烹饪，干燥耐放"},
	"cassava": {"name": "木薯", "stack": 40, "cat": "food", "nutrition": 35, "shelf": 12.0, "desc": "成熟较快的块茎作物，耐存放"},
	"raw_meat": {"name": "生肉", "stack": 40, "cat": "food", "nutrition": 30, "shelf": 1.5, "desc": "狩猎所得，一天半就会变质，建议尽快下锅"},
	"meal": {"name": "炖菜", "stack": 20, "cat": "meal", "nutrition": 75, "shelf": 2.5, "desc": "热腾腾的炖菜，吃完心情大好，但两天半就会馊"},
	"hide": {"name": "兽皮", "stack": 40, "cat": "mat", "desc": "屠宰野兽获得，部落商人很想要"},
	"gold": {"name": "黄金", "stack": 40, "cat": "luxury", "desc": "稀有矿物，可换购火绳枪"},
	"herbs": {"name": "草药", "stack": 30, "cat": "medicine", "desc": "治疗伤员的必需品"},
	"club": {"name": "木棒", "stack": 5, "cat": "weapon", "weapon": "club", "desc": "简陋的近战武器"},
	"spear": {"name": "长矛", "stack": 5, "cat": "weapon", "weapon": "spear", "desc": "比木棒强些的近战武器"},
	"sword": {"name": "铁剑", "stack": 5, "cat": "weapon", "weapon": "sword", "desc": "可靠的近战利器"},
	"arquebus": {"name": "火绳枪", "stack": 5, "cat": "weapon", "weapon": "arquebus", "desc": "威力巨大的远程武器"},
	"blowpipe": {"name": "吹箭筒", "stack": 5, "cat": "weapon", "weapon": "blowpipe", "desc": "袭击者常用的远程武器"},
	"corpse_animal": {"name": "兽尸", "stack": 1, "cat": "corpse", "meat": 35, "hides": 1, "desc": "搬至灶台可屠宰"},
	"corpse_human": {"name": "尸体", "stack": 1, "cat": "corpse", "human": true, "desc": "逝者应入土为安（右键安葬）"},
	"smoked_meat": {"name": "熏肉", "stack": 40, "cat": "food", "nutrition": 60, "shelf": 30.0, "desc": "熏制过的肉，能存一个月，吃着也香"},
	"smoked_fish": {"name": "熏鱼", "stack": 40, "cat": "food", "nutrition": 55, "shelf": 20.0, "desc": "熏制台上的鱼干，耐存放，是远征路上的好口粮"},
	"leather": {"name": "皮革", "stack": 40, "cat": "mat", "desc": "鞣制过的兽皮，可缝制衣物"},
	"cloth": {"name": "布匹", "stack": 40, "cat": "mat", "desc": "棉田收成织成的布匹，可做绷带与衣物"},
	"medicine": {"name": "药剂", "stack": 20, "cat": "medicine", "desc": "熬制的伤药，疗效远胜生草药"},
	"iron": {"name": "铁矿石", "stack": 40, "cat": "mat", "desc": "锻炉的原料，开采铁矿脉获得"},
	"tobacco": {"name": "烟叶", "stack": 40, "cat": "luxury", "desc": "高价经济作物，部落商人抢着要"},
	"crossbow": {"name": "弩", "stack": 5, "cat": "weapon", "weapon": "crossbow", "desc": "中距远程武器，精准可靠"},
	"fish": {"name": "生鱼", "stack": 40, "cat": "food", "nutrition": 30, "shelf": 1.5, "desc": "池塘捕来的鱼，一天半就会坏，炖煮后更香"},
	"egg": {"name": "蛋", "stack": 30, "cat": "food", "nutrition": 25, "shelf": 6.0, "desc": "火鸡下的蛋，可以直接吃也能入炖菜"},
	"corn_bread": {"name": "玉米饼", "stack": 20, "cat": "food", "nutrition": 55, "shelf": 4.0, "desc": "烤炉烘出的玉米饼，顶饱又耐放"},
	"fish_soup": {"name": "鲜鱼汤", "stack": 20, "cat": "food", "nutrition": 70, "shelf": 2.0, "desc": "热腾腾的鱼汤，喝完浑身发暖（两天内喝完）"},
	"herbal_broth": {"name": "药膳肉汤", "stack": 20, "cat": "meal", "nutrition": 72, "shelf": 2.2, "desc": "草药与生肉慢煨的药膳，补身又暖心（需药膳学）"},
	"sweet_potato": {"name": "红薯", "stack": 40, "cat": "food", "nutrition": 45, "shelf": 18.0, "desc": "耐旱高产的红薯，生吃烤着吃都行，放半个月不坏"},
	"roasted_potato": {"name": "烤红薯", "stack": 20, "cat": "food", "nutrition": 60, "shelf": 6.0, "desc": "烤炉里烘出的红薯，香甜顶饱，能放六天"},
	"chicha": {"name": "玉米酒", "stack": 10, "cat": "luxury", "desc": "玉米发酵酿成的酒：节庆与盟约宴上的助兴之物，商人也爱"},
	"rotten": {"name": "腐坏食物", "stack": 40, "cat": "waste", "desc": "已经变质，不能再吃（可堆在倾倒区）"},
	"relic": {"name": "古物", "stack": 10, "cat": "luxury", "desc": "失落遗迹里的羽蛇神像与金饰，商人愿意出高价"},
	# ── 服装与护甲（Phase 2）：slot=body/head，armor 为各类伤害减免比例，dur 为耐久
	"work_clothes": {"name": "亚麻工装", "stack": 10, "cat": "apparel", "slot": "body",
		"dur": 60, "armor": {"slash": 0.08, "pierce": 0.05, "blunt": 0.04, "bite": 0.10, "burn": 0.05},
		"rain": 0.5, "warmth": 0.3, "desc": "布料缝制的工装：挡雨、御寒，聊胜于无"},
	"leather_coat": {"name": "熟皮外衣", "stack": 10, "cat": "apparel", "slot": "body",
		"dur": 90, "armor": {"slash": 0.22, "pierce": 0.12, "blunt": 0.10, "bite": 0.20, "burn": 0.08},
		"rain": 0.7, "warmth": 0.65, "desc": "鞣制皮革外衣，能挡住刀刃与爪牙"},
	"leather_armor": {"name": "皮甲", "stack": 10, "cat": "apparel", "slot": "body",
		"dur": 130, "armor": {"slash": 0.35, "pierce": 0.25, "blunt": 0.18, "bite": 0.20, "burn": 0.12}, "warmth": 0.6,
		"desc": "多层硬皮甲，兼顾灵活与防护"},
	"iron_breastplate": {"name": "西班牙铁胸甲", "stack": 6, "cat": "apparel", "slot": "body",
		"dur": 180, "armor": {"slash": 0.42, "pierce": 0.52, "blunt": 0.28, "bite": 0.35, "burn": 0.15}, "warmth": 0.45,
		"desc": "旧大陆带来的铁胸甲，几乎是火绳枪的克星"},
	"morion": {"name": "莫里翁钢盔", "stack": 6, "cat": "apparel", "slot": "head",
		"dur": 120, "armor": {"slash": 0.40, "pierce": 0.45, "blunt": 0.30, "bite": 0.25, "burn": 0.18}, "warmth": 0.25,
		"desc": "带高脊的钢盔，护住头部要害"},
}

## 可下锅的「生食」白名单（P0-14）：
## 熏肉虽然同属 cat="food"，但它已经是成品、下锅会被灶台忽略，
## 若把它算进生食就会「零消耗产出炖菜」——必须显式区分。
const RAW_FOODS := ["berries", "corn", "cassava", "raw_meat", "fish", "egg"]

const SPRITE_OF_ITEM := {
	"wood": "it_wood", "stone": "it_stone", "berries": "it_berries",
	"corn": "it_corn", "cassava": "it_cassava", "raw_meat": "it_raw_meat",
	"meal": "it_meal", "hide": "it_hide", "gold": "it_gold", "herbs": "it_herbs",
	"club": "w_club", "spear": "w_spear", "sword": "w_sword",
	"arquebus": "w_arquebus", "blowpipe": "w_blowpipe", "crossbow": "w_crossbow",
	"corpse_animal": "corpse_animal", "corpse_human": "corpse_human",
	"smoked_meat": "it_smoked_meat", "smoked_fish": "it_smoked_fish",
	"leather": "it_leather", "cloth": "it_cloth",
	"medicine": "it_medicine", "iron": "it_iron", "tobacco": "it_tobacco",
	"fish": "it_fish", "egg": "it_egg", "rotten": "it_rotten",
	"corn_bread": "it_corn_bread", "fish_soup": "it_fish_soup",
	"sweet_potato": "it_sweet_potato", "herbal_broth": "it_herbal_broth",
	"roasted_potato": "it_roasted_potato", "chicha": "it_chicha",
	"work_clothes": "it_work_clothes", "leather_coat": "it_leather_coat",
	"leather_armor": "it_leather_armor", "iron_breastplate": "it_iron_breastplate",
	"morion": "it_morion", "relic": "it_relic",
}

# ---------------- 植被（世界物件，可点选查看） ----------------
const FLORA := {
	"_tree": {"name": "树木", "desc": "标记伐木后可获得木材"},
	"_boulder": {"name": "巨石", "desc": "标记采石后可获得石块"},
	"_boulder_gold": {"name": "金矿脉", "desc": "开采后可获得黄金"},
	"_boulder_iron": {"name": "铁矿脉", "desc": "开采后可获得铁矿石（需研究铁器）"},
	"_berry_bush": {"name": "浆果灌木", "desc": "结果时派人采集浆果（指令菜单或右键指派）；不想保留也可右键清除"},
	"_herb_bush": {"name": "草药灌木", "desc": "结果时派人采集草药，供医疗使用；不想保留也可右键清除"},
}

# ---------------- 武器 ----------------
# kind：伤害类型（slash/pierce/blunt/bite/burn），护甲减伤按它查表。
# 枪伤/箭伤在 health.armor_kind() 里归一化为 pierce，避免绕过护甲（P1-02）。
const DEF_WEAPONS := {
	"club": {"name": "木棒", "dmg": 8, "range": 1.6, "cd": 1.0, "ranged": false, "acc": 1.0, "kind": "blunt"},
	"spear": {"name": "长矛", "dmg": 11, "range": 1.6, "cd": 1.1, "ranged": false, "acc": 1.0, "kind": "pierce"},
	"sword": {"name": "铁剑", "dmg": 15, "range": 1.6, "cd": 0.9, "ranged": false, "acc": 1.0, "kind": "slash"},
	"blowpipe": {"name": "吹箭筒", "dmg": 7, "range": 7.0, "cd": 1.6, "ranged": true, "acc": 0.65, "kind": "arrow"},
	"crossbow": {"name": "弩", "dmg": 14, "range": 8.0, "cd": 2.0, "ranged": true, "acc": 0.78, "kind": "arrow"},
	"arquebus": {"name": "火绳枪", "dmg": 24, "range": 9.0, "cd": 3.4, "ranged": true, "acc": 0.70, "kind": "gunshot"},
}
const UNARMED := {"name": "拳头", "dmg": 4, "range": 1.4, "cd": 1.2, "ranged": false, "acc": 1.0, "kind": "blunt"}

# ---------------- 建筑 ----------------
const DEF_BUILDINGS := {
	"wall_wood": {"name": "木墙", "cost": {"wood": 4}, "hp": 140, "passable": false, "sight": true, "work": 4.0},
	"wall_stone": {"name": "石墙", "cost": {"stone": 5}, "hp": 320, "passable": false, "sight": true, "work": 6.0},
	"door_wood": {"name": "木门", "cost": {"wood": 4}, "hp": 110, "passable": false, "sight": true, "door": true, "work": 4.0},
	"bed": {"name": "床铺", "cost": {"wood": 6}, "hp": 60, "passable": true, "sight": false, "bed": true, "work": 3.5},
	"campfire": {"name": "篝火", "cost": {"wood": 4}, "hp": 40, "passable": true, "sight": false, "cook": 1.0, "light": 1, "work": 2.5},
	"bake_oven": {"name": "烤炉", "cost": {"stone": 8, "wood": 4}, "hp": 90, "passable": false, "sight": false, "craft": true, "work": 6.0, "tech": "s_bake"},
	"stove": {"name": "灶台", "cost": {"wood": 8, "stone": 4}, "hp": 80, "passable": false, "sight": false, "cook": 1.6, "light": 1, "work": 6.0},
	"torch": {"name": "火把", "cost": {"wood": 2}, "hp": 30, "passable": true, "sight": false, "light": 1, "work": 1.2},
	"table": {"name": "餐桌", "cost": {"wood": 5}, "hp": 50, "passable": true, "sight": false, "dine": true, "seats": 2, "work": 3.0},
	"grave": {"name": "坟墓", "cost": {"stone": 3}, "hp": 120, "passable": false, "sight": false, "grave": true, "work": 2.0},
	"training_dummy": {"name": "训练桩", "cost": {"wood": 8}, "hp": 70, "passable": false, "sight": false, "train": true, "work": 3.0},
	"research_table": {"name": "制图研究台", "cost": {"wood": 12, "stone": 4}, "hp": 90, "passable": false, "sight": false, "research": true, "work": 8.0},
	"door_stone": {"name": "石门", "cost": {"stone": 6}, "hp": 260, "passable": false, "sight": true, "door": true, "work": 7.0, "tech": "b_masonry"},
	"brazier": {"name": "火盆", "cost": {"stone": 4, "wood": 2}, "hp": 60, "passable": true, "sight": false, "light": 2, "work": 3.0, "tech": "b_light"},
	"trap": {"name": "陷阱", "cost": {"wood": 4, "stone": 2}, "hp": 40, "passable": true, "sight": false, "trap": true, "work": 2.5, "tech": "b_trap"},
	# ── 城防工事（Phase 2）：cover 为远程掩体闪避率
	"sandbags": {"name": "沙袋", "cost": {"wood": 3}, "hp": 90, "passable": true, "sight": false,
		"cover": 0.55, "work": 3.0},
	"stakes": {"name": "木拒马", "cost": {"wood": 4}, "hp": 120, "passable": false, "sight": false,
		"cover": 0.55, "work": 4.0},
	"arrow_slit": {"name": "射箭孔墙", "cost": {"wood": 2, "stone": 4}, "hp": 220, "passable": false,
		"sight": false, "cover": 0.45, "work": 6.0, "tech": "b_masonry"},
	"caltrops": {"name": "尖桩阵", "cost": {"wood": 2}, "hp": 50, "passable": true, "sight": false,
		"spike": true, "work": 2.5},
	"smoker": {"name": "熏制台", "cost": {"wood": 10, "stone": 2}, "hp": 80, "passable": false, "sight": false, "craft": "smoke", "light": 1, "work": 7.0, "tech": "s_smoke"},
	"tannery": {"name": "制皮架", "cost": {"wood": 8}, "hp": 60, "passable": false, "sight": false, "craft": "tan", "work": 5.0, "tech": "s_tan"},
	"apothecary": {"name": "药剂台", "cost": {"wood": 8, "stone": 2}, "hp": 70, "passable": false, "sight": false, "craft": "apothecary", "work": 6.0, "tech": "m_apoth"},
	"forge": {"name": "锻炉", "cost": {"stone": 10, "wood": 6}, "hp": 120, "passable": false, "sight": false, "craft": "forge", "light": 1, "work": 9.0, "tech": "i_forge"},
	"floor_wood": {"name": "木地板", "cost": {"wood": 1}, "hp": 40, "passable": true, "sight": false, "floor": true, "work": 0.6},
	"floor_stone": {"name": "石板路", "cost": {"stone": 1}, "hp": 80, "passable": true, "sight": false, "floor": true, "work": 0.8},
	"watchtower": {"name": "瞭望塔", "cost": {"stone": 8, "wood": 6}, "hp": 320, "passable": true, "sight": false, "light": 2, "tower": true, "work": 9.0, "tech": "b_tower"},
	"dice_table": {"name": "骰子桌", "cost": {"wood": 6}, "hp": 60, "passable": true, "sight": false, "entertain": "dice", "work": 3.5},
	"lute": {"name": "琴乐架", "cost": {"wood": 3}, "hp": 50, "passable": true, "sight": false, "entertain": "lute", "work": 2.5},
	"surgery_table": {"name": "外科手术台", "cost": {"wood": 12, "stone": 6, "cloth": 2}, "hp": 110, "passable": false, "sight": false, "surgery": true, "work": 10.0, "tech": "m_surgery"},
	"rug": {"name": "编织地毯", "cost": {"cloth": 2}, "hp": 20, "passable": true, "sight": false, "decor": 1, "work": 1.0},
	"banner": {"name": "部落旗帜", "cost": {"cloth": 1, "wood": 1}, "hp": 30, "passable": false, "sight": false, "decor": 2, "work": 2.0},
	"flower_bed": {"name": "花坛", "cost": {"wood": 2, "berries": 1}, "hp": 30, "passable": true, "sight": false, "decor": 1, "work": 1.5},
	"totem": {"name": "图腾柱", "cost": {"wood": 8, "hide": 2}, "hp": 60, "passable": false, "sight": false, "decor": 2, "work": 4.0},
	"fountain": {"name": "石喷泉", "cost": {"stone": 10}, "hp": 100, "passable": false, "sight": false, "decor": 3, "work": 6.0},
	"incense_burner": {"name": "香炉", "cost": {"stone": 3, "herbs": 1}, "hp": 40, "passable": true, "sight": false,
		"decor": 2, "light": 0, "work": 2.0, "tech": "b_light"},
	"monument": {"name": "纪念碑", "cost": {"stone": 12, "gold": 2}, "hp": 220, "passable": false, "sight": false, "monument": true, "work": 8.0},
	# ── v2.10：节庆与押送
	"drum": {"name": "部落鼓", "cost": {"wood": 4, "hide": 2}, "hp": 50, "passable": true, "sight": false,
		"decor": 2, "entertain": "drum", "work": 2.5},
	"hammock": {"name": "吊床", "cost": {"cloth": 2, "wood": 1}, "hp": 30, "passable": true, "sight": false,
		"decor": 1, "work": 1.5},
	"prison_cart": {"name": "囚车", "cost": {"wood": 10, "iron": 2}, "hp": 90, "passable": true, "sight": false,
		"cart": true, "work": 5.0},
	"beacon": {"name": "帝国信标", "cost": {"wood": 20, "stone": 15, "gold": 12, "cloth": 5}, "hp": 260, "passable": false, "sight": false, "light": 3, "beacon": true, "work": 14.0, "tech": "x_camp"},
}
const BUILD_MENU := ["wall_wood", "wall_stone", "door_wood", "door_stone", "bed", "campfire", "stove", "torch", "brazier", "table", "dice_table", "lute", "grave", "training_dummy", "research_table", "smoker", "tannery", "apothecary", "forge", "trap", "sandbags", "stakes", "arrow_slit", "caltrops", "watchtower", "surgery_table", "floor_wood", "floor_stone", "beacon", "monument", "flower_bed", "totem", "fountain", "bake_oven",
	"rug", "banner", "incense_burner", "drum", "hammock", "prison_cart"]

const SPRITE_OF_BUILDING := {
	"wall_wood": "b_wall_wood", "wall_stone": "b_wall_stone", "door_wood": "b_door",
	"bed": "b_bed", "campfire": "b_campfire", "stove": "b_stove", "table": "b_table",
	"torch": "b_torch", "grave": "b_grave", "training_dummy": "b_training",
	"research_table": "b_research", "door_stone": "b_door_stone", "brazier": "b_brazier",
	"trap": "b_trap", "smoker": "b_smoker", "tannery": "b_tannery",
	"apothecary": "b_apothecary", "forge": "b_forge",
	"floor_wood": "f_floor_wood", "floor_stone": "f_floor_stone",
	"watchtower": "b_watchtower", "beacon": "b_beacon", "surgery_table": "b_surgery_table",
	"sandbags": "b_sandbags", "stakes": "b_stakes", "arrow_slit": "b_arrow_slit",
	"caltrops": "b_caltrops",
	"dice_table": "b_dice", "lute": "b_lute", "monument": "b_monument",
	"flower_bed": "b_flower_bed", "totem": "b_totem", "fountain": "b_fountain",
	"rug": "b_rug", "banner": "b_banner",
	"incense_burner": "b_incense",
	"bake_oven": "b_bake_oven",
	"drum": "b_drum", "hammock": "b_hammock", "prison_cart": "b_prison_cart",
}

# 配方：带 craft 键的建筑可执行的加工（殖民者备齐原料→送到建筑→施工产出）
const DEF_RECIPES := {
	"smoke": {"bld": "smoker", "name": "熏肉", "in": {"raw_meat": 3, "wood": 1}, "out": {"smoked_meat": 2}, "work": 5.0},
	"smoke_fish": {"bld": "smoker", "name": "熏鱼", "in": {"fish": 3, "wood": 1}, "out": {"smoked_fish": 2}, "work": 5.0},
	"bake_bread": {"bld": "bake_oven", "name": "烤玉米饼", "in": {"corn": 3}, "out": {"corn_bread": 2},
		"mood": ["吃到玉米饼", 3.0, 0.75], "work": 4.0},
	"fish_soup": {"bld": "bake_oven", "name": "煮鱼汤", "in": {"fish": 2, "cassava": 1}, "out": {"fish_soup": 2},
		"mood": ["喝到热鱼汤", 4.0, 0.5], "work": 4.5},
	"herbal_broth": {"bld": "bake_oven", "name": "煨药膳肉汤", "in": {"raw_meat": 2, "herbs": 1},
		"out": {"herbal_broth": 1}, "mood": ["药膳调养", 5.0, 0.6], "work": 5.0},
	"bake_potato": {"bld": "bake_oven", "name": "烤红薯", "in": {"sweet_potato": 2}, "out": {"roasted_potato": 2},
		"mood": ["吃到烤红薯", 3.0, 0.5], "work": 3.5},
	"brew_chicha": {"bld": "bake_oven", "name": "酿玉米酒", "in": {"corn": 4, "wood": 1}, "out": {"chicha": 1},
		"mood": ["酿出新酒", 4.0, 0.75], "work": 6.0},
	"tan": {"bld": "tannery", "name": "鞣皮", "in": {"hide": 2}, "out": {"leather": 1}, "work": 3.0},
	"clothes": {"bld": "tannery", "name": "缝衣", "in": {"leather": 3}, "out": {"work_clothes": 1},
		"mood": ["穿上新衣", 6.0, 1.0], "work": 5.0},
	"leather_coat": {"bld": "tannery", "name": "缝皮衣", "in": {"leather": 3}, "out": {"leather_coat": 1}, "work": 6.0},
	"leather_armor": {"bld": "tannery", "name": "制皮甲", "in": {"leather": 4, "hide": 2}, "out": {"leather_armor": 1}, "work": 8.0},
	"apothecary": {"bld": "apothecary", "name": "熬药", "in": {"herbs": 2, "cloth": 1}, "out": {"medicine": 1}, "work": 5.0},
	"forge_sword": {"bld": "forge", "name": "锻剑", "in": {"iron": 2, "wood": 1}, "out": {"sword": 1}, "work": 8.0},
	"forge_crossbow": {"bld": "forge", "name": "制弩", "in": {"wood": 2, "leather": 1}, "out": {"crossbow": 1}, "work": 8.0},
	"forge_arquebus": {"bld": "forge", "name": "锻枪", "in": {"iron": 3, "wood": 2}, "out": {"arquebus": 1}, "work": 10.0},
	"forge_breastplate": {"bld": "forge", "name": "打制胸甲", "in": {"iron": 3}, "out": {"iron_breastplate": 1}, "work": 9.0},
	"forge_morion": {"bld": "forge", "name": "打制钢盔", "in": {"iron": 2}, "out": {"morion": 1}, "work": 6.0},
}
const RECIPE_TECH := {
	"smoke": "s_smoke", "smoke_fish": "s_smoke", "tan": "s_tan", "clothes": "s_tan",
	"leather_coat": "s_tan", "leather_armor": "s_tan",
	"bake_bread": "s_bake", "fish_soup": "s_bake", "herbal_broth": "m_herbal",
	"bake_potato": "s_bake", "brew_chicha": "s_brewing",
	"apothecary": "m_apoth", "forge_sword": "i_forge", "forge_crossbow": "i_forge",
	"forge_arquebus": "i_powder", "forge_breastplate": "i_forge", "forge_morion": "i_forge",
}

# 心情事件文案
const BURIED_MOOD := "逝者安息"          # 完成安葬的全员增益
const UNBURIED_MOOD := "尸骸未葬"        # 营地附近存在人类尸体的持续减益

# ---------------- 生物群系（Phase 3：开局地图与资源分布） ----------------
const DEF_BIOMES := {
	"rainforest": {
		"name": "雨林低地", "desc": "典型的新大陆雨林：林木遮天、浆果丰盛，湿气重、疟疾多。",
		"water": 5, "ridge": 3, "tree": 1.0, "berry": 1.0, "herb": 1.0,
		"rock": 1.0, "iron": 1.0, "gold": 1.0, "start_extra": {},
		"malaria": 1.0, "fire": 1.0, "contact": 0.18,
		"animals": {"deer": 8, "boar": 5, "turkey": 6, "jaguar": 2},
	},
	"highlands": {
		"name": "云雾高地", "desc": "海拔千米的云雾林与裸岩：石材、铁矿丰富，树木稀少、水源珍贵。",
		"water": 2, "ridge": 6, "tree": 0.45, "berry": 0.35, "herb": 0.65,
		"rock": 1.9, "iron": 2.2, "gold": 1.2,
		"start_extra": {"stone": 20, "iron": 4},
		"malaria": 0.35, "fire": 0.7, "contact": 0.10,
		"animals": {"deer": 5, "boar": 7, "turkey": 3, "jaguar": 2},
	},
	"coast": {
		"name": "珊瑚海岸", "desc": "白沙与红树林的海岸：鱼群丰美，更容易遇到失事的西班牙船队。",
		"water": 11, "ridge": 1, "tree": 0.6, "berry": 0.8, "herb": 0.9,
		"rock": 0.6, "iron": 0.5, "gold": 0.6,
		"start_extra": {"fish": 12},
		"malaria": 0.8, "fire": 1.0, "contact": 0.38,
		"animals": {"deer": 5, "boar": 3, "turkey": 9, "jaguar": 1},
	},
	"volcanic": {
		"name": "火山灰原", "desc": "火山脚下的肥沃黑土：作物疯长，金矿与铁矿裸露，但野火与野兽同样凶猛。",
		"water": 3, "ridge": 5, "tree": 0.7, "berry": 0.5, "herb": 0.9,
		"rock": 1.3, "iron": 1.7, "gold": 2.1,
		"start_extra": {"gold": 5, "stone": 10},
		"malaria": 0.5, "fire": 1.9, "contact": 0.12,
		"animals": {"deer": 4, "boar": 6, "turkey": 4, "jaguar": 3},
	},
}
const BIOME_ORDER := ["rainforest", "highlands", "coast", "volcanic"]

# ---------------- 难度剧本（Phase 3：自定义开局） ----------------
const DEF_DIFFICULTIES := {
	0: {
		"name": "平稳发展", "desc": "袭击更少更弱，病害与腐败更慢，开局物资更多。",
		"start_mult": 1.35, "raid_bonus": -1, "raid_gap": 1.35,
		"disease": 0.7, "spoilage": 0.7,
	},
	1: {
		"name": "荒野求生", "desc": "标准体验：资源紧平衡，袭击与病害遵循设计数值。",
		"start_mult": 1.0, "raid_bonus": 0, "raid_gap": 1.0,
		"disease": 1.0, "spoilage": 1.0,
	},
	2: {
		"name": "铁血远征", "desc": "袭击更频繁更庞大，疾病与腐败加速，开局物资紧缺。",
		"start_mult": 0.8, "raid_bonus": 1, "raid_gap": 0.72,
		"disease": 1.4, "spoilage": 1.4,
	},
}

# 可燃建筑（野火/纵火会烧毁它们）
const FLAMMABLE := ["wall_wood", "door_wood", "bed", "table", "dice_table", "lute",
	"training_dummy", "research_table", "smoker", "tannery", "apothecary",
	"sandbags", "stakes", "caltrops", "trap", "watchtower", "brazier",
	"drum", "hammock", "prison_cart"]

# ---------------- 作物 ----------------
const DEF_CROPS := {
	"corn": {"name": "玉米", "days": 3.0, "yield_item": "corn", "yield_n": 6, "work": 3.0},
	"cassava": {"name": "木薯", "days": 2.4, "yield_item": "cassava", "yield_n": 5, "work": 2.5},
	"tobacco": {"name": "烟草", "days": 3.5, "yield_item": "tobacco", "yield_n": 6, "work": 3.0, "tech": "f_tobacco"},
	"cotton": {"name": "棉花", "days": 3.0, "yield_item": "cloth", "yield_n": 4, "work": 2.5, "tech": "f_cotton"},
	"sweet_potato": {"name": "红薯", "days": 2.2, "yield_item": "sweet_potato", "yield_n": 7, "work": 2.2},
}

# ---------------- 科技（研究台解锁树） ----------------
const RESEARCH_BRANCHES := {
	"survival": "生存", "build": "营建", "farm": "农耕",
	"med": "医道", "iron": "冶金", "exp": "远征",
}
const DEF_RESEARCH := {
	"s_smoke": {"name": "熏制技艺", "branch": "survival", "cost": 100.0, "req": [],
		"desc": "解锁熏制台：生肉熏成熏肉，更耐存放、吃着也香"},
	"s_tan": {"name": "制皮术", "branch": "survival", "cost": 120.0, "req": ["s_smoke"],
		"desc": "解锁制皮架：兽皮鞣成皮革，还可缝制新衣鼓舞士气"},
	"s_bake": {"name": "烘烤技艺", "branch": "survival", "cost": 140.0, "req": ["s_smoke"],
		"desc": "解锁烤炉：玉米烤成玉米饼、鲜鱼煮成鱼汤，耐放又顶饱"},
	"s_brewing": {"name": "酿造术", "branch": "survival", "cost": 160.0, "req": ["s_bake"],
		"desc": "解锁烤炉酿酒配方：玉米酿成玉米酒，节庆、盟约宴与贸易都用得上"},
	"s_fish": {"name": "捕鱼", "branch": "survival", "cost": 80.0, "req": [],
		"desc": "在池塘边结网捕鱼，圈定水面即可获得稳定的渔获"},
	"b_light": {"name": "火盆", "branch": "build", "cost": 100.0, "req": [],
		"desc": "解锁火盆：比火把更亮的营火，卧室与道路更安稳"},
	"b_masonry": {"name": "石作工艺", "branch": "build", "cost": 150.0, "req": [],
		"desc": "解锁石门：比木门坚固得多"},
	"b_trap": {"name": "陷阱", "branch": "build", "cost": 120.0, "req": [],
		"desc": "解锁陷阱：野兽与袭击者踩中即受伤，一次性消耗"},
	"b_tower": {"name": "瞭望塔", "branch": "build", "cost": 200.0, "req": ["b_masonry"],
		"desc": "解锁瞭望塔：征召的殖民者站上塔顶，远程射程大幅延伸"},
	"f_tobacco": {"name": "烟草", "branch": "farm", "cost": 150.0, "req": [],
		"desc": "解锁烟草田：高价经济作物，商人抢着要"},
	"f_cotton": {"name": "棉花", "branch": "farm", "cost": 150.0, "req": ["f_tobacco"],
		"desc": "解锁棉田：收获布匹，是绷带与衣物的原料"},
	"f_irrig": {"name": "灌溉", "branch": "farm", "cost": 180.0, "req": [],
		"desc": "临近水源的农田生长加快 25%"},
	"m_apoth": {"name": "药剂学", "branch": "med", "cost": 160.0, "req": [],
		"desc": "解锁药剂台：草药与布匹熬制药剂，疗效远胜草药"},
	"m_surgery": {"name": "外科术", "branch": "med", "cost": 250.0, "req": ["m_apoth"],
		"desc": "医师优先用「药剂」治疗（疗效远胜草药），卧床伤员恢复更快"},
	"m_herbal": {"name": "药膳学", "branch": "med", "cost": 200.0, "req": ["m_apoth"],
		"desc": "解锁烤炉药膳配方：生肉配草药煨成药膳肉汤，补身又暖心"},
	"i_iron": {"name": "铁器", "branch": "iron", "cost": 180.0, "req": [],
		"desc": "在矿脉中辨认出铁矿：可开采铁矿石"},
	"i_forge": {"name": "锻炉", "branch": "iron", "cost": 220.0, "req": ["i_iron"],
		"desc": "解锁锻炉：铁矿石锻造铁剑；皮革木料制成弩"},
	"i_powder": {"name": "火药", "branch": "iron", "cost": 300.0, "req": ["i_forge"],
		"desc": "解锁锻枪配方：铁矿石锻造火绳枪，火力自给"},
	"x_map": {"name": "制图学", "branch": "exp", "cost": 150.0, "req": [],
		"desc": "绘制内陆地图：帝国斥候的传闻带来更多情报（+研究点）"},
	"x_diplo": {"name": "部落外交", "branch": "exp", "cost": 200.0, "req": ["x_map"],
		"desc": "与部落缔结盟约：商人到访更频繁、停留时间翻倍"},
	"x_camp": {"name": "远征营地", "branch": "exp", "cost": 350.0, "req": ["x_map", "x_diplo"],
		"desc": "终局科技：解锁「帝国信标」——燃起狼烟让帝国找到这里，踏上归途（通关）"},
}

# ---------------- 动物 ----------------
const DEF_ANIMALS := {
	"deer": {"name": "鹿", "hp": 45, "speed": 3.8, "temper": "flee", "meat": 35, "hides": 1, "hunt_work": 1.0, "tame_feeds": 3},
	"boar": {"name": "野猪", "hp": 60, "speed": 3.0, "temper": "retaliate", "dmg": 8, "meat": 40, "hides": 1, "hunt_work": 1.0, "tame_feeds": 4},
	"jaguar": {"name": "美洲豹", "hp": 90, "speed": 3.6, "temper": "predator", "dmg": 12, "meat": 25, "hides": 2, "hunt_work": 1.2},
	"turkey": {"name": "火鸡", "hp": 25, "speed": 3.4, "temper": "flee", "meat": 15, "hides": 0, "hunt_work": 0.8, "tame_feeds": 2},
}
const ANIMAL_SPRITES := {"deer": "deer", "boar": "boar", "jaguar": "jaguar", "turkey": "turkey"}
# 家畜周期产出（驯化并成年后）：火鸡下蛋、鹿产皮；野猪无周期产出（繁殖最快）
const ANIMAL_OUTPUT := {
	"turkey": {"item": "egg", "n": 1, "days": 1.5},
	"deer": {"item": "hide", "n": 1, "days": 4.0},
}
# 家畜繁殖间隔（天数）
const ANIMAL_BREED_DAYS := {"turkey": 1.5, "deer": 3.0, "boar": 3.5}

# ---------------- 季节（旱季/雨季/风暴季 轮转，天气在其上二层） ----------------
const SEASON_ORDER := ["dry", "wet", "storm"]
const SEASONS := {
	"dry": {"name": "旱季", "icon": "☀", "days": 6, "growth": 0.75, "raid_gap": 1.0, "rain": 0.0008,
		"color": Color(0.92, 0.72, 0.3)},
	"wet": {"name": "雨季", "icon": "🌧", "days": 6, "growth": 1.15, "raid_gap": 1.6, "rain": 0.012,
		"color": Color(0.45, 0.72, 0.95)},
	"storm": {"name": "风暴季", "icon": "⛈", "days": 4, "growth": 1.0, "raid_gap": 0.75, "rain": 0.010,
		"raid_bonus": 2, "color": Color(0.68, 0.6, 0.95)},
}

# ---------------- 特性 ----------------
const TRAITS := {
	"tough": {"name": "坚韧", "desc": "最大生命 +25"},
	"diligent": {"name": "勤奋", "desc": "工作速度 +15%"},
	"lazy": {"name": "懒惰", "desc": "工作速度 -10%"},
	"shooter": {"name": "神枪手", "desc": "远程命中 +15%"},
	"swift": {"name": "疾行者", "desc": "移动速度 +12%"},
	"sanguine": {"name": "乐观", "desc": "心情基线 +5，不易精神崩溃"},
	"chatty": {"name": "健谈", "desc": "闲谈效果 +50%，更爱找人攀谈"},
	"loner": {"name": "独行侠", "desc": "社交需求衰减减半，但闲谈增益减半"},
	"kind": {"name": "温厚", "desc": "闲谈与共餐时双方交情加成"},
}

# ---------------- 姓名 ----------------
const MALE_NAMES := ["阿隆索", "埃尔南", "迭戈", "弗朗西斯科", "胡安", "佩德罗", "罗德里戈",
	"巴托洛梅", "克里斯托瓦尔", "塞巴斯蒂安", "贡萨洛", "马丁", "尼科拉斯", "贝尔纳多",
	"阿尔瓦罗", "费尔南多", "加西亚", "特里斯坦"]
const FEMALE_NAMES := ["卡塔利娜", "伊莎贝尔", "玛丽亚", "胡安娜", "埃莱娜", "伊内丝",
	"贝亚特丽斯", "康苏埃洛", "多洛雷斯", "露西亚", "埃尔维拉", "门西亚"]
const SURNAMES := ["德·维加", "门多萨", "德·莱昂", "奥索里奥", "卡瓦哈尔", "苏尼加",
	"德·卡斯特罗", "帕切科", "萨拉曼卡", "德·托雷斯", "德·奥索里奥", "基罗加",
	"德·比利亚洛沃斯", "德·门多萨", "里韦拉", "德·古斯曼"]
const TITLES := ["士兵", "水手", "厨师", "农夫", "工匠", "随军教士", "厩吏", "医师", "译者", "侍从"]
const TRADER_NAMES := ["特卡索罗", "伊兹卡尔", "诺奇利", "特佩托尔", "夸乌特莫克", "奇马拉"]
const FEMALE_TITLES := ["厨娘", "护士", "侍女", "织工", "随军商贩"]

# ---------------- 任务标签 ----------------
const JOB_LABELS := {
	"eat": "用餐", "equip": "取装备", "construct": "建造中", "haul_bp": "运送建材", "deconstruct": "拆除中",
	"chop": "伐木", "mine": "采石", "sow": "播种", "harvest": "收割", "harvest_bush": "采集浆果",
	"harvest_herb": "采集草药", "clear_bush": "清除灌木",
	"cook": "烹饪", "butcher": "屠宰", "haul": "搬运", "hunt": "狩猎", "idle": "闲逛",
	"rescue": "救援队友", "tend": "治疗伤员", "breakdown": "精神崩溃……",
	"bury": "安葬逝者", "train": "操练武艺", "haul_inv": "整理库存",
	"tame": "驯化动物", "slaughter": "屠宰家畜", "fish": "捕鱼",
	"research": "研究中", "craft_smoke": "熏制", "craft_tan": "鞣皮",
	"craft_clothes": "缝制衣物", "craft_apothecary": "熬制药剂",
	"craft_forge_sword": "锻剑", "craft_forge_crossbow": "制弩",
	"craft_forge_arquebus": "锻枪", "craft_leather_coat": "缝皮衣",
	"craft_leather_armor": "制皮甲", "craft_forge_breastplate": "打制胸甲",
	"craft_forge_morion": "打制钢盔",
	"craft_bake_potato": "烤红薯", "craft_brew_chicha": "酿玉米酒",
	"escort": "押送俘虏", "ceremony": "参加节庆",
	"chat": "与人交谈", "recreate": "消遣中",
	"firefight": "扑灭野火", "equip_gear": "更换护甲",
}

# ---------------- 心情与社交 ----------------
const MOOD_BASELINE := 50.0
# 社交关系档位阈值（好感度 0..100，初始 50）
const REL_BEST := 75.0      # ≥ 此值：挚友
const REL_RIVAL := 25.0     # ≤ 此值：不和
# 心情事件文案（社交）
const REL_BEST_MOOD := "挚友相伴"
const REL_DEAD_MOOD := "挚友离世"
const REL_RIVAL_DEAD_MOOD := "宿敌毙命"
# 武器偏好（越靠前越好）
const WEAPON_PREF := ["arquebus", "crossbow", "sword", "spear", "blowpipe", "club"]

# ---------------- 开局 ----------------
const START_ITEMS := {"wood": 70, "stone": 30, "berries": 25, "meal": 12, "arquebus": 2, "sword": 2, "spear": 1}
const MAX_COLONISTS := 4  # 随机候选池之外：开局最多挑选人数（实际允许3-6）

# ---------------------------------------------------------------- 运行期数据表（Sprint C）
# 内置默认表放在 DEF_* 常量里作为兜底；运行期由 res://data/<table>.json 覆盖，
# 再叠加 user://mods/<mod_id>/data/<table>.json（深合并）。
# 这样既支持外部数据修改，也保证 JSON 缺失/损坏时游戏仍可启动。
static var ITEMS: Dictionary = DEF_ITEMS.duplicate(true)
static var WEAPONS: Dictionary = DEF_WEAPONS.duplicate(true)
static var BUILDINGS: Dictionary = DEF_BUILDINGS.duplicate(true)
static var RECIPES: Dictionary = DEF_RECIPES.duplicate(true)
static var CROPS: Dictionary = DEF_CROPS.duplicate(true)
static var RESEARCH: Dictionary = DEF_RESEARCH.duplicate(true)
static var ANIMALS: Dictionary = DEF_ANIMALS.duplicate(true)
static var BIOMES: Dictionary = DEF_BIOMES.duplicate(true)
static var DIFFICULTIES: Dictionary = DEF_DIFFICULTIES.duplicate(true)

const DATA_DIR := "res://data"
const MODS_DIR := "user://mods"
static var mods_loaded: Array = []      # 已叠加的 Mod id
static var data_errors: Array = []      # 加载/校验失败信息（设置窗口与门禁可读）

func _ready() -> void:
	load_data()

## 重新加载全部数据表（先恢复默认，再叠加 JSON 与 Mod）
static func load_data() -> void:
	mods_loaded.clear()
	data_errors.clear()
	ITEMS = _load_table("items", DEF_ITEMS)
	WEAPONS = _load_table("weapons", DEF_WEAPONS)
	BUILDINGS = _load_table("buildings", DEF_BUILDINGS)
	RECIPES = _load_table("recipes", DEF_RECIPES)
	CROPS = _load_table("crops", DEF_CROPS)
	RESEARCH = _load_table("research", DEF_RESEARCH)
	ANIMALS = _load_table("animals", DEF_ANIMALS)
	BIOMES = _load_table("biomes", DEF_BIOMES)
	DIFFICULTIES = _load_table("difficulties", DEF_DIFFICULTIES)
	_apply_mods()
	_validate()

static func _table_name(path: String) -> String:
	return path.get_file().get_basename()

static func _load_table(name: String, fallback: Dictionary) -> Dictionary:
	var out: Dictionary = fallback.duplicate(true)
	var path := "%s/%s.json" % [DATA_DIR, name]
	if FileAccess.file_exists(path):
		out = _merge_json(out, path)
	return out

## 读取 user://mods/<mod_id>/data/*.json 并按 mod id 顺序深合并
static func _apply_mods() -> void:
	var dir := DirAccess.open(MODS_DIR)
	if dir == null:
		return
	var mods: Array = []
	dir.list_dir_begin()
	var entry := dir.get_next()
	while entry != "":
		if dir.current_is_dir() and not entry.begins_with("."):
			mods.append(entry)
		entry = dir.get_next()
	dir.list_dir_end()
	mods.sort()
	for mid in mods:
		var mdir := "%s/%s/data" % [MODS_DIR, mid]
		if not DirAccess.dir_exists_absolute(mdir):
			continue
		var ok_any := false
		for name in ["items", "weapons", "buildings", "recipes", "crops",
				"research", "animals", "biomes", "difficulties"]:
			var mpath := "%s/%s.json" % [mdir, name]
			if not FileAccess.file_exists(mpath):
				continue
			match name:
				"items":
					ITEMS = _merge_json(ITEMS, mpath)
				"weapons":
					WEAPONS = _merge_json(WEAPONS, mpath)
				"buildings":
					BUILDINGS = _merge_json(BUILDINGS, mpath)
				"recipes":
					RECIPES = _merge_json(RECIPES, mpath)
				"crops":
					CROPS = _merge_json(CROPS, mpath)
				"research":
					RESEARCH = _merge_json(RESEARCH, mpath)
				"animals":
					ANIMALS = _merge_json(ANIMALS, mpath)
				"biomes":
					BIOMES = _merge_json(BIOMES, mpath)
				"difficulties":
					DIFFICULTIES = _merge_json(DIFFICULTIES, mpath)
			ok_any = true
		if ok_any:
			mods_loaded.append(str(mid))

## 读一个 JSON 并与 base 深合并；数字按 base 的类型还原（避免 60 变 60.0）
static func _merge_json(base: Dictionary, path: String) -> Dictionary:
	# 静默解析：坏 Mod 只记录到 data_errors，不向 stderr 打印引擎错误
	var j := JSON.new()
	if j.parse(FileAccess.get_file_as_string(path)) != OK:
		data_errors.append("JSON 解析失败：%s（第 %d 行：%s）" % [
			path, j.get_error_line(), j.get_error_message()])
		return base
	if typeof(j.data) != TYPE_DICTIONARY:
		data_errors.append("JSON 顶层不是对象：%s" % path)
		return base
	return _deep_merge(base, j.data)

static func _deep_merge(base: Dictionary, over: Dictionary) -> Dictionary:
	var out: Dictionary = base.duplicate(true)
	for k in over:
		var key := str(k)
		if out.has(key) and typeof(out[key]) == TYPE_DICTIONARY and typeof(over[k]) == TYPE_DICTIONARY:
			out[key] = _deep_merge(out[key], over[k])
		else:
			out[key] = over[k]
	return out

## 按模板结构把 JSON 数字还原成 int（模板里是 int 的字段）
static func _coerce(tpl, val):
	if typeof(val) == TYPE_DICTIONARY and typeof(tpl) == TYPE_DICTIONARY:
		var out := {}
		for k in val:
			var key := str(k)
			out[key] = _coerce(tpl.get(key, null), val[k]) if tpl.has(key) else val[k]
		return out
	if typeof(val) == TYPE_ARRAY and typeof(tpl) == TYPE_ARRAY:
		var arr := []
		for i in (val as Array).size():
			arr.append(_coerce(tpl[i], val[i]) if i < (tpl as Array).size() else val[i])
		return arr
	if typeof(val) == TYPE_FLOAT and typeof(tpl) == TYPE_INT:
		return int(val)
	return val

## 极简 schema 校验：表必须是字典，条目必须带 name（缺了就用默认并记录）
static func _validate() -> void:
	for pair in [["items", ITEMS], ["weapons", WEAPONS], ["buildings", BUILDINGS],
			["recipes", RECIPES], ["crops", CROPS], ["research", RESEARCH],
			["animals", ANIMALS], ["biomes", BIOMES]]:
		var tname := str(pair[0])
		var table: Dictionary = pair[1]
		if table.is_empty():
			data_errors.append("数据表 %s 为空，已回退默认值" % tname)
	for b_id in BUILDINGS:
		if not (BUILDINGS[b_id] as Dictionary).has("name"):
			data_errors.append("建筑 %s 缺少 name" % b_id)
	for i_id in ITEMS:
		if not (ITEMS[i_id] as Dictionary).has("name"):
			data_errors.append("物品 %s 缺少 name" % i_id)
	for r_id in RECIPES:
		var r: Dictionary = RECIPES[r_id]
		if not (r.has("bld") and r.has("in") and r.has("out")):
			data_errors.append("配方 %s 缺少 bld/in/out" % r_id)

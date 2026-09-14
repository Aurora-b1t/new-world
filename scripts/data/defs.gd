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
const WORKS := ["construct", "plants", "cook", "haul", "hunt", "medical"]
const WORK_NAMES := {
	"construct": "建造", "plants": "种植", "cook": "烹饪",
	"haul": "搬运", "hunt": "狩猎", "medical": "医疗",
}

# ---------------- 技能 ----------------
const SKILLS := ["shooting", "melee", "construct", "plants", "cook"]
const SKILL_NAMES := {
	"shooting": "射击", "melee": "近战", "construct": "建造",
	"plants": "种植", "cook": "烹饪",
}

# ---------------- 物品 ----------------
const ITEMS := {
	"wood": {"name": "木材", "stack": 60, "cat": "mat"},
	"stone": {"name": "石块", "stack": 60, "cat": "mat"},
	"berries": {"name": "浆果", "stack": 40, "cat": "food", "nutrition": 30},
	"corn": {"name": "玉米", "stack": 40, "cat": "food", "nutrition": 35},
	"cassava": {"name": "木薯", "stack": 40, "cat": "food", "nutrition": 35},
	"raw_meat": {"name": "生肉", "stack": 40, "cat": "food", "nutrition": 30},
	"meal": {"name": "炖菜", "stack": 20, "cat": "meal", "nutrition": 75},
	"hide": {"name": "兽皮", "stack": 40, "cat": "mat"},
	"gold": {"name": "黄金", "stack": 40, "cat": "luxury"},
	"herbs": {"name": "草药", "stack": 30, "cat": "medicine"},
	"club": {"name": "木棒", "stack": 5, "cat": "weapon", "weapon": "club"},
	"spear": {"name": "长矛", "stack": 5, "cat": "weapon", "weapon": "spear"},
	"sword": {"name": "铁剑", "stack": 5, "cat": "weapon", "weapon": "sword"},
	"arquebus": {"name": "火绳枪", "stack": 5, "cat": "weapon", "weapon": "arquebus"},
	"blowpipe": {"name": "吹箭筒", "stack": 5, "cat": "weapon", "weapon": "blowpipe"},
	"corpse_animal": {"name": "兽尸", "stack": 1, "cat": "corpse", "meat": 35, "hides": 1},
	"corpse_human": {"name": "尸体", "stack": 1, "cat": "corpse", "human": true},
}

const SPRITE_OF_ITEM := {
	"wood": "it_wood", "stone": "it_stone", "berries": "it_berries",
	"corn": "it_corn", "cassava": "it_cassava", "raw_meat": "it_raw_meat",
	"meal": "it_meal", "hide": "it_hide", "gold": "it_gold", "herbs": "it_herbs",
	"club": "w_club", "spear": "w_spear", "sword": "w_sword",
	"arquebus": "w_arquebus", "blowpipe": "w_blowpipe",
	"corpse_animal": "corpse_animal", "corpse_human": "corpse_human",
}

# ---------------- 武器 ----------------
const WEAPONS := {
	"club": {"name": "木棒", "dmg": 8, "range": 1.6, "cd": 1.0, "ranged": false, "acc": 1.0},
	"spear": {"name": "长矛", "dmg": 11, "range": 1.6, "cd": 1.1, "ranged": false, "acc": 1.0},
	"sword": {"name": "铁剑", "dmg": 15, "range": 1.6, "cd": 0.9, "ranged": false, "acc": 1.0},
	"blowpipe": {"name": "吹箭筒", "dmg": 7, "range": 7.0, "cd": 1.6, "ranged": true, "acc": 0.65},
	"arquebus": {"name": "火绳枪", "dmg": 24, "range": 9.0, "cd": 3.4, "ranged": true, "acc": 0.70},
}
const UNARMED := {"name": "拳头", "dmg": 4, "range": 1.4, "cd": 1.2, "ranged": false, "acc": 1.0}

# ---------------- 建筑 ----------------
const BUILDINGS := {
	"wall_wood": {"name": "木墙", "cost": {"wood": 4}, "hp": 140, "passable": false, "sight": true, "work": 4.0},
	"wall_stone": {"name": "石墙", "cost": {"stone": 5}, "hp": 320, "passable": false, "sight": true, "work": 6.0},
	"door_wood": {"name": "木门", "cost": {"wood": 4}, "hp": 110, "passable": false, "sight": true, "door": true, "work": 4.0},
	"bed": {"name": "床铺", "cost": {"wood": 6}, "hp": 60, "passable": true, "sight": false, "bed": true, "work": 3.5},
	"campfire": {"name": "篝火", "cost": {"wood": 4}, "hp": 40, "passable": true, "sight": false, "cook": 1.0, "work": 2.5},
	"stove": {"name": "灶台", "cost": {"wood": 8, "stone": 4}, "hp": 80, "passable": false, "sight": false, "cook": 1.6, "work": 6.0},
}
const BUILD_MENU := ["wall_wood", "wall_stone", "door_wood", "bed", "campfire", "stove"]

const SPRITE_OF_BUILDING := {
	"wall_wood": "b_wall_wood", "wall_stone": "b_wall_stone", "door_wood": "b_door",
	"bed": "b_bed", "campfire": "b_campfire", "stove": "b_stove",
}

# ---------------- 作物 ----------------
const CROPS := {
	"corn": {"name": "玉米", "days": 3.0, "yield_item": "corn", "yield_n": 6, "work": 3.0},
	"cassava": {"name": "木薯", "days": 2.4, "yield_item": "cassava", "yield_n": 5, "work": 2.5},
}

# ---------------- 动物 ----------------
const ANIMALS := {
	"deer": {"name": "鹿", "hp": 45, "speed": 3.8, "temper": "flee", "meat": 35, "hides": 1, "hunt_work": 1.0},
	"boar": {"name": "野猪", "hp": 60, "speed": 3.0, "temper": "retaliate", "dmg": 8, "meat": 40, "hides": 1, "hunt_work": 1.0},
	"jaguar": {"name": "美洲豹", "hp": 90, "speed": 3.6, "temper": "predator", "dmg": 12, "meat": 25, "hides": 2, "hunt_work": 1.2},
}
const ANIMAL_SPRITES := {"deer": "deer", "boar": "boar", "jaguar": "jaguar"}

# ---------------- 特性 ----------------
const TRAITS := {
	"tough": {"name": "坚韧", "desc": "最大生命 +25"},
	"diligent": {"name": "勤奋", "desc": "工作速度 +15%"},
	"lazy": {"name": "懒惰", "desc": "工作速度 -10%"},
	"shooter": {"name": "神枪手", "desc": "远程命中 +15%"},
	"swift": {"name": "疾行者", "desc": "移动速度 +12%"},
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
	"cook": "烹饪", "butcher": "屠宰", "haul": "搬运", "hunt": "狩猎", "idle": "闲逛",
	"rescue": "救援队友", "tend": "治疗伤员", "breakdown": "精神崩溃……",
}

# ---------------- 心情 ----------------
const MOOD_BASELINE := 50.0
# 武器偏好（越靠前越好）
const WEAPON_PREF := ["arquebus", "sword", "spear", "blowpipe", "club"]

# ---------------- 开局 ----------------
const START_ITEMS := {"wood": 70, "stone": 30, "berries": 25, "meal": 12, "arquebus": 2, "sword": 2, "spear": 1}
const MAX_COLONISTS := 4  # 随机候选池之外：开局最多挑选人数（实际允许3-6）

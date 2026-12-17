extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 世界存档序列化（v1/v2）与反序列化（从 world.gd 拆出的领域模块）。
## to_dict 以显式 w（SimWorld）参数工作；反序列化与旧档迁移见 world_io_load.gd。

const AnimalC := preload("res://scripts/sim/animal.gd")
const ItemC := preload("res://scripts/sim/item_entity.gd")
const BldC := preload("res://scripts/sim/building.gd")
const Factions := preload("res://scripts/sim/factions.gd")
## 存档结构版本：1=初始版本；2=健康/护甲/派系/远征/群系/历史等扩展
const SAVE_VERSION := 2
const Caravan := preload("res://scripts/sim/caravan.gd")
const WorldIOLoad := preload("res://scripts/sim/world_io_load.gd")

static func to_dict(w) -> Dictionary:
	var rle: Array = []
	var run_t: int = w.terrain[0]
	var run_n := 0
	for v in w.terrain:
		if v == run_t:
			run_n += 1
		else:
			rle.append(run_t)
			rle.append(run_n)
			run_t = v
			run_n = 1
	rle.append(run_t)
	rle.append(run_n)
	var ents: Array = []
	for e in w.entities.values():
		ents.append(e.to_dict())
	var farm := {}
	for c in w.farm_zones:
		var z: Dictionary = w.farm_zones[c]
		farm["%d,%d" % [c.x, c.y]] = [z.crop, int(z.g * 1000), z.sown]
	var stock: Array = []
	for c in w.stock_zones:
		stock.append([c.x, c.y])
	var scfg: Array = []
	for c in w.stock_cfg:
		var cf: Dictionary = w.stock_cfg[c]
		scfg.append([c.x, c.y, cf.get("cats", []), int(cf.get("pri", 2))])
	var past: Array = []
	for c in w.pasture_zones:
		past.append([c.x, c.y])
	var area: Array = []
	for c in w.activity_area:
		area.append([c.x, c.y])
	var fishes: Array = []
	for c in w.fish_des:
		fishes.append([c.x, c.y])
	var fcd: Array = []
	for c in w.fish_cd:
		fcd.append([c.x, c.y, int(w.fish_cd[c])])
	var fired: Array = []
	for c in w.fires:
		fired.append([c.x, c.y, int(w.fires[c])])
	var tames: Array = []
	for id in w.tame_des:
		tames.append(id)
	var slaughters: Array = []
	for id in w.slaughter_des:
		slaughters.append(id)
	var chop: Array = []
	for c in w.chop_des:
		chop.append([c.x, c.y])
	var mine: Array = []
	for c in w.mine_des:
		mine.append([c.x, c.y])
	var forage: Array = []
	for c in w.forage_des:
		forage.append([c.x, c.y])
	var cbush: Array = []
	for c in w.clear_bush_des:
		cbush.append([c.x, c.y])
	var hunt: Array = []
	for id in w.hunt_des:
		hunt.append(id)
	var decon: Array = []
	for id in w.decon_des:
		decon.append(id)
	# Phase 5：牢房（囚床/俘虏/押送令）与术后任务随存档保留
	var prison_b: Array = []
	for id in w.prison_beds:
		prison_b.append(int(id))
	var caps: Array = []
	for id in w.captives:
		caps.append(int(id))
	var escorts: Array = []
	for id in w.escort_orders:
		escorts.append([int(id), int(w.escort_orders[id])])
	# v2.10：囚车押送队列（看守 id → 随车俘虏 id 列表）
	var chains: Array = []
	for gid in w.escort_chains:
		var cids: Array = w.escort_chains[gid]
		if not cids.is_empty():
			chains.append([int(gid), cids.duplicate()])
	var surg: Array = []
	for id in w.surgery_orders:
		surg.append([int(id), str(w.surgery_orders[id].get("part", ""))])
	# 餐桌占用座位随存档/快照保留
	var table_users: Array = []
	for e in w.entities.values():
		if e.etype == "bld" and not e.users.is_empty():
			table_users.append([e.id, e.users.duplicate()])
	return {
		"v": SAVE_VERSION, "sv": w.seed_v, "sz": [w.size.x, w.size.y], "t": w.t, "sp": w.speed,
		"ter": rle, "home": [w.home.x, w.home.y], "nid": w.next_id,
		"col": w.colonists, "gov": w.governor.id if w.governor != null else 0,
		"ents": ents,
		"stock": stock, "scfg": scfg, "farm": farm, "chop": chop, "mine": mine,
		"forage": forage, "cbush": cbush,
		"hunt": hunt, "decon": decon, "tu": table_users,
		"pz": past, "aa": area, "shel": 1 if w.shelter else 0, "fs": fishes, "fcd": fcd, "fr": fired,
		"td": tames, "sd": slaughters, "ba": w.breed_at,
		"pb": prison_b, "cap": caps, "esc": escorts, "surg": surg,
		"ec": chains, "cer": w.ceremony.duplicate(true),
		"sty": w.story.duplicate(true),
		"dir": w.director, "log": w.events_log.slice(maxi(0, w.events_log.size() - 40)),
		"evseq": w.ev_seq, "over": w.over, "we": w.weather, "wu": w.weather_until,
		"se": w.season, "su": w.season_until,
		"rprog": w.research_prog, "rdone": w.research_done, "rtgt": w.research_target,
		"msi": w.milestone_idx, "st": w.stats,
		"wn": w.won, "wat": w.win_at, "haz": w.hazards,
		"fac": Factions.to_dict(w),
		"cvs": Caravan.to_dict(w),
		"bio": w.biome, "dif": w.difficulty, "end": w.ending_id,
		"hist": w.history.duplicate(true),
		# 随机数状态：不落盘会让读档后的天气/袭击/掉落与存档前脱节（可被读档刷随机数）
		"rn": [int(w.rng.seed), int(w.rng.state)],
	}

## 反序列化（v2.10 拆到 world_io_load.gd；保留入口兼容旧调用）
static func from_dict(d: Dictionary):
	return WorldIOLoad.from_dict(d)

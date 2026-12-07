extends RefCounted

## 数据表运行期可被 res://data/*.json 与 Mod 覆盖，属于静态成员；
## 静态函数里不能访问 autoload 实例，因此这里给脚本类起一个常量别名。
const Defs := preload("res://scripts/data/defs.gd")

## 角色分层外观（Phase 6）：把 pawn 的状态解析成 5 个独立图层键 + 手持武器。
## 图层顺序：body → clothes → head → hair → hat（手持武器由 entity_node 另画）。
## 每层都可以用 res://assets/override/ 或 user://assets/override/ 的同名 PNG 手绘替换；
## 未安装分层素材时，entity_node 会自动回退到旧的单张整身精灵（pawn_colonist_0 等）。

const LAYER_ORDER := ["body", "clothes", "head", "hair", "hat"]

## 只有殖民者使用分层外观（袭击者/商人保留整身精灵，便于用专属覆盖图替换）
static func is_allowed(p) -> bool:
	return p != null and str(p.etype) == "pawn" and int(p.faction) == 0

static func gender_of(p) -> String:
	return "f" if str(p.gender) == "f" else "m"

static func skin_index(p) -> int:
	return absi(hash(str(p.pname))) % 4

static func hair_index(p) -> int:
	return absi(hash(str(p.pname) + "|hair")) % 4

## 当前着装图层键：总督/商队用长袍色，其余按护甲区分
static func outfit_key(p) -> String:
	if bool(p.governor):
		return "coat"
	match str(p.body_item):
		"iron_breastplate":
			return "iron"
		"leather_coat", "leather_armor":
			return "leather"
		_:
			return "work"

static func hat_key(p) -> String:
	if str(p.head_item) == "morion":
		return "morion"
	if bool(p.governor):
		return "wide"
	return ""

## 行走两帧（0/1）
static func frame_of(moving: bool, walk_t: float) -> int:
	if not moving:
		return 0
	return 0 if fmod(walk_t, 0.5) < 0.25 else 1

## 解析全部图层键；空串表示该层不画
static func layer_keys(p, moving: bool, walk_t: float) -> Dictionary:
	var frame := frame_of(moving, walk_t)
	var hat := hat_key(p)
	return {
		"body": "pawn_layer_body_%s_%d" % [gender_of(p), frame],
		"clothes": "pawn_layer_clothes_%s" % outfit_key(p),
		"head": "pawn_layer_head_%d" % skin_index(p),
		"hair": "pawn_layer_hair_%d" % hair_index(p),
		"hat": ("pawn_layer_hat_%s" % hat) if hat != "" else "",
	}

## 是否具备分层渲染的最低素材（body/clothes/head/hair 必须齐全）
static func supports_layers(view, p, moving: bool, walk_t: float) -> bool:
	if not is_allowed(p) or view == null:
		return false
	var keys := layer_keys(p, moving, walk_t)
	for k in ["body", "clothes", "head", "hair"]:
		if not view.has_sprite(str(keys[k])):
			return false
	return true

## 分层素材的全部键（门禁与文档用）
static func all_keys() -> Array:
	var out: Array = []
	for g in ["m", "f"]:
		for f in [0, 1]:
			out.append("pawn_layer_body_%s_%d" % [g, f])
	for i in range(4):
		out.append("pawn_layer_head_%d" % i)
		out.append("pawn_layer_hair_%d" % i)
	for k in ["work", "leather", "iron", "coat", "raider"]:
		out.append("pawn_layer_clothes_%s" % k)
	for k2 in ["morion", "wide"]:
		out.append("pawn_layer_hat_%s" % k2)
	return out

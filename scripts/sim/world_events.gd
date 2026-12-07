extends RefCounted

## 分支叙事事件表：遗迹抉择等待玩家选择的待决事件（含联机同步）。
## 全部函数以显式 w（SimWorld）参数工作；world.gd 保留同名薄委托。

static func push_choice(w, kind: String, title: String, text: String, options: Array, ctx: Dictionary = {}) -> int:
	var cid = w.next_choice_id
	w.next_choice_id += 1
	w.pending_choices.append({
		"id": cid, "kind": kind, "title": title, "text": text,
		"options": options.duplicate(true), "ctx": ctx.duplicate(true),
	})
	w.push_event(text, "warn")
	return cid

static func find_choice(w, cid: int):
	for c in w.pending_choices:
		if int(c.id) == int(cid):
			return c
	return null

static func drop_choice(w, cid: int) -> void:
	for i in range(w.pending_choices.size() - 1, -1, -1):
		if int(w.pending_choices[i].id) == int(cid):
			w.pending_choices.remove_at(i)

static func next_choice(w):
	if w.pending_choices.is_empty():
		return null
	return w.pending_choices[0]

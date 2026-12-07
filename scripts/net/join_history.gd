extends RefCounted

## 联机地址的小工具（v2.3）：正规化、去重、最近服务器列表。
## 纯函数，便于单测；持久化由 AppSettings 负责。

const DEFAULT_PORT := 7777
const MAX_RECENT := 6

## 把用户输入整理成 "ip:port"（去空格；端口非法时回退默认端口；端口 0/负数视为默认）
static func normalize(ip: String, port: int) -> String:
	var host := ip.strip_edges()
	# 允许直接粘贴 "ip:port"（主菜单只有一个 IP 输入框时很方便）
	if host.contains(":") and host.count(":") == 1:
		var parts := host.split(":")
		if parts[1].is_valid_int():
			host = parts[0].strip_edges()
			port = int(parts[1])
	if host == "":
		host = "127.0.0.1"
	if port <= 0 or port >= 65536:
		port = DEFAULT_PORT
	return "%s:%d" % [host, port]

## 解析 "ip:port"（兼容只给 IP）
static func split_entry(entry: String) -> Dictionary:
	var s := entry.strip_edges()
	if s.contains(":") and s.count(":") == 1:
		var parts := s.split(":")
		return {"ip": parts[0].strip_edges(), "port": int(parts[1]) if parts[1].is_valid_int() else DEFAULT_PORT}
	return {"ip": s, "port": DEFAULT_PORT}

## 把一条地址压入列表：已存在则提到最前，超出上限截断（不修改入参）
static func push(list_v: Array, entry: String, limit := MAX_RECENT) -> Array:
	var out: Array = []
	var e := entry.strip_edges()
	if e == "":
		return list_v.duplicate()
	out.append(e)
	for item in list_v:
		var s := str(item).strip_edges()
		if s == "" or s == e:
			continue
		out.append(s)
		if out.size() >= limit:
			break
	return out.slice(0, limit)

## 从列表里移除一条
static func remove(list_v: Array, entry: String) -> Array:
	var out: Array = []
	for item in list_v:
		if str(item) == entry:
			continue
		out.append(str(item))
	return out

## 展示文案（过长时中间省略，UI 用）
static func display(entry: String, max_len := 26) -> String:
	if entry.length() <= max_len:
		return entry
	return entry.substr(0, max_len - 3) + "..."

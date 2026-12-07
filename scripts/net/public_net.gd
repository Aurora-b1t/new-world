extends RefCounted

## 公网联机辅助（v2.3）：UPnP 自动端口映射 + 公网地址探测。
##
## 设计原则：**尽力而为**。UPnP 失败只影响提示文字，不影响局域网联机；
## 映射在后台线程完成（discover 可能阻塞数秒），主线程轮询状态。
## 联机协议不变：仍然是 ENet UDP 主机权威，朋友用「公网 IP:端口」直连。
##
## 用法：
##   PublicNet.map(port)     —— 开始探测/映射（重复调用忽略）
##   PublicNet.poll()        —— 主线程每帧调用，推进状态机
##   PublicNet.unmap()       —— 离开房间/退出时删除映射
##   PublicNet.status_text() —— UI 直接展示

const MAPPING_DESC := "NewWorldCoop"

## 状态机：idle → probing → mapped / failed
static var state := "idle"
static var external_ip := ""
static var mapped_port := 0
static var message := ""

static var _thread: Thread = null
static var _port := 0
static var _result: Dictionary = {}
static var _upnp: UPNP = null

## 端口是否合法（供 UI / 测试复用）
static func valid_port(p: int) -> bool:
	return p > 0 and p < 65536

static func is_busy() -> bool:
	return state == "probing"

## UI 文案
static func status_text() -> String:
	match state:
		"probing":
			return "正在通过 UPnP 尝试自动端口映射……"
		"mapped":
			return "公网地址：%s:%d（已自动映射，发给朋友即可直连）" % [external_ip, mapped_port]
		"failed":
			return message
		_:
			return ""

## 公网地址（未映射时为空串）
static func public_address() -> String:
	if state != "mapped" or external_ip == "":
		return ""
	return "%s:%d" % [external_ip, mapped_port]

## 开始探测与映射（port = 联机 UDP 端口）
static func map(port: int) -> void:
	if not valid_port(port):
		state = "failed"
		message = "端口不合法：%d" % port
		return
	if state == "probing":
		return
	unmap()
	state = "probing"
	message = "正在通过 UPnP 尝试自动端口映射……"
	external_ip = ""
	mapped_port = 0
	_port = port
	_result = {}
	_thread = Thread.new()
	var err := _thread.start(_worker.bind(port))
	if err != OK:
		_thread = null
		state = "failed"
		message = "无法启动 UPnP 探测线程（错误码 %d）" % err

## 主线程每帧调用：线程结束后落定状态
static func poll() -> void:
	if state != "probing" or _thread == null:
		return
	if _thread.is_alive():
		return
	_thread.wait_to_finish()
	_thread = null
	if bool(_result.get("ok", false)):
		state = "mapped"
		external_ip = str(_result.get("ip", ""))
		mapped_port = _port
		message = "UPnP 映射成功"
	else:
		state = "failed"
		message = str(_result.get("msg", "UPnP 不可用"))

## 删除映射（离开房间/退出时调用）
static func unmap() -> void:
	if _thread != null:
		if _thread.is_alive():
			_thread.wait_to_finish()
		_thread = null
	if _upnp != null:
		if mapped_port > 0:
			_upnp.delete_port_mapping(mapped_port, "UDP")
		_upnp = null
	state = "idle"
	external_ip = ""
	mapped_port = 0
	message = ""

## 测试用：重置状态（不触碰映射）
static func reset_for_test() -> void:
	if _thread != null and _thread.is_alive():
		_thread.wait_to_finish()
	_thread = null
	_upnp = null
	state = "idle"
	external_ip = ""
	mapped_port = 0
	message = ""

static func _worker(port: int) -> void:
	var res := {"ok": false, "ip": "", "msg": ""}
	var upnp := UPNP.new()
	var err := upnp.discover()
	if err != OK:
		res.msg = "未发现支持 UPnP 的路由器（错误码 %d）；请在路由器手动转发 UDP %d" % [err, port]
		_result = res
		return
	var gw = upnp.get_gateway()
	if gw == null or not gw.is_valid():
		res.msg = "发现路由器但不支持端口映射；请在路由器手动转发 UDP %d" % port
		_result = res
		return
	err = upnp.add_port_mapping(port, port, MAPPING_DESC, "UDP", 0)
	if err != OK:
		res.msg = "端口映射失败（错误码 %d）；请在路由器手动转发 UDP %d" % [err, port]
		_result = res
		return
	var ip := str(upnp.get_external_address())
	if ip == "" or ip.begins_with("0.0.0.0"):
		res.msg = "映射已提交但读不到公网地址；请在路由器查看外网 IP 并手动转发 UDP %d" % port
		_result = res
		return
	res.ok = true
	res.ip = ip
	_result = res
	# 线程内保存实例，供主线程 unmap 使用（主线程只在线程结束后读取）
	_upnp = upnp

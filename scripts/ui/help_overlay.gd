extends Control
## 帮助浮层：左侧章节导航 + 右侧滚动正文（H 键或 ？ 按钮打开）。
## 现代重制版：分栏布局，章节切换带高亮。

const TU := preload("res://scripts/ui/theme_util.gd")

const HELP_SECTIONS := [
	["基础操作", """• WASD / 方向键 / 中键拖拽 —— 移动镜头；滚轮缩放
• 左键点击 / 拖拽框选 —— 选中殖民者
• 底部「人物」按钮或 P / C 键 —— 人物管理窗口：
  查看属性、调整工作优先级、指派床位，窗口可拖动
• 底部「物资」按钮 —— 物资总账：统计全殖民地物资与食物储备
• 右键点击目标 —— 上下文菜单（攻击 / 狩猎 / 交易 / 拆除……），同样可拖动
• 征召中：右键地面=移动，右键敌人=攻击
• 空格 暂停 | 1/2/3 变速 | R 征召 | C 人物管理 | G 地图标记 | M 小地图 | H 帮助 | ESC 菜单"""],
	["目标与引导", """• 屏幕上方常驻「当前目标」卡：从安床、灶台、农田一路
  引导到设防、铁器、驯养，最终建造「帝国信标」通关归家
• 每达成一个目标全员士气+8，目标卡自动切换到下一项并给出操作提示
• 目标可以乱序完成：先做成的会立即结算，不会浪费进度
• 右上角会弹出顾问警报：食物不足一天、有人快饿晕、
  尸体未安葬、有人没床、第二天还没灶台……按提示补齐即可
• 终局路线：研究 制图学 → 部落外交 → 远征营地，
  然后建造「帝国信标」（木20 石15 黄金12 布匹5）——
  狼烟升起，帝国远征军抵达，游戏通关结算"""],
	["生存要点", """• 划定储物区与农田，保证食物循环（狩猎→屠宰→烹饪）
• 炖菜做好后会被搬进储物区，殖民者饿了会自动取食
• 底栏「物资」按钮打开物资总账：全殖民地物资统计（散落/库存）、
  食物储备天数与储物区概况，支持名称筛选
• 储物区一格最多可混放 4 堆不同物品（叠放更密实）；
  右键格内物品可看到「同格物资」列表，右键空储物格也能列出格内全部物品
• 建「餐桌」：殖民者会走去坐下吃饭，吃得香、心情大好；
  桌位满了或走不到时就在原地凑合一顿，绝不会饿着
• 作息：晚上 9 点后困了就会回床睡到天亮（5 点起身）；
  白天只会在极困时打盹——困了优先回「自己的床」
• 每张床会被最先睡它的人认领（一人一床），也可在人物管理里指派，
  或选中殖民者后右键床「指派」——床是有归属的，殖民者会认定自己的床；
  新床建成后，还没有床的殖民者会自动认领
• 用墙+门把床围进屋里当卧室，床边放盏火把、铺上木地板——
  「卧室安眠」心情加成更高；露天床位或摸黑的屋子睡起来可不舒服
• 没床的殖民者只能蜷在原地打盹，恢复慢还减心情——
  人手一床是幸福的第一步
• 倒地的伤员会被抬回床上，在床上休养恢复更快
• 夜里闲下来的殖民者会围到篝火边取暖，火光也能照亮卧室
• 浆果/草药灌木：营附近的会自动采收；更远的用「指令→🌿采集」
  框选，或右键灌木「派人采集」——不想保留灌木，右键「清除灌木」即可挖掉
• 木地板/石板路（建造菜单末尾）：铺路铺地板，走上去更快，
  铺在卧室里睡眠心情更好；右键可拆除返还一半材料
• 袭击会越来越强，尽早用木墙+木门围出营地
• 倒地的殖民者会被有「医疗」优先级的队友抬回床上
• 受伤的殖民者消耗草药得到治疗
• 心情低落会精神崩溃：吃炖菜、睡床铺、打胜仗都能提振士气
• 殖民者陨落会沉重打击士气——建一座「坟墓」，右键尸体安葬，
  让逝者入土为安，生者才能放下悲伤
• 建「训练桩」让武艺不精的殖民者在白天操练（「狩猎」优先级控制，
  技能上限8级）；技能在使用中也会慢慢成长
• 部落商人偶尔到访，可用兽皮/黄金换取物资"""],
	["研究与技艺", """• 建造「制图研究台」，让殖民者做「研究」工作积累研究点
• 底栏「研究」按钮打开科技面板，点选研究目标（不选会自动挑最便宜的一项）
• 每项科技解锁新建筑/作物/配方：熏制台、制皮架、药剂台、锻炉、
  烟草棉田、陷阱、石门、火盆……解锁后即可在建造/区域菜单中正常建造
• 工艺建筑（熏制/制皮/熬药/锻造）会自动备料加工，
  产出由搬运工入库；受「工艺」优先级控制
• 铁矿石来自铁矿脉（采石指令），研究「铁器」后才会出现矿脉
• 研究「制图学」后，帝国斥候的传闻会附带研究点加成
• 进阶科技：瞭望塔（征召殖民者登塔，远程射程大幅延伸）、
  外科术（医师优先用「药剂」治疗，疗效大增、卧床恢复更快）、
  火药（锻炉自产火绳枪）、部落外交（商人更常来、停留翻倍）、
  远征营地（终局：解锁帝国信标 → 通关）"""],
	["存档与设置", """• ESC 菜单（游戏中）：保存游戏 / 存档管理 / 设置 / 退出
• 存档管理：8 个槽位（快捷保存 + 6 个手动槽位 + 自动存档），
  每个槽位显示天数、时间、殖民者数、研究数与保存时间，
  可随时存入、读取或删除
• 每天自动存档一次到「自动存档」槽位（可在设置中调整间隔或关闭）
• 读取存档会先用当前进度覆盖一次自动存档，防止误覆盖
• 主菜单：可「继续上次游戏」（自动找最近的存档）或「读取存档」挑选
• 设置：全屏 / 垂直同步 / 镜头速度 / 平滑缩放 / 主音量 /
  背景音乐（开关+音量）/ 环境音（开关+音量）/ 战斗与建造音效音量 /
  界面音效 / 自动存档 / 减少动效 / 显示帧率"""],
	["四季·畜牧·渔猎", """• 一年分三季，16天一轮（HUD右下常显）：☀旱季 → 🌧雨季 → ⛈风暴季
• 旱季：作物生长放缓（临水灌溉的农田不受影响——记得研究「灌溉」）；
  晴天有野火风险，火会沿树林蔓延、烧毁林地，还会灼伤靠近的人，
  一场大雨能把火全部浇灭
• 雨季：作物生长加速，袭击者也被雨水困住（来袭更少）
• 风暴季：狂风会折断大树（掉落木材），袭击者在风暴掩护下更凶（+2人）
• 畜牧：右键鹿/野猪/火鸡「派人驯化」——殖民者带着玉米/木薯/浆果
  去喂食，几次后即驯服（受「狩猎」优先级控制，驯化与狩猎互斥）
• 划「围栏区」（区域菜单）：家畜会安家围栏、温顺待在里面不乱跑；
  两只同种成年家畜会定期繁殖添幼崽
• 家畜产出：火鸡定期下蛋（能吃也能入炖菜），家鹿定期产皮；
  右键家畜「屠宰」可稳定获得兽尸（→灶台屠宰→肉/皮，受「烹饪」优先级控制），
  肉可熏制、皮可鞣革——从此肉皮蛋不再看狩猎运气
• 捕鱼：研究「捕鱼」后，用「指令→🎣捕鱼」在池塘水面拖画圈定渔场
  （受「狩猎」优先级控制）；殖民者下网捕到生鱼，渔场有冷却不会竭泽"""],
]

var hud
var body_rtl: RichTextLabel
var sec_btns: Array = []
var cur_sec := -1

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.62)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			visible = false)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	var sb := TU._panel_style(TU.COL_BG_SOLID, TU.COL_ACCENT_DARK, TU.R_PANEL, 20)
	panel.add_theme_stylebox_override("panel", sb)
	center.add_child(panel)
	var v := TU.vbox(10)
	panel.add_child(v)
	var trow := TU.hbox(8)
	v.add_child(trow)
	var t := TU.title("—— 新世界：操作与生存指南 ——", 20)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	trow.add_child(t)
	trow.add_child(TU.icon_btn("✕", func() -> void: visible = false, Vector2(30, 30), "关闭"))
	# 分栏：左导航 + 右正文
	var split := HBoxContainer.new()
	split.add_theme_constant_override("separation", 12)
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(split)
	var nav := TU.vbox(4)
	nav.custom_minimum_size = Vector2(120, 640)
	split.add_child(nav)
	for i in HELP_SECTIONS.size():
		var b := TU.btn(str(HELP_SECTIONS[i][0]), _goto.bind(i), Vector2(116, 34))
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		nav.add_child(b)
		sec_btns.append(b)
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(560, 640)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	split.add_child(scroll)
	body_rtl = RichTextLabel.new()
	body_rtl.bbcode_enabled = true
	body_rtl.fit_content = true
	body_rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(body_rtl)
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(btn_row)
	btn_row.add_child(TU.primary_btn("知道了", func() -> void: visible = false, Vector2(160, 36)))
	visible = false
	_goto(0)

func _goto(i: int) -> void:
	cur_sec = i
	for j in sec_btns.size():
		var b: Button = sec_btns[j]
		if j == i:
			b.add_theme_color_override("font_color", TU.COL_ACCENT)
		else:
			b.remove_theme_color_override("font_color")
	body_rtl.text = "[color=#c9a24d][b]【%s】[/b][/color]\n\n%s" % [
		str(HELP_SECTIONS[i][0]), str(HELP_SECTIONS[i][1]).replace("•", "　•")]

func toggle() -> void:
	if not visible:
		var vp: Vector2 = get_viewport().get_visible_rect().size
		size = vp
		get_child(0).size = vp
		get_child(1).size = vp
		TU.appear(get_child(1), 0.16, Vector2(0, 10))
	visible = not visible

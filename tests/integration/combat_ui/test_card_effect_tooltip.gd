extends "res://tests/integration/combat_ui/full_battle_fixture.gd"
## 悬停浮窗的端到端用例（本轮：让玩家看得到已装备的加成与卡的效果）。[br]
## [br][b]锁定的语义[/b]：[br]
##   ① 悬停手牌 → 浮窗里有[b]卡名 / 类型与费用 / 至少一条效果文案[/b]；[br]
##   ② 悬停角色卡 → 浮窗里有[b]全部属性[/b]与[b]来自功法法宝的加成[/b]
##      （且加成的数字与战斗读到的增量是同一个）；[br]
##   ③ 悬停某一格 → 浮窗[b]只讲这一格[/b]（那一件的名字 + 它自己的加成，
##      不写角色总属性、不写别的槽）。[br]
## [br][b]为什么用真实 [code]push_input[/code] 移动事件[/b]：悬停这条路是
## 「鼠标移到哪儿 → 浮窗说什么」——直调 [code]lines_for[/code] 测不出
## 「事件到不到得了输入层」（本仓库已有两次这类缺陷：备战角色卡点不动、
## 出牌层吞掉顶栏）。故驱动真实 [code]InputEventMouseMotion[/code]，
## 断言的是浮窗[b]自己记下的那几行[/b]（[code]current_lines()[/code]）。[br]
## [br][b]为什么不测浮窗画到屏幕上的像素[/b]：那要截图像素比对（另有人工取证）；
## 本用例钉的是「浮窗收到了什么内容」这一层，它才是玩家读到的字。[br]
## [br]来源: design/ux/combat-ui.md §悬浮详情面板、design/gdd/combat-ui-system.md
## §手牌区（悬停查看详情）、GDD binding-system.md §1、ADR-0031 §2、
## 先例 [code]test_equip_by_drag.gd[/code]（同一套真实投递夹具）。

const DragDriverScript := preload("res://tests/integration/combat_ui/real_input_click_driver.gd")

## 被悬停考察的功法模板（[code]type = 1[/code] 进功法位——真模板，不造资源）。
const TECHNIQUE_ID: StringName = &"ku_mu_feng_chun_jue"
## 该功法的模板名（浮窗第一行应当是它，而不是英文卡种 ID）。
const TECHNIQUE_NAME: String = "枯木逢春诀"
## 该功法的效果（[code]heal 1[/code] → 「回复 1 点生命」）——浮窗效果行的判据。
const TECHNIQUE_EFFECT_KEYWORD: String = "回复"
## 功法绑定位类型（与 [code]CharacterEquip.SLOT_GONGFA[/code] 同值）。
const SLOT_GONGFA: int = 0
## 有[b]平加成[/b]的法宝模板（[code]buff 3[/code] → 攻击 +3）。[br]
## [br][b]为什么整卡悬停用这件而不是那张功法[/b]：功法是治疗类，不是平加成——
## 用它断「加成那一行」永远落空（浮窗上本来就不该有）。
const ARTIFACT_ID: StringName = &"artifact_ji_chu_fa_qi"
## 法宝绑定位类型（与 [code]CharacterEquip.SLOT_FABAO[/code] 同值）。
const SLOT_FABAO: int = 1

## 真实投递驱动。
var driver: RefCounted = null
## 本用例放进手牌的那张卡的实例 ID（功法或法宝——开战辅助函数决定）。
var technique_id: int = -1


func before_all() -> void:
	# 模板异步加载——等真目录读完（上限防挂死，同既有完整战斗用例）。
	for _i: int in range(300):
		if CardSystem.get_template(&"basic_attack") != null \
				and CardSystem.get_template(TECHNIQUE_ID) != null:
			break
		await get_tree().process_frame
	AISystem.load_templates()


func after_each() -> void:
	# 绑定表是 Autoload，三索引随进程存活——本文件装的功法要在用例结束时收干净，
	# 否则下一个用例会看到「上一场装上去的那张」（槽位浮窗会多讲一件）。
	for cid: int in char_ids:
		for raw: Variant in BindingManager.get_binding_ids_by_character(cid):
			BindingManager.remove_binding(int(raw))
	await teardown()


# ═══════════════════════════════════════════════════════════════════════════════
# ① 手牌悬停：卡名 / 类型与费用 / 效果
# ═══════════════════════════════════════════════════════════════════════════════

func test_hover_hand_card_shows_name_cost_and_effect() -> void:
	## 悬停手牌一张功法卡 → 浮窗里有卡名、类型与费用、至少一条效果文案。[br]
	## [br][b]为什么要求「卡名是中文模板名」[/b]：手牌条目里的 [code]name[/code] 是
	## 卡种 ID（[code]ku_mu_feng_chun_jue[/code]），直接用它浮窗会写成英文——
	## 老板 2026-11-28 反馈过同一个毛病（卡面卡名还是英文）。
	# Arrange
	await _open_battle_with_technique()
	var lines: Array = _hover_hand_card(_technique_index())
	# Assert
	assert_gt(lines.size(), 0, "悬停手牌应有浮窗内容")
	var text: String = "\n".join(lines.map(func(l: Variant) -> String: return str(l)))
	assert_true(text.contains(TECHNIQUE_NAME), "浮窗应含模板中文名：%s" % text)
	assert_true(text.contains("灵力"), "浮窗应含费用行：%s" % text)
	assert_true(text.contains("功法"), "浮窗应含类型：%s" % text)
	assert_true(text.contains(TECHNIQUE_EFFECT_KEYWORD),
			"浮窗应含至少一条效果文案：%s" % text)


func test_hover_off_any_card_hides_the_tooltip() -> void:
	## 移到空白处（敌我区以外的空地）浮窗收掉——不能停在原位压着别的元素。[br]
	## [br][b]为什么这条要锁[/b]：浮窗若只在「换了一个悬停对象」时才更新，
	## 玩家把鼠标挪开之后它会一直挂在屏幕上，而他下一次看到的字已经不对了。
	# Arrange
	await _open_battle_with_technique()
	_hover_hand_card(_technique_index())
	assert_gt(_tooltip_lines().size(), 0, "前置：悬停手牌时浮窗应有内容")
	# Act——移到屏幕右上角的空白（不在手牌 / 角色卡 / 底栏上）
	_move_to(Vector2(host_size.x - 8.0, 8.0))
	# Assert
	assert_eq(_tooltip_lines().size(), 0, "离开任何元素后浮窗应清空")


# ═══════════════════════════════════════════════════════════════════════════════
# ② 角色卡整卡悬停：全部属性 + 汇总加成
# ═══════════════════════════════════════════════════════════════════════════════

func test_hover_character_card_shows_stats_and_equipped_bonus() -> void:
	## 悬停角色卡 → 浮窗里有生命 / 攻击 / 防御，以及「来自功法 / 法宝」那一行，
	## 且加成数字与战斗读到的增量[b]一致[/b]。 [br]
	## [br][b]为什么这条装的是法宝而不是那张功法[/b]：功法
	## [code]ku_mu_feng_chun_jue[/code] 是治疗类（[code]heal 1[/code]），它给角色的是
	## 「其它效果」而不是平加成——用它永远测不出「加成那一行」（浮窗上根本不该有）。
	## 法宝「基础法器」[code]buff 3[/code] 才是能产生攻击 +3 的那种卡。[br]
	## [br][b]为什么加成数字要对着 [code]get_equipped_bonus[/code] 断言[/b]：
	## 卡面写「攻击 +3」而实际加 4（或反之）是把玩家当试错机器——两个数字必须
	## 出自同一次汇总。
	# Arrange
	await _open_battle_with_card(ARTIFACT_ID)
	var ally_id: int = int(char_ids[0])
	_drag(_hand_card_point(_card_index()), _card_point(ally_id))
	assert_eq(int(BindingManager.count_bound_slots(ally_id, SLOT_FABAO)), 1,
			"前置：法宝应装到该角色身上")
	# Act——悬停角色卡（取卡内偏上的一点：卡中心会落到 HP 条那一段）
	var lines: Array = _hover_ally_card(ally_id)
	# Assert
	var text: String = "\n".join(lines.map(func(l: Variant) -> String: return str(l)))
	assert_true(text.contains("生命"), "浮窗应含生命：%s" % text)
	assert_true(text.contains("攻击"), "浮窗应含攻击：%s" % text)
	assert_true(text.contains("防御"), "浮窗应含防御：%s" % text)
	assert_true(text.contains("来自功法"), "浮窗应含加成来源那一行：%s" % text)
	var bonus: Dictionary = _roster().call(&"get_equipped_bonus", ally_id)
	assert_gt(int(bonus.get("atk", 0)), 0, "前置：法宝应带来正的攻击加成")
	assert_true(text.contains("+%d" % int(bonus.get("atk", 0))),
			"浮窗上的加成应与战斗读到的一致（%d）：%s" % [int(bonus.get("atk", 0)), text])


func test_character_card_hover_without_equipment_has_no_bonus_line() -> void:
	## 没装东西时不写那一行「来自功法 / 法宝」——空角色卡上多一行是噪音。[br]
	## [br][b]为什么这条重要[/b]：恒写一行「攻击 +0」，玩家会以为装备没生效，
	## 而实际上他本来就什么都没装。
	# Arrange
	await _open_battle_with_technique()
	var ally_id: int = int(char_ids[0])
	# Act
	var lines: Array = _hover_ally_card(ally_id)
	# Assert
	var text: String = "\n".join(lines.map(func(l: Variant) -> String: return str(l)))
	assert_false(text.contains("来自功法"), "未装备 → 不该有加成行：%s" % text)


# ═══════════════════════════════════════════════════════════════════════════════
# ③ 槽位格悬停：只讲这一格
# ═══════════════════════════════════════════════════════════════════════════════

func test_hover_slot_shows_only_that_slot() -> void:
	## 悬停某一格 → 浮窗只有那一件的名字与它自己的加成，[b]不带角色总属性[/b]。[br]
	## [br][b]为什么必须钉「不带总属性」[/b]：悬停在某一格上问的是「这一格是什么」；
	## 把整张卡的信息再铺一遍，玩家每次看一格都要在两句无关数字里找那一句
	## （2026-11-30 交互裁定）。
	# Arrange
	await _open_battle_with_technique()
	var ally_id: int = int(char_ids[0])
	_drag(_hand_card_point(_technique_index()), _card_point(ally_id))
	assert_eq(int(BindingManager.count_bound_slots(ally_id, SLOT_GONGFA)), 1,
			"前置：功法应装到该角色身上")
	# Act——悬停那一格图标（局部坐标由卡自己给，几何只有一个定义处）
	var lines: Array = _hover_slot(ally_id, SLOT_GONGFA, 0)
	# Assert
	var text: String = "\n".join(lines.map(func(l: Variant) -> String: return str(l)))
	assert_gt(lines.size(), 0, "悬停已占槽位应有浮窗内容")
	assert_true(text.contains(TECHNIQUE_NAME), "槽位浮窗应含那一件的名字：%s" % text)
	assert_false(text.contains("生命"), "槽位浮窗不该写角色总属性：%s" % text)


func test_hover_empty_slot_does_not_claim_an_item() -> void:
	## 悬停[b]空槽[/b]时浮窗里[b]没有任何「装着什么」的说法[/b]——空槽上没有东西可讲。[br]
	## [br][b]为什么不断言「一行都没有」[/b]：空槽所在的像素仍在角色卡[b]里面[/b]，
	## 那里本该给出这张卡的信息（同「卡上任意一点都能问出这个人是谁」）。若在这一条
	## 窄带上什么都不显示，玩家扫过卡左缘会看到浮窗忽然空掉——那正是本仓库反复在修的
	## 「看着可用、碰了没反应」的失败形态（先例：备战角色卡点不动、出牌层吞掉顶栏）。[br]
	## [br][b]要钉的是另一件事[/b]：浮窗不能假装这一格装了东西——不出现那一件的名字，
	## 也不出现「已装备」这种占位断言。
	# Arrange
	await _open_battle_with_technique()
	var ally_id: int = int(char_ids[0])
	# Act——第 1 格（下标 1）没有任何绑定
	var lines: Array = _hover_slot(ally_id, SLOT_GONGFA, 1)
	# Assert
	var text: String = "\n".join(lines.map(func(l: Variant) -> String: return str(l)))
	assert_false(text.contains(TECHNIQUE_NAME), "空槽不该出现那一件的名字：%s" % text)
	assert_false(text.contains("已装备"), "空槽不该谎报装了东西：%s" % text)


# ═══════════════════════════════════════════════════════════════════════════════
# ④ 浮窗「看得见」：节点可见 + 有尺寸 + 矩形落在宿主里
# ═══════════════════════════════════════════════════════════════════════════════

func test_hovered_tooltip_is_visible_and_inside_the_host() -> void:
	## 悬停后浮窗节点 [code]is_visible_in_tree()[/code] 为真、[code]size.x > 0[/code]、
	## 且矩形完全落在宿主矩形内。[br]
	## [br][b]为什么这三条要一起钉[/b]：前三组用例钉的是[b]浮窗收到了什么内容[/b]
	## （[code]current_lines()[/code]），内容对而节点不可见时它们全绿——而玩家看到的
	## 是[b]空白[/b]。这正是本轮报上来的形态：数据通了、屏幕上一个字都没有。[br]
	## [br][b]为什么用 [code]is_visible_in_tree()[/code] 而不是 [code]visible[/code][/b]：
	## 后者只是本节点的局部标志，父级隐藏时它照样是 [code]true[/code]——引擎自己的
	## 绘制与拾取走的是树内可见性（同 [code]RealInputClickDriver._receives[/code] 口径）。[br]
	## [br][b]为什么矩形要落在宿主里[/b]：浮窗挂在输入层之下，坐标是宿主局部坐标；
	## 一旦越出宿主边界，父级一裁就是「节点可见、像素没有」——玩家同样什么都看不到。
	# Arrange
	await _open_battle_with_technique()
	# Act
	_hover_hand_card(_technique_index())
	var tip: Control = _tooltip_node()
	assert_not_null(tip, "前置：浮窗节点应已装配")
	if tip == null:
		return
	var host: Control = _tooltip_host(tip)
	# Assert
	assert_gt(_tooltip_lines().size(), 0, "前置：悬停手牌时浮窗应有内容")
	assert_true(tip.is_visible_in_tree(), "悬停后浮窗节点应在树内可见")
	assert_gt(tip.size.x, 0.0, "悬停后浮窗应有正的宽度：size=%s" % str(tip.size))
	assert_true(host.get_global_rect().encloses(tip.get_global_rect()),
			"浮窗矩形应完全落在宿主矩形内：浮窗=%s 宿主=%s"
			% [str(tip.get_global_rect()), str(host.get_global_rect())])


func test_second_hover_keeps_the_box_next_to_the_cursor() -> void:
	## 光标在同一张卡上挪十几像素后，盒子应跟着走——[b]不许跳回宿主左上角[/b]。[br]
	## [br][b]这条是本轮那个真缺陷的回归[/b]：[code]box_rect[/code] 曾拿浮窗[b]自己
	## 上一次的 [code]size[/code][/b] 当可用区域（[code]size if size.x > 0 else 视口[/code]）。
	## 第一次调用时 [code]size[/code] 还是零、走视口，位置正确；第二次起可用区域缩小成
	## 上一个盒子，钳边把位置压到 [code](SCREEN_MARGIN, SCREEN_MARGIN)[/code]——实测
	## 光标在卡上、盒子跳到左上角 (12, 12)，而那里正压在顶栏之下（顶栏被抬到输入层
	## 之上绘制），玩家看到的就是[b]什么都没有[/b]。[br]
	## [br][b]为什么真实鼠标每移动一像素都会踩到[/b]：[code]show_lines[/code] 由
	## [code]CombatHoverController.update[/code] 在每次鼠标移动时调用——第二次移动
	## 就已经中招，不是罕见路径。[br]
	## [br][b]为什么断言「跟着走」而不是「等于光标 + 14」[/b]：后者要把生产代码的
	## 坐标换算在测试里再抄一遍（两处口径迟早漂移）；「挪一点 → 盒子挪一点」是同一个
	## 性质的更粗但更强的表述——缺陷态下距离是几百像素，不是几十。
	# Arrange
	await _open_battle_with_technique()
	var index: int = _technique_index()
	_hover_hand_card(index)
	var tip: Control = _tooltip_node()
	assert_not_null(tip, "前置：浮窗节点应已装配")
	if tip == null:
		return
	assert_gt(_tooltip_lines().size(), 0, "前置：第一次悬停应有内容")
	var first: Vector2 = tip.position
	# Act——光标在同一张卡上右移 14px（真实鼠标挪一格）
	var node: Control = _hand_card_node(index)
	_hover_hand_card_at(node, Vector2(node.size.x * 0.5 + 14.0, node.size.y * 0.25))
	assert_gt(_tooltip_lines().size(), 0, "前置：第二次悬停仍应命中手牌")
	var moved: Vector2 = tip.position
	# Assert
	assert_lt(moved.distance_to(first), 40.0,
			"盒子应随光标平移：第一次=%s 第二次=%s" % [str(first), str(moved)])
	assert_true(tip.is_visible_in_tree(), "第二次悬停后浮窗仍应在树内可见")


# ═══════════════════════════════════════════════════════════════════════════════
# 内部：开战 + 悬停驱动
# ═══════════════════════════════════════════════════════════════════════════════

## 开一场打到出牌阶段的仗，并把 [param p_card_id] 这张卡塞进手牌第 0 位。[br]
## [br][b]为什么参数化[/b]：本文件要考察两类卡——治疗类功法（手牌浮窗的效果行）
## 与有平加成的法宝（整卡浮窗的加成行）。同一套夹具换个卡种即可，不必各写一遍。
func _open_battle_with_card(p_card_id: StringName) -> void:
	setup(false)
	driver = DragDriverScript.new()
	driver.call(&"setup", Callable(self, "_root"))
	confirm_deploy()
	assert_true(drive_to_play(), "前置：应进入出牌阶段")
	technique_id = int(SeedScript.make_card(p_card_id))
	assert_gt(technique_id, 0, "前置：卡实例应创建成功")
	var hand: Array = cs.get_hand()
	hand.insert(0, technique_id)
	cs.call(&"set_hand", hand)
	_refresh_hand()
	await _settle()


## 塞一张功法卡开战（手牌浮窗 / 槽位浮窗用——那两条考察的是「卡名与效果」）。
func _open_battle_with_technique() -> void:
	await _open_battle_with_card(TECHNIQUE_ID)


## 手牌区重画（手牌是直接塞进战斗系统的，没有 [code]hand_changed[/code] 信号）。
func _refresh_hand() -> void:
	var wiring: Variant = scene.get("interaction_wiring")
	assert_not_null(wiring, "前置：交互接线应在")
	if wiring == null:
		return
	var hand_wiring: Variant = (wiring as Object).get("hand_wiring")
	if hand_wiring != null:
		hand_wiring.call(&"refresh")


## 放两帧让容器完成布局（[constant Control.NOTIFICATION_SORT_CHILDREN] 晚于
## [code]add_child[/code] 那一帧——不等的话所有卡都还叠在原点，坐标全错）。
func _settle() -> void:
	await get_tree().process_frame
	await get_tree().process_frame


## 那张卡此刻在手牌里的下标（装 / 卸会改变手牌顺序，不能写死 0）。[br]
## [br][b]为什么按实例 ID 现查[/b]：装上去时卡离开手牌（后面的往前顶），
## 卸下时回到[b]末尾[/b]——固定下标第二轮抓到的就是另一张牌。
func _card_index() -> int:
	var raw: Variant = _root().call("interaction").call("hand_snapshot")
	var snapshot: Array = raw if raw is Array else []
	for i: int in range(snapshot.size()):
		if int((snapshot[i] as Dictionary).get("card_instance_id", -1)) == technique_id:
			return i
	return -1


## 手牌卡下标（[method _card_index] 的别名——本文件多处读作「功法」）。
func _technique_index() -> int:
	return _card_index()


## 悬停手牌第 [param p_index] 张卡，返回浮窗当时的行。[br]
## [br][b]取卡内偏上的一点[/b]：末位卡的中心会落进底栏避让带（输入层把底栏那一条
## 让给按钮），那一小块上根本收不到鼠标移动——真实玩家也扫不到。
func _hover_hand_card(p_index: int) -> Array:
	assert_gte(p_index, 0, "前置：功法卡应在手牌里")
	var node: Control = _hand_card_node(maxi(p_index, 0))
	assert_not_null(node, "前置：手牌第 %d 张应有卡节点" % p_index)
	if node == null:
		return []
	return _hover_hand_card_at(node, Vector2(node.size.x * 0.5, node.size.y * 0.25))


## 悬停手牌某张卡的[b]卡内某一点[/b]（第二次悬停要挪一点，见那条用例的说明）。
func _hover_hand_card_at(p_card: Control, p_local: Vector2) -> Array:
	_move_to(driver.call(&"point_in_viewport", p_card, p_local))
	return _tooltip_lines()


## 悬停角色卡（取卡内偏上的一点——中心落在 HP 条那一段，避开卡上的槽位格）。
func _hover_ally_card(p_character_id: int) -> Array:
	var card: Control = _stage().call(&"get_card", p_character_id) as Control
	assert_not_null(card, "前置：角色 %d 应有卡" % p_character_id)
	if card == null:
		return []
	_move_to(driver.call(&"point_in_viewport", card,
			Vector2(card.size.x * 0.5, card.size.y * 0.28)))
	return _tooltip_lines()


## 悬停某一格图标（局部坐标向卡要——几何只有一个定义处）。
func _hover_slot(p_character_id: int, p_slot_type: int,
		p_slot_index: int) -> Array:
	var card: Control = _stage().call(&"get_card", p_character_id) as Control
	assert_not_null(card, "前置：角色 %d 应有卡" % p_character_id)
	if card == null:
		return []
	var rect: Variant = card.call(&"binding_slot_rect_local", p_slot_type, p_slot_index)
	assert_true(rect is Rect2 and (rect as Rect2).size.x > 0.0,
			"前置：应取到槽位矩形")
	if not (rect is Rect2):
		return []
	_move_to(driver.call(&"point_in_viewport", card, (rect as Rect2).get_center()))
	return _tooltip_lines()


## 投递一次鼠标移动到某视口坐标（悬停的唯一入口——按下 / 释放之外的第三条路）。
func _move_to(p_viewport_pos: Vector2) -> void:
	driver.call(&"push_motion", p_viewport_pos, p_viewport_pos + Vector2(1.0, 1.0))


## 浮窗当前显示的行（浮窗未装配时为空数组——前置断言会先报出来）。
func _tooltip_lines() -> Array:
	var tooltip: Variant = _interaction().call(&"get_tooltip")
	assert_not_null(tooltip, "前置：悬停浮窗应已装配")
	if tooltip == null:
		return []
	return tooltip.call(&"current_lines") as Array


## 浮窗[b]节点本体[/b]（可见性与矩形断言的落点；未装配返回 null）。[br]
## [br][b]为什么与 [method _tooltip_lines] 同一个来源[/b]：拿行与拿节点必须是同一个
## 对象——分两处取会写出「A 有内容、B 不可见」这种谁也判不清的断言。
func _tooltip_node() -> Control:
	var mount: Variant = _interaction()
	if mount != null and (mount as Object).has_method(&"get_tooltip"):
		return (mount as Object).call(&"get_tooltip") as Control
	return null


## 浮窗的宿主（浮窗矩形「落在里面」的那一个矩形——浮窗的父节点）。[br]
## [br][b]为什么问父节点而不是写死全屏 1920×1080[/b]：浮窗坐标是宿主局部坐标，
## 宿主由夹具给尺寸（默认 1280×720）；写死一个屏幕尺寸会让断言与坐标口径分家。
func _tooltip_host(p_tooltip: Control) -> Control:
	var parent: Node = p_tooltip.get_parent()
	assert_true(parent is Control, "前置：浮窗的父节点应是 Control（宿主）")
	return parent as Control


## 手牌第 [param p_index] 张的卡节点。
func _hand_card_node(p_index: int) -> Control:
	var hand: Variant = _root().get("hand_area")
	return (hand as Object).call(&"get_card", p_index) as Control


## 手牌第 [param p_index] 张卡中心的视口坐标。
func _hand_card_point(p_index: int) -> Vector2:
	var card: Control = _hand_card_node(p_index)
	assert_not_null(card, "前置：手牌第 %d 张应存在" % p_index)
	if card == null:
		return Vector2.ZERO
	return driver.call(&"control_center_in_viewport", card)


## 我方 / 敌方角色卡中心的视口坐标（装佩拖拽的落点）。
func _card_point(p_character_id: int) -> Vector2:
	var card: Control = _stage().call(&"get_card", p_character_id) as Control
	assert_not_null(card, "前置：角色 %d 应有卡" % p_character_id)
	if card == null:
		return Vector2.ZERO
	return driver.call(&"control_center_in_viewport", card)


## 一次完整的真实拖拽（按下 → 两次移动越过 8px 阈值 → 松手）。
func _drag(p_from: Vector2, p_to: Vector2) -> void:
	driver.call(&"push_mouse", p_from, true)
	driver.call(&"push_motion", p_from.lerp(p_to, 0.5), p_from)
	driver.call(&"push_motion", p_to, p_from)
	driver.call(&"push_mouse", p_to, false)
	await _settle()


## 战场门面与角色卡装配台。
func _stage() -> Variant:
	return _root().get("actor_stage")


## 出牌交互层（浮窗挂在它下面）。
func _interaction() -> Variant:
	return _root().call(&"interaction")


## 战斗状态表（ATK / DEF / 装备加成的唯一读入口所在）。
func _roster() -> Variant:
	return cs.call(&"_get_roster_state")

extends "res://tests/integration/combat_ui/full_battle_fixture.gd"
## 战斗内「拖拽装佩 / 卸下」的端到端用例（本轮·范围：只做拖拽这一条路）。[br]
## [br][b]锁定的两条语义[/b]：[br]
##   ① 手牌里的[b]功法 / 法宝[/b]卡拖到我方角色卡上 = [b]装到该角色身上[/b]
##      ——不是「打出」（不扣费、不进弃牌堆），也不是「取消」；[br]
##   ② 角色卡槽位上[b]已装备[/b]的功法 / 法宝拖到「手牌区」= [b]卸下[/b]
##      ——槽位清空、卡回到手牌、不进弃牌堆。[br]
## [br][b]为什么用真实 [code]push_input[/code][/b]：这条链的缺陷恰恰落在
## 「事件能不能从视口走到手势层」这一段——本仓库已有先例（备战角色卡点不动、
## 出牌层吞掉顶栏），都是直调内部方法测不出来的。故按下 / 移动 / 松手三件事
## 全部经 [code]Viewport.push_input[/code] 投递，坐标经
## [code]get_global_transform_with_canvas()[/code] 换算。[br]
## [br][b]为什么是集成而不是单元[/b]：装佩要真跑
## [code]CharacterEquip[/code] → [code]BindingManager[/code] 三索引，
## 卸下要真读绑定记录；桩断言等于断言自己造的假数据。[br]
## [br][b]结算只有一套[/b]：本用例不碰 [code]src/feature/binding/*[/code]，
## 装佩的判定与文案全部来自 [code]character_equip.gd[/code]。
##
## 来源: design/ux/interaction-patterns.md §装备拖拽（Equip Drag）、ADR-0013 §关键接口、
## ADR-0031 §2（零状态所有权）、GDD binding-system.md §1、GDD card-system.md §卡牌类型。

## 具名功法模板（[code]type = 1[/code] 才进功法位——真模板，不造资源）。
const TECHNIQUE_ID: StringName = &"ku_mu_feng_chun_jue"
## 功法绑定位类型（与 [code]CharacterEquip.SLOT_GONGFA[/code] 同值）。
const SLOT_GONGFA: int = 0
const DragDriverScript := preload("res://tests/integration/combat_ui/real_input_click_driver.gd")

## 视图 → 视口坐标的驱动（真实投递）。
var driver: RefCounted = null
## 本用例放进手牌的那张功法卡的实例 ID。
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
	# 否则下一个用例会看到「上一场装上去的那张」（「功法位应空出」这类断言随之失真）。
	for cid: int in char_ids:
		for raw: Variant in BindingManager.get_binding_ids_by_character(cid):
			BindingManager.remove_binding(int(raw))
	await teardown()


# ═══════════════════════════════════════════════════════════════════════════════
# ① 手牌功法卡 → 我方角色卡 = 装佩
# ═══════════════════════════════════════════════════════════════════════════════

func test_technique_card_dragged_onto_ally_equips_without_playing() -> void:
	## 功法卡拖到我方角色卡上 → 进该角色的功法位，[b]不是打出[/b]。[br]
	## [br][b]为什么同时锁「不扣费 / 不进弃牌堆」[/b]：装佩若走成打出，症状是
	## 玩家白丢一张功法（灵力扣了、卡进了弃牌堆），而他以为只是「装上去」——
	## 卡在角色身上也看得见，两边的迹象互相矛盾，最难归因。[br]
	## [br][b]手牌少一张是需求明写的[/b]：卡进了角色槽位就不能同时留在手里。
	# Arrange
	await _open_battle_with_technique()
	var ally_id: int = int(char_ids[0])
	var hand_before: int = cs.get_hand().size()
	var cost_before: int = int(CostSystem.get_current_cost())
	var discard_before: int = cs.get_discard_pile().size()
	assert_true(cs.get_hand().has(technique_id), "前置：功法卡应在手牌里")
	# Act——真实投递：按下手牌 → 移动越过阈值 → 松在我方角色卡上
	_drag(_hand_card_point(0), _card_point(ally_id))
	# Assert
	assert_eq(int(BindingManager.get_character_by_card(technique_id)), ally_id,
			"功法卡应进入该角色的功法位")
	assert_eq(int(BindingManager.count_bound_slots(ally_id, SLOT_GONGFA)), 1,
			"功法位应占一格")
	assert_false(cs.get_hand().has(technique_id), "装佩不是打出——卡应离开手牌")
	assert_eq(cs.get_hand().size(), hand_before - 1, "手牌应少一张")
	assert_eq(int(CostSystem.get_current_cost()), cost_before, "装佩不扣灵力")
	assert_eq(cs.get_discard_pile().size(), discard_before, "装佩不进弃牌堆")


func test_equipped_card_shows_on_the_character_card() -> void:
	## 装上之后角色卡上[b]看得见[/b]那一格（功法计数 1）。[br]
	## [br][b]为什么这条也要锁[/b]：绑定表写进去了但卡面不刷新，玩家看到的是
	## 「拖上去什么都没发生」——他会再拖一次，第二次被绑定系统按
	## [code]stack_limit[/code] 叠层或拒绝，界面却仍无变化。
	# Arrange
	await _open_battle_with_technique()
	var ally_id: int = int(char_ids[0])
	# Act
	_drag(_hand_card_point(0), _card_point(ally_id))
	# Assert
	var card: Control = _stage().call(&"get_card", ally_id) as Control
	assert_not_null(card, "前置：该角色应有卡")
	assert_eq(int(card.get(&"gongfa_count")), 1, "角色卡上应显示一格功法")


# ═══════════════════════════════════════════════════════════════════════════════
# ② 槽位上的功法 → 手牌区 = 卸下
# ═══════════════════════════════════════════════════════════════════════════════

func test_equipped_slot_dragged_to_hand_area_unequips() -> void:
	## 槽位上的功法拖到「手牌区」→ 卸下，卡回到手里，槽位空出。[br]
	## [br][b]为什么回到手牌而不是弃牌堆[/b]：卸下的语义是「原样退回」，不是消耗；
	## 而且卡本来就是从这只手里拖上去的——玩家做完一个可逆动作后应该能再用它。[br]
	## [br][b]为什么落点要定义成「手牌区」[/b]：屏幕下半的唯一去处就是手牌，
	## 让玩家去找一个专门的卸下按钮是另一条路（本轮不加按钮）。
	# Arrange
	await _open_battle_with_technique()
	var ally_id: int = int(char_ids[0])
	_drag(_hand_card_point(0), _card_point(ally_id))
	assert_eq(int(BindingManager.get_character_by_card(technique_id)), ally_id,
			"前置：功法卡应先装在该角色身上")
	var hand_after_equip: int = cs.get_hand().size()
	var discard_before: int = cs.get_discard_pile().size()
	# Act——从角色卡拉出，松在手牌区
	_drag(_slot_point(ally_id, SLOT_GONGFA, 0), _hand_drop_point())
	# Assert
	assert_eq(int(BindingManager.get_character_by_card(technique_id)), -1,
			"槽位应清空——卡回到未绑定状态")
	assert_eq(int(BindingManager.count_bound_slots(ally_id, SLOT_GONGFA)), 0,
			"功法位应空出")
	assert_true(cs.get_hand().has(technique_id), "卡应回到手牌")
	assert_eq(cs.get_hand().size(), hand_after_equip + 1, "手牌应回一张")
	assert_eq(cs.get_discard_pile().size(), discard_before, "卸下不进弃牌堆")


func test_unequip_clears_the_character_card_icon() -> void:
	## 卸下之后角色卡上的那一格[b]消失[/b]（计数回 0）——与 ① 的卡面刷新对称。
	# Arrange
	await _open_battle_with_technique()
	var ally_id: int = int(char_ids[0])
	_drag(_hand_card_point(0), _card_point(ally_id))
	# Act
	_drag(_slot_point(ally_id, SLOT_GONGFA, 0), _hand_drop_point())
	# Assert
	var card: Control = _stage().call(&"get_card", ally_id) as Control
	assert_not_null(card, "前置：该角色应有卡")
	assert_eq(int(card.get(&"gongfa_count")), 0, "卸下后卡面不该还画着那一格")


# ═══════════════════════════════════════════════════════════════════════════════
# ③ 既有语义不许被这条新分支改坏
# ═══════════════════════════════════════════════════════════════════════════════

func test_click_on_ally_still_switches_caster() -> void:
	## 点我方角色卡 = 切施法者（未拿卡时）——本轮只加拖拽分支，点击这条路不动。[br]
	## [br][b]为什么必须在本文件里锁[/b]：装备分支插在「落点是我方角色」上，
	## 而「点我方角色」用的是同一个命中结果——两者若共用一段判定，很容易
	## 把点击也一并吃掉（玩家再也换不了人）。
	# Arrange
	await _open_battle_with_technique()
	var other_id: int = int(char_ids[1])
	assert_ne(other_id, int(cs.call(&"get_current_phase")), "占位断言不影响语义")
	# Act——真实点击（不拖动：位移 0 < 8px 阈值）
	driver.call(&"click", _card_point(other_id))
	# Assert
	assert_eq(int(_stage().call(&"current_caster_id")), other_id,
			"点我方角色应切换施法者")


func test_enemy_card_drag_onto_ally_still_switches_caster() -> void:
	## [b]非[/b]功法 / 法宝卡拖到我方角色上仍是「切施法者」——本条钉住分流写反的形态
	## （把「可装佩」判成「不可装佩」会让火符变成装到人身上）。[br]
	## [br][b]为什么断言 [code]current_caster_id[/code] 而不是返回值[/b]：玩家看得见的
	## 后果是「谁在行动」，返回值是实现细节。
	# Arrange
	await _open_battle_with_technique()
	var ally_id: int = int(char_ids[0])
	var other_id: int = int(char_ids[1])
	var attack_index: int = _basic_attack_index()
	assert_gt(attack_index, 0, "前置：手上应有基础攻击（索引 0 是功法卡）")
	# Act——把攻击卡拖到另一个道友身上
	_drag(_hand_card_point(attack_index), _card_point(other_id))
	# Assert
	assert_eq(int(_stage().call(&"current_caster_id")), other_id, "应切换施法者")
	assert_false(cs.get_hand().is_empty(), "卡还拎在手里——不该被这一下打出去")
	assert_eq(int(BindingManager.get_character_by_card(ally_id)), -1, "不该凭空装到人身上")


# ═══════════════════════════════════════════════════════════════════════════════
# 内部：开战 + 手牌里放一张功法卡
# ═══════════════════════════════════════════════════════════════════════════════

## 开一场打到出牌阶段的仗，并把一张功法卡塞进手牌第 0 位。[br]
## [br][b]为什么塞手牌而不是塞卡组[/b]：开局只抽 4 张，功法卡排在卡组末尾永远抽不到；
## 本用例要考的是「拖这张卡」，不是「抽到这张卡」。
func _open_battle_with_technique() -> void:
	setup(false)
	driver = DragDriverScript.new()
	driver.call(&"setup", Callable(self, "_root"))
	confirm_deploy()
	assert_true(drive_to_play(), "前置：应进入出牌阶段")
	technique_id = int(SeedScript.make_card(TECHNIQUE_ID))
	assert_gt(technique_id, 0, "前置：功法卡实例应创建成功")
	var hand: Array = cs.get_hand()
	hand.insert(0, technique_id)
	cs.call(&"set_hand", hand)
	_refresh_hand()
	await _settle()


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


## 手牌第 [param p_index] 张卡的中心（核对用；拖动起点取它）。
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


## 手牌里第一张基础攻击的索引（索引 0 已被功法卡占用）。
func _basic_attack_index() -> int:
	return 1


func _stage() -> Variant:
	return _root().get("actor_stage")


## 我方 / 敌方角色卡中心的视口坐标。
func _card_point(p_character_id: int) -> Vector2:
	var card: Control = _stage().call(&"get_card", p_character_id) as Control
	assert_not_null(card, "前置：角色 %d 应有卡" % p_character_id)
	if card == null:
		return Vector2.ZERO
	return driver.call(&"control_center_in_viewport", card)


## 建成后角色卡上第 [param p_slot_type] 类第 [param p_index] 格图标的视口坐标。[br]
## [br][b]为什么向卡要局部坐标再由驱动换算[/b]：图标几何是卡自己的绘制坐标
## （[code]CharacterCardStyle[/code]），在用例里重算一份必然与画面对不上。
func _slot_point(p_character_id: int, p_slot_type: int, p_index: int) -> Vector2:
	var card: Control = _stage().call(&"get_card", p_character_id) as Control
	assert_not_null(card, "前置：角色 %d 应有卡" % p_character_id)
	if card == null:
		return Vector2.ZERO
	var local: Variant = card.call(&"binding_slot_center_local", p_slot_type, p_index)
	assert_true(local is Vector2 and (local as Vector2) != Vector2.ZERO,
			"前置：应取到槽位图标中心")
	return driver.call(&"point_in_viewport", card, local)


## 手牌区落点的视口坐标（区域内靠下、避开角色卡与底栏——见 [method hand_drop_rect]）。
func _hand_drop_point() -> Vector2:
	var hand: Control = _root().get("hand_area") as Control
	assert_not_null(hand, "前置：手牌区应在")
	if hand == null:
		return Vector2.ZERO
	var rect: Variant = hand.call(&"hand_drop_rect")
	assert_true(rect is Rect2 and (rect as Rect2).size.y > 0.0,
			"前置：手牌区落点矩形应非空")
	var local: Vector2 = (rect as Rect2).get_center()
	return driver.call(&"point_in_viewport", hand, local)


## 一次完整的真实拖拽：按下 [param p_from] → 两次移动（第一次即越过 8px 阈值）→
## 在 [param p_to] 松手。[br]
## [br][b]为什么移动要分两次[/b]：手势层「刚越过阈值」那一下起幽灵、之后的移动跟手，
## 两次能把这两段都走到（只发一次的话幽灵起是起了，但没跟到落点）。
func _drag(p_from: Vector2, p_to: Vector2) -> void:
	driver.call(&"push_mouse", p_from, true)
	driver.call(&"push_motion", p_from.lerp(p_to, 0.5), p_from)
	driver.call(&"push_motion", p_to, p_from)
	driver.call(&"push_mouse", p_to, false)
	await _settle()

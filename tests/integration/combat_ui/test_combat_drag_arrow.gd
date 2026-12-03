extends GutTest
## 拖拽箭头的视觉得证（本轮任务书 a/b/c 三条判据）。[br]
## [br][b]本文件锁定三条[/b]：[br]
##   a) [b]未拖拽时箭头不画[/b]——[method CombatDragVisual.arrow_visible] 为假；[br]
##   b) [b]拖到我方角色卡上 ⇒ 可放置；拖到空白区 ⇒ 无效[/b]——画的是哪一档、[br]
##   c) [b]几何函数不许被复制[/b]——箭头起点 = [code]HandArcRules.hand_card_position()[/code]
##      返回的那张牌的中心，用真手牌区（[HandArea]）算出来对。[br]
## [br][b]为什么 c 条要用真手牌区而不是桩[/b]：这条要证明的正是「没有另起一套几何」——
## 用桩就等于自己把那套几何又写了一遍，测试与被测代码一起漂，永远绿。[br]
## [br][b]为什么装置带一个不在原点的宿主[/b]：箭头全程只用全局坐标（同
## [code]DragGhost[/code] 先例）；把全局坐标当局部坐标用的写法在原点宿主上看不出来。[br]
## [br]来源: 本轮任务书判据 a/b/c、design/art/art-bible.md §4.1（松石青语义）、
## .claude/rules/ui-code.md（色盲可读——叉与颜色双通道）、
## 风格先例 tests/unit/combat_ui/test_combat_drag_visual.gd。

const Visual := preload("res://src/ui/combat/interaction/combat_drag_visual.gd")
const ArrowRules := preload("res://src/ui/combat/shared/drag_arrow_rules.gd")
const HandAreaScript := preload("res://src/ui/combat/layout/hand_area.gd")
const ArcRules := preload("res://src/ui/combat/shared/hand_arc_rules.gd")

## 手牌区尺寸（用例自己摆——不依赖真实战斗场景）。
const AREA: Vector2 = Vector2(1280, 720)
## 卡 ID 段（本文件独立，不与其它文件夹具冲突）。
const ID_BASE: int = 9100
const CARD_INDEX: int = 1
const CARD_ID: int = ID_BASE + CARD_INDEX
const ALLY_A: int = 8001
const ENEMY_A: int = 9001
## 我方角色卡 / 敌方角色卡的屏幕位置（互不重叠）。
const ALLY_RECT: Rect2 = Rect2(200, 300, 120, 160)
const ENEMY_RECT: Rect2 = Rect2(700, 120, 120, 160)


## 门面桩——命中（敌我两区）+ 矩形 + [b]真手牌区[/b]（判据 c 的关键：
## 箭头要问手牌区「这张牌的中心在哪」，故这里必须给真件）。
class FacadeStub extends RefCounted:
	var hand: Control = null

	func enemy_at(p_global_pos: Vector2) -> int:
		return ENEMY_A if ENEMY_RECT.has_point(p_global_pos) else -1

	func ally_at(p_global_pos: Vector2) -> int:
		return ALLY_A if ALLY_RECT.has_point(p_global_pos) else -1

	func target_rect(p_character_id: int) -> Rect2:
		if p_character_id == ALLY_A:
			return ALLY_RECT
		if p_character_id == ENEMY_A:
			return ENEMY_RECT
		return Rect2()

	func hand_area() -> Variant:
		return hand


## 供给桩——「这张卡能不能放在这个人身上」与卡名。
class ProviderStub extends RefCounted:
	var valid_targets: Array = [ENEMY_A]

	func card_name_of(_p_card_instance_id: int) -> String:
		return "测试牌"

	func is_valid_drop_target(_p_card_instance_id: int, p_character_id: int) -> bool:
		return valid_targets.has(p_character_id)


var host: Control = null
var hand_area: Control = null
var facade: FacadeStub = null
var provider: ProviderStub = null
var visual: RefCounted = null


func before_each() -> void:
	host = Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	# 宿主不在原点——全局/局部坐标混用会在这里暴露。
	host.position = Vector2(60, 40)
	add_child_autofree(host)
	hand_area = HandAreaScript.new()
	hand_area.size = AREA
	host.add_child(hand_area)
	hand_area.call(&"set_reduce_motion", true)  # 直跳终态——中心不落在动画中间态上
	hand_area.call(&"apply_hand", _cards(4))
	facade = FacadeStub.new()
	facade.hand = hand_area
	provider = ProviderStub.new()
	visual = Visual.new()
	visual.call(&"attach", host, facade, provider)


func after_each() -> void:
	hand_area = null


## 手牌快照工厂（带 card_instance_id——箭头按 ID 反查中心）。
func _cards(count: int) -> Array:
	var out: Array = []
	for i: int in range(count):
		out.append({
			"card_instance_id": ID_BASE + i,
			"name": "卡%d" % i, "cost": 1, "rarity": 1, "type": 1,
		})
	return out


# ═══════════════════════════════════════════════════════════════════════════════
# a) 未拖拽时箭头不画
# ═══════════════════════════════════════════════════════════════════════════════

func test_arrow_is_not_drawn_before_dragging() -> void:
	## 没拖 → 不画箭头（[method arrow_visible] 为假）。[br]
	## [br][b]为什么这条要先钉住[/b]：箭头挂在每帧的重绘路径上；「一直画着」这种
	## 缺陷在静态截图里看不出来（截图恰好都在拖拽中），只有这条断言挡得住。
	assert_false(bool(visual.call(&"arrow_visible")), "未拖拽时不该有箭头")


func test_arrow_disappears_on_release() -> void:
	## 松手即消失——[method end] 之后箭头不再可见。[br]
	## [br][b]为什么「消失」与「不画」是两条[/b]：前者是起过又收掉（end 路径），
	## 后者是从没起过；漏了 end 会让箭头留在屏上指着最后一次的落点。
	# Arrange
	visual.call(&"begin", CARD_ID, Vector2(400, 300))
	visual.call(&"follow", CARD_ID, ENEMY_RECT.get_center())
	assert_true(bool(visual.call(&"arrow_visible")), "前置：拖拽中应有箭头")
	# Act
	visual.call(&"end")
	# Assert
	assert_false(bool(visual.call(&"arrow_visible")), "松手后箭头应消失")
	assert_eq(int(visual.call(&"arrow_state")), ArrowRules.STATE_HIDDEN,
			"松手后状态回到未拖拽")


func test_arrow_appears_once_dragging() -> void:
	## 起拖 → 箭头出现（可见性单测的另一半：不能永远不画）。
	# Act
	visual.call(&"begin", CARD_ID, Vector2(400, 300))
	# Assert
	assert_true(bool(visual.call(&"arrow_visible")), "拖拽中应有箭头")


# ═══════════════════════════════════════════════════════════════════════════════
# b) 落点语义：我方角色卡 = 可放置；空白 = 无效
# ═══════════════════════════════════════════════════════════════════════════════

func test_drop_on_valid_ally_card_is_placeable() -> void:
	## 拖到我方角色卡上（这张卡对他生效）⇒ 状态为「可放置」。[br]
	## [br][b]为什么用我方而不是敌方[/b]：任务书这一条写的就是「指针在我方角色卡上」——
	## 治疗 / 装佩类的落点。判据本身对两边对称，用哪边都测得出，但口径照任务书。
	# Arrange
	provider.valid_targets = [ALLY_A]
	visual.call(&"begin", CARD_ID, Vector2(10, 10))
	# Act
	visual.call(&"follow", CARD_ID, ALLY_RECT.get_center())
	# Assert
	assert_eq(int(visual.call(&"arrow_state")), ArrowRules.STATE_VALID_TARGET,
			"我方角色卡上 = 可放置")


func test_drop_on_empty_area_is_invalid() -> void:
	## 拖到空白区 ⇒ 无效。[br]
	## [br][b]为什么这条最重要[/b]：无效却标成有效，玩家会在「看起来能放」的地方
	## 松手然后什么也不发生——试错感的来源就是这一条。
	# Arrange
	visual.call(&"begin", CARD_ID, Vector2(10, 10))
	# Act——远离我方区、敌方区与手牌带
	visual.call(&"follow", CARD_ID, Vector2(10, 10))
	# Assert
	assert_eq(int(visual.call(&"arrow_state")), ArrowRules.STATE_INVALID,
			"空白 = 无效")


func test_drop_on_hand_zone_is_valid_zone() -> void:
	## 落在手牌带内 ⇒ 合法落点区（回拖卸下那条路）。[br]
	## [br][b]为什么与角色卡分档[/b]：两者都承诺生效，但承诺的对象不同——
	## 一个是那个人，一个是那条带；落点框的画法也不同（粗环 / 细框）。
	# Arrange
	var zone: Rect2 = hand_area.call(&"hand_drop_rect")
	assert_gt(zone.size.y, 0.0, "前置：手牌区应给出落点矩形")
	visual.call(&"begin", CARD_ID, Vector2(10, 10))
	# Act
	visual.call(&"follow", CARD_ID, zone.get_center())
	# Assert
	assert_eq(int(visual.call(&"arrow_state")), ArrowRules.STATE_VALID_ZONE,
			"手牌带内 = 合法落点区")


func test_hit_but_not_valid_stays_invalid() -> void:
	## 命中了角色但这张卡对他不生效 ⇒ 无效（不因「压在带上」降级成合法区）。[br]
	## [br][b]为什么不能通融[/b]：指针压着的是那张卡，玩家指的是它——把落点解释成
	## 底下那条带，就是替玩家回答了一个他没问的问题。
	# Arrange——只有敌方生效，却拖到我方卡上
	provider.valid_targets = [ENEMY_A]
	visual.call(&"begin", CARD_ID, Vector2(10, 10))
	# Act
	visual.call(&"follow", CARD_ID, ALLY_RECT.get_center())
	# Assert
	assert_eq(int(visual.call(&"arrow_state")), ArrowRules.STATE_INVALID,
			"命中但不生效 = 无效")


func test_zone_rect_is_the_hand_drop_rect() -> void:
	## 合法区那一档圈的是[b]手牌区自己的落点矩形[/b]（与释放判据同源）。[br]
	## [br][b]为什么逐值相等[/b]：另算一个框（比如「手牌卡的位置」）会在手牌张数
	## 变化时与释放判据漂开——框说能放、松手却不生效。
	# Arrange
	var zone: Rect2 = hand_area.call(&"hand_drop_rect")
	visual.call(&"begin", CARD_ID, Vector2(10, 10))
	# Act
	visual.call(&"follow", CARD_ID, zone.get_center())
	# Assert
	assert_eq(visual.call(&"arrow_rect"), zone, "细框就是手牌区落点矩形")


func test_target_rect_marks_the_ally_card() -> void:
	## 可放置那一档圈的是[b]那张角色卡的全局矩形[/b]。[br]
	## [br][b]为什么不是手牌带[/b]：这一档承诺的是「装给这个人 / 打这个人」，
	## 圈错对象玩家就会以为松手会落在带上。
	# Arrange
	provider.valid_targets = [ALLY_A]
	visual.call(&"begin", CARD_ID, Vector2(10, 10))
	# Act
	visual.call(&"follow", CARD_ID, ALLY_RECT.get_center())
	# Assert
	assert_eq(visual.call(&"arrow_rect"), ALLY_RECT, "粗环就是那张卡的全局矩形")


# ═══════════════════════════════════════════════════════════════════════════════
# c) 几何不许被复制：起点 = hand_card_position() 的中心
# ═══════════════════════════════════════════════════════════════════════════════

func test_arrow_starts_at_the_hand_card_position_center() -> void:
	## 箭头起点 = [code]HandArcRules.hand_card_position()[/code] 给的中心
	## （换成本区全局坐标）——几何真源只有一处。[br]
	## [br][b]为什么这条能证伪「另起一套几何」[/b]：若绘制层自己用
	## [code]node.position + size/2[/code] 或「卡宽 / 2」重算，弧形抬升 / 响应式卡宽
	## 任何一处调参都会让两者不等；逐值比对钉住「同一次计算」。[br]
	## [br][b]为什么在此时 [code]get_card()[/code] 的 position 不再可信[/b]：
	## 卡的 position 是左上角、且在重排 Tween 期间是中间态——真源只能是纯函数。
	# Arrange
	var total: int = 4
	var pos: Dictionary = ArcRules.hand_card_position(CARD_INDEX, total,
			AREA.x, AREA.y)
	var expected: Vector2 = hand_area.get_global_transform_with_canvas() \
			* Vector2(float(pos["x"]), float(pos["y"]))
	# Act
	visual.call(&"begin", CARD_ID, Vector2(400, 300))
	# Assert
	var from: Vector2 = visual.call(&"arrow_from")
	assert_true(from.distance_to(expected) < 0.5,
			"起点应是那张牌的中心：期望 %s，实得 %s" % [str(expected), str(from)])


func test_arrow_from_tracks_the_card_not_the_pointer() -> void:
	## 起点跟着[b]被拖的那张牌[/b]，不跟着指针——拖拽中指针动、起点不动。[br]
	## [br][b]为什么单锁这条[/b]：「起点=指针」的退化解也能画出箭头（长度为零），
	## 只有把指针挪开再看起点才分得出来。
	# Arrange
	visual.call(&"begin", CARD_ID, Vector2(400, 300))
	var from_at_begin: Vector2 = visual.call(&"arrow_from")
	# Act
	visual.call(&"follow", CARD_ID, Vector2(900, 600))
	# Assert
	assert_eq(visual.call(&"arrow_from"), from_at_begin, "起点不随指针移动")
	assert_ne(visual.call(&"arrow_from"), Vector2(900, 600), "起点不是指针位置")


func test_different_cards_start_at_different_centers() -> void:
	## 拖不同的牌 → 起点落在各自的位置（不是常量、不是第一张）。[br]
	## [br][b]为什么用「不同」而不是某个坐标[/b]：本条要钉的是「起点按卡查」，
	## 具体坐标已由上一条逐值锁死。
	# Arrange
	visual.call(&"begin", ID_BASE + 0, Vector2(400, 300))
	var first: Vector2 = visual.call(&"arrow_from")
	visual.call(&"end")
	# Act
	visual.call(&"begin", CARD_ID, Vector2(400, 300))
	# Assert
	assert_ne(visual.call(&"arrow_from"), first, "不同卡的起点应不同")


func test_unknown_card_falls_back_to_the_pointer() -> void:
	## 卡不在手牌里（ID 查不到）→ 起点退成指针位置，而不是崩 / 或指到原点。[br]
	## [br][b]为什么必须退而非报错[/b]：手牌快照可能在拖拽中途刷新（打出别的牌）；
	## 视觉层挂在每帧路径上，一次空引用就是每帧崩一次。
	# Act
	visual.call(&"begin", 999999, Vector2(400, 300))
	# Assert
	assert_eq(visual.call(&"arrow_from"), Vector2(400, 300), "拿不到中心时退成指针位置")
	assert_true(bool(visual.call(&"arrow_visible")), "仍应画箭头（灰的也比没有好）")


# ═══════════════════════════════════════════════════════════════════════════════
# 4. 降级与颜色来源
# ═══════════════════════════════════════════════════════════════════════════════

func test_arrow_control_ignores_mouse() -> void:
	## 箭头覆盖全屏但[b]不参与命中测试[/b]——否则拖拽期间指针就到不了下面的角色卡，
	## 落点判定会与玩家看到的错开。
	# Act
	visual.call(&"begin", CARD_ID, Vector2(400, 300))
	var arrow: Control = visual.call(&"arrow")
	# Assert
	assert_not_null(arrow, "箭头控件应存在")
	assert_eq(arrow.mouse_filter, Control.MOUSE_FILTER_IGNORE, "箭头不该吃鼠标事件")


func test_arrow_colors_come_from_the_project_theme() -> void:
	## 可放置色 = art-bible 的松石青、无效色 = 灰阶；两者都不相等且都不是朱砂红。[br]
	## [br][b]为什么钉「不是朱砂红」[/b]：art-bible §4.1 明列朱砂红的语义是
	## 「生命在流动或消逝」并禁止用作交互高亮——把「拖错地方」染成危险色会让玩家
	## 以为扣了血。[br]
	## [br][b]为什么断言值而不是「读过主题」[/b]：本用例不在场景树里，
	## [code]get_theme_color[/code] 走的是引擎默认主题（返回 → 兜底 hex）；
	## 生产路径的主题取自 [code]theme/main.tres[/code]（token 名与生成器同源）。
	# Act
	var ok: Color = visual.call(&"arrow").call(&"success_color")
	var bad: Color = visual.call(&"arrow").call(&"invalid_color")
	# Assert
	assert_eq(ok, Color("#4A9494"), "可放置色 = 松石青（art-bible §4.1）")
	assert_eq(bad, Color("#98948C"), "无效色 = 辅助灰阶（art-bible §4.7.2）")
	assert_ne(ok, Color("#C23B3B"), "可放置色不该是朱砂红")


func test_without_facade_still_shows_the_arrow() -> void:
	## 门面未注入（装配点漏接）→ 箭头仍画（灰的），但不崩、不算出落点框。[br]
	## [br][b]为什么不是「什么都不画」[/b]：拖拽本身仍在进行——玩家至少该看到
	## 「我在拖」；门面缺失是装配缺陷，不该伪装成「没在拖」。
	# Arrange
	var bare: RefCounted = Visual.new()
	bare.call(&"attach", host, null, provider)
	# Act
	bare.call(&"begin", CARD_ID, Vector2(400, 300))
	bare.call(&"follow", CARD_ID, Vector2(700, 300))
	# Assert
	assert_true(bool(bare.call(&"arrow_visible")), "无门面时仍画箭头（灰的也比没有好）")
	assert_eq(int(bare.call(&"arrow_state")), ArrowRules.STATE_INVALID,
			"无门面 → 一律无效档")
	assert_eq(bare.call(&"arrow_rect"), Rect2(), "无门面 → 不画落点框")

extends GutTest
## 战斗拖拽的视觉反馈（本轮·需求 4）。[br]
## [br][b]本文件锁定三条[/b]：[br]
##   1. [b]幽灵跟手[/b]——拖起来后幽灵在光标处（不是原点、不是上次的位置）；[br]
##   2. [b]合法落点高亮[/b]——高亮矩形就是那个落点自己的全局矩形；[br]
##   3. [b]无效落点不高亮[/b]——高亮是「松手会生效」的唯一承诺，标了就必须生效。[br]
## [br][b]为什么第 3 条是重点[/b]：高亮与释放走的是[b]同一个判据[/b]
## （[code]CombatPlayProvider.is_valid_drop_target[/code]）；这条用例把「高亮过的地方
## 松手却不生效」这种最伤信任的缺陷钉住——玩家会因此不敢再用拖拽。[br]
## [br][b]装置为什么不用真场景[/b]：本类只做「坐标 → 画一笔」，与战场布局无关；
## 门面用桩（回答「这个坐标是谁」）才能把「高亮算错」与「命中测错」两类失败分开。
##
## 来源: 本轮任务书第 4 条、design/ux/interaction-patterns.md §装备拖拽（Equip Drag）、
## .claude/rules/ui-code.md（色盲可读——高亮不只靠颜色）、ADR-0031 §2.1。

const Visual := preload("res://src/ui/combat/interaction/combat_drag_visual.gd")
const Ghost := preload("res://src/ui/shared/drag_ghost.gd")

const CARD_HEAL: int = 42
const ENEMY_A: int = 9001
const ALLY_A: int = 8001
const CARD_NAME: String = "回春诀"
## 敌方卡与友方卡的屏幕位置（互不重叠——命中测试才分得清）。
const ENEMY_RECT: Rect2 = Rect2(700, 200, 120, 160)
const ALLY_RECT: Rect2 = Rect2(200, 400, 120, 160)


## 桩门面——回答「这个坐标命中谁」与「这个人在哪」。
class FacadeStub extends RefCounted:
	var enemy_rect: Rect2 = ENEMY_RECT
	var ally_rect: Rect2 = ALLY_RECT

	func enemy_at(p_global_pos: Vector2) -> int:
		return ENEMY_A if enemy_rect.has_point(p_global_pos) else -1

	func ally_at(p_global_pos: Vector2) -> int:
		return ALLY_A if ally_rect.has_point(p_global_pos) else -1

	func target_rect(p_character_id: int) -> Rect2:
		if p_character_id == ENEMY_A:
			return enemy_rect
		if p_character_id == ALLY_A:
			return ally_rect
		return Rect2()


## 桩供给——回答「这张卡能不能放在这儿」与「这张卡叫什么」。
class ProviderStub extends RefCounted:
	var names: Dictionary = {}
	## 合法的落点（不在其中 = 无效落点，不该高亮）。
	var valid_targets: Array = [ENEMY_A]

	func card_name_of(p_card_instance_id: int) -> String:
		return str(names.get(p_card_instance_id, ""))

	func is_valid_drop_target(_p_card_instance_id: int, p_character_id: int) -> bool:
		return valid_targets.has(p_character_id)


var host: Control = null
var facade: FacadeStub = null
var provider: ProviderStub = null
var visual: RefCounted = null


func before_each() -> void:
	host = Control.new()
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	# 宿主不在原点——幽灵若把全局坐标当成局部坐标用，下面的断理会立刻暴露。
	host.position = Vector2(120, 60)
	add_child_autofree(host)
	facade = FacadeStub.new()
	provider = ProviderStub.new()
	provider.names = {CARD_HEAL: CARD_NAME}
	visual = Visual.new()
	visual.call(&"attach", host, facade, provider)


# ═══════════════════════════════════════════════════════════════════════════════
# 1. 幽灵跟手
# ═══════════════════════════════════════════════════════════════════════════════

func test_begin_shows_ghost_with_the_card_name() -> void:
	## 拖起来 → 幽灵可见，且写着被拖卡的名字（玩家据此确认拎的是哪一张）。[br]
	## [br][b]为什么名字不能空着[/b]：空幽灵与「没在拖」在屏上分不出来。
	# Act
	visual.call(&"begin", CARD_HEAL, Vector2(400, 300))
	# Assert
	assert_true(bool(visual.call(&"is_dragging")), "幽灵应显示")
	assert_eq(str(visual.call(&"ghost_text")), CARD_NAME, "幽灵上写的是卡名")


func test_ghost_follows_the_cursor() -> void:
	## 幽灵跟着光标走——移动到新位置后幽灵的全局位置随之改变。[br]
	## [br][b]为什么断言「变了」而不是某个确切坐标[/b]：幽灵相对光标有一个固定偏移
	## （避免压住落点），偏移量属于画法细节；本条要锁的是「手一动它就动」。
	# Arrange
	visual.call(&"begin", CARD_HEAL, Vector2(400, 300))
	var before: Vector2 = _ghost_global_pos()
	# Act
	visual.call(&"follow", CARD_HEAL, Vector2(650, 500))
	# Assert
	assert_ne(_ghost_global_pos(), before, "幽灵应跟到新位置")
	assert_true(absf(_ghost_global_pos().x - 650.0) < 60.0
			and absf(_ghost_global_pos().y - 500.0) < 60.0,
			"幽灵应在光标附近（不飞回原点）: %s" % str(_ghost_global_pos()))


func test_ghost_lands_at_the_cursor_not_at_the_origin() -> void:
	## 起手位置就在光标处（不从原点飞入）。[br]
	## [br][b]为什么单锁这条[/b]：宿主不在原点时，「把全局坐标当局部坐标写进
	## [code]position[/code]」这个写法会画在偏移处——严重时整块幽灵在屏幕外，
	## 而代码「看起来是对的」。
	# Act
	visual.call(&"begin", CARD_HEAL, Vector2(800, 500))
	# Assert
	var pos: Vector2 = _ghost_global_pos()
	assert_true(absf(pos.x - 800.0) < 60.0 and absf(pos.y - 500.0) < 60.0,
			"幽灵应在起手光标处而非原点/宿主原点: %s" % str(pos))


func test_end_hides_the_ghost_and_the_highlight() -> void:
	## 收拖 → 幽灵与高亮一起消失（幂等）。
	# Arrange
	visual.call(&"begin", CARD_HEAL, ENEMY_RECT.get_center())
	visual.call(&"follow", CARD_HEAL, ENEMY_RECT.get_center())
	assert_true(bool(visual.call(&"has_highlight")), "前置：此时应有高亮")
	# Act
	visual.call(&"end")
	# Assert
	assert_false(bool(visual.call(&"is_dragging")), "幽灵应隐藏")
	assert_false(bool(visual.call(&"has_highlight")), "高亮应撤掉")


# ═══════════════════════════════════════════════════════════════════════════════
# 2. 合法落点高亮（需求 4 的后半句）
# ═══════════════════════════════════════════════════════════════════════════════

func test_valid_drop_highlights_the_target_rect() -> void:
	## 落在合法目标上 → 高亮矩形[b]就是那个目标的全局矩形[/b]。[br]
	## [br][b]为什么要求逐值相等[/b]：高亮画错位置（差一个父容器原点）时，
	## 玩家看到的是「圈住了旁边那张卡」——比没有高亮更糟。
	# Arrange
	visual.call(&"begin", CARD_HEAL, Vector2(10, 10))
	# Act
	visual.call(&"follow", CARD_HEAL, ENEMY_RECT.get_center())
	# Assert
	assert_true(bool(visual.call(&"has_highlight")), "合法落点应高亮")
	assert_eq(visual.call(&"highlight_rect"), ENEMY_RECT, "高亮的正是该目标的全局矩形")


func test_highlight_moves_with_the_cursor() -> void:
	## 光标移出落点 → 高亮撤掉；移回 → 又亮。[br]
	## [br][b]为什么锁「撤掉」[/b]：高亮留着不动等于告诉玩家「这里还能放」——
	## 松手却什么也不发生，正是试错感的来源。
	# Arrange
	visual.call(&"begin", CARD_HEAL, Vector2(10, 10))
	visual.call(&"follow", CARD_HEAL, ENEMY_RECT.get_center())
	# Act——移到空白
	visual.call(&"follow", CARD_HEAL, Vector2(10, 10))
	# Assert
	assert_false(bool(visual.call(&"has_highlight")), "空白处不该高亮")
	# Act——移回落点
	visual.call(&"follow", CARD_HEAL, ENEMY_RECT.get_center())
	assert_true(bool(visual.call(&"has_highlight")), "移回落点应再次高亮")


func test_invalid_target_is_not_highlighted() -> void:
	## 落点命中了一个角色，但这张卡[b]对他不生效[/b] → 不高亮。[br]
	## [br][b]需求 4 的「无效落点不执行」在视觉侧的对应物[/b]：不执行的前提是玩家
	## 看得出来它不会执行——高亮就是那个唯一承诺。
	# Arrange——友方对这张卡不生效（valid_targets 里只有敌人）
	visual.call(&"begin", CARD_HEAL, Vector2(10, 10))
	# Act
	visual.call(&"follow", CARD_HEAL, ALLY_RECT.get_center())
	# Assert
	assert_false(bool(visual.call(&"has_highlight")), "无效落点不该高亮")


func test_highlight_appears_when_the_ally_becomes_valid() -> void:
	## 同一处落点，卡换成对友方生效的 → 高亮出现（判据来自供给桩，不是写死的「只亮敌方」）。
	# Arrange
	provider.valid_targets = [ALLY_A]
	visual.call(&"begin", CARD_HEAL, Vector2(10, 10))
	# Act
	visual.call(&"follow", CARD_HEAL, ALLY_RECT.get_center())
	# Assert
	assert_true(bool(visual.call(&"has_highlight")), "对友方生效的卡应高亮友方")
	assert_eq(visual.call(&"highlight_rect"), ALLY_RECT, "高亮的是那位道友")


# ═══════════════════════════════════════════════════════════════════════════════
# 3. 降级与边界
# ═══════════════════════════════════════════════════════════════════════════════

func test_missing_name_falls_back_to_the_card_id() -> void:
	## 拿不到卡名（供给桩没有 / 卡不在快照里）→ 幽灵退成「卡片 N」而非空。[br]
	## [br][b]为什么不能空着[/b]：空幽灵与「没在拖」在屏上分不出来——玩家会以为
	## 拖拽没起来，再按一次。
	# Arrange——CARD_HEAL 不在 names 里
	provider.names = {}
	# Act
	visual.call(&"begin", CARD_HEAL, Vector2(400, 300))
	# Assert
	assert_eq(str(visual.call(&"ghost_text")), Visual.TEXT_UNKNOWN_CARD % CARD_HEAL,
			"退成卡 ID 文案")


func test_without_facade_nothing_is_drawn() -> void:
	## 门面未注入（装配点漏接）→ 不起幽灵也不崩。[br]
	## [br][b]为什么锁「不崩」[/b]：视觉层挂在输入路径上，一次空引用就是每帧崩一次。
	# Arrange
	var bare: RefCounted = Visual.new()
	bare.call(&"attach", host, null, provider)
	# Act
	bare.call(&"begin", CARD_HEAL, Vector2(400, 300))
	bare.call(&"follow", CARD_HEAL, ENEMY_RECT.get_center())
	# Assert
	assert_false(bool(bare.call(&"has_highlight")), "无门面时不高亮（也拿不到落点）")
	assert_eq(bare.call(&"highlight_rect"), Ghost.NO_RECT, "空矩形哨兵")


func test_ghost_control_ignores_mouse() -> void:
	## 幽灵覆盖全屏但[b]不参与命中测试[/b]——否则拖拽期间指针就到不了下面的角色卡，
	## 高亮与实际落点会指向不同的东西。
	# Act
	visual.call(&"begin", CARD_HEAL, Vector2(400, 300))
	var ghost: Control = visual.call(&"ghost")
	# Assert
	assert_not_null(ghost, "幽灵控件应存在")
	assert_eq(ghost.mouse_filter, Control.MOUSE_FILTER_IGNORE, "幽灵不该吃鼠标事件")


func test_attach_is_idempotent() -> void:
	## 重复挂载不重建控件（[code]setup[/code] 会再调一次）——否则会有两个幽灵叠着，
	## 一个跟手、一个留在原地。
	# Arrange
	var first: Control = visual.call(&"ghost")
	# Act
	visual.call(&"attach", host, facade, provider)
	# Assert
	assert_eq(visual.call(&"ghost"), first, "仍是同一个幽灵控件")


## 幽灵当前的全局位置（探针）。
func _ghost_global_pos() -> Vector2:
	return visual.call(&"ghost").call(&"ghost_global_pos")

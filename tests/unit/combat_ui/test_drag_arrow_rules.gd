extends GutTest
## 拖拽箭头「这条拖到哪儿有效」的语义判据（本轮·拖拽箭头提示）。[br]
## [br][b]本文件锁定三档语义[/b]：[br]
##   1. 落在[b]生效的角色[/b]上 → 可放置（[constant DragArrowRules.STATE_VALID_TARGET]）；[br]
##   2. 落在[b]合法落点区[/b]内 → 合法区（[constant DragArrowRules.STATE_VALID_ZONE]）；[br]
##   3. 其余（空白 / 命中了但不生效 / 区外）→ 无效（[constant DragArrowRules.STATE_INVALID]）。[br]
## [br][b]为什么要单测这个纯函数[/b]：判据会被箭头颜色与落点框粗细两处消费——
## 分头写迟早长出「箭头说能放、框说不能」的矛盾，而那正是玩家最不信任的一类
## 不一致。把判据钉在这里，绘制层就只剩「照状态画」。[br]
## [br][b]为什么「可放置」与「合法区」不能合成一级[/b]：两者都承诺生效，但承诺的
## 对象不同（那个人 / 那条带）；合成一级就等于让「圈住这张卡」与「圈住这条带」
## 用同一种画法，玩家读不出自己指的是哪一个。[br]
## [br]来源: 本轮任务书、.claude/rules/ui-code.md（色盲可读——形状与颜色双通道）、
## ADR-0031 §2.1、风格先例 tests/unit/combat_ui/test_combat_target_policy.gd。

const Rules := preload("res://src/ui/combat/shared/drag_arrow_rules.gd")

## 一个存在的角色 ID（判据只关心「≥0 = 命中了人」）。
const TARGET: int = 9001


# ═══════════════════════════════════════════════════════════════════════════════
# 1. 三档落定
# ═══════════════════════════════════════════════════════════════════════════════

func test_state_of_hit_and_valid_is_placeable() -> void:
	## 命中了角色且这张卡对他生效 → 可放置（画粗环）。[br]
	## [br][b]为什么这条是主线[/b]：拖牌打人就是这个游戏最频繁的一次手势——
	## 「这一下打得着」必须一眼可辨。
	# Act
	var state: int = Rules.state_of(TARGET, true, false)
	# Assert
	assert_eq(state, Rules.STATE_VALID_TARGET, "命中且生效 = 可放置")


func test_state_of_hit_but_invalid_is_not_placeable() -> void:
	## 命中了角色但这张卡对他不生效 → 无效（不承诺生效）。[br]
	## [br][b]为什么不能退化成「合法落点区」[/b]：指针压的是那张卡，底下那条手牌带
	## 不是玩家的意图所指——把「治不到的敌人」显示成「能放在这条带上」是错的答案。
	# Act
	var state: int = Rules.state_of(TARGET, false, true)
	# Assert
	assert_eq(state, Rules.STATE_INVALID, "命中但不生效 = 无效（不降级成区）")


func test_state_of_zone_hit_is_valid_zone() -> void:
	## 没命中角色、但落在手牌带内 → 合法落点区（画细框）。[br]
	## [br][b]为什么这一档必须存在[/b]：卸下装备 / 把牌放回手牌走的就是这条带——
	## 它承诺生效，但不该用「圈住那个人」的画法。
	# Act
	var state: int = Rules.state_of(-1, false, true)
	# Assert
	assert_eq(state, Rules.STATE_VALID_ZONE, "落在手牌带内 = 合法落点区")


func test_state_of_nothing_is_invalid() -> void:
	## 空白处（没命中角色也不在带内）→ 无效（灰箭头 + 小叉）。
	# Act
	var state: int = Rules.state_of(-1, false, false)
	# Assert
	assert_eq(state, Rules.STATE_INVALID, "空白 = 无效")


func test_state_of_valid_target_wins_over_zone() -> void:
	## 角色卡与手牌带同时命中（卡画在带之上）→ 取「可放置」。[br]
	## [br][b]为什么顺序不能反[/b]：命中测试也是「先角色后区」（玩家点到的就是看到的）；
	## 判据顺序与之不一致会让箭头指着带、而松手却作用在那个人身上。
	# Act
	var state: int = Rules.state_of(TARGET, true, true)
	# Assert
	assert_eq(state, Rules.STATE_VALID_TARGET, "同时命中时取可放置")


# ═══════════════════════════════════════════════════════════════════════════════
# 2. 状态 → 画什么（承诺生效 = 上色；无效 = 灰 + 叉）
# ═══════════════════════════════════════════════════════════════════════════════

func test_promises_effect_only_for_the_two_valid_states() -> void:
	## 「松手会生效」只对可放置与合法区成立——箭头只有这两档上色。[br]
	## [br][b]为什么与释放判据同源[/b]：上色却不生效是把玩家当试错机器。
	for state: int in [Rules.STATE_VALID_TARGET, Rules.STATE_VALID_ZONE]:
		assert_true(Rules.promises_effect(state), "状态 %d 应承诺生效" % state)
	for state: int in [Rules.STATE_INVALID, Rules.STATE_HIDDEN]:
		assert_false(Rules.promises_effect(state), "状态 %d 不该承诺生效" % state)


func test_draws_rect_matches_promise() -> void:
	## 落点框只在承诺生效时画——框是「这里能放」的承诺，无效区域画框等于说谎。
	assert_true(Rules.draws_rect(Rules.STATE_VALID_TARGET), "可放置要画框")
	assert_true(Rules.draws_rect(Rules.STATE_VALID_ZONE), "合法区要画框")
	assert_false(Rules.draws_rect(Rules.STATE_INVALID), "无效不画框")
	assert_false(Rules.draws_rect(Rules.STATE_HIDDEN), "未拖拽不画框")


func test_draws_arrow_for_every_dragging_state() -> void:
	## 只要在拖拽就有箭头——无效果区域也要画（灰箭头 + 小叉）。[br]
	## [br][b]为什么不画等于更好[/b]：「拖到这儿没用」本身就是这一帧要告诉玩家的
	## 事；不画会让玩家以为箭头坏了 / 拖拽掉了。
	assert_true(Rules.draws_arrow(Rules.STATE_VALID_TARGET), "可放置要画箭头")
	assert_true(Rules.draws_arrow(Rules.STATE_VALID_ZONE), "合法区要画箭头")
	assert_true(Rules.draws_arrow(Rules.STATE_INVALID), "无效也要画箭头（灰 + 叉）")
	assert_false(Rules.draws_arrow(Rules.STATE_HIDDEN), "未拖拽不画箭头")


func test_state_constants_are_distinct() -> void:
	## 四个状态常量互不相等——同值会让「未拖拽」与某一档在代码里无法区分。
	var states: Array = [Rules.STATE_HIDDEN, Rules.STATE_INVALID,
			Rules.STATE_VALID_ZONE, Rules.STATE_VALID_TARGET]
	for i: int in range(states.size()):
		for j: int in range(i + 1, states.size()):
			assert_ne(states[i], states[j], "状态常量 %d 与 %d 不该相等" % [i, j])


# ═══════════════════════════════════════════════════════════════════════════════
# 3. 箭头顶点（自交多边形会让三角化失败——顺序是能被断言的事实）
# ═══════════════════════════════════════════════════════════════════════════════

## 箭尾 / 箭身头端半宽、三角头长 / 半宽（取生产值——判据与绘制层同源）。
const TAIL_HALF: float = 1.5
const BODY_HALF: float = 3.0
const HEAD_LEN: float = 18.0
const HEAD_HALF: float = 9.0


## 三个点的有向面积（判断在中间那个点处是左转还是右转）。
func _turn(p_a: Vector2, p_b: Vector2, p_c: Vector2) -> float:
	var u: Vector2 = p_b - p_a
	var v: Vector2 = p_c - p_a
	return u.x * v.y - u.y * v.x


## 多边形是否[b]处处同向拐弯[/b]（凸且不自交）。[br]
## [br][b]为什么判「同向」而不是判「左转」[/b]：绕向取决于屏幕坐标与
## [code]orthogonal()[/code] 的方向约定，钉死某一向会让用例在约定变更时误红；
## 真正要挡的是[b]自交[/b]——自交的蝴蝶结必有一处反向拐弯，同向性正好是它的
## 可断言形式。[br]
## [br][b]为什么要逐顶点而不是看总面积[/b]：蝴蝶结的净面积可以不为零（两瓣抵消），
## 但它的子三角里必有一个翻面。
func _is_convex_wound(p_points: PackedVector2Array) -> bool:
	var n: int = p_points.size()
	if n < 3:
		return false
	var pos: int = 0
	var neg: int = 0
	for i: int in range(n):
		var t: float = _turn(p_points[i], p_points[(i + 1) % n], p_points[(i + 2) % n])
		if t > 0.0:
			pos += 1
		elif t < 0.0:
			neg += 1
	return pos == n or neg == n


func test_shaft_quad_is_convex_and_consistently_wound() -> void:
	## 箭身四边形是个[b]不自交的凸四边形[/b]——每个顶点同向拐弯。[br]
	## [br][b]为什么这条能挡住三角化失败[/b]：顶点顺序写错（尾上 → 头下 → 头上 →
	## 尾下）时，相邻两点会跳到轴的另一侧，某个顶点就反向拐弯。画面上「看着还行」，
	## 只有这条例外才会红。
	# Arrange——箭身足够长（135px >> 头长 18px）
	var quad: PackedVector2Array = Rules.shaft_quad(
			Vector2(100, 500), Vector2(100, 365), TAIL_HALF, BODY_HALF, HEAD_LEN)
	# Assert
	assert_eq(quad.size(), 4, "箭身是四边形")
	assert_true(_is_convex_wound(quad), "顶点应同向拐弯（反向 = 自交，三角化会失败）")


func test_shaft_quad_follows_the_arrow_axis() -> void:
	## 四个顶点分别在「箭轴两端 ± 半宽」上——尾两点在箭尾，头两点在头根。[br]
	## [br][b]为什么逐值锁[/b]：顺序对了但把尾宽当成头宽，形状仍是凸的
	## （同向性检查发现不了），只有比半宽才分得出来。
	# Arrange——竖直向上的一支箭：尾 (100,500)、尖 (100,365)，头根在 y=383
	var quad: PackedVector2Array = Rules.shaft_quad(
			Vector2(100, 500), Vector2(100, 365), TAIL_HALF, BODY_HALF, HEAD_LEN)
	# Assert——0/3 是尾侧（半宽 1.5），1/2 是头侧（半宽 3.0）
	assert_almost_eq(quad[0].y, 500.0, 0.01, "顶点 0 在箭尾")
	assert_almost_eq(quad[3].y, 500.0, 0.01, "顶点 3 在箭尾")
	assert_almost_eq(quad[1].y, 383.0, 0.01, "顶点 1 在三角头根部")
	assert_almost_eq(quad[2].y, 383.0, 0.01, "顶点 2 在三角头根部")
	assert_almost_eq(absf(quad[0].x - 100.0), TAIL_HALF, 0.01, "箭尾半宽")
	assert_almost_eq(absf(quad[1].x - 100.0), BODY_HALF, 0.01, "头根半宽")


func test_shaft_quad_is_empty_when_shorter_than_the_head() -> void:
	## 箭身短于一个三角头 → 返回空（不画箭身）。[br]
	## [br][b]为什么必须退成空而不是硬画[/b]：此时三角头的基点在箭尾[b]之后[/b]，
	## 四边形反向必然自交——那正是「牌中心与指针几乎重合」那一帧的三角化失败。
	## 空数组是「这一帧没有箭身」的诚实表达，绘制层跳过即可。
	# Arrange——10px 的箭身，短于 18px 的头
	var quad: PackedVector2Array = Rules.shaft_quad(
			Vector2(100, 500), Vector2(100, 490), TAIL_HALF, BODY_HALF, HEAD_LEN)
	# Assert
	assert_true(quad.is_empty(), "短于一个三角头时不画箭身")


func test_head_triangle_stays_pointed_when_the_shaft_is_short() -> void:
	## 箭身短于头长时，三角头[b]退到箭尾处[/b]仍是个正常的尖（不自交、不翻面）。[br]
	## [br][b]为什么要收住而不是照抄头长[/b]：基点越过箭尾会让底边落到箭尾另一侧，
	## 三角朝向就反了——玩家读到的是「箭头指回去」。
	# Arrange——10px 的箭身，三角头应收成 10px 而不是 18px
	var head: PackedVector2Array = Rules.head_triangle(
			Vector2(100, 500), Vector2(100, 490), HEAD_LEN, HEAD_HALF)
	# Assert——底边两点是「箭尾处 ± 半宽」，故比 y 而不是比点（点差着 9px 的横向偏移）
	assert_eq(head.size(), 3, "三角头是三个点")
	var has_tip: bool = false
	var base_hits: int = 0
	for point: Vector2 in head:
		if point.distance_to(Vector2(100, 490)) < 0.01:
			has_tip = true
		if absf(point.y - 500.0) < 0.01:
			base_hits += 1
	assert_true(has_tip, "三角头要含箭头尖")
	assert_eq(base_hits, 2, "底边两点都落在箭尾那条线上")
	assert_true(_is_convex_wound(head), "三角头不该翻面")


func test_head_triangle_collapses_when_tail_meets_tip() -> void:
	## 起点与终点重合（拿不到牌中心时退成指针起画）→ 空数组，不给 NaN。[br]
	## [br][b]为什么这条不能省[/b]：归一化零向量会得到 NaN 顶点，
	## [code]draw_colored_polygon[/code] 收到 NaN 会三角化失败并连刷错误——
	## 而「拖拽中手牌刷新、卡查不到」是每帧都会走到的路径。
	# Act
	var head: PackedVector2Array = Rules.head_triangle(
			Vector2(100, 500), Vector2(100, 500), HEAD_LEN, HEAD_HALF)
	# Assert
	assert_true(head.is_empty(), "零长度箭头不给顶点")

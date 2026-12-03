class_name DragArrowRules
extends RefCounted
## DragArrowRules —— 拖拽箭头「这条拖到哪儿有效」的语义判据纯函数。[br]
## [br][b]职责[/b]：把落点事实（命中了谁 / 那张卡对他生不生效 / 在不在合法落点区）
## 收敛成三档状态，供绘制层决定箭头颜色、末端记号与落点框粗细：[br]
##   - [constant STATE_VALID_TARGET]：可放置——指针在角色卡上且这张卡对他生效；[br]
##   - [constant STATE_VALID_ZONE]：合法落点区——手牌区（回拖卸下 / 放回原处）；[br]
##   - [constant STATE_INVALID]：无效果区域。[br]
## [br][b]为什么独立成纯函数[/b]：判据会被两处消费（箭头的颜色与落点框的粗细），
## 分头写就会出现「箭头说能放、框说不能」——那正是玩家最不信任的一类矛盾。
## 本类只吃值、不碰节点，边界（命中但不生效 / 命中且生效 / 都没命中）可零 UI 断言。[br]
## [br][b]纯函数[/b]（ADR-0031 Logic 内核模式）：无状态、无副作用、确定映射。[br]
## [br][b]为什么不用布尔「有效/无效」两级[/b]：可放置的目标要画[b]粗环[/b]、
## 合法落点区只画[b]细框[/b]——两者都是「松手会生效」，但承诺的对象不同
## （一个是那个人，一个是那条带）。合成一级就丢了这个区分。[br]
## [br][b]颜色不在这里定[/b]：色值一律从 [code]theme/main.tres[/code] 的
## [code]GamePalette[/code] 取（本类只给语义，绘制层给颜色）。
##
## @experimental
## 来源: 本轮任务书（拖拽箭头提示——参考《月圆之夜》）、
## design/art/art-bible.md §4.1（松石青 = 灵力运转）、ADR-0031 §2.1（瞬态交互视觉豁免）、
## 先例 [code]combat_target_policy.gd[/code]（语义判据单一定义处）。

## 无箭头（未拖拽 / 已松手）。
const STATE_HIDDEN: int = 0
## 无效果区域——箭头变灰、末端画叉。
const STATE_INVALID: int = 1
## 合法落点区（手牌区回拖卸下）——同色细框。
const STATE_VALID_ZONE: int = 2
## 可放置（指针在我方角色卡上且这张卡对他生效）——同色粗环。
const STATE_VALID_TARGET: int = 3


## 落点事实 → 箭头状态。[br]
## [br][param p_target_id] 落点命中的角色 ID（[code]-1[/code] = 没命中任何角色）。[br]
## [param p_target_valid] 这张卡对那个角色是否生效（判据归
## [code]CombatPlayProvider.is_valid_drop_target[/code]——本类只收结果）。[br]
## [param p_in_zone] 落点是否在合法落点区（手牌区）内。[br]
## [br][b]目标优先于区[/b]：角色卡画在手牌带之上，两者同时命中时玩家指的是那张卡
## （命中测试也是这个顺序——见 [code]CombatInputLayer.hit_test[/code]）。[br]
## [br][b]「命中了角色但不生效」不算区[/b]：指针压在一张治不到的敌人卡上时，
## 底下那条手牌带不是玩家的意图所指——落点是敌人，不是带。
static func state_of(p_target_id: int, p_target_valid: bool,
		p_in_zone: bool) -> int:
	# 命中了角色就先答「那个人」——不生效时直接无效，不往下看区
	# （见类文档「『命中了角色但不生效』不算区」）。
	if p_target_id >= 0:
		return STATE_VALID_TARGET if p_target_valid else STATE_INVALID
	if p_in_zone:
		return STATE_VALID_ZONE
	return STATE_INVALID


## 该状态是否承诺「松手会生效」（颜色取可放置色、而非灰）。[br]
## [br][b]与释放判据同源[/b]：高亮与箭头只对这两档上色——上色却不生效是把玩家
## 当试错机器（[code]CombatDragVisual[/code] 的类文档同款条款）。
static func promises_effect(p_state: int) -> bool:
	return p_state == STATE_VALID_TARGET or p_state == STATE_VALID_ZONE


## 该状态是否要画落点框（可放置 = 粗环；合法区 = 细框；无效 = 不画）。[br]
## [br][b]无效落点不画框[/b]：框是「这里能放」的承诺，无效区域画框等于说谎。
static func draws_rect(p_state: int) -> bool:
	return promises_effect(p_state)


## 该状态是否画箭头（只要在拖拽就有箭头——灰箭头也是信息）。[br]
## [br][b]与 [method draws_rect] 的区别[/b]：无效果区域仍要画一支灰箭头 + 小叉，
## 「拖到这儿没用」本身就是这一帧要告诉玩家的事；不画等于让玩家以为箭头坏了。
static func draws_arrow(p_state: int) -> bool:
	return p_state != STATE_HIDDEN


# ═══════════════════════════════════════════════════════════════════════════════
# 箭头本体的顶点（绘制层只管把这些点交给 draw_colored_polygon）
# ═══════════════════════════════════════════════════════════════════════════════

## 箭身四边形的四个顶点——尾细、靠箭头渐宽。[br]
## [br][b]为什么顶点顺序值得单列成纯函数[/b]：四个点写成「尾上 → 头下 → 头上 → 尾下」
## 就是一个自交的蝴蝶结，[code]draw_colored_polygon[/code] 的三角化会失败并连刷
## [code]Invalid polygon data, triangulation failed[/code]，而画面上「看着还行」——
## 只有箭身短到露馅时才看得出来。顺序是能被断言的事实，钉在这里，绘制层就只剩
## 「照点画」。[br]
## [br][param p_tail] 箭尾（被拖那张牌的中心）；[param p_tip] 箭头尖（指针）。[br]
## [param p_tail_half] 箭尾半宽；[param p_body_half] 靠箭头一端的半宽。[br]
## [param p_head_length] 三角头长（箭身须长过一个头才画）。[br]
## [br][b]顶点按周长绕圈排[/b]（同侧的两点相邻），得到凸四边形。[br]
## [br][b]箭身短于一个三角头时返回空[/b]：此时基点落在箭尾[b]之后[/b]，四边形反向、
## 必然自交；语义上也只剩箭头——「牌中心与指针几乎重合」是拖拽的常态而非异常。
static func shaft_quad(p_tail: Vector2, p_tip: Vector2, p_tail_half: float,
		p_body_half: float, p_head_length: float) -> PackedVector2Array:
	var delta: Vector2 = p_tip - p_tail
	var length: float = delta.length()
	if length <= p_head_length:
		return PackedVector2Array()
	var dir: Vector2 = delta / length
	var perp: Vector2 = dir.orthogonal()
	var base: Vector2 = p_tip - dir * p_head_length
	return PackedVector2Array([
		p_tail + perp * p_tail_half,
		base + perp * p_body_half,
		base - perp * p_body_half,
		p_tail - perp * p_tail_half,
	])


## 实心三角头的三个顶点。[br]
## [br][b]箭身不够一个头时长[/b]，基点在箭尾处（退成一枚短而宽的尖）——
## 与 [method shaft_quad] 的「返回空」配套：短箭只画这枚尖，不画箭身。
static func head_triangle(p_tail: Vector2, p_tip: Vector2, p_head_length: float,
		p_head_half: float) -> PackedVector2Array:
	var delta: Vector2 = p_tip - p_tail
	var length: float = delta.length()
	if length <= 0.0:
		return PackedVector2Array()
	var base: Vector2 = p_tip - (delta / length) * minf(p_head_length, length)
	var perp: Vector2 = (delta / length).orthogonal()
	return PackedVector2Array([
		p_tip,
		base + perp * p_head_half,
		base - perp * p_head_half,
	])

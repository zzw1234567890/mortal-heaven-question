class_name CombatDragArrow
extends Control
## CombatDragArrow —— 拖拽期「从被拖的牌指向指针」的方向箭头（参考《月圆之夜》）。[br]
## [br][b]职责[/b]：在拖拽期间画一条箭头——起点是[b]被拖那张牌的中心[/b]，
## 终点是指针；箭头自身的颜色 / 末端记号 / 落点框由「这一条拖到哪儿有效」
## 决定（判据归 [code]DragArrowRules[/code]，本类只负责把它画出来）。[br]
## [br][b]三档表达[/b]（[code]DragArrowRules[/code] 的状态）：[br]
##   - [b]可放置[/b]——松石青箭头 + 目标卡周围一圈高亮描边；[br]
##   - [b]合法落点区[/b]——松石青箭头 + 落点区一圈细框；[br]
##   - [b]无效[/b]——灰箭头，末端画一个小叉（箭头提前收住，叉不与箭头重叠）。[br]
## [br][b]为什么是「灰箭头 + 小叉」而不是只变灰[/b]：颜色是单通道，色弱玩家读不出；
## 形状（有叉 / 无叉）与颜色两通道同时表达同一个结论（.claude/rules/ui-code.md
## 「色盲可读」）。叉的形状也刻意不是「箭头反过来」——退回去会被读成「拖回去」。[br]
## [br][b]为什么不复用 [code]DragGhost[/code] 的落点高亮[/b]：那支高亮的颜色是项目
## 「当前这一项」的视觉语言（焦点环色），语义是「选中」；本类要表达的是
## 「松手会生效」（松石青 = 灵力在运转，art-bible §4.1 的语义域）。两件事共用一种
## 颜色会让玩家分不清「高亮 = 当前操作项」与「高亮 = 这里能放」。绘制的分工是：
## 幽灵的框管「圈住哪一块」，本类管「能不能放」。[br]
## [br][b]为什么不改 [code]DragGhost[/code][/b]：那个控件同时被背包 / 行囊界面
## 使用（那边的落点是列表行，没有「箭头指过来」这回事），把战场专用的三档语义
## 塞进共享控件会让另一处也跟着长出一套用不上的分支。[br]
## [br][b]全程只用全局坐标[/b]（同 [code]DragGhost[/code] 的先例）：绘制时统一减父
## 容器原点，于是「挂在原点的面板」与「挂在有偏移的战场里」是同一条路径。[br]
## [br][b]零状态所有权[/b]（ADR-0031 §2.1 瞬态交互视觉豁免）：拖拽结束即
## [method end]，不留任何跨手势数据；无 [code]_process()[/code]。[br]
## [br][b]色值不新造[/b]：松石青与灰阶都从 [code]theme/main.tres[/code] 的
## [code]GamePalette[/code] 现读（脱离项目主题启动时退到同名 hex 字面量——同
## [code]app_backdrop.gd[/code] 的先例）。本类不改主题。
##
## @experimental
## 来源: 本轮任务书（拖拽箭头提示——参考《月圆之夜》）、
## design/art/art-bible.md §4.1（松石青 = 灵力运转 / 朱砂红不做高亮）、
## .claude/rules/ui-code.md（色盲可读）、ADR-0031 §2.1、
## 先例 [code]drag_ghost.gd[/code]（瞬态拖拽视觉的画法单一定义处）。

## 「这一条拖到哪儿有效」的语义判据（状态常量在这里取，不再抄一份）。
const Rules := preload("res://src/ui/combat/shared/drag_arrow_rules.gd")

## 主题里承载语义色的自定义 type 与槽位名（与 [code]theme/main.tres[/code] 同源）。
const PALETTE_TYPE: StringName = &"GamePalette"
## 可放置 / 合法落点区的色槽（松石青——art-bible §4.1「灵力在运转」）。
const SUCCESS_KEY: StringName = &"accent_success"
## 无效落点的色槽（辅助文字灰阶——art-bible §4.7.2 的第三级）。
## [br][b]为什么不用朱砂红[/b]：art-bible §4.1 明列朱砂红的语义是「生命在流动或
## 消逝」，且禁止用作交互高亮——把「拖错地方」染成危险色会让玩家以为扣了血。
const INVALID_KEY: StringName = &"text_tertiary"
## 主题查不到时的兜底色（与生成器 [code]tools/gen_theme.gd[/code] 同源 hex）。
const FALLBACK_SUCCESS: Color = Color("#4A9494")
const FALLBACK_INVALID: Color = Color("#98948C")

## 箭尾半宽（px——「箭尾细」）。
const TAIL_HALF_WIDTH: float = 1.5
## 箭身靠箭头一端的半宽（px——由尾到头渐宽）。
const BODY_HEAD_HALF_WIDTH: float = 3.0
## 箭头三角长（px）。
const HEAD_LENGTH: float = 18.0
## 箭头三角底半宽（px——实心三角）。
const HEAD_HALF_WIDTH: float = 9.0
## 发光描边外扩量（px——半透的一圈，见类文档「带一点发光」）。
const GLOW_EXTRA: float = 3.0
## 发光不透明度（低——只做「灵力」的余韵，不喧宾夺主）。
const GLOW_ALPHA: float = 0.22
## 本体不透明度（略透——箭头压在卡面上时仍能看见底下的内容）。
const BODY_ALPHA: float = 0.92
## 无效落点：箭头收住、给叉留的间隙（px——叉不与箭头重叠）。
const CROSS_GAP: float = 10.0
## 小叉的臂长（px）与线宽（px）。
const CROSS_HALF: float = 7.0
const CROSS_WIDTH: float = 3.0
## 目标卡高亮描边的外扩量（px——画在卡缘[b]外面[/b]一圈，不压卡面内容）。
const RING_PAD: float = 4.0
## 目标卡高亮描边宽度（px——「一圈高亮描边」）。
const RING_WIDTH: float = 3.0
## 合法落点区细框宽度（px——比描边细，承诺的是「一条带」而不是「那个人」）。
const ZONE_FRAME_WIDTH: float = 2.0
## 箭头短于此长度就只画末端记号（卡中心与指针几乎重合时不做除法）。
const MIN_DRAW_LENGTH: float = 4.0

## 空矩形哨兵（无落点框）。
const NO_RECT: Rect2 = Rect2()

## 箭头起点（全局坐标）。
var _from_global: Vector2 = Vector2.ZERO
## 箭头终点 / 指针（全局坐标）。
var _to_global: Vector2 = Vector2.ZERO
## 当前状态（[code]DragArrowRules[/code] 的 STATE_*）。
var _state: int = Rules.STATE_HIDDEN
## 当前落点框（全局矩形；[constant NO_RECT] = 不画框）。
var _rect_global: Rect2 = NO_RECT


func _init() -> void:
	name = "CombatDragArrow"
	# 覆盖整块宿主：箭头可能落在任何位置。
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# 不参与命中测试——拖拽期间指针仍要能被下面的角色卡命中（同 DragGhost）。
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


## 起拖——定下箭头起点（被拖那张牌的中心 / 拖起来的那个槽位所在卡的中心）。[br]
## [br][param p_from_global] 起点全局坐标；传非有限值（[constant Vector2.INF]）
## 表示「拿不到起点」，此时退化为从指针起画（长度为零，只留末端记号）。[br]
## [param p_to_global] 当前指针位置（箭头立刻到位，不从原点飞入）。
func begin(p_from_global: Vector2, p_to_global: Vector2) -> void:
	_from_global = p_from_global if p_from_global.is_finite() else p_to_global
	_to_global = p_to_global
	_state = Rules.STATE_INVALID
	_rect_global = NO_RECT
	visible = true
	queue_redraw()


## 拖拽中——指针跟手 + 状态与落点框落定。[br]
## [br][b]只写四个成员[/b]：拖拽是每帧事件，这里做任何分配都会进热路径。
func follow(p_to_global: Vector2, p_state: int, p_rect_global: Rect2 = NO_RECT) -> void:
	if not visible:
		return
	_to_global = p_to_global
	_state = p_state
	_rect_global = p_rect_global if Rules.draws_rect(p_state) else NO_RECT
	queue_redraw()


## 收拖——箭头消失（幂等：没在拖时调用是安全的空操作）。
func end() -> void:
	visible = false
	_state = Rules.STATE_HIDDEN
	_rect_global = NO_RECT
	queue_redraw()


# === 探针（测试与截图取证用——不触及内部绘制路径）=============================

## 当前是否在画箭头（未拖拽时为 false）。[br]
## [br][b]与 [method arrow_state] 的分工[/b]：这条回答「画不画」，那条回答
## 「画成什么样」——把两者分开，用例才能分别钉住「松手即消失」与「三档语义」。
func arrow_visible() -> bool:
	return visible and Rules.draws_arrow(_state)


## 当前状态（[code]DragArrowRules.STATE_*[/code]）。
func arrow_state() -> int:
	return _state


## 箭头起点的全局坐标（用例据此断言「起点就是被拖那张牌的中心」）。
func arrow_from() -> Vector2:
	return _from_global


## 箭头终点（指针）的全局坐标。
func arrow_to() -> Vector2:
	return _to_global


## 当前落点框（全局矩形；无框为 [constant NO_RECT]）。
func arrow_rect() -> Rect2:
	return _rect_global


## 可放置色（松石青——从主题现读，脱离主题时退到同名 hex）。
func success_color() -> Color:
	return _palette_color(SUCCESS_KEY, FALLBACK_SUCCESS)


## 无效色（辅助灰阶——从主题现读，脱离主题时退到同名 hex）。
func invalid_color() -> Color:
	return _palette_color(INVALID_KEY, FALLBACK_INVALID)


# === 绘制 =====================================================================

## 画箭头本体（发光 + 实心三角头）与落点框 / 小叉。[br]
## [br][b]为什么用 [method CanvasItem._draw] 而不是拼子节点[/b]：与
## [code]DragGhost[/code] 同一条理由——箭头每帧随指针移动，子节点会各触发一次
## 重排；直接画只有一次 [method CanvasItem.queue_redraw]。
func _draw() -> void:
	if not visible or _state == Rules.STATE_HIDDEN:
		return
	var origin: Vector2 = _parent_origin()
	if _rect_global != NO_RECT:
		_draw_drop_frame(_rect_global.position - origin, _rect_global.size)
	var tip: Vector2 = _to_global - origin
	var tail: Vector2 = _from_global - origin
	var color: Color = _arrow_color()
	# 无效落点：箭头提前收住，末端另画小叉（两记号不叠在一起）。
	if not Rules.promises_effect(_state):
		_draw_cross(tip, color)
		tip -= _unit(tail, tip) * CROSS_GAP
	if tail.distance_to(tip) < MIN_DRAW_LENGTH:
		return
	_draw_shaft(tail, tip, color)


## 箭头本体：先铺一层外扩的半透发光，再压实心三角头 + 渐宽箭身。[br]
## [br][b]顶点顺序与「短箭不画箭身」两条判据都归 [code]DragArrowRules[/code][/b]：
## 四边形顶点写成「尾上 → 头下 → 头上 → 尾下」是自交的蝴蝶结，
## [code]draw_colored_polygon[/code] 的三角化会直接失败（连刷
## [code]Invalid polygon data, triangulation failed[/code]）而画面看着还行——
## 顶点是能被断言的事实，钉在纯函数里，这里只负责把它画出来。[br]
## [br][b]箭身短于一个三角头时不画箭身[/b]：拖拽中「牌中心与指针几乎重合」是常态，
## 那一帧该只剩箭头（纯函数此时返回空数组）。
func _draw_shaft(p_tail: Vector2, p_tip: Vector2, p_color: Color) -> void:
	# 发光：同一形状、半宽各加一圈（尖端不动——「带一点发光」）。
	var glow: Color = Color(p_color.r, p_color.g, p_color.b, GLOW_ALPHA)
	_fill_shaft(p_tail, p_tip, GLOW_EXTRA, glow)
	# 本体：箭尾细、靠箭头渐宽的实心四边形 + 实心三角头。
	_fill_shaft(p_tail, p_tip, 0.0,
			Color(p_color.r, p_color.g, p_color.b, BODY_ALPHA))


## 画一层箭头（[param p_extra] = 0 为本体，> 0 为发光层）。[br]
## [br][b]两个空数组都要跳过[/b]：短箭身返回空多边形，交给
## [code]draw_colored_polygon[/code] 会在三角化里报错。
func _fill_shaft(p_tail: Vector2, p_tip: Vector2, p_extra: float,
		p_color: Color) -> void:
	var quad: PackedVector2Array = Rules.shaft_quad(p_tail, p_tip,
			TAIL_HALF_WIDTH + p_extra, BODY_HEAD_HALF_WIDTH + p_extra, HEAD_LENGTH)
	if not quad.is_empty():
		draw_colored_polygon(quad, p_color)
	var head: PackedVector2Array = Rules.head_triangle(p_tail, p_tip,
			HEAD_LENGTH, HEAD_HALF_WIDTH + p_extra)
	if not head.is_empty():
		draw_colored_polygon(head, p_color)


## 落点框——可放置画粗描边（圈住那个人），合法落点区画细框（圈住那条带）。[br]
## [br][b]描边统一画在框[b]外面[/b][/b]（[code]grow[/code]）：卡缘本身已有稀有度
## 描边与选中环，压上去会糊成一片；往外让一圈仍然读得出「圈的是这张卡」。
func _draw_drop_frame(p_top_left: Vector2, p_size: Vector2) -> void:
	var width: float = RING_WIDTH if _state == Rules.STATE_VALID_TARGET \
			else ZONE_FRAME_WIDTH
	var pad: float = RING_PAD if _state == Rules.STATE_VALID_TARGET else 0.0
	var rect := Rect2(p_top_left, p_size).grow(pad)
	# 先铺一层极淡的填充——描边落在复杂卡面上时仍有可读的底。
	draw_rect(rect, Color(_arrow_color().r, _arrow_color().g, _arrow_color().b, 0.10),
			true)
	draw_rect(rect, _arrow_color(), false, width)


## 无效落点末端的小叉（两笔交叉——形状通道，不靠颜色）。
func _draw_cross(p_center: Vector2, p_color: Color) -> void:
	var color: Color = Color(p_color.r, p_color.g, p_color.b, BODY_ALPHA)
	draw_line(p_center + Vector2(-CROSS_HALF, -CROSS_HALF),
			p_center + Vector2(CROSS_HALF, CROSS_HALF), color, CROSS_WIDTH)
	draw_line(p_center + Vector2(-CROSS_HALF, CROSS_HALF),
			p_center + Vector2(CROSS_HALF, -CROSS_HALF), color, CROSS_WIDTH)


# === 内部 =====================================================================

## 当前状态对应的箭头色（承诺生效 = 松石青；否则灰）。
func _arrow_color() -> Color:
	return success_color() if Rules.promises_effect(_state) else invalid_color()


## 单位方向（起点与终点重合时不给 NaN——退回 (1,0)）。
func _unit(p_from: Vector2, p_to: Vector2) -> Vector2:
	var delta: Vector2 = p_to - p_from
	return delta.normalized() if delta.length() > 0.001 else Vector2.RIGHT


## 主题色槽取值（查不到 → 兜底 hex——同 [code]app_backdrop.gd[/code] 的判据）。
func _palette_color(p_key: StringName, p_fallback: Color) -> Color:
	var themed: Color = get_theme_color(p_key, PALETTE_TYPE)
	return p_fallback if themed == Color.BLACK else themed


## 父容器的全局原点（绘制坐标的换算基准——见类文档「全程只用全局坐标」）。
func _parent_origin() -> Vector2:
	var parent: Node = get_parent()
	if parent is Control and is_instance_valid(parent):
		return (parent as Control).global_position
	return Vector2.ZERO

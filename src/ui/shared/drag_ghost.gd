class_name DragGhost
extends Control
## DragGhost —— 拖拽期的视觉反馈层：跟手的幽灵 + 合法落点高亮（本轮·需求 4）。[br]
## [br][b]职责[/b]：拖起后回答两件事——「玩家手里拎着什么」（幽灵跟手）与
## 「松手会不会生效」（落点高亮）。两者必须同时可见：只画幽灵而不标高亮，玩家要
## 靠试错才知道哪里能放；只标亮而没有幽灵，玩家不知道自己还在拖。[br]
## [br][b]为什么是一个覆盖全屏的控件而不是改被拖的行[/b]：被拖的行仍留在列表里
## （列表不会因为拖拽而重排），幽灵是[b]画在行之上[/b]的第二份视觉——它不参与布局、
## 不参与命中测试（[member Control.mouse_filter] = IGNORE），因此拖拽期间列表的
## 键盘游标、滚动位置、命中测试全部不受影响。[br]
## [br][b]高亮为什么也在这里画[/b]：落点可能是列表里的一行、战场上的角色卡、
## 一整块栏位区——它们的坐标属于各自的父容器。由一个覆盖层按[b]矩形[/b]画高亮，
## 比让每个落点自己改绘制更省事，也不会把布局知识复制到落点模块里（落点只需
## 回答「我的全局矩形是什么」，那本来就是它自己的事）。[br]
## [br][b]全程只用全局坐标，控件自己的变换不动[/b]：跟手的位置不写进
## [member Control.position]——那样画出来的东西会跟着父容器的位置漂（父容器
## 一旦不在原点就整体偏掉）。这里把光标与落点都按全局坐标存下，绘制时统一减去
## 父容器原点，于是「挂在原点处的面板」与「挂在有偏移的战场里」是同一条路径。[br]
## [br][b]高亮走项目统一的焦点环配色[/b]（[constant ShopPanelLayout.FOCUS_BORDER_COLOR]）：
## 项目里「当前这一项」的视觉语言只有一套，落点复用它是让玩家少学一种颜色。[br]
## [br][b]零状态所有权[/b]（ADR-0031 §2）：这不是玩法状态，是瞬态交互视觉
## （§2.1 豁免）——拖拽结束即 [method end_drag]，不留任何持久数据。[br]
## [br][b]文案本地化豁免[/b]：与 inventory_screen / shop_panel_screen 同源口径。[br]
##
## 来源: design/ux/interaction-patterns.md §装备拖拽（Equip Drag）、
## .claude/rules/ui-code.md（双输入 + 色盲可读 + 焦点可见）、ADR-0031 §2.1、
## 先例 [code]shop_panel_layout.gd[/code]（焦点环单一定义处）。

## 焦点环配色 / 宽度 / 圆角（复用商店布局的单一定义——不抄数值）。
const ShopLayoutScript := preload("res://src/ui/exploration/shop_panel_layout.gd")
const FOCUS_BORDER_COLOR: Color = ShopLayoutScript.FOCUS_BORDER_COLOR
const FOCUS_BORDER_WIDTH: int = ShopLayoutScript.FOCUS_BORDER_WIDTH
const FOCUS_CORNER_RADIUS: int = ShopLayoutScript.FOCUS_CORNER_RADIUS

const FONT_SIZE: int = 16
## 幽灵内边距（文本四周留白）。
const PADDING: float = 8.0
## 幽灵相对光标的偏移（避免压住玩家正在看的落点）。
const CURSOR_OFFSET: Vector2 = Vector2(14.0, 12.0)
## 幽灵底色（半透明深色——底下的内容仍可辨认）。
const GHOST_BG: Color = Color(0.08, 0.08, 0.12, 0.88)
## 幽灵文字色。
const GHOST_TEXT: Color = Color(0.96, 0.94, 0.86)
## 落点高亮底色（极淡——只提亮落点，不遮蔽其内容）。
const DROP_BG: Color = Color(1.0, 1.0, 1.0, 0.12)
## 空矩形（无高亮时的哨兵）。
const NO_RECT: Rect2 = Rect2()

## 幽灵文本（被拖条目的名字）。
var _text: String = ""
## 光标全局坐标（跟手——见类文档「全程只用全局坐标」）。
var _cursor_global: Vector2 = Vector2.ZERO
## 当前高亮的落点（[b]全局[/b]矩形；[constant NO_RECT] = 无高亮）。
var _drop_global: Rect2 = NO_RECT


func _init() -> void:
	name = "DragGhost"
	# 覆盖整块宿主：幽灵与高亮都可能出现在任何位置。
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# 不参与命中测试——拖拽期间指针仍要能被下面的列表 / 角色卡命中。
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


## 开始拖拽——显示幽灵并记住被拖条目的名字。[br]
## [br][param p_text] 幽灵上的文本（条目名，由调用方给——本控件不拼文案）。[br]
## [param p_global_pos] 当前光标位置（幽灵立刻跟到位，不从原点飞入）。
func begin_drag(p_text: String, p_global_pos: Vector2) -> void:
	_text = p_text
	visible = true
	move_ghost(p_global_pos)
	queue_redraw()


## 拖拽中——幽灵跟手。[br]
## [br][b]只更新两个浮点[/b]：不重建控件、不重排列表——拖拽是每帧事件，
## 这里做任何分配都会进入热路径（.claude/rules/engine-code.md）。
func move_ghost(p_global_pos: Vector2) -> void:
	if not visible:
		return
	_cursor_global = p_global_pos
	queue_redraw()


## 标出当前合法落点（[param p_global_rect] 为落点的[b]全局[/b]矩形）。[br]
## [br][b]传空矩形 = 撤掉高亮[/b]：无效落点必须不高亮——高亮是「松手会生效」的
## 唯一承诺，标了就必须生效。
func set_drop_rect(p_global_rect: Rect2) -> void:
	if _drop_global == p_global_rect:
		return
	_drop_global = p_global_rect
	queue_redraw()


## 结束拖拽——藏起幽灵并撤掉高亮（幂等）。
func end_drag() -> void:
	visible = false
	_text = ""
	_drop_global = NO_RECT
	queue_redraw()


## 当前是否有幽灵在显示（测试探针）。
func is_dragging() -> bool:
	return visible


## 幽灵文本（测试探针——断言「拎着的是这一条」）。
func ghost_text() -> String:
	return _text


## 当前是否有落点高亮（测试探针）。
func has_highlight() -> bool:
	return _drop_global != NO_RECT and visible


## 当前高亮矩形（[b]全局[/b]坐标——测试探针；无高亮为 [constant NO_RECT]）。
func highlight_rect() -> Rect2:
	return _drop_global


## 幽灵当前的全局位置（测试探针——断言「跟手」）。
func ghost_global_pos() -> Vector2:
	return _cursor_global + CURSOR_OFFSET


## 画幽灵与落点高亮。[br]
## [br][b]为什么用 [method CanvasItem._draw] 而不是 [Panel] + [Label] 子节点[/b]：
## 幽灵每帧随光标移动，子节点会各触发一次重排；直接画只有一次
## [method CanvasItem.queue_redraw]，且尺寸由文本自带（不必先量一次再摆一次）。
func _draw() -> void:
	if not visible:
		return
	var origin: Vector2 = _parent_origin()
	if _drop_global != NO_RECT:
		_draw_border(_drop_global.position - origin, _drop_global.size)
	if _text.strip_edges().is_empty():
		return
	var font: Font = ThemeDB.fallback_font
	var text_size: Vector2 = font.get_string_size(_text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE)
	var top_left: Vector2 = _cursor_global + CURSOR_OFFSET - origin
	var box := Rect2(top_left, text_size + Vector2(PADDING, PADDING) * 2.0)
	draw_rect(box, GHOST_BG, true)
	draw_rect(box, FOCUS_BORDER_COLOR, false, float(FOCUS_BORDER_WIDTH))
	draw_string(font, top_left + Vector2(PADDING, PADDING + font.get_ascent(FONT_SIZE)),
			_text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, GHOST_TEXT)


## 落点高亮的画法（半透明底色 + 焦点环粗边——两通道标记，不只靠颜色）。
func _draw_border(p_top_left: Vector2, p_size: Vector2) -> void:
	var rect := Rect2(p_top_left, p_size)
	draw_rect(rect, DROP_BG, true)
	draw_rect(rect, FOCUS_BORDER_COLOR, false, float(FOCUS_BORDER_WIDTH))


## 父容器的全局原点（绘制坐标的换算基准——见类文档「全程只用全局坐标」）。
func _parent_origin() -> Vector2:
	var parent: Node = get_parent()
	if parent is Control and is_instance_valid(parent):
		return (parent as Control).global_position
	return Vector2.ZERO

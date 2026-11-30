class_name CombatHoverTooltip
extends Control
## CombatHoverTooltip —— 战斗悬停浮窗（手牌 / 角色卡 / 槽位格共用一个）。[br]
## [br][b]职责[/b]：把一串已经拼好的中文行[b]画出来[/b]——盒子尺寸按最长一行算，
## 位置贴着鼠标并钳进屏幕；内容与措辞一概不归它（那在
## [code]combat_tooltip_text.gd[/code] 的纯函数里，可被单测逐字断言）。[br]
## [br][b]为什么自绘而不是 Label 子节点[/b]：浮窗每帧可能换内容、换尺寸，多行 Label +
## PanelContainer 的组合要反复走容器重排；这里是纯 [code]_draw()[/code] 的一笔，
## 尺寸自己算（同 [code]NodeGraphTooltipPainter[/code] 的取舍）。[br]
## [br][b]不挡鼠标[/b]：整节点 [code]MOUSE_FILTER_IGNORE[/code]——浮窗出现在光标旁边，
## 认领鼠标会让「移到浮窗上」把悬停对象换掉，出现闪烁。[br]
## [br][b]零状态所有权[/b]（ADR-0031 §2）：只存「当前画哪几行」这份瞬态渲染状态，
## 不缓存卡 / 角色 / 绑定数据。[br][b]零轮询[/b]：无 [code]_process()[/code]，
## 由交互层的鼠标移动事件驱动。
##
## @experimental
## 来源: design/ux/combat-ui.md §悬浮详情面板、design/gdd/combat-ui-system.md §手牌区、
## ADR-0031 §2。

## 背板色（半透明深墨——压在任何战场元素上都读得清）。
const BG_COLOR: Color = Color(0.05, 0.05, 0.08, 0.92)
## 边框色（浅金，与卡面前排边框同色系）。
const BORDER_COLOR: Color = Color(0.91, 0.76, 0.35, 0.75)
## 首行（名字）色——比正文亮，一眼看出这是谁。
const TITLE_COLOR: Color = Color(0.98, 0.94, 0.80)
## 正文色。
const TEXT_COLOR: Color = Color(0.90, 0.90, 0.86)
## 内边距（px）。
const PADDING: float = 8.0
## 行距（px——行高 + 间距）。
const LINE_HEIGHT: float = 18.0
## 字号（pt——经 font_size_responsive 分档）。
const BASE_FONT_SIZE: int = 13
## 字宽估算（px/字符——stub 阶段无字体度量，同 NodeGraphTooltipPainter 口径）。
const CHAR_WIDTH: float = 13.0
## 盒子最小 / 最大宽度（px）——太窄读不出一句话，太宽铺满屏幕。
const MIN_WIDTH: float = 120.0
const MAX_WIDTH: float = 420.0
## 光标与盒子的间距（px——贴太近会被指针盖住第一行）。
const CURSOR_OFFSET: float = 14.0
## 屏幕边缘留白（px）。
const SCREEN_MARGIN: float = 6.0

## 响应式字号纯函数（禁止内联）。
const UiFont := preload("res://src/ui/combat/shared/combat_ui_font.gd")

## 当前显示的行（空 = 不显示）。
var _lines: Array = []


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false
	# [b]左上锚点而不是全屏锚点[/b]：本节点是个自由摆放的盒子（位置交给
	# [method show_lines]、尺寸自己算），锚在四角上再赋 [code]size[/code] 会触发引擎
	# 「非对称锚点的尺寸会在 _ready 后被覆写」告警，也让「可用区域」与「盒子尺寸」
	# 混成同一个量（见 [method box_rect]）。
	set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)


## 显示这几行，锚在光标旁。[br]
## [br][b]空数组 = 清掉浮窗[/b]：与 [method clear] 同效——调用方不必先判空。[br]
## [br][b]内容不变时不重绘[/b]：鼠标每移动一像素都会重算一次内容，若每次都
## [code]queue_redraw()[/code]，停在同一个角色上也在满帧重绘。
func show_lines(p_lines: Array, p_cursor: Vector2) -> void:
	if p_lines.is_empty():
		clear()
		return
	var same: bool = p_lines == _lines
	_lines = p_lines.duplicate()
	visible = true
	var box: Rect2 = box_rect(p_lines, p_cursor)
	position = box.position
	size = box.size
	if not same:
		queue_redraw()


## 清掉浮窗（离开战场元素 / 拖拽开始 / 关闭输入）。
func clear() -> void:
	if _lines.is_empty() and not visible:
		return
	_lines = []
	visible = false
	queue_redraw()


## 当前显示的行（测试断言用；未显示时为空数组）。
func current_lines() -> Array:
	return _lines.duplicate()


## 浮窗盒子（宿主局部坐标——尺寸按最长一行估算，位置贴着光标并钳进屏幕）。[br]
## [br][b]为什么钳边[/b]：光标在屏幕右侧时盒子会伸出去被裁掉一半——
## 玩家最需要看清的正是靠近边缘那几张手牌。[br]
## [br][b]可用区域问的是父级不是自己[/b]：本节点就是一个盒子，[code]size[/code] 是
## [b]结果[/b]而不是[b]边界[/b]。若拿自己上次的 [code]size[/code] 当可用区域，第二次
## 调用（真实鼠标每移动一像素都会走一次）就把盒子钳进「上一次的自己」里——实测
## 悬停第二张卡时光标在屏幕正中，盒子却跳到左上角 (12, 12)（
## [code]tools/probe_tooltip_rect.gd[/code] 取证）。[code]get_parent_area_size()[/code]
## 是唯一的正解：它答「我这个父级给我多少地方」，与自己的尺寸无关。
func box_rect(p_lines: Array, p_cursor: Vector2) -> Rect2:
	var font_size: int = _font_size()
	var width: float = MIN_WIDTH
	for line: Variant in p_lines:
		width = maxf(width, float(str(line).length()) * CHAR_WIDTH + PADDING * 2.0)
	width = minf(width, MAX_WIDTH)
	var height: float = float(maxi(p_lines.size(), 1)) * LINE_HEIGHT + PADDING * 2.0
	var area: Vector2 = _area_size()
	var pos: Vector2 = p_cursor + Vector2(CURSOR_OFFSET, CURSOR_OFFSET)
	pos.x = clampf(pos.x, SCREEN_MARGIN, maxf(SCREEN_MARGIN,
			area.x - width - SCREEN_MARGIN))
	pos.y = clampf(pos.y, SCREEN_MARGIN, maxf(SCREEN_MARGIN,
			area.y - height - SCREEN_MARGIN))
	return Rect2(pos, Vector2(width, height))


## 绘制——背板 + 边框 + 逐行文字（首行用名字色）。[br]
## [br][b]自绘而非子节点[/b]：见类文档；字号经 [code]font_size_responsive[/code] 分档。
func _draw() -> void:
	if _lines.is_empty():
		return
	var box: Rect2 = Rect2(Vector2.ZERO, size)
	draw_rect(box, BG_COLOR)
	draw_rect(box, BORDER_COLOR, false, 1.0)
	var font: Font = ThemeDB.fallback_font
	var font_size: int = _font_size()
	for i: int in range(_lines.size()):
		var color: Color = TITLE_COLOR if i == 0 else TEXT_COLOR
		draw_string(font,
				Vector2(PADDING, PADDING + LINE_HEIGHT * float(i) + LINE_HEIGHT * 0.75),
				str(_lines[i]), HORIZONTAL_ALIGNMENT_LEFT,
				size.x - PADDING * 2.0, font_size, color)


## 屏幕高度（未入树时回退 1080——font_size_responsive 输入）。
func _font_size() -> int:
	var screen_height: int = int(_area_size().y)
	return UiFont.font_size_responsive(BASE_FONT_SIZE, screen_height)


## 可用区域（父级给的摆放空间——未入树时回退 1920×1080）。[br]
## [br][b]为什么不是视口[/b]：浮窗挂在输入层之下，坐标是宿主局部坐标；宿主若不满屏
## （测试夹具用 1280×720 的宿主），拿视口尺寸钳边会让盒子钳到宿主之外去。
## [code]get_parent_area_size()[/code] 答的正是「父级给我多少地方」。
func _area_size() -> Vector2:
	var area: Vector2 = get_parent_area_size()
	if area.x > 0.0 and area.y > 0.0:
		return area
	return _viewport_size()


## 视口尺寸（无树时回退 1920×1080）。
func _viewport_size() -> Vector2:
	if get_viewport() == null:
		return Vector2(1920.0, 1080.0)
	var area: Vector2 = get_viewport_rect().size
	return area if area.x > 0.0 and area.y > 0.0 else Vector2(1920.0, 1080.0)

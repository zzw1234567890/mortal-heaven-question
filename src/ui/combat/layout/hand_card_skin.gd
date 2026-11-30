extends RefCounted
## HandCardSkin —— 手牌卡面的《月圆之夜》式绘制（本轮任务书 6 条样式）。[br]
## [br][b]为什么单独成文件[/b]：[code]hand_card.gd[/code] 越过单文件 500 行软上限
## （coding-standards），而「卡面画成什么样」占了其中一大块——与状态写入入口
## （[code]set_card_data[/code] 等）、焦点/确认接线都不相交。拆分先例见
## [code]character_card_painter.gd[/code]。[br]
## [br][b]零状态所有权[/b]（ADR-0031 §2）：本模块不持任何状态——宿主（卡）作为
## [param p_host] 传入，只[b]读[/b]它的渲染快照并把画笔落在它身上；状态更新仍走
## 卡上的入口方法。[br]
## [br][b]本轮六条样式[/b]：[br]
##   ① 插画满版——cover 裁切铺满整卡（纵向偏上），不再留「下部深色留白区」；[br]
##   ② 底部信息带——卡底 32px，自上而下「透明 → 85% 黑」渐隐，卡名居中压在上面；[br]
##   ③ 左上费用——半径 15px 的暗金圆底 + 亮金外描边 + 数字，贴角内缩 12px 不遮脸；[br]
##   ④ 稀有度——1.5px 稀有度色描边，外面再套 1px 暗色外描边（任何背景都分离得开）；[br]
##   ⑤ 圆角——四角 6px（走[b]圆角多边形裁剪[/b]，不用贴图）；[br]
##   ⑥ 类型标签 / 灵能锁 / 焦点环 / 悬停放大 / 选中态——语义与配色都不动。[br]
## [br][b]圆角为什么是「多边形 + draw_polygon」而不是 StyleBox[/b]：[code]draw_style_box[/code]
## 画的是[b]盒子边框[/b]，管不住「插画也得跟着圆角裁」这一半——插画是纹理，只有带
## [code]uvs[/code] 的 [code]draw_polygon[/code] 能让纹理按任意多边形裁剪。于是全卡的
## 每一层（暗色外描边 / 插画 / 信息带 / 描边 / 焦点环）都落在同一族圆角多边形上，[br]
## 几何只此一处（见 [method card_polygon] / [method band_polygon]）。[br]
## [br][b]uvs 是归一化坐标（实测）[/b]：[code]tools/probe_uv_space.gd[/code] 用 8 列灰度
## 阶梯 + 全视口四边形实测——uv 给 (0,0)-(8,0)-(8,8)-(0,8) 时画面[b]并非[/b]八段阶梯铺满，
## 而是 u 越过 1.0 被夹住（左 1/8 塞下整条阶梯、其余全白），故 [code]uvs[/code] 收
## [b]0~1 归一化值[/b]（按纹理像素给会整张糊成边缘像素拉伸）。[br]
## [br]来源: 本轮任务书 6 条样式、[code]character_card_painter.gd[/code]（拆分与 cover 先例）、
## design/gdd/combat-ui-system.md §2 手牌区、ADR-0031 §2。

## 共享字号纯函数（禁止内联写死像素字号——任务书硬约束）。
const UiFont := preload("res://src/ui/combat/shared/combat_ui_font.gd")

## === ⑤ 圆角 ==================================================================

## 卡四角圆角半径（px）。
const CARD_RADIUS: float = 6.0
## 每个圆角的折线段数（6px 半径下 6 段肉眼已是弧，再多只是加顶点）。
const CORNER_SEGMENTS: int = 6

## === ② 底部信息带 ============================================================

## 信息带高度（px——任务书给 30~34 区间，取中）。
const BAND_HEIGHT: float = 32.0
## 信息带最底部的压暗比例（顶端透明 → 底端 85% 黑）。
const BAND_BOTTOM_ALPHA: float = 0.85
## 卡名色（浅色——压在压暗带上才读得清）。
const NAME_COLOR: Color = Color(0.92, 0.92, 0.88)

## === ① 插画满版 ==============================================================

## cover 裁切窗口的纵向偏置（0.5 = 居中；0.35 取到人物头肩而不是把脸裁掉半张）。
const ART_COVER_BIAS: float = 0.35
## 卡面底色（[member HandCard._art] 缺失时的降级填充）。
const CARD_BG: Color = Color(0.16, 0.17, 0.21)

## === ③ 左上费用徽章 ==========================================================

## 费用徽章半径（px——任务书「~15px」）。
const COST_BADGE_RADIUS: float = 15.0
## 徽章外框到卡左上角的间距（px——任务书「内缩 12px」，不挡脸）。
const COST_BADGE_INSET: float = 12.0
## 徽章底色（暗金）。
const COST_BADGE_BG: Color = Color(0.20, 0.15, 0.06, 0.92)
## 徽章外描边色（亮金）。
const COST_BADGE_RING_COLOR: Color = Color(0.82, 0.68, 0.30, 0.95)
## 徽章外描边线宽（px——「轻微」）。
const COST_BADGE_RING_WIDTH: float = 1.5

## === ④ 描边 ==================================================================

## 稀有度描边线宽（px——任务书 1.5px）。
const RARITY_BORDER_WIDTH: float = 1.5
## 暗色外描边线宽（px——保证在任何背景上都分离得开）。
const OUTLINE_WIDTH: float = 1.0
## 暗色外描边色（近黑——不与任何稀有度色抢眼）。
const OUTLINE_COLOR: Color = Color(0.04, 0.04, 0.06, 0.9)

## === ⑥ 保持不变的那几样（取值原样搬过来，观感一个像素不动）===================

## 焦点环色（松石青——同商店 / 卡组编辑面板）。
const FOCUS_RING_COLOR: Color = Color(0.35, 0.85, 0.8)
## 焦点环线宽（px——比稀有度边框粗，一眼分得出「边框」与「焦点」）。
const FOCUS_RING_WIDTH: float = 3.0
## 焦点环圆角每段折线数（比卡体圆角细一档——环是细线，折角明显）。
const FOCUS_RING_SEGMENTS: int = 6
## 锁标记色（灵能预览——与旧实现同值）。
const LOCK_COLOR: Color = Color(0.95, 0.85, 0.40)
## 灵能锁圆底色（与旧实现同值）。
const LOCK_BACKDROP: Color = Color(0.06, 0.07, 0.10, 0.82)
## 锁图标圆底半径（px）。
const LOCK_BADGE_RADIUS: float = 9.0
## 锁图标圆心到卡右上角的距离（px）。
const LOCK_CENTER_INSET: float = 16.0

## === 字号基准（pt——一律经 [method CombatUiFont.font_size_responsive] 分档）========

const NAME_FONT_SIZE: int = 12
const COST_FONT_SIZE: int = 16
const TYPE_FONT_SIZE: int = 12
const LOCK_FONT_SIZE: int = 14


# ═══════════════════════════════════════════════════════════════════════════════
# 绘制总入口
# ═══════════════════════════════════════════════════════════════════════════════

## 卡面绘制总入口（宿主 [code]_draw()[/code] 内调用）。[br]
## [br][b]层序（自下而上）[/b]：暗色外描边 → 插画（圆角裁剪）→ 底部信息带 →
## 稀有度描边 → 卡名 → 费用徽章 → 类型标签 → 灵能锁 → 焦点环。[br]
## [br][b]文字全在 [code]_draw()[/code] 里 draw_string[/b]（R-02 §3 合批——零独立
## Label 子节点，10 张手牌不炸 DC），字号一律走 [code]UiFont.font_size_responsive[/code]。[br]
## [br][b]悬停放大**先于**所有绘制设变换[/b]：直接改 [member CanvasItem.scale] 会以
## 左上角为锚点往右下跑，故按卡中心现算一个 Transform2D；变换在本函数内一次设定，
## 后续所有落笔都跟着缩。
static func draw_all(p_host: Control) -> void:
	var card_size: Vector2 = p_host.size
	if card_size.x <= 0.0 or card_size.y <= 0.0:
		return
	if not is_equal_approx(p_host.hover_scale, 1.0):
		var s: Vector2 = Vector2(p_host.hover_scale, p_host.hover_scale)
		p_host.draw_set_transform_matrix(
				Transform2D(0.0, s, 0.0, card_size * 0.5 * (Vector2.ONE - s)))
	var font: Font = ThemeDB.fallback_font
	var screen_h: int = p_host._screen_height()
	var name_size: int = UiFont.font_size_responsive(NAME_FONT_SIZE, screen_h)
	draw_outline(p_host, card_size)
	draw_art(p_host, card_size)
	draw_band(p_host, card_size)
	draw_rarity_border(p_host, card_size)
	draw_name(p_host, card_size, font, name_size)
	draw_cost_badge(p_host, font, screen_h)
	draw_type_label(p_host, card_size, font, screen_h)
	draw_lock(p_host, card_size, font)
	draw_focus_ring(p_host, card_size)


# ═══════════════════════════════════════════════════════════════════════════════
# ④ 暗色外描边
# ═══════════════════════════════════════════════════════════════════════════════

## 卡外 1px 暗色描边。[br]
## [br][b]做法[/b]：先铺一块比卡[b]大一圈[/b]的圆角暗色块（放大 = 描边半宽 + 1px），
## 随后的插画/信息带都按卡本体多边形裁剪，于是画面里只剩「贴着卡外沿的 1px 暗环」。
## 比「画一条更粗的深色折线再盖一条细的稀有度线」稳：后者会在卡内也留下 1px 暗边，
## 把插画边缘压掉一圈。[br]
## [br][b]外扩量随描边线宽走[/b]：选中态描边加粗到 3.5px，若暗环固定 1px，
## 加粗的那半截就会盖住暗环、在浅色背景上糊边——故外扩 = 描边半宽 + [constant OUTLINE_WIDTH]，
## 任何状态下暗环都实打实留 1px。
static func draw_outline(p_host: Control, p_card_size: Vector2) -> void:
	var grow: float = p_host.get_border_width() * 0.5 + OUTLINE_WIDTH
	var poly: PackedVector2Array = rounded_rect_polygon(
			p_card_size + Vector2(grow, grow) * 2.0, CARD_RADIUS + grow)
	_fill(p_host, _offset(poly, Vector2(-grow, -grow)), OUTLINE_COLOR)


# ═══════════════════════════════════════════════════════════════════════════════
# ① 插画满版
# ═══════════════════════════════════════════════════════════════════════════════

## 插画按卡本体多边形裁剪铺满整卡（cover，纵向偏上）。[br]
## [br][b]为什么不是 [code]draw_texture_rect[/code][/b]：那画的是[b]方块[/b]纹理，
## 圆角会被方角盖回去；带 [code]uvs[/code] 的 [code]draw_polygon[/code] 才是
## 「纹理按多边形裁」。[br]
## [br][b]无图降级[/b]：填 [constant CARD_BG]——不是空成透明（手牌位置会露出后面的
## 桌面），也不是白块（在深色战斗场景里比没画还刺眼）。
static func draw_art(p_host: Control, p_card_size: Vector2) -> void:
	var poly: PackedVector2Array = card_polygon(p_card_size)
	var art: Texture2D = p_host._art
	if art == null:
		_fill(p_host, poly, CARD_BG)
		return
	var src: Vector2 = art.get_size()
	if src.x <= 0.0 or src.y <= 0.0:
		_fill(p_host, poly, CARD_BG)
		return
	var region: Rect2 = cover_region(p_card_size, src)
	p_host.draw_polygon(poly, _solid(poly.size()),
			cover_uvs(poly, p_card_size, region, src), art)


## 卡矩形上 cover 裁切的源区域（纵向按 [constant ART_COVER_BIAS] 偏上）。[br]
## [br][b]纯函数[/b]：绘制与断言读同一份（[code]test_hand_card_skin.gd[/code] 用它
## 断言「满版」= 源窗口的宽高比与卡一致、且纵向确实偏上）。[br]
## [br][b]两边都要守卫[/b]：只守源尺寸、不守卡尺寸时，[code]fit[/code] 会算出 0、
## 随后整条式子变成 [code]0/0[/code]（实测回的是 nan 矩形，不是空矩形）——
## 调用方判 `size.x <= 0` 会漏过去。
static func cover_region(p_card_size: Vector2, p_src: Vector2) -> Rect2:
	if p_card_size.x <= 0.0 or p_card_size.y <= 0.0:
		return Rect2()
	if p_src.x <= 0.0 or p_src.y <= 0.0:
		return Rect2()
	var fit: float = maxf(p_card_size.x / p_src.x, p_card_size.y / p_src.y)
	var win: Vector2 = Vector2(p_card_size.x / fit, p_card_size.y / fit)
	return Rect2((p_src.x - win.x) * 0.5, (p_src.y - win.y) * ART_COVER_BIAS,
			win.x, win.y)


## 多边形各顶点在 [param p_region]（纹理像素）内的归一化 uv。[br]
## [br][b]归一化（0~1）而不是纹理像素[/b]——实测依据见文件头注记。[br]
## [br][b]⛔ 曾经写错在这里（本轮病根）[/b]：顶点是[b]卡坐标[/b]（卡左上角为原点，
## 尺度 0~150 / 0~210），而源窗口是[b]纹理像素[/b]（0~1234 / 0~1728）——两者尺度差
## 一个 [code]fit[/code]。旧式 [code](region.position + p) / src[/code] 把卡坐标当纹理像素加，
## 于是整张卡只采到源图左上角 [b]150×210 像素[/b]。刚好看的「煞气斩」左上角是暗部
## （渲染出深色块，像一张画），其余六张左上角都是[b]留白底色[/b]（渲染出一片奶油色）——
## 这正是「七张只有一张有插画」的真相：图一直都在，采错了地方。[br]
## [br][b]正确式[/b]：顶点先按卡矩形归一到 0~1（[code]p / 卡尺寸[/code]），再乘源窗口像素
## 尺寸加窗口原点，最后除源图尺寸。窗口与卡同比例且铺满卡矩形，故这一步就是
## 「卡内比例 → 窗口内比例 → 源图 uv」。[br]
## [br][b]纯函数[/b]：绘制与断言读同一份（[code]test_hand_card_skin.gd[/code] 拿它钉
## 「四角 uv 落在窗口四角」「窗口比例 == 卡比例」）。
static func cover_uvs(p_poly: PackedVector2Array, p_card_size: Vector2,
		p_region: Rect2, p_src: Vector2) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	if p_card_size.x <= 0.0 or p_card_size.y <= 0.0:
		return out
	if p_src.x <= 0.0 or p_src.y <= 0.0:
		return out
	for p: Vector2 in p_poly:
		var unit: Vector2 = Vector2(p.x / p_card_size.x, p.y / p_card_size.y)
		out.append(Vector2(
				(p_region.position.x + unit.x * p_region.size.x) / p_src.x,
				(p_region.position.y + unit.y * p_region.size.y) / p_src.y))
	return out


# ═══════════════════════════════════════════════════════════════════════════════
# ② 底部信息带
# ═══════════════════════════════════════════════════════════════════════════════

## 底部信息带：一次性多边形 + 逐顶点颜色做「透明 → 85% 黑」的上淡下浓。[br]
## [br][b]为什么不是 N 条横带[/b]：一条 32px 的带子按 1px 分条要 32 次绘制调用，
## 10 张手牌就是 320 次；逐顶点色只花 1 次，且是真正的连续渐变。[br]
## [br][b]为什么带子得是圆角多边形而不是矩形[/b]：矩形会把卡底两角切掉的圆角重新
## 填成直角——6px 的角在 150px 宽的卡上肉眼一眼可见。
static func draw_band(p_host: Control, p_card_size: Vector2) -> void:
	var top: float = band_top(p_card_size)
	var poly: PackedVector2Array = band_polygon(p_card_size)
	if poly.size() < 3:
		return
	var colors: PackedColorArray = PackedColorArray()
	for p: Vector2 in poly:
		colors.append(Color(0.0, 0.0, 0.0, band_overlay_alpha(p_card_size, p.y)))
	p_host.draw_polygon(poly, colors)


## 信息带顶边的 y（卡高不足 [constant BAND_HEIGHT] 时从 0 起，带子占满整卡）。
static func band_top(p_card_size: Vector2) -> float:
	return maxf(p_card_size.y - BAND_HEIGHT, 0.0)


## 信息带矩形（判断带子位置用——绘制走 [method band_polygon] 的圆角形状）。
static func band_rect(p_card_size: Vector2) -> Rect2:
	var top: float = band_top(p_card_size)
	return Rect2(0.0, top, maxf(p_card_size.x, 1.0), maxf(p_card_size.y - top, 0.0))


## 高度 [param p_y] 处的压暗比例（0 = 不压暗，[constant BAND_BOTTOM_ALPHA] = 全压）。[br]
## [br][b]纯函数[/b]：这就是「底带确实压暗」这条验收的判定内核——headless 下读不到
## 帧缓冲（见 [code]test_hand_card_skin.gd[/code] 头注），用它把「亮度」算出来，
## 与截图的肉眼结论对齐。
static func band_overlay_alpha(p_card_size: Vector2, p_y: float) -> float:
	var top: float = band_top(p_card_size)
	if p_y <= top:
		return 0.0
	var span: float = maxf(p_card_size.y - top, 1.0)
	return BAND_BOTTOM_ALPHA * clampf((p_y - top) / span, 0.0, 1.0)


## 底色亮度 [param p_base] 经信息带压暗后的可见亮度（黑覆盖：out = base × (1 - α)）。
static func shaded_luminance(p_base: float, p_card_size: Vector2, p_y: float) -> float:
	return p_base * (1.0 - band_overlay_alpha(p_card_size, p_y))


## 信息带圆心 y（卡名居中画在这条线上）。
static func band_center_y(p_card_size: Vector2) -> float:
	return band_top(p_card_size) + maxf(p_card_size.y - band_top(p_card_size), 0.0) * 0.5


# ═══════════════════════════════════════════════════════════════════════════════
# ④ 稀有度描边
# ═══════════════════════════════════════════════════════════════════════════════

## 稀有度色描边（选中态：换成高亮色 + 加粗，双通道不变）。[br]
## [br][b]折线走圆角多边形[/b]：方框描边在圆角卡上四角会翘到卡外。
static func draw_rarity_border(p_host: Control, p_card_size: Vector2) -> void:
	var color: Color = p_host.get_border_color()
	var width: float = p_host.get_border_width()
	var poly: PackedVector2Array = rounded_rect_polygon(p_card_size, CARD_RADIUS)
	p_host.draw_polyline(_closed(poly), color, width, true)


# ═══════════════════════════════════════════════════════════════════════════════
# ② 卡名 / ③ 费用 / ⑥ 类型标签与灵能锁
# ═══════════════════════════════════════════════════════════════════════════════

## 卡名：居中压在信息带上，浅色。[br]
## [br][b]居中而不是左对齐[/b]：信息带是「卡面唯一的信息条」，左对齐会让卡名读成
## 「挨着费用徽章的一行小字」；居中才是卡面的题名。[br]
## [br][b]落笔点由 [method name_text_rect] 给[/b]——绘制与几何断言同源，改一处不会
## 只动一边。超过可用宽度的长名由 [code]draw_string[/code] 自行左右溢出（不裁字），
## 真实卡名（≤5 字）不会走到那一步。
static func draw_name(p_host: Control, p_card_size: Vector2, p_font: Font,
		p_font_size: int) -> void:
	if p_host.card_name.is_empty():
		return
	var rect: Rect2 = name_text_rect(p_card_size, p_font, p_font_size, p_host.card_name)
	var baseline: float = rect.position.y + p_font.get_ascent(p_font_size)
	p_host.draw_string(p_font, Vector2(rect.position.x, baseline), p_host.card_name,
			HORIZONTAL_ALIGNMENT_LEFT, -1, p_font_size, NAME_COLOR)


## 卡名的文字矩形（居中于信息带；宽度按真实字体量，不按字符数估）。
static func name_text_rect(p_card_size: Vector2, p_font: Font, p_font_size: int,
		p_text: String) -> Rect2:
	return text_rect(p_font, p_font_size, p_text,
			Vector2(p_card_size.x * 0.5, band_center_y(p_card_size)))


## 左上费用徽章：暗金圆底 + 亮金外描边 + 数字。[br]
## [br][b]压在插画上[/b]（任务书第 3 条）：贴角内缩 [constant COST_BADGE_INSET]，
## 圆的直径 30px 落在 150×210 的左上角，避开画面中上部的脸。[br]
## [br][b]数字颜色仍走 [method HandCard.get_cost_color][/b]——费用不足时变红这条
## 三态语义不变。
static func draw_cost_badge(p_host: Control, p_font: Font, p_screen_height: int) -> void:
	var center: Vector2 = cost_badge_center()
	p_host.draw_circle(center, COST_BADGE_RADIUS, COST_BADGE_BG)
	# 外描边画在半径之外半线宽处——「轻微外描边」而不是「描在圆上」。
	p_host.draw_arc(center, COST_BADGE_RADIUS + COST_BADGE_RING_WIDTH * 0.5,
			0.0, TAU, 32, COST_BADGE_RING_COLOR, COST_BADGE_RING_WIDTH, true)
	var font_size: int = UiFont.font_size_responsive(COST_FONT_SIZE, p_screen_height)
	var text: String = str(p_host.cost)
	var rect: Rect2 = text_rect(p_font, font_size, text, center)
	var baseline: float = rect.position.y + p_font.get_ascent(font_size)
	p_host.draw_string(p_font, Vector2(rect.position.x, baseline), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, p_host.get_cost_color())


## 费用徽章的包围盒（左上角贴角内缩 [constant COST_BADGE_INSET]）。
static func cost_badge_rect() -> Rect2:
	return Rect2(COST_BADGE_INSET, COST_BADGE_INSET,
			COST_BADGE_RADIUS * 2.0, COST_BADGE_RADIUS * 2.0)


## 费用徽章圆心。
static func cost_badge_center() -> Vector2:
	return Vector2(COST_BADGE_INSET + COST_BADGE_RADIUS,
			COST_BADGE_INSET + COST_BADGE_RADIUS)


## 类型标签（右下角——任务书第 6 条：本样式不动）。
static func draw_type_label(p_host: Control, p_card_size: Vector2, p_font: Font,
		p_screen_height: int) -> void:
	p_host.draw_string(p_font, Vector2(6.0, p_card_size.y - 6.0), p_host.type_label(),
			HORIZONTAL_ALIGNMENT_RIGHT, p_card_size.x - 12.0,
			UiFont.font_size_responsive(TYPE_FONT_SIZE, p_screen_height), NAME_COLOR)


## 灵能锁（右上角——任务书第 6 条：本样式不动）。
static func draw_lock(p_host: Control, p_card_size: Vector2, p_font: Font) -> void:
	if not p_host.is_psychic:
		return
	var center: Vector2 = Vector2(p_card_size.x - LOCK_CENTER_INSET, LOCK_CENTER_INSET)
	p_host.draw_circle(center, LOCK_BADGE_RADIUS, LOCK_BACKDROP)
	p_host.draw_string(p_font,
			Vector2(center.x - LOCK_BADGE_RADIUS, center.y + 5.0), "🔒",
			HORIZONTAL_ALIGNMENT_CENTER, LOCK_BADGE_RADIUS * 2.0,
			LOCK_FONT_SIZE, LOCK_COLOR)


## 焦点环（键盘/手柄焦点可见——最后画，压在其余视觉之上）。[br]
## [br][b]颜色 / 线宽 / 触发条件都不动[/b]（任务书第 6 条），只是[b]形状[/b]跟着卡走：
## 圆角卡上套一个方框，四个角会翘到卡外、在浅色背景上看着像画歪了。
static func draw_focus_ring(p_host: Control, p_card_size: Vector2) -> void:
	if not p_host.is_focused:
		return
	var poly: PackedVector2Array = rounded_rect_polygon(p_card_size, CARD_RADIUS,
			FOCUS_RING_SEGMENTS)
	p_host.draw_polyline(_closed(poly), FOCUS_RING_COLOR, FOCUS_RING_WIDTH, true)


# ═══════════════════════════════════════════════════════════════════════════════
# 几何（唯一的形/位来源——绘制与断言读同一份）
# ═══════════════════════════════════════════════════════════════════════════════

## 卡本体圆角多边形（左上角为原点）。[br]
## [br][b]这份顶点表就是圆角裁剪本身[/b]：插画按它裁、描边按它走、焦点环按它走；
## 验收里的「四角外那点的 alpha 为 0」判的就是「该点不在本多边形内」。
static func card_polygon(p_card_size: Vector2) -> PackedVector2Array:
	return rounded_rect_polygon(p_card_size, CARD_RADIUS, CORNER_SEGMENTS)


## 通用圆角矩形多边形（顺时针，左上角为原点）。[br]
## [param p_segments] 为每个角的折线段数（[constant CORNER_SEGMENTS] / 焦点环用另一档）。
static func rounded_rect_polygon(p_card_size: Vector2, p_radius: float,
		p_segments: int = CORNER_SEGMENTS) -> PackedVector2Array:
	var w: float = maxf(p_card_size.x, 1.0)
	var h: float = maxf(p_card_size.y, 1.0)
	var r: float = clampf(p_radius, 0.0, minf(w, h) * 0.5)
	var seg: int = maxi(p_segments, 2)
	var pts: PackedVector2Array = PackedVector2Array()
	# 上边
	pts.append(Vector2(r, 0.0))
	pts.append(Vector2(w - r, 0.0))
	# 右上
	_corner(pts, Vector2(w - r, r), r, -PI * 0.5, 0.0, seg)
	# 右边
	pts.append(Vector2(w, h - r))
	# 右下
	_corner(pts, Vector2(w - r, h - r), r, 0.0, PI * 0.5, seg)
	# 下边
	pts.append(Vector2(r, h))
	# 左下
	_corner(pts, Vector2(r, h - r), r, PI * 0.5, PI, seg)
	# 左边
	pts.append(Vector2(0.0, r))
	# 左上——末点与首点重合，不收（否则多边形多一个重复顶点）
	_corner(pts, Vector2(r, r), r, PI, PI * 1.5, seg, false)
	return pts


## 底部信息带的圆角多边形（平顶 + 圆底两角）。[br]
## [br][b]为什么单独一条而不是复用 [method rounded_rect_polygon][/b]：信息带的顶边
## 是一条直线（带子是「贴底的一条」），复用整卡多边形会把顶边也画成弧。
static func band_polygon(p_card_size: Vector2) -> PackedVector2Array:
	var w: float = maxf(p_card_size.x, 1.0)
	var h: float = maxf(p_card_size.y, 1.0)
	var top: float = band_top(p_card_size)
	var r: float = clampf(CARD_RADIUS, 0.0, minf(w, h) * 0.5)
	var seg: int = CORNER_SEGMENTS
	var pts: PackedVector2Array = PackedVector2Array()
	pts.append(Vector2(0.0, top))
	pts.append(Vector2(w, top))
	if h - r > top:
		pts.append(Vector2(w, h - r))
	_corner(pts, Vector2(w - r, h - r), r, 0.0, PI * 0.5, seg)
	pts.append(Vector2(r, h))
	_corner(pts, Vector2(r, h - r), r, PI * 0.5, PI, seg)
	if h - r > top:
		pts.append(Vector2(0.0, h - r))
	return pts


## 文字盒（以 [param p_center] 为几何中心；宽度按真实字体量）。[br]
## [br][b]为什么要有它[/b]：卡名居中、费用数字居中在圆底里——两处都靠「盒子居中」
## 而不是「基线 + 手调偏移」，验收里「费用数字与卡名区域不重叠」也是拿这两个盒子判的。
static func text_rect(p_font: Font, p_font_size: int, p_text: String,
		p_center: Vector2) -> Rect2:
	var text_size: Vector2 = p_font.get_string_size(p_text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, p_font_size)
	var box_height: float = p_font.get_ascent(p_font_size) + p_font.get_descent(p_font_size)
	return Rect2(p_center.x - text_size.x * 0.5, p_center.y - box_height * 0.5,
			text_size.x, box_height)


# ═══════════════════════════════════════════════════════════════════════════════
# 内部小工具
# ═══════════════════════════════════════════════════════════════════════════════

## 往顶点表里追加一段圆角（[param p_include_end] 为 false 时不含终点——首尾相接的
## 那个角必须收着点，否则多边形末尾多一个与首点重合的顶点）。[br]
## [br][b]不含起点[/b]：起点的位置就是上一条直线边的终点，已经追加过了。
static func _corner(p_pts: PackedVector2Array, p_center: Vector2, p_radius: float,
		p_from: float, p_to: float, p_segments: int,
		p_include_end: bool = true) -> void:
	var last: int = p_segments if p_include_end else p_segments - 1
	for i: int in range(1, last + 1):
		var angle: float = p_from + (p_to - p_from) * (float(i) / float(p_segments))
		p_pts.append(p_center + Vector2(cos(angle), sin(angle)) * p_radius)


## 顶点表平移。
static func _offset(p_pts: PackedVector2Array, p_delta: Vector2) -> PackedVector2Array:
	var out: PackedVector2Array = PackedVector2Array()
	for p: Vector2 in p_pts:
		out.append(p + p_delta)
	return out


## 闭合折线（[method CanvasItem.draw_polyline] 不闭合首尾——末点补回首点）。
static func _closed(p_pts: PackedVector2Array) -> PackedVector2Array:
	var out: PackedVector2Array = p_pts.duplicate()
	if out.size() > 0:
		out.append(out[0])
	return out


## 单色填充（[method CanvasItem.draw_polygon] 的 colors 与 points 等长）。
static func _solid(p_count: int, p_color: Color = Color.WHITE) -> PackedColorArray:
	var out: PackedColorArray = PackedColorArray()
	for _i: int in range(p_count):
		out.append(p_color)
	return out


## 多边形的单色填充。
static func _fill(p_host: Control, p_poly: PackedVector2Array, p_color: Color) -> void:
	p_host.draw_polygon(p_poly, _solid(p_poly.size(), p_color))

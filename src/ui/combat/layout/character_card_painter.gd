extends RefCounted
## CharacterCardPainter —— 角色状态卡的六层绘制（L0-L5，纯绘制）。[br]
## [br][b]为什么单独成文件[/b]：[code]character_status_card.gd[/code] 越过单文件
## 300 行软上限（coding-standards），而「六层画成什么样」占了其中一大块——
## 与状态更新的入口方法（[code]apply_hp[/code] 等）、Tween 编排都不相交。[br]
## [br][b]零状态所有权[/b]（ADR-0031 §2）：本模块不持任何状态——宿主（卡）作为
## [param p_host] 传入，只[b]读[/b]它的渲染快照并把画笔落在它身上；状态更新仍走
## 卡上的入口方法。[br]
## [br]来源: ADR-0031、design/ux/combat-ui.md §角色状态卡、
## production/qa/evidence/r02-batching-spec.md、combat-ui-layout Story 002/003。

## 共享图集与纯函数模块（story 001/002 唯一落地处——禁止内联）。
const Icons := preload("res://src/ui/combat/shared/combat_icon_atlas.gd")
## 卡面插画解析（卡种 ID → 贴图；与手牌区同一套归一索引）。
const ArtResolver := preload("res://src/ui/combat/card_art_resolver.gd")

## 绑定位类型字面值（与 [code]BindingRecord.BindingSlot[/code] /
## [code]CharacterEquip.SLOT_*[/code] 同值——本模块只用来分左右两栏，不参与结算）。
const SLOT_GONGFA: int = 0
const SLOT_FABAO: int = 1
const Rules := preload("res://src/ui/combat/shared/combat_ui_rules.gd")
## 阵亡判定与视觉规格（判定收在那边，本模块只画）。
const DefeatMarker := preload("res://src/ui/combat/layout/combat_card_defeat_marker.gd")
## 视觉规格常量（尺寸/配色/时长——唯一来源）。
const Style := preload("res://src/ui/combat/layout/character_card_style.gd")


## 六层绘制总入口（宿主 [code]_draw()[/code] 内调用）。[br]
## [br][b]层序[/b]：L0 头像 → L1 渐变遮罩 → L2 侧栏 → L3 底条 → L4 角标 →
## L5 待命标记 → 阵亡灰化 → 已行动遮罩 → 边框（最后绘——顶层描边）。
static func draw_all(p_host: Control) -> void:
	var card_size: Vector2 = p_host.size
	if card_size.x <= 0.0 or card_size.y <= 0.0:
		return
	draw_portrait(p_host, card_size)
	draw_name_plate(p_host, card_size)
	draw_bottom_bar(p_host, card_size)
	draw_badges(p_host)
	draw_standby_badge(p_host)
	# 阵亡灰化（story 003 AC-4——压住头像与 HP 条，让「这格倒了」一眼可见；
	# 画在文字子节点之下、边框之上）。规格与绘制同源，见 DefeatMarker；
	# 底部条高度由本卡给出，免得那边也写一个 40。
	DefeatMarker.draw_on(p_host, card_size, p_host.is_defeated, Style.BOTTOM_BAR_HEIGHT)
	# 已行动灰色遮罩（story 003 AC-2——顶层覆盖，L5 标记之上边框之下）
	if p_host.is_acted:
		p_host.draw_rect(Rect2(Vector2.ZERO, card_size), Style.ACTED_OVERLAY_COLOR)
	draw_border(p_host)


## L0 头像全幅背景 + L1 底部渐变遮罩 + L2 左右侧栏。[br]
## [br][b]合批[/b]（R-02 §3）：头像走独立纹理（每角色唯一），遮罩与侧栏图标
## 同走 [CombatIconAtlas] 单图集（同纹理 [code]draw_texture_rect_region[/code] 合批）。
static func draw_portrait(p_host: Control, card_size: Vector2) -> void:
	if p_host.portrait != null:
		# 立绘按 cover 裁切铺满卡片——[code]draw_texture_rect(..., true)[/code] 是平铺，
		# 竖构图立绘在 120×168 的卡上会被切成重复的小块（老板 2026-11-28 反馈
		# 「角色卡上阵后也要展示图片」——图片要真看得出来是人，不是小瓷砖）。
		_item_cover(p_host, p_host.portrait, Rect2(Vector2.ZERO, card_size), PORTRAIT_COVER_BIAS)
	else:
		p_host.draw_rect(Rect2(Vector2.ZERO, card_size), Style.PORTRAIT_PLACEHOLDER)
		p_host.draw_rect(Rect2(Vector2.ZERO, card_size), Style.PORTRAIT_PLACEHOLDER)
	# L1 底部渐变遮罩（透明 → 黑 60%——L3 文字可读性）
	p_host.draw_texture_rect(Icons.get_mask(), Rect2(Vector2.ZERO, card_size), false)
	# L2 左右功法/法宝竖排（同一图集批次）
	draw_side_icons(p_host, true)
	draw_side_icons(p_host, false)


## 名牌底衬：名字是子节点 Label，直接压在立绘上会读不清（浅色水墨底 + 浅色字）。
## 画一层半透明深色横条当底——不遮人（只占顶部一行），但字立得住。
static func draw_name_plate(p_host: Control, card_size: Vector2) -> void:
	if p_host.display_name.is_empty():
		return
	p_host.draw_rect(Rect2(0.0, Style.NAME_LABEL_TOP - 2.0, card_size.x,
			Style.LABEL_HEIGHT + 4.0), Style.NAME_PLATE_COLOR)


## 立绘 cover 裁切：按比例取一块覆盖矩形区域的源区域，纵向偏上（[param p_bias]）
## 让头肩落在中间，而不是把脚裁掉一半。
const PORTRAIT_COVER_BIAS: float = 0.30
## 槽位小图（L2，约 17×17px）的 cover 纵向偏置。[br]
## [br][b]为什么偏上多一些[/b]：卡面插画是竖构图（法器居中偏上），槽位是[b]方形小窗[/b]
## ——按 0.30 裁会取到画面中段（常常只是背景），偏到 0.15 才落在器物本体上。
const SLOT_ART_COVER_BIAS: float = 0.15


static func _item_cover(p_host: Control, p_tex: Texture2D, p_rect: Rect2,
		p_bias: float) -> void:
	var src: Vector2 = p_tex.get_size()
	if src.x <= 0.0 or src.y <= 0.0 or p_rect.size.x <= 0.0 or p_rect.size.y <= 0.0:
		return
	var fit: float = maxf(p_rect.size.x / src.x, p_rect.size.y / src.y)
	var win: Vector2 = Vector2(p_rect.size.x / fit, p_rect.size.y / fit)
	var region: Rect2 = Rect2((src.x - win.x) * 0.5, (src.y - win.y) * p_bias, win.x, win.y)
	p_host.draw_texture_rect_region(p_tex, p_rect, region)


## L3 底部条：不透明背板 + HP 条（[code]draw_rect[/code] 纯色）+ ATK 文字。[br]
## [br][b]文字在 Label 子节点上[/b]（R-02 §3 单 Label 合并）——本模块只画背板与血条，
## 数值文字由卡的 [code]_refresh()[/code] 摆放（文字要随响应式字号重排）。
static func draw_bottom_bar(p_host: Control, card_size: Vector2) -> void:
	var bar_rect: Rect2 = Rect2(0.0, card_size.y - Style.BOTTOM_BAR_HEIGHT,
			card_size.x, Style.BOTTOM_BAR_HEIGHT)
	p_host.draw_rect(bar_rect, Style.BOTTOM_BAR_BG)
	draw_hp_bar(p_host, bar_rect)


## HP 条绘制（R-02 §2——[code]draw_rect[/code] 纯色三段：底槽 / 前景 /
## 边框省略——§5 实测边框 outline 可裁剪省 1 DC，本实现裁剪）。
static func draw_hp_bar(p_host: Control, bar_rect: Rect2) -> void:
	var track: Rect2 = Rect2(
			bar_rect.position.x + Style.SIDE_BAR_WIDTH,
			bar_rect.position.y + Style.HP_TRACK_TOP,
			bar_rect.size.x - Style.SIDE_BAR_WIDTH * 2.0, Style.HP_TRACK_HEIGHT)
	p_host.draw_rect(track, Style.HP_TRACK_COLOR)
	var fill_width: float = track.size.x * p_host._hp_display_ratio
	if fill_width > 0.0:
		var fill: Rect2 = Rect2(track.position.x, track.position.y,
				fill_width, track.size.y)
		p_host.draw_rect(fill, Rules.hp_bar_color(hp_ratio(p_host)))


## 当前 HP 比例（[code]max_hp == 0[/code] 时给 1.0——除零守卫，同
## [code]apply_hp[/code] 的口径）。
static func hp_ratio(p_host: Control) -> float:
	if p_host.max_hp == 0:
		return 1.0
	return clampf(float(p_host.current_hp) / float(p_host.max_hp), 0.0, 1.0)


## L4 角标绘制：左下 buff/debuff + 右下境界（仅高于玩家境界）。[br]
## [br][b]左 buff 上 / debuff 下[/b]，合计 ≤5——上限钳制在
## [code]set_status_effects[/code]（本模块不再钳一次）。
static func draw_badges(p_host: Control) -> void:
	var atlas: Texture2D = Icons.get_atlas()
	var buff_region: Rect2 = Icons.get_region(Icons.IconId.BUFF)
	var debuff_region: Rect2 = Icons.get_region(Icons.IconId.DEBUFF)
	var y_base: float = p_host.size.y - Style.BOTTOM_BAR_HEIGHT \
			- Style.BADGE_SIZE - Style.BADGE_BOTTOM_INSET
	var x: float = Style.SIDE_BAR_WIDTH + Style.BADGE_INSET
	var slot: int = 0
	for i: int in p_host.buff_count:
		p_host.draw_texture_rect_region(atlas,
			Rect2(x, y_base - float(slot) * (Style.BADGE_SIZE + Style.BADGE_GAP),
				Style.BADGE_SIZE, Style.BADGE_SIZE), buff_region)
		slot += 1
	for i: int in p_host.debuff_count:
		p_host.draw_texture_rect_region(atlas,
			Rect2(x, y_base - float(slot) * (Style.BADGE_SIZE + Style.BADGE_GAP),
				Style.BADGE_SIZE, Style.BADGE_SIZE), debuff_region)
		slot += 1
	# 右下：境界角标（story AC-6——仅高于玩家境界时显示）
	if p_host.realm > p_host.player_realm and p_host.realm > 0:
		var realm_region: Rect2 = Icons.get_region(Icons.IconId.BADGE_REALM)
		p_host.draw_texture_rect_region(atlas,
			Rect2(p_host.size.x - Style.SIDE_BAR_WIDTH - Style.BADGE_SIZE
				- Style.BADGE_INSET,
				y_base, Style.BADGE_SIZE, Style.BADGE_SIZE), realm_region)


## L5 待命/已行动标记（左上——is_standby=true 待命沙漏 / false 已行动对勾；
## 渲染归本 story，切换逻辑归 story 003）。[br]
## [br][b]淡出中的沙漏[/b]：语义已就绪但仍按 [code]_badge_alpha[/code] 画沙漏
## （待命→已就绪的 0.3s 渐隐通道——瞬态视觉状态，§2.1 豁免）。
static func draw_standby_badge(p_host: Control) -> void:
	var badge_id: int
	var alpha: float = 1.0
	if p_host.is_standby:
		badge_id = Icons.IconId.BADGE_STANDBY
	elif p_host._badge_alpha > 0.0:
		badge_id = Icons.IconId.BADGE_STANDBY  # 淡出中的沙漏（语义已就绪）
		alpha = p_host._badge_alpha
	else:
		badge_id = Icons.IconId.BADGE_ACTED
	var region: Rect2 = Icons.get_region(badge_id)
	p_host.draw_texture_rect_region(Icons.get_atlas(),
			Rect2(Style.SIDE_BAR_WIDTH + Style.BADGE_INSET, Style.ICON_ORIGIN,
				Style.BADGE_SIZE, Style.BADGE_SIZE),
			region, Color(1.0, 1.0, 1.0, alpha))


## 前后排边框（story AC-4：前排金色实线 / 后排蓝色虚线）。
static func draw_border(p_host: Control) -> void:
	var border_rect: Rect2 = Rect2(Vector2.ZERO, p_host.size)
	if p_host.is_front_row:
		p_host.draw_rect(border_rect, Style.FRONT_BORDER_COLOR, false,
				Style.BORDER_WIDTH)
		return
	# 虚线边框：四边分段 draw_dashed_line（同色 4 次绘制——直线合批友好）
	var w: float = p_host.size.x
	var h: float = p_host.size.y
	for segment: Array in [[Vector2(0, 0), Vector2(w, 0)],
			[Vector2(w, 0), Vector2(w, h)], [Vector2(w, h), Vector2(0, h)],
			[Vector2(0, h), Vector2(0, 0)]]:
		p_host.draw_dashed_line(segment[0], segment[1], Style.BACK_BORDER_COLOR,
				Style.BORDER_WIDTH, Style.DASH_LENGTH, true)


## L2 侧栏第 [param p_index] 格图标的矩形（宿主局部坐标）。[br]
## [br][b]为什么抽成函数[/b]：图标几何只有一个定义处——[method draw_side_icons] 画它，
## 拖拽装佩的命中测试问它。各写一份的话，画面上那一格与实际能拖的那一格会错位。
static func side_slot_rect(p_host: Control, p_left_side: bool,
		p_index: int) -> Rect2:
	if p_host == null or p_index < 0:
		return Rect2()
	var x: float = Style.ICON_ORIGIN if p_left_side \
			else p_host.size.x - Style.SIDE_BAR_WIDTH + Style.ICON_ORIGIN
	var y: float = Style.ICON_SLOT_TOP \
			+ float(p_index) * (Style.ICON_SIZE + Style.ICON_GAP)
	return Rect2(x, y, Style.ICON_SIZE, Style.ICON_SIZE)


## L2 侧栏图标绘制（左功法/右法宝竖排）。[br]
## [br][b]每一格画它自己那张卡[/b]（老板 2026-11-30：「不要用同一个占位图片」）
## ——六个槽位此前全画同一个 [code]GONGFA[/code] / [code]FABAO[/code] 图标，
## 玩家看不出这一格装的是什么。卡种 ID → 插画走 [CardArtResolver]（与手牌同一套
## 归一索引），按方形 cover 裁进槽位；查不到图的格子退回占位图标（降级不抛错）。[br]
## [br][b]背板整栏一条[/b]：半透明底衬按当前图标数定高——空侧栏不画底衬。[br]
## [br][b]取图在写入时做[/b]（[method resolve_slot_arts]）：绘制期首次 [code]load()[/code]
## 的贴图要等本帧之后才上传，那一格会一直画成空白。
static func draw_side_icons(p_host: Control, left_side: bool) -> void:
	var count: int = p_host.gongfa_count if left_side else p_host.fabao_count
	var icon_id: int = Icons.IconId.GONGFA if left_side else Icons.IconId.FABAO
	var atlas: Texture2D = Icons.get_atlas()
	var backing_region: Rect2 = Icons.get_region(Icons.IconId.BACKING)
	var icon_region: Rect2 = Icons.get_region(icon_id)
	var arts: Array = p_host.call(&"slot_card_arts", left_side)
	# 0 件时也留出 SIDE_MIN_SLOTS 格空槽：以前只有 count>0 才画，玩家
	# 看到的是一张没有功法/法宝栏的卡（老板 2026-11-28 的反馈）。
	var slot_count: int = maxi(count, Style.SIDE_MIN_SLOTS)
	var first: Rect2 = side_slot_rect(p_host, left_side, 0)
	var backing: Rect2 = Rect2(first.position.x - Style.ICON_BACKING_INSET,
			Style.ICON_ORIGIN, Style.SIDE_BAR_WIDTH,
			float(slot_count) * (Style.ICON_SIZE + Style.ICON_GAP)
			+ Style.ICON_BACKING_INSET)
	p_host.draw_texture_rect_region(atlas, backing, backing_region)
	for i: int in slot_count:
		var slot: Rect2 = side_slot_rect(p_host, left_side, i)
		if i < count:
			var art: Variant = arts[i] if i < arts.size() else null
			if art is Texture2D:
				_item_cover(p_host, art as Texture2D, slot, SLOT_ART_COVER_BIAS)
			else:
				# 这一格有卡但取不到插画（新卡还没入库）——退回占位图标，
				# 而不是画成空槽：空槽的含义是「这里没装东西」。
				p_host.draw_texture_rect_region(atlas, slot, icon_region)
		else:
			# 空槽分两种：还在本境界上限内的画虚边（可装），超出的置灰（不可用）—— 老板 2026-11-30
			# 「改成展示 3 个栏位，不可用的栏位置灰」。
			var usable: bool = i < int(p_host.get(&"gongfa_limit" if left_side else &"fabao_limit"))
			p_host.draw_rect(slot, Style.EMPTY_SLOT_COLOR if usable else Style.LOCKED_SLOT_COLOR, false, 1.0)


## 卡种 ID 表 → 插画表（与输入等长同序；查不到图的格子为 [code]null[/code]）。[br]
## [br][b]为什么解析与绘制分家[/b]：绘制期首次 [code]load()[/code] 的贴图要等本帧之后
## 才上传——在 [method draw_side_icons] 里现查，那一格会一直画成空白，直到下一次重绘
## 才出现（同 [code]HandCard.set_card_data[/code] 的取舍）。[br]
## [br][b]空卡种返回 null[/b]（不是查一遍再失败）：卡种为空时解析器也会返回 null，
## 但这里提前挡住能省掉一次字典查询——六个槽位每帧都问一次是没必要的。[br]
## [br][b]返回类型是 [code]Array[Texture2D][/code] 而不是裸 [code]Array[/code][/b]：
## 宿主把它直接存进类型化字段，裸数组会抛
## 「Trying to assign an array of type Array to a variable of type Array[Texture2D]」
## ——写入被拒的那一帧，六个槽位全都退回占位图标。
static func resolve_slot_arts(p_kinds: Array) -> Array[Texture2D]:
	var arts: Array[Texture2D] = []
	for raw: Variant in p_kinds:
		var kind: StringName = StringName(str(raw))
		arts.append(ArtResolver.texture_for(kind) if kind != &"" else null)
	return arts


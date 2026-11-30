extends GutTest
## 角色卡「名字 + 数值 + 血条」三段的容纳回归（2026-11-30 老板反馈「生命值 / 攻击力
## 这行字快溢出卡牌下沿了」）。[br]
## [br][b]锁定的语义[/b]：[br]
##   ① 数值行（HP/ATK）与名牌的矩形完全落在卡矩形[b]之内[/b]；[br]
##   ② 数值行底边距卡底 ≥ 6px（任务书给的验收下限）；[br]
##   ③ 数值行不与血条重叠（血条下沿 ≤ 数值行上沿）；[br]
##   ④ 数值文字横向装得下（不裁字）；[br]
##   ⑤ 两档视图尺寸（1920×1080 / 1280×720）下都成立——[br]
##     字号的响应式分档是 [code]CombatUiFont[/code] 按屏幕高度给的，卡上的几何
##     若与字号不同步（例如把行高也乘上 CARD_SCALE），大屏就会露馅。[br]
## [br][b]为什么用真实 [code]SubViewport[/code] 而不是直接读常量[/b]：字号分档走的是
## [code]get_viewport_rect()[/code]——那是真实视口给的，测试里手写一个数字等于把
## 「两档」这件事抄成两份常量。挂进两种尺寸的子视口，卡自己就会读到对应档位
## （实测 1080 → 15pt / 720 → 13pt）。[br]
## [br][b]为什么断言矩形而不是「画出来好不好看」[/b]：像素审美归人工取证；本文件钉的是
## 几何约束——越界与压字是能用矩形判死的，且改一处常量就会红。[br]
## [br]来源: 本轮任务书第 3 条（卡牌高度）、[code]character_card_style.gd[/code] §三段最小需求、
## [code]character_card_labels.gd[/code] §几何唯一来源、先例
## [code]tests/unit/combat_ui/test_font_size_responsive.gd[/code]。

const CardScript: GDScript = preload("res://src/ui/combat/layout/character_status_card.gd")
const LabelsScript: GDScript = preload("res://src/ui/combat/layout/character_card_labels.gd")
const Style: GDScript = preload("res://src/ui/combat/layout/character_card_style.gd")

## 两档待测屏幕（宽 / 高）——与任务书的验收口径一致。
const SCREENS: Array[Vector2i] = [Vector2i(1920, 1080), Vector2i(1280, 720)]

## 卡面数值文字里的最长一行（3 位数 HP + 3 位数上限 + 2 位数 ATK——
## 战到中后期就是这个量级，卡面必须装得下）。
const WIDEST_STAT_TEXT: String = "100/100 · 27"


## 把一张卡挂进指定尺寸的子视口并渲染两帧（等 [code]NOTIFICATION_SORT_CHILDREN[/code]
## 与字体解析落地——不等的话 Label 的尺寸还是 0，字号也还是上一档的）。[br]
## [br][b]返回[/b]：[code]{card, stat, name}[/code]；节点由 [code]add_child_autofree[/code]
## 在用例结束时自动回收。
func _mount_card(p_screen: Vector2i) -> Dictionary:
	var vp := SubViewport.new()
	vp.size = p_screen
	add_child_autofree(vp)
	var card: Control = CardScript.new()
	vp.add_child(card)
	card.size = card.custom_minimum_size
	card.apply_name("青云弟子")
	card.apply_hp(100, 100)
	card.apply_atk(27)
	await get_tree().process_frame
	await get_tree().process_frame
	return {
		"card": card,
		"stat": card.get_node_or_null("StatLabel"),
		"name": card.get_node_or_null("NameLabel"),
	}


## 数值行矩形——问生产代码的几何入口（[code]CharacterCardLabels.stat_rect[/code]），
## 不在测试里重算一份（重算的那份会与画面上真正摆的位置漂移）。
func _stat_rect(p_card: Control, p_stat: Label) -> Rect2:
	return LabelsScript.stat_rect(p_card.size,
			p_stat.get_theme_font_size(&"font_size"))


func _tag(p_screen: Vector2i) -> String:
	return "%dx%d" % [p_screen.x, p_screen.y]


# ═══════════════════════════════════════════════════════════════════════════════
# ① 数值行与名牌都装得进卡里
# ═══════════════════════════════════════════════════════════════════════════════

func test_stat_row_is_fully_inside_the_card_on_both_screens() -> void:
	## 数值行矩形完全落在卡矩形内——[b]两档都成立[/b]。[br]
	## [br][b]这条为什么是本轮的核心[/b]：此前数值行按「条顶 + 22×0.86 的基线偏移」
	## 摆放、Label 高又是 18×0.86，两者加起来超过了底条高（34.4），文字直接探到
	## 卡外（老板看到的就是这一条）。[br]
	for screen: Vector2i in SCREENS:
		var mounted: Dictionary = await _mount_card(screen)
		var card: Control = mounted["card"]
		var stat: Label = mounted["stat"]
		assert_not_null(stat, "[%s] 应有 StatLabel" % _tag(screen))
		if stat == null:
			continue
		var card_rect: Rect2 = Rect2(Vector2.ZERO, card.size)
		var stat_rect: Rect2 = _stat_rect(card, stat)
		assert_true(card_rect.encloses(stat_rect),
				"[%s] 数值行应完全落在卡内：数值行=%s 卡=%s"
				% [_tag(screen), str(stat_rect), str(card_rect)])


func test_stat_row_keeps_six_pixel_bottom_inset_on_both_screens() -> void:
	## 数值行底边距卡底 ≥ 6px（任务书验收下限）——两档都成立。[br]
	## [br][b]为什么不是「只要在卡内就行」[/b]：贴底 0.5px 在矩形断言里也算「在卡内」，
	## 而画面上那已经是压在边框线上了——6px 是「看得清这是一行字」的下限。[br]
	for screen: Vector2i in SCREENS:
		var mounted: Dictionary = await _mount_card(screen)
		var card: Control = mounted["card"]
		var stat: Label = mounted["stat"]
		if stat == null:
			continue
		var stat_rect: Rect2 = _stat_rect(card, stat)
		var gap: float = card.size.y - stat_rect.end.y
		assert_gte(gap, 6.0,
				"[%s] 数值行底边距卡底应 ≥6px，实际 %.2f（数值行=%s 卡高=%.2f）"
				% [_tag(screen), gap, str(stat_rect), card.size.y])


func test_name_label_is_fully_inside_the_card_on_both_screens() -> void:
	## 名牌同样要装得进卡里——三段里「名字」那一段改成按行高摆放之后，
	## 若卡高没跟着涨，名牌就会顶到卡顶之外。[br]
	for screen: Vector2i in SCREENS:
		var mounted: Dictionary = await _mount_card(screen)
		var card: Control = mounted["card"]
		var card_rect: Rect2 = Rect2(Vector2.ZERO, card.size)
		var name_rect: Rect2 = LabelsScript.name_rect(card.size)
		assert_true(card_rect.encloses(name_rect),
				"[%s] 名牌应完全落在卡内：名牌=%s 卡=%s"
				% [_tag(screen), str(name_rect), str(card_rect)])


# ═══════════════════════════════════════════════════════════════════════════════
# ② 三段之间不打架
# ═══════════════════════════════════════════════════════════════════════════════

func test_hp_track_does_not_overlap_the_stat_row() -> void:
	## 血条下沿 ≤ 数值行上沿——条压字的话数字就糊在色块上（对比度直接崩）。[br]
	for screen: Vector2i in SCREENS:
		var mounted: Dictionary = await _mount_card(screen)
		var card: Control = mounted["card"]
		var stat: Label = mounted["stat"]
		if stat == null:
			continue
		var bar_top: float = card.size.y - Style.BOTTOM_BAR_HEIGHT
		var track_bottom: float = bar_top + Style.HP_TRACK_TOP + Style.HP_TRACK_HEIGHT
		var stat_rect: Rect2 = _stat_rect(card, stat)
		assert_lte(track_bottom, stat_rect.position.y,
				"[%s] 血条下沿(%.2f)应不越过数值行上沿(%.2f)"
				% [_tag(screen), track_bottom, stat_rect.position.y])


func test_name_plate_does_not_overlap_the_bottom_bar() -> void:
	## 名牌（含底衬）不与底部条重叠——重叠时名牌的深色底衬会盖掉血条上缘。[br]
	for screen: Vector2i in SCREENS:
		var mounted: Dictionary = await _mount_card(screen)
		var card: Control = mounted["card"]
		var bar_top: float = card.size.y - Style.BOTTOM_BAR_HEIGHT
		# 绘制侧的底衬比 Label 高 4px（上下各 2，见 CharacterCardPainter.draw_name_plate）。
		var plate_bottom: float = Style.NAME_LABEL_TOP + Style.LABEL_HEIGHT + 2.0
		assert_lte(plate_bottom, bar_top,
				"[%s] 名牌底衬(%.2f)应不压到底部条顶(%.2f)"
				% [_tag(screen), plate_bottom, bar_top])


# ═══════════════════════════════════════════════════════════════════════════════
# ③ 横向也装得下（纵向够高但字被裁同样是读不出来）
# ═══════════════════════════════════════════════════════════════════════════════

func test_widest_stat_text_fits_the_row_width_on_both_screens() -> void:
	## 最长的一行数值（「100/100 · 27」）应横向装得下——按真实字体量宽，
	## 不按字符数估。[br]
	## [br][b]为什么必须量而不是估[/b]：这行的横向空间此前被侧栏宽（24.08px ×2）
	## 吃掉近一半，剩下 55px 只装得下「9/20 · 4」；换成三位数就横向探出卡外。[br]
	## [br][b]量的是[b]该档字号[/b][/b]：720 档 13pt 与 1080 档 15pt 的宽度差 ~16%，
	## 用基准字号量会让小屏那档假绿。
	for screen: Vector2i in SCREENS:
		var mounted: Dictionary = await _mount_card(screen)
		var card: Control = mounted["card"]
		var stat: Label = mounted["stat"]
		if stat == null:
			continue
		var font_size: int = stat.get_theme_font_size(&"font_size")
		var text_width: float = ThemeDB.fallback_font.get_string_size(
				WIDEST_STAT_TEXT, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		var stat_rect: Rect2 = _stat_rect(card, stat)
		assert_lte(text_width, stat_rect.size.x,
				"[%s] %dpt 下「%s」宽 %.1f 应装得进行宽 %.1f"
				% [_tag(screen), font_size, WIDEST_STAT_TEXT, text_width,
						stat_rect.size.x])


# ═══════════════════════════════════════════════════════════════════════════════
# ④ 几何只有一个来源（绘制与断言读同一批常量）
# ═══════════════════════════════════════════════════════════════════════════════

func test_style_geometry_is_internally_consistent() -> void:
	## 常量之间自洽：底条高 = 血条段 + 间隔 + 数值行 + 底边距；卡高 ≥ 三段之和。[br]
	## [br][b]为什么这条值得单列[/b]：[code]BOTTOM_BAR_HEIGHT[/code] 现在是「自下而上
	## 反推」的派生量——有人把它改回手填的数字时，这条会立刻红，而不是等到
	## 某次截图里发现文字又出界。[br]
	assert_almost_eq(Style.BOTTOM_BAR_HEIGHT,
			Style.HP_TRACK_TOP + Style.HP_TRACK_HEIGHT + Style.STAT_GAP
			+ Style.LABEL_HEIGHT + Style.STAT_BOTTOM_INSET, 0.0001,
			"底条高应由血条段 + 间隔 + 数值行 + 底边距反推")
	var three_segments: float = Style.PORTRAIT_MIN_HEIGHT + Style.LABEL_HEIGHT \
			+ Style.NAME_BAND_GAP + Style.BOTTOM_BAR_HEIGHT
	assert_gte(Style.CARD_HEIGHT, three_segments,
			"卡高应装得下「立绘 + 名牌 + 血条与数值」三段")
	assert_gte(Style.STAT_BOTTOM_INSET, 6.0,
			"底条内的底边距常量本身就该 ≥6px（验收下限）")

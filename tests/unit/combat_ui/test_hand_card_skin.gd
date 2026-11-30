extends GutTest
## HandCardSkin —— 《月圆之夜》式卡面的几何验收（本轮任务书三条用例 + 满版/圆角/接线）。[br]
## [br][b]为什么断言几何而不是像素[/b]：本仓库的 GUT 全量在 [code]--headless[/code] 下跑，
## 而 headless 拿不到帧缓冲——实测（[code]tools/probe_headless_pixel.gd[/code]，临时探针、
## 未提交）挂进 [code]SubViewport[/code] 画一块红色矩形、等两帧再
## [code]get_texture().get_image()[/code]，返回的是 [code]null[/code]。所以「四角 alpha 为 0」
## 这条只能落在[b]同一份几何[/b]上：卡面多边形就是圆角裁剪本身
## （[method HandCardSkin.card_polygon]），「该点不在多边形内」与「该点 alpha 为 0」
## 是同一件事的两种写法。[br]
## [br][b]为什么这些纯函数在生产里而不是测试里[/b]：绘制与断言读同一份
## （[method HandCardSkin.cover_region] / [method HandCardSkin.band_overlay_alpha] /
## [method HandCardSkin.name_text_rect]）——改一处常量不会只动一边；先例见
## [code]character_card_labels.gd[/code] 的「几何唯一来源」。
##
## 来源: 本轮任务书（样式 6 条 + 用例 3 条）、[code]hand_card_skin.gd[/code]、
## [code]hand_card.gd[/code]、先例 [code]tests/unit/combat_ui/test_character_card_fit.gd[/code]。

const SkinScript := preload("res://src/ui/combat/layout/hand_card_skin.gd")
const CardScript := preload("res://src/ui/combat/layout/hand_card.gd")
const UiFont := preload("res://src/ui/combat/shared/combat_ui_font.gd")
const ArtResolver := preload("res://src/ui/combat/card_art_resolver.gd")

## 取证用的卡矩形（150×210——[code]HandArcRules.DEFAULT_CARD_WIDTH/HEIGHT[/code]）。
const CARD: Vector2 = Vector2(150.0, 210.0)
## 已出厂插画的真实尺寸（[code]assets/cards/illustrations/card_*.png[/code]，竖构图）。
const ART_SRC: Vector2 = Vector2(1296.0, 1728.0)
## 任取一个插画底色亮度（压暗是乘法，取值不影响「谁更暗」）。
const BASE_LUMINANCE: float = 0.72


## 卡面多边形是否覆盖某点——「该点 alpha 为 0」的几何等价写法。[br]
## [br][b]纯读[/b]：多边形就是圆角裁剪本身，不额外造一份掩膜。
func _covered(p_point: Vector2) -> bool:
	return Geometry2D.is_point_in_polygon(p_point, SkinScript.card_polygon(CARD))


# ═══════════════════════════════════════════════════════════════════════════════
# ① 圆角（任务书第 5 条 / 用例①）
# ═══════════════════════════════════════════════════════════════════════════════

func test_radius_is_six_pixels() -> void:
	assert_eq(SkinScript.CARD_RADIUS, 6.0, "四角圆角半径应是 6px（任务书硬数字）")


func test_four_corner_points_are_cut_away() -> void:
	## 四角各取「斜对角 1px 处」——这是方角会被填上、圆角必然镂空的位置。
	for corner: Vector2 in [Vector2(1.0, 1.0), Vector2(CARD.x - 1.0, 1.0),
			Vector2(1.0, CARD.y - 1.0), Vector2(CARD.x - 1.0, CARD.y - 1.0)]:
		assert_false(_covered(corner),
				"四角贴边点应落在卡面多边形之外（圆角生效）: %s" % str(corner))


func test_corner_interior_is_still_card() -> void:
	## 反证：同样的角上、往里 5px 的位置必须[b]在卡内[/b]——否则不是「圆角」，
	## 而是把角整块切掉了（半径给大了）。
	for corner: Vector2 in [Vector2(5.0, 5.0), Vector2(CARD.x - 5.0, 5.0),
			Vector2(5.0, CARD.y - 5.0), Vector2(CARD.x - 5.0, CARD.y - 5.0)]:
		assert_true(_covered(corner), "角内 5px 处仍应是卡面: %s" % str(corner))


func test_body_edges_and_center_are_card() -> void:
	assert_true(_covered(CARD * 0.5), "卡中心应在卡内")
	assert_true(_covered(Vector2(CARD.x * 0.5, 2.0)), "上边中点应在卡内")
	assert_true(_covered(Vector2(2.0, CARD.y * 0.5)), "左边中点应在卡内")


func test_polygon_never_exceeds_the_card_rect() -> void:
	## 描边/焦点环都按这条折线走——顶点跑到卡外就会出现「画歪了」的角。
	for p: Vector2 in SkinScript.card_polygon(CARD):
		assert_between(p.x, 0.0, CARD.x, "顶点 x 应在 [0, 卡宽]")
		assert_between(p.y, 0.0, CARD.y, "顶点 y 应在 [0, 卡高]")
	assert_true(SkinScript.card_polygon(CARD).size() >= 24,
			"圆角折线顶点数应够密（每角多段，肉眼成弧）")


# ═══════════════════════════════════════════════════════════════════════════════
# ② 底部信息带（任务书第 2 条 / 用例②）
# ═══════════════════════════════════════════════════════════════════════════════

func test_band_height_is_within_the_asked_range() -> void:
	assert_between(SkinScript.BAND_HEIGHT, 30.0, 34.0, "信息带高度应落在任务书给的 30~34px")


func test_band_starts_transparent_and_ends_dark() -> void:
	var top: float = SkinScript.band_top(CARD)
	assert_almost_eq(SkinScript.band_overlay_alpha(CARD, top), 0.0, 0.0001,
			"带上沿不压暗（渐隐的起点）")
	assert_almost_eq(SkinScript.band_overlay_alpha(CARD, top - 5.0), 0.0, 0.0001,
			"带上沿之上不压暗")
	assert_almost_eq(SkinScript.band_overlay_alpha(CARD, CARD.y), SkinScript.BAND_BOTTOM_ALPHA,
			0.0001, "卡底压暗到 BAND_BOTTOM_ALPHA")
	assert_almost_eq(SkinScript.BAND_BOTTOM_ALPHA, 0.85, 0.0001, "卡底压暗比例应是 85% 黑")


func test_band_darkens_the_name_area_relative_to_the_art_center() -> void:
	## 用例②：卡底带上卡名区域的亮度 < 插画区中心的亮度。[br]
	## [br][b]「插画区中心」的口径[/b]：满版之后插画铺满整卡，视觉中心落在信息带
	## [b]之上[/b]那一段的中线（[method HandCardSkin.band_top] 的一半），该处不压暗。
	var art_center_y: float = SkinScript.band_top(CARD) * 0.5
	var name_y: float = SkinScript.band_center_y(CARD)
	var art_lum: float = SkinScript.shaded_luminance(BASE_LUMINANCE, CARD, art_center_y)
	var name_lum: float = SkinScript.shaded_luminance(BASE_LUMINANCE, CARD, name_y)
	assert_almost_eq(art_lum, BASE_LUMINANCE, 0.0001, "插画区中心不应被压暗")
	assert_lt(name_lum, art_lum, "卡名区域应比插画区中心暗（底带确实压暗）")
	assert_lt(name_lum, art_lum * 0.9, "压暗幅度应肉眼可辨（不止 10%）")


func test_band_darkening_grows_monotonically_downward() -> void:
	var prev: float = -1.0
	for step: int in range(1, 9):
		var y: float = SkinScript.band_top(CARD) + (CARD.y - SkinScript.band_top(CARD)) \
				* float(step) / 8.0
		var alpha: float = SkinScript.band_overlay_alpha(CARD, y)
		assert_gt(alpha, prev, "自上而下应单调变浓（渐隐不回头）: y=%f" % y)
		prev = alpha


func test_name_rect_sits_inside_the_band() -> void:
	## 「卡名居中画在这条带上」——名字盒子必须整个落在带内。
	var font: Font = ThemeDB.fallback_font
	var size: int = UiFont.font_size_responsive(SkinScript.NAME_FONT_SIZE, 1080)
	var rect: Rect2 = SkinScript.name_text_rect(CARD, font, size, "煞气斩")
	var band: Rect2 = SkinScript.band_rect(CARD)
	assert_almost_eq(rect.get_center().x, CARD.x * 0.5, 0.001, "卡名应在卡上居中")
	assert_almost_eq(rect.get_center().y, SkinScript.band_center_y(CARD), 0.001,
			"卡名应在带上居中")
	assert_between(rect.position.y, band.position.y, band.end.y,
			"卡名上沿应落在带内")
	assert_between(rect.end.y, band.position.y, band.end.y, "卡名下沿应落在带内")
	assert_between(rect.position.x, 0.0, CARD.x, "卡名不应横向出卡")


func test_band_polygon_is_flat_top_and_round_bottom() -> void:
	## 带子是「贴底的一条」——复用整卡多边形会把顶边也画成弧。
	var poly: PackedVector2Array = SkinScript.band_polygon(CARD)
	assert_gt(poly.size(), 3, "带子多边形应有足够顶点")
	var top: float = SkinScript.band_top(CARD)
	var flat: int = 0
	for p: Vector2 in poly:
		if is_equal_approx(p.y, top):
			flat += 1
	assert_eq(flat, 2, "顶边应是两个共线的端点（直线边）")


# ═══════════════════════════════════════════════════════════════════════════════
# ③ 左上费用徽章（任务书第 3 条 / 用例③）
# ═══════════════════════════════════════════════════════════════════════════════

func test_cost_badge_is_inset_in_the_top_left_corner() -> void:
	var rect: Rect2 = SkinScript.cost_badge_rect()
	assert_almost_eq(rect.position.x, SkinScript.COST_BADGE_INSET, 0.001, "徽章应贴左上角内缩")
	assert_almost_eq(rect.position.y, SkinScript.COST_BADGE_INSET, 0.001, "徽章应贴左上角内缩")
	assert_almost_eq(SkinScript.COST_BADGE_INSET, 12.0, 0.001, "内缩量应是任务书给的 12px")
	assert_almost_eq(SkinScript.COST_BADGE_RADIUS, 15.0, 0.001, "半径应是任务书给的 ~15px")
	assert_true(rect.end.x <= CARD.x * 0.5, "徽章应落在左半（左上是「左上」）")
	assert_true(rect.end.y <= CARD.y * 0.5, "徽章应落在上半（左上是「左上」）")


func test_cost_number_is_centered_in_the_badge() -> void:
	var font: Font = ThemeDB.fallback_font
	var size: int = UiFont.font_size_responsive(SkinScript.COST_FONT_SIZE, 1080)
	var text: Rect2 = SkinScript.text_rect(font, size, "12", SkinScript.cost_badge_center())
	var badge: Rect2 = SkinScript.cost_badge_rect()
	assert_almost_eq(text.get_center().x, badge.get_center().x, 0.001, "数字应水平居中于圆底")
	assert_almost_eq(text.get_center().y, badge.get_center().y, 0.001, "数字应垂直居中于圆底")
	assert_true(text.size.x <= badge.size.x, "两位数要装得进圆底")


func test_cost_area_does_not_overlap_the_card_name() -> void:
	## 用例③：费用数字画在左上、且与卡名区域不重叠。
	var font: Font = ThemeDB.fallback_font
	var cost_size: int = UiFont.font_size_responsive(SkinScript.COST_FONT_SIZE, 1080)
	var name_size: int = UiFont.font_size_responsive(SkinScript.NAME_FONT_SIZE, 1080)
	var cost_text: Rect2 = SkinScript.text_rect(font, cost_size, "12",
			SkinScript.cost_badge_center())
	var name_rect: Rect2 = SkinScript.name_text_rect(CARD, font, name_size, "煞气斩")
	assert_false(cost_text.intersects(name_rect), "费用数字与卡名区域不应重叠")
	assert_false(SkinScript.cost_badge_rect().intersects(name_rect), "费用徽章与卡名区域不应重叠")
	assert_true(cost_text.end.y < name_rect.position.y, "费用在卡名上方（不是压着名字）")


func test_cost_number_uses_the_state_colour() -> void:
	## 徽章换了形状，但「费用不足变红」这条三态语义不动——颜色仍取自卡。
	var card: Control = CardScript.new()
	card.call("set_card_data", 1, "煞气斩", 2, 3, 1, &"sha_qi_zhan")
	var normal: Color = card.call("get_cost_color")
	card.call("set_affordable", false)
	var grayed: Color = card.call("get_cost_color")
	assert_ne(normal, grayed, "费用不足时数字色应不同")
	assert_eq(grayed, CardScript.COST_UNAFFORDABLE_COLOR, "费用不足应取红色常量")
	card.free()


# ═══════════════════════════════════════════════════════════════════════════════
# ④ 插画满版（任务书第 1 条）
# ═══════════════════════════════════════════════════════════════════════════════

func test_cover_region_matches_the_card_aspect() -> void:
	## 「满版」的几何含义：源窗口与卡[b]同比例[/b]，于是按卡矩形铺满既不拉伸也不留边
	## （旧实现只铺上部 72%，下部 28% 是深色留白——本轮的病根）。
	var region: Rect2 = SkinScript.cover_region(CARD, ART_SRC)
	assert_almost_eq(region.size.x / region.size.y, CARD.x / CARD.y, 0.0001,
			"源窗口宽高比应与卡一致")
	assert_between(region.size.x, 0.0, ART_SRC.x, "源窗口不应超出原图宽")
	assert_between(region.size.y, 0.0, ART_SRC.y, "源窗口不应超出原图高")


func test_cover_region_horizontally_centred_and_bias_upward_when_it_bites() -> void:
	## [b]实测的两个事实[/b]：[br]
	##   ① 出厂插画是 1296×1728（3:4 = 0.75），而卡是 150×210（5:7 ≈ 0.714）——
	##      源[b]相对更宽[/b]，cover 于是按高铺、裁的是[b]左右[/b]，纵向一点不裁，
	##      [constant ART_COVER_BIAS] 对这批素材是空转（真实素材下窗口高 == 原图高）。[br]
	##   ② 偏上偏置真正起作用的是「源比卡更瘦高」那一类（旧版角色卡 200×280 恰好等比例、
	##      也不裁；给一张 512×2048 才看得出来）。故这里两种都钉住。[br]
	## [br]横向始终居中（人物在画面中轴），与素材比例无关。
	var real: Rect2 = SkinScript.cover_region(CARD, ART_SRC)
	assert_almost_eq(real.position.x, (ART_SRC.x - real.size.x) * 0.5, 0.001,
			"横向应居中（人物在画面中轴）")
	assert_almost_eq(real.size.y, ART_SRC.y, 0.001,
			"出厂 3:4 插画铺 5:7 的卡：按高铺满，纵向不裁")
	assert_gt(real.size.x, 0.0, "横向应裁掉两侧一点点（窗口宽 < 原图宽）")
	assert_lt(real.size.x, ART_SRC.x, "出厂插画比卡宽，横向必有裁切")
	var tall: Vector2 = Vector2(512.0, 2048.0)
	var tall_region: Rect2 = SkinScript.cover_region(CARD, tall)
	var centered_y: float = (tall.y - tall_region.size.y) * 0.5
	assert_lt(tall_region.size.y, tall.y, "瘦高源按宽铺，纵向必有裁切")
	assert_lt(tall_region.position.y, centered_y,
			"纵向裁切时应偏上取画面（取正中会裁掉半张脸）")
	assert_between(tall_region.position.y, 0.0, centered_y, "偏置应落在 [0, 居中] 之间")


func test_cover_region_survives_degenerate_input() -> void:
	assert_eq(SkinScript.cover_region(CARD, Vector2.ZERO), Rect2(),
			"源尺寸不可用时应回空矩形（调用方据此降级填底色）")
	assert_eq(SkinScript.cover_region(Vector2.ZERO, ART_SRC), Rect2(),
			"卡尺寸不可用时应回空矩形")


func test_cover_region_works_for_square_and_wide_sources() -> void:
	for src: Vector2 in [Vector2(512.0, 512.0), Vector2(2048.0, 512.0),
			Vector2(512.0, 2048.0), ART_SRC]:
		var region: Rect2 = SkinScript.cover_region(CARD, src)
		assert_almost_eq(region.size.x / region.size.y, CARD.x / CARD.y, 0.0001,
				"任何源比例下窗口都应与卡同比例: %s" % str(src))
		assert_between(region.size.x, 0.0, src.x, "窗口宽不应超出原图: %s" % str(src))
		assert_between(region.size.y, 0.0, src.y, "窗口高不应超出原图: %s" % str(src))


## 本轮回归：七张样例卡都必须解析到插画，且 cover 窗口是[b]真 cover[/b]
## （宽高比 0.95~1.05 —— 与卡同比例）。[br]
## [br][b]本用例本可以抓住原始 bug 吗——能，但抓的是另一半[/b]：「_art 为 null」这半
## 是旧的「只查解析」用例已覆盖的病；本轮真正的病是[b]uv 算错尺度[/b]（见下一条
## [method test_cover_uvs_map_the_card_rect_onto_the_cover_window]），
## 那条才是「图在但采错地方」的判定内核。
func test_seven_sample_cards_all_resolve_real_cover_art() -> void:
	var kinds: Array[StringName] = [
		&"basic_attack", &"sha_qi_zhan", &"bing_leng_ci", &"pill_hui_chun_dan",
		&"wan_hun_fan", &"shuang_po_jian_jue", &"artifact_shang_pin_fa_qi",
	]
	for kind: StringName in kinds:
		# 任务书要求的那条：直接问解析器要贴图，必须是真图——不走卡对象，绕开
		# 「卡没赋值 _art」这类中间环节，防止将来解析链某段断掉却仍显示得过去。
		var resolved: Texture2D = ArtResolver.texture_for(kind)
		assert_ne(resolved, null,
				"CardArtResolver.texture_for(%s) 必须非 null（手牌不能空白）" % str(kind))
		var card: Control = CardScript.new()
		card.call("set_card_data", 1, "样例", 1, 3, 1, kind)
		var art: Texture2D = card.get("_art")
		assert_ne(art, null, "卡种 %s 应解析出插画（手牌不能空白）" % str(kind))
		if art != null:
			var region: Rect2 = SkinScript.cover_region(CARD, art.get_size())
			var ratio: float = region.size.x / region.size.y
			assert_between(ratio, 0.95 * (CARD.x / CARD.y), 1.05 * (CARD.x / CARD.y),
					"卡种 %s 的 cover 窗口应是真 cover（宽高比贴合卡）: %f" % [str(kind), ratio])
		card.free()


## 本轮病根回归：uv 必须把[b]卡坐标[/b]顶点的比例映射到[b]源窗口[/b]的比例。[br]
## [br][b]旧式（错）[/b]：[code](region.position + p) / src[/code] —— 把卡坐标（0~150/0~210）
## 当纹理像素加，整张卡只采到源图左上角 150×210 像素。[br]
## [br][b]判定内核[/b]：cover 窗口与卡同比例且铺满卡矩形，故卡四角应映到窗口四角。
## 旧式下「卡右下角」算出的 uv 是 [code](30.9+150)/1296 ≈ 0.14[/code]——远不到窗口右沿
## [code](30.9+1234.3)/1296 ≈ 0.976[/code]，本用例会当场红。[br]
## [br][b]顺带钉住的第二条[/b]：uv 必须落在 0~1（[code]draw_polygon[/code] 的 uv 语义是
## 归一化——按纹理像素给会整张糊成边缘像素拉伸，见 [code]tools/probe_uv_space.gd[/code]）。
func test_cover_uvs_map_the_card_rect_onto_the_cover_window() -> void:
	var src: Vector2 = ART_SRC
	var region: Rect2 = SkinScript.cover_region(CARD, src)
	var poly: PackedVector2Array = SkinScript.card_polygon(CARD)
	var uvs: PackedVector2Array = SkinScript.cover_uvs(poly, CARD, region, src)
	assert_eq(uvs.size(), poly.size(), "uv 应与顶点一一对应")
	# 遍历：每个顶点都由「卡内比例 → 窗口内比例」得出，且都在 0~1
	var min_u: float = 1.0
	var min_v: float = 1.0
	var max_u: float = 0.0
	var max_v: float = 0.0
	for i: int in range(poly.size()):
		var expect: Vector2 = Vector2(
				(region.position.x + (poly[i].x / CARD.x) * region.size.x) / src.x,
				(region.position.y + (poly[i].y / CARD.y) * region.size.y) / src.y)
		assert_almost_eq(uvs[i].x, expect.x, 0.0001, "第 %d 个顶点的 u 应按卡内比例映射" % i)
		assert_almost_eq(uvs[i].y, expect.y, 0.0001, "第 %d 个顶点的 v 应按卡内比例映射" % i)
		assert_between(uvs[i].x, 0.0, 1.0, "uv 必须在 0~1（draw_polygon 归一化语义）")
		assert_between(uvs[i].y, 0.0, 1.0, "uv 必须在 0~1（draw_polygon 归一化语义）")
		max_u = maxf(max_u, uvs[i].x)
		max_v = maxf(max_v, uvs[i].y)
		min_u = minf(min_u, uvs[i].x)
		min_v = minf(min_v, uvs[i].y)
	# 反证：顶点必须真的铺到窗口四沿。[br]
	# [br][b]为什么取 min/max 而不是拿 [code]uvs[0][/code] 当左上角[/b]：圆角多边形的
	# 首点是 [code](r, 0)[/code]（上边左端，不是左上角），拿它当「卡左上角」会算错
	# （实测 0.0619 vs 0.0238）。但[b]左沿 / 上沿 / 右沿 / 下沿一定有顶点踩到[/b]——
	# [code](0, r)[/code] / [code](r, 0)[/code] / [code](w, h-r)[/code] / [code](r, h)[/code]
	# 都是显式追加的。故 min/max 才是四角的正确口径。[br]
	# [br][b]旧式（错）会当场红[/b]：整卡只采到源图左上角 150×210 像素，卡右沿算出的 u
	# 只有 [code](30.9+150)/1296 ≈ 0.14[/code]，远不到窗口右沿 [code]≈0.976[/code]。
	assert_almost_eq(min_u, region.position.x / src.x, 0.001,
			"卡左沿应映到窗口左沿")
	assert_almost_eq(min_v, region.position.y / src.y, 0.001,
			"卡上沿应映到窗口上沿")
	assert_almost_eq(max_u, (region.position.x + region.size.x) / src.x, 0.001,
			"卡右沿应映到窗口右沿（旧式只到 ~0.14）")
	assert_almost_eq(max_v, (region.position.y + region.size.y) / src.y, 0.001,
			"卡下沿应映到窗口下沿（旧式只到 ~0.12）")


func test_cover_uvs_survives_degenerate_input() -> void:
	assert_eq(SkinScript.cover_uvs(SkinScript.card_polygon(CARD), Vector2.ZERO,
			Rect2(), ART_SRC).size(), 0, "卡尺寸不可用时应回空表")
	assert_eq(SkinScript.cover_uvs(SkinScript.card_polygon(CARD), CARD,
			Rect2(), Vector2.ZERO).size(), 0, "源尺寸不可用时应回空表")


# ═══════════════════════════════════════════════════════════════════════════════
# ⑤ 接线：卡把画笔交给皮肤（而不是留着自己画）
# ═══════════════════════════════════════════════════════════════════════════════

func test_card_draw_module_is_the_skin() -> void:
	## [method GDScript.get_script_constant_map] 不能在「类」上直呼（实测报
	## 「Cannot call non-static function ... on the class HandCard directly」）——
	## 要么拿实例的 [method Object.get_script]，要么把类型标注成 [Script]。
	var consts: Dictionary = (CardScript as Script).get_script_constant_map()
	assert_true(consts.has("CardSkin"), "卡应持有皮肤模块常量（_draw 交给它）")
	var skin: GDScript = consts.get("CardSkin")
	assert_eq(skin.resource_path, "res://src/ui/combat/layout/hand_card_skin.gd",
			"卡引用的应是 hand_card_skin.gd")
	assert_false(consts.has("SkinScript"),
			"常量不该叫 SkinScript——Godot 有同名原生类，解析不过")


func test_card_no_longer_carries_the_old_split_layout() -> void:
	## 旧布局常量（上部 72% 插画 / 下部留白 / 分隔线）必须消失——留着就会被再画一遍。
	var consts: Dictionary = (CardScript as Script).get_script_constant_map()
	for gone: String in ["ART_HEIGHT_RATIO", "CARD_HEAD", "NAME_GAP"]:
		assert_false(consts.has(gone), "旧卡面布局常量 %s 应已移除" % gone)


func test_skin_routes_font_sizes_through_the_shared_function() -> void:
	## 「卡面文字仍走既有字号函数」——皮肤必须持共享字号模块（禁止内联像素字号）。
	var consts: Dictionary = (SkinScript as Script).get_script_constant_map()
	assert_true(consts.has("UiFont"), "皮肤应 preload 共享字号模块")
	assert_eq((consts.get("UiFont") as GDScript).resource_path,
			"res://src/ui/combat/shared/combat_ui_font.gd", "字号模块应是 combat_ui_font.gd")


func test_card_exposes_the_type_label_for_the_skin() -> void:
	var card: Control = CardScript.new()
	card.call("set_card_data", 1, "煞气斩", 2, 3, 1, &"sha_qi_zhan")
	assert_eq(str(card.call("type_label")), "功法", "类型 1 应给出「功法」")
	card.call("set_card_data", 1, "煞气斩", 2, 3, 99, &"sha_qi_zhan")
	assert_eq(str(card.call("type_label")), CardScript.TYPE_LABELS[
			CardScript.TYPE_LABELS.size() - 1], "越界类型应夹到最后一档（不崩）")
	card.free()


func test_card_resolves_the_illustration_before_drawing() -> void:
	## 满版的前提是「有图」——解析在 [method HandCard.set_card_data] 里做完，
	## 绘制期间不再 load()（首次 load 的贴图要等本帧之后才上传，卡会先白一帧）。
	var card: Control = CardScript.new()
	card.call("set_card_data", 1, "煞气斩", 2, 3, 1, &"sha_qi_zhan")
	assert_ne(card.get("_art"), null, "有插画的卡种应解析出贴图")
	assert_ne(ArtResolver.texture_for(&"sha_qi_zhan"), null, "该卡种在资产里应有插画")
	card.free()


func test_card_without_art_still_draws_a_card() -> void:
	## 缺图卡（法术/法宝暂无插画）走降级填充——不能空成透明（手牌位会露出桌面）。
	var card: Control = CardScript.new()
	card.call("set_card_data", 1, "无名", 0, 1, 0, &"__no_such_card_kind__")
	assert_eq(card.get("_art"), null, "无此卡种应解析为无图")
	assert_gt(SkinScript.card_polygon(card.size).size(), 3, "无图时卡面多边形照常可用")
	card.free()

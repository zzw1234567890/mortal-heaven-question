extends Node
## ui_shot_card_skin —— 本轮《月圆之夜》式卡面的视觉取证（三张图）。[br]
## [br][b]为什么是场景而非 [code]-s[/code] 脚本[/b]：同 [code]ui_shot_combat.gd[/code]
## 头部注记——[code]-s[/code] 下 Autoload 只是运行时节点、编译期没有全局标识符。[br]
## [br][b]为什么不用 headless[/b]：headless 下 [code]root.get_texture()[/code] 拿不到
## 真实渲染结果（实测回 [code]null[/code]），本轮要看的就是玩家实际看到的卡面。[br]
## [br][b]运行[/b]（非 headless）：[br]
## [code]Godot_v4.6.3-stable_win64.exe res://tools/ui_shot_card_skin.tscn[/code][br]
## [br][b]三张图各考什么[/b]：[br]
##   · [code]ui_shot_card_skin[/code]：单张卡 3 倍放大——圆角 / 满版插画 / 底带渐隐 /
##     左上暗金费用圆底 / 稀有度描边 + 外暗描边，五样都得在图上看得出来；[br]
##   · [code]ui_shot_hand_skin[/code]：真实 [code]HandArea[/code] 七张手牌——满版插画
##     在真手牌几何（弧形 / 叠放）下不被裁破，费用与卡名互不打架；[br]
##   · [code]ui_shot_hand_skin_hover[/code]：悬停态——第 4 张抬起并压住邻居。[br]
## [br]走的是生产链路：卡由 [code]HandArea.apply_hand[/code] 装出来、插画经
## [code]CardArtResolver[/code] 解析、字号经 [code]CombatUiFont[/code] 分档。[br]
## [br]来源: 本轮任务书（样式 6 条 + 收尾三图）、[code]hand_card_skin.gd[/code]、
## [code]ui_shot_combat.gd[/code]（截取与结构先例）。

const OUT_DIR: String = "res://tools/"

const HandAreaScript := preload("res://src/ui/combat/layout/hand_area.gd")
const CardScript := preload("res://src/ui/combat/layout/hand_card.gd")
const ArtResolver := preload("res://src/ui/combat/card_art_resolver.gd")

## 单卡放大倍数（任务书「3 倍放大」）。
const ZOOM: float = 3.0

## 取证用的卡种 ID（真实模板——插画按 card_<id>.png 解析）。
const SAMPLE_KINDS: Array[StringName] = [
	&"basic_attack", &"sha_qi_zhan", &"bing_leng_ci", &"pill_hui_chun_dan",
	&"wan_hun_fan", &"shuang_po_jian_jue", &"artifact_shang_pin_fa_qi",
]
## 假数据里的卡名——真实链路是 snapshot 从模板取中文名，这里照抄模板。
const SAMPLE_NAMES: Array[String] = [
	"基础攻击", "煞气斩", "冰棱刺", "回春丹",
	"万魂幡", "霜魄剑诀", "上品法器",
]

var _holder: Control = null
var _area: Node = null


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	await get_tree().process_frame
	await _shoot_single_zoom()
	await _shoot_hand()
	await _shoot_hand_hover()
	print("[shot-skin] 完成，三张图在 " + ProjectSettings.globalize_path(OUT_DIR))
	get_tree().quit()


## 单张卡 3 倍放大——五样样式逐项入画。[br]
## [br][b]放大走 [member CanvasItem.scale][/b]：卡自己的 [member HandCard.hover_scale]
## 只作用于 [code]_draw()[/code] 内的绘制变换（绘制模块用它做悬停），拿它当取证放大
## 会把「悬停态」混进这张静态图里。
func _shoot_single_zoom() -> void:
	await _clear()
	_force_window_size(760, 900)
	_holder = Control.new()
	_holder.name = "CardSkinShotHolder"
	_holder.size = Vector2(760, 900)
	add_child(_holder)
	var card: Control = CardScript.new()
	card.name = "ZoomCard"
	card.call(&"set_card_data", 1, "煞气斩", 3, 5, 1, &"sha_qi_zhan")
	_holder.add_child(card)
	# 卡 150×210 → 3 倍后 450×630，居中摆放（缩放以左上角为锚，故需手动让出半边）。
	card.scale = Vector2(ZOOM, ZOOM)
	card.position = Vector2((760.0 - 450.0) * 0.5, (900.0 - 630.0) * 0.5)
	await _settle(8)
	_report_card(card, "单卡 3×")
	await _capture("ui_shot_card_skin")
	_force_window_size(1920, 1080)


## 七张手牌（真实弧位 + 叠放）。
func _shoot_hand() -> void:
	await _clear()
	_force_window_size(1920, 1080)
	_holder = Control.new()
	_holder.name = "HandSkinShotHolder"
	_holder.size = Vector2(1920, 1080)
	add_child(_holder)
	_area = HandAreaScript.new()
	(_area as Control).name = "HandArea"
	(_area as Control).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_holder.add_child(_area)
	await _settle(4)
	_area.call(&"apply_hand", _cards())
	await _settle(6)
	_report_hand()
	await _capture("ui_shot_hand_skin")


## 悬停态：中间那张抬起并置顶（手牌每张遮 1/3，只有这样才能看全）。
func _shoot_hand_hover() -> void:
	var cards: Array = _cards()
	_area.call(&"apply_hand", cards)
	await _settle(6)
	if cards.size() >= 4:
		_area.call(&"set_hovered_card", int((cards[3] as Dictionary).get("card_instance_id", -1)))
	await _settle(12)
	print("[shot-skin] 悬停卡 = 第 4 张（应抬起并压在邻居之上）")
	await _capture("ui_shot_hand_skin_hover")
	_force_window_size(1920, 1080)


func _cards() -> Array:
	var out: Array = []
	for i: int in range(SAMPLE_KINDS.size()):
		out.append({
			"card_instance_id": 100 + i,
			"name": SAMPLE_NAMES[i % SAMPLE_NAMES.size()],
			"cost": i % 4,
			"rarity": (i % 5) + 1,
			"type": i % 3,
			"target_type": &"",
			"card_kind": SAMPLE_KINDS[i],
			"affordable": i % 3 != 2,
		})
	return out


## 单卡读数：插画是否解析到、卡面矩形。
func _report_card(p_card: Control, p_tag: String) -> void:
	var kind: StringName = StringName(str(p_card.get(&"card_kind")))
	var art: String = ArtResolver.path_for(kind)
	print("[shot-skin] %s name=%s cost=%d rect=%s kind=%s art=%s"
			% [p_tag, str(p_card.get(&"card_name")), int(p_card.get(&"cost")),
			str(p_card.get_global_rect()), str(kind),
			"OK" if not art.is_empty() else "MISSING"])


## 手牌读数：每张的插画解析结果（缺图会在图上是一块深底色，不进这里看不出来）。
func _report_hand() -> void:
	var count: int = int(_area.call(&"get_card_count"))
	var missing: int = 0
	for i: int in range(count):
		var card: Control = _area.call(&"get_card", i)
		if card == null:
			continue
		var kind: StringName = StringName(str(card.get(&"card_kind")))
		var art: String = ArtResolver.path_for(kind)
		if art.is_empty():
			missing += 1
		print("[shot-skin] hand card%d rect=%s kind=%s art=%s"
				% [i, str(card.get_global_rect()), str(kind),
				"OK" if not art.is_empty() else "MISSING"])
	print("[shot-skin] 手牌 %d 张，缺图 %d 张" % [count, missing])


func _force_window_size(p_w: int, p_h: int) -> void:
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(Vector2i(p_w, p_h))
	var window: Window = get_window()
	window.content_scale_size = Vector2i(p_w, p_h)
	window.size = Vector2i(p_w, p_h)


func _clear() -> void:
	if _holder != null and is_instance_valid(_holder):
		_holder.queue_free()
		_holder = null
		_area = null
	await get_tree().process_frame


func _settle(p_frames: int) -> void:
	for _i: int in range(maxi(p_frames, 1)):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw


func _capture(p_name: String) -> void:
	var image: Image = get_tree().root.get_texture().get_image()
	var path: String = OUT_DIR + p_name + ".png"
	var err: int = image.save_png(path)
	print("[shot-skin] %s -> %s (%dx%d, err=%d)"
			% [p_name, path, image.get_width(), image.get_height(), err])

extends GutTest
## combat-ui-layout Story 006 单元测试：手牌 Z 层序。
##
## **2026-11-28 口径变更**：老板反馈「左边一张右边一张、剩下都是多出来的、点不动」——
## 原口径是「中心卡最高、向两侧递减」，紧挨扇形（每张只露 1/3）下等于让中间那张
## 盖住左右邻居的大半张，肉眼看着像有牌被压住了、点不到。改成**越靠右越在上**的
## 摊牌式层序（index 即 z），悬停/选中另走 `HOVER_Z_INDEX` 置顶。
##
## 边界：total<=0 时返回 0（非负契约）。

const Rules := preload("res://src/ui/combat/shared/hand_arc_rules.gd")


func test_z_index_follows_index() -> void:
	assert_eq(Rules.hand_card_z_index(0, 7), 0, "最左 z=0")
	assert_eq(Rules.hand_card_z_index(3, 7), 3, "index 即 z")
	assert_eq(Rules.hand_card_z_index(6, 7), 6, "最右最高")


func test_z_index_is_strictly_increasing() -> void:
	for total: int in [1, 2, 5, 7, 10]:
		for i: int in range(total - 1):
			assert_lt(Rules.hand_card_z_index(i, total), Rules.hand_card_z_index(i + 1, total),
					"total=%d：index %d 应低于 %d" % [total, i, i + 1])


func test_z_index_empty_hand_is_zero() -> void:
	assert_eq(Rules.hand_card_z_index(0, 0), 0, "空手牌 z=0（非负契约）")

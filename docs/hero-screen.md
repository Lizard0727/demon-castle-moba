# 英雄页 (MetaHeroScreen)

* 详情区是 `ScrollContainer`：鼠标滚轮、触屏拖动、滚动条、键盘（上下/PgUp/PgDn/Home/End）；购买行与“出装顺序”按钮固定在底部，不被裁切。
* 技能组由 `HeroSkillSets.sets(hero)` 数据驱动（无英雄 id 硬编码），多于一组时显示页签：
  * 双形态（`skills_by_form` + `passive.dual`）：“形态一·少年 / 形态二·修罗”，每页 3 个技能 + 形态切换键 + 被动。
  * 强化（技能 `evolve`）：“强化”页显示进化后的技能与条件（如墨魂满 3 层）。
  * 解锁技（技能 `unlock`）：“解锁技”页显示平时封印的融合技与解锁条件（如司空曜 E）。
  * 二段技能（`recast`）在条目上标注“可二段”；被动阶段（如廷达罗斯 清醒/盲目痴愚）列在被动条目标签中。
* 出装编辑器见 `docs/items.md`“赛前出装编辑器”。
* 测试：`tests/integration/hero_detail_test.gd`（`--shots=DIR` 输出截图到 `production/qa/evidence/meta/`）。

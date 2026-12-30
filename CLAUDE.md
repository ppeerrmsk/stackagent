# 项目说明

双人卡牌经营原型（Godot 4，GDScript）。和作者用中文交流。

- 文档索引在 `docs/INDEX.md`。方向看 `docs/vision.md`，现行规则看 `docs/design/current-rules.md`。
- 设计哲学在 `docs/vision.md`：简洁直觉、由简入深、分阶段追加机制并逐个教学（让玩家自己实验，不手把手）、缺东西就不允许行动、规则按卡的种类成立不写特例。做任何设计和实现前先对照。
- 需求来自 `docs/user-stories/`，按故事推进。
- 改了规则要同步 `docs/design/current-rules.md`；定了方向性的事在 `docs/decisions.md` 追加一条；新文档要登记到 `docs/INDEX.md`。
- 规则只写在 `godot/data/defs.gd`、`godot/core/world_gen.gd`（世界和委托的生成）、`godot/core/table_state.gd`（八句规则）和 `godot/core/table_base.gd`（卡牌手感）；`godot/game/table_view.gd` 只画快照、发意图。
- **防止再长回来**（`docs/design/two-verbs.md` 第 8 节，`tests/test_loop.gd` 会查前两条）：
  - 规则最多八句，要加一句先删一句。
  - 图标最多四个，左栏最多三个数（现金、组织和名额、离清查），元素最多六种（人、地点、东西、现金、组织、委托；素材是没有图标的东西）。
  - 一张新卡要用新的句子才说得清，就不做。
  - 教学一段只讲一样新东西；加机制先定它在哪一段出现（段号在 `defs.gd` 的 `S_…`）。
  - 试玩反馈先问“能删什么”，再问“能改哪个数”，最后才是“加什么”。
- 每个人最多精通两样本事（擅长的到 3 点后才长第二样），不做什么都会的人；一个锁要什么，直接画在锁上。
- 规则数据里不出现具体的卡，只写种类；具体的人、组织、地点、物件都是生成的。
- 每次改完跑三项检查，命令见 `godot/README.md`：逻辑测试、机器人通关、手势自测。Godot 不在 PATH 上。
- 作者报 bug、自测没过，都先读日志再猜原因：每一把和每一局机器人都自动留一份，位置和查法见 `godot/README.md` 的「日志」。写新的机器人或自测也要接上日志。
- 做任何界面前先看 `docs/design/ui-guidelines.md`。颜色、字号、间距、动效时长只从 `godot/ui/ui.gd` 取，控件用 `godot/ui/widgets.gd`。
- 弹球只有物理效果，不要给它加玩法效果。

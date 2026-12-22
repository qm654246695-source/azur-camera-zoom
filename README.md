# 镜头调整（FOV＋机位）· `camera.zoom`

《蓝色星原：旅谣》国服第三方 **AzurLua** 模组：调整大世界/战斗跟随、战斗锁定与坐骑镜头的 **FOV（视野）**、**机位高度**、**水平偏移**，并带切换过渡平滑。

> ⚠️ 第三方模组存在账号风险，使用后果自担。本项目与游戏官方无关，不包含、不分发任何游戏本体文件。请只在可信环境使用。

## 功能

- **大世界 / 普通战斗 / 战斗锁定（`LookAtCameraTacticsManager`）**：共用全局的「视野百分比、机位高度偏移、水平偏移」。
- **坐骑（`RiderCameraTacticsManager`）**：独立三项——「坐骑视野百分比、坐骑机位高度偏移、坐骑水平偏移」，不与大世界联动。
- **特写镜头**（技能/宠物技能等：`SkillTimeline`、`PetBreakSkill`、`BossBigCourage`）：按「特写效果强度」缩小机位偏移，FOV 按该镜头原生值温和压一点，避免硬套大世界 FOV 把人推出画面。
- **平滑过渡**：大世界 ↔ 坐骑 ↔ 锁定等全套镜头切换、或调参时，FOV/机位高度/水平偏移按约 1 秒时间常数指数缓动；从特写回全套也从当前值平滑过去。
- **一键启停**：游戏内默认按 **F8** 可在任意时刻一键关闭/恢复整个模组——关闭时立即恢复原生 FOV、机位与朝向并停止生效，再按一次重新接回当前镜头；热键可在管理器里改（虚拟键码，0 = 关闭热键）。
- **不作用的镜头**：菜单、加载、外部托管镜头、**星结模式（`KiboCatch`）**（叠加效果会与瞄准镜头冲突而抖），以及**角色大招演出 CG（`UltimateSkill`）**（本身已是原生 FOV≈36° 的演出镜头，叠加特写偏移会把 CG 推歪）——这些镜头整段交还游戏原生相机。

## 安装

环境：已安装 AzurLua（开发/测试基于 **0.2.19**，模组 API `azlua1`）。

1. 下载 [Releases](https://github.com/qm654246695-source/azur-camera-zoom/releases) 里的 `camera.zoom-0.5.1.zip` 并解压。
2. 把解压出的 `camera.zoom` 文件夹放进 AzurLua 的 `mods\` 目录，最终路径类似：
   `AzurLua\_azurlua\mods\camera.zoom\main.lua`
3. 打开 **AzurLua Mod Manager**，确认「镜头调整（FOV＋机位）」已启用（或编辑 `_azurlua\enabled.ini` 加上 `camera.zoom=1`）。
4. 改完代码/更新版本后，在管理器里把模组关一下再开（或重启游戏）使新代码生效；只改参数通常实时生效。

## 设置项（8 项）

| 键名 | 界面名 | 范围 / 默认 | 作用 |
|---|---|---|---|
| `zoom_percent` | 视野百分比（%） | 40–100 / 85 | 大世界/普通战斗/战斗锁定的 FOV，相对游戏原始 FOV（60°）的百分比。例如 62 → 37.2°；越小越近，100 = 不改 |
| `height_offset_cm` | 机位高度偏移（厘米） | -100–100 / -20 | 负值压低镜头、正值抬高，0 = 原样 |
| `horizontal_shift_cm` | 水平偏移（厘米） | -100–100 / 0 | 正值镜头向右移（人物在画面里偏左），负值向左（人物偏右），0 = 原样 |
| `closeup_strength_percent` | 特写效果强度（%） | 0–100 / 20 | 特写里保留多少比例的机位偏移（20 = 只留两成）；同时决定 FOV 压多少：原生 × (1 − (100−zoom_percent)/100 × 强度)。0 = 特写里不加偏移、FOV 等于原生。坐骑/锁定不吃这一项 |
| `rider_zoom_percent` | 坐骑视野百分比（%） | 40–100 / 62 | 只作用于坐骑；62 → 37.2°，100 = 坐骑里不缩 |
| `rider_height_offset_cm` | 坐骑机位高度偏移（厘米） | -100–100 / -38 | 只作用于坐骑；不填/非法时回落到 `height_offset_cm` 的当前值 |
| `rider_horizontal_shift_cm` | 坐骑水平偏移（厘米） | -100–100 / 55 | 只作用于坐骑；不填/非法时回落到 `horizontal_shift_cm` 的当前值 |
| `toggle_key_vk` | 一键启停热键（虚拟键码） | 0–255 / 119 | 游戏内按一下切换整个模组启停；默认 119 = F8，F7=118、F9=120、F10=121、F6=117；0 = 不启用热键 |

> 机位高度/水平偏移是叠加在主相机最终位置上的幂等平移；停用模组时恢复原值。过渡平滑：全套镜头用 1.0 秒时间常数的指数缓动，特写内即时贴合。
>
> 一键启停：关闭时立刻恢复原生 FOV/机位/朝向并停止应用模组；再按一次重新启用并接回当前镜头。热键按住不会连发（上升沿去重）。

## 文件结构

```
camera.zoom/
├── main.lua          # 模组本体（Lua）
├── mod.ini           # AzurLua 清单（id=camera.zoom, version=0.4.4）
├── config.ui.json    # 管理器里的 7 个设置项定义
├── README.md
└── LICENSE
```

## 兼容性与已知限制

- 仅测试了国服 + AzurLua 0.2.19；游戏更新后策略类名/字段可能变化，模组可能失效，需要适配。
- **星结模式（`KiboCatch`）完全不使用模组效果**（原生相机），以免瞄准时抖动。
- **战斗锁定（`LookAt`）的 FOV**：会尝试把活动虚拟相机的 FOV 也压到大世界同款，但该策略会每帧驱动自己的 FOV，受游戏 Cinemachine 更新时机影响，某些时候锁定 FOV 仍可能显示该镜头的原生值（偏移/机位生效）。这是已知限制，后续版本会继续尝试修复。
- 特写镜头的 FOV 压制同样依赖对活动虚拟相机 `m_Lens.FieldOfView` 的写入，不同镜头/重载后表现可能略有差异。
- 大世界切换会先停用模组再重新启用；`pause()` 时会恢复各虚拟相机的原生 FOV 与主相机位置。
- 第三方模组可能违反游戏条款，账号风险自担；不要分享你的账号、Cookie 或密钥。

## 卸载

在 Mod Manager 里关闭该模组，或删除 `_azurlua\mods\camera.zoom\` 目录并从 `_azurlua\enabled.ini` 去掉 `camera.zoom=1`。

## 致谢

- [AzurLua](https://github.com/horizon8964/AzurLua) 与 [AzurLua-FirstPerson](https://github.com/horizon8964/AzurLua-FirstPerson)：模组运行时 / 相机入口参考（`m_Lens.FieldOfView`、游戏 Lua 环境绑定、`Canvas.willRenderCanvases`）。
- [CabbirdAP/Cabbird](https://github.com/CabbirdAP/Cabbird)（AGPL-3.0）：阅读其 CameraTools 源码，学习了“渲染时临时覆盖、随后还原”的思路；本项目**没有拷贝其代码**，完全独立用 Lua 实现。
- 本模组由 **欧鲸鲸 (Oukiki)** 编写，以 MIT License 发布。

## 更新记录

- **v0.4.4（2026-12-19）** 首个公开版本：大世界/锁定/坐骑完整效果；坐骑三项独立设置；特写强度；1s 过渡平滑；星结模式交还原生相机。
- **v0.5.0（2026-12-19）** 新增游戏内一键启停热键（默认 F8，可用 `toggle_key_vk` 改键/关闭）；界面第 8 项设置。
- **v0.5.1（2026-12-23）** 修复角色放大招时演出 CG 偏移：`UltimateSkillCameraTacticsManager` 移出特写名单、整段交还原生相机；真特写保留 SkillTimeline / PetBreakSkill / BossBigCourage。

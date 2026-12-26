# 植物大战僵尸2 国服 v4.3.3 (`com.popcap.ios.chs.PVZ2`) 悬浮修改插件

纯 Objective-C + UIKit 实现，**零 CydiaSubstrate / Substitute / ElleKit 依赖**，支持 Rootless / Rootful 越狱安装以及 TrollStore 巨魔 / 自签 IPA 直接集成。

## 一、推荐悬浮球功能一览（三分页吸边面板）

- **分页一 · 局内战斗（无需改代码段，纯运行时直调）**
  - **阳光修改 & 自动锁定 9900**：精确读取当前局内阳光，支持自定义数值、`+5000` 快捷加阳光，以及自动维持 9900 无限阳光。
  - **一键清屏**：立即秒杀当前全屏僵尸 (`Board::KillAllZombies`)。
  - **全场植物大招**：给场上所有植物集体释放能量豆大招 (`Board::PlantFoodAllPlants`)。
  - **僵尸波次控制**：暂停/恢复出怪波次、一键立即触发下一波。
  - **全局变速**：`0.5x / 1x / 2x / 3x / 5x` 实时变速。
  - **FPS 性能浮标**：切换显示帧率与调试状态。
- **分页二 · 强化开关（IPA 跳板集成版即时驱动原生引擎）**
  - `FreePlanting`：**0阳光 + 无冷却种植**
  - `UnlimitedPlantfood`：**无限能量豆**
  - `InvinciblePlants`：**植物无敌**
  - `PlantfoodZombies`：**全僵尸必掉能量豆**
  - `SetPlantLevel5`：**全植物临时 5 阶满级**
  - `SetPlantAvatar`：**全植物装扮生效**
  - `FreezeBoardTimer`：**冻结关卡计时器**
  - `HealthBars`：**全屏血条显示**
  - `PopUpDisabled`：**屏蔽干扰弹窗**
  - 支持「推荐强化一键全开」与自动记忆开关状态。
- **分页三 · 货币与存档**
  - **金币 / 钻石修改**：实时读取加密存档数值，支持自定义数值、`+100万金币`、`+10万钻石`、一键双满并自动加密落盘。
  - **一键解锁全部世界关卡** + 立即写入本地存档。

## 二、逆向验证核心偏移表 (`PvZ2` arm64 v4.3.3)

| 模块 | 符号 / 用途 | 虚拟地址 (arm64) | 机制说明 |
| :--- | :--- | :--- | :--- |
| **全局单例** | `gLawnApp` / `Board*` | `0x106667f50` / `+0xa80` | 关卡内非空，大厅为 `NULL` |
| **局内阳光** | `Board::AddSun` / `GetMaxSun` | `0x101824fbc` / `0x10184378c` | `Board+0x32c/0x330` `ror32(val, key) ^ key` |
| **清屏 / 大招** | `KillAllZombies` / `PlantFoodAllPlants` | `0x101833094` / `0x1018461ac` | 遍历实体表直接执行 |
| **波次控制** | `GetWaveMgr` / `NextWave` | `0x101822b64` / `0x101b66b34` | `*(uint8_t *)(waveMgr + 0x45)` 暂停开关 |
| **全局变速** | `RC::SetTimeScale` / `gTimeScaleMgr` | `0x101b66a58` / `0x10633b518` | `*(float *)(mgr + 0x38)` |
| **档案货币** | `GetCoins/SetCoins`, `GetGems/SetGems`, `Save` | `0x101967510`/`0x101967488`, `0x10195a0b8`/`0x10195a0f0`, `0x101972e8c` | 原生旋转异或加密写回 + 立即存档 |
| **内置引擎桥接** | `CheatManager::IsCheatEnabled` -> 跳板 -> 槽位 | `0x10123aa64` -> `0x10583bf00` -> `0x1066aff00` | 严格校验 `x0 == CheatManager::GetInstance()` 防止 ICF 误伤 |

## 三、构建与打包

```bash
# macOS 本地构建
chmod +x PvZ2Mod/build_ios.sh && ./PvZ2Mod/build_ios.sh

# Windows 端一键打跳板并注入 IPA
py tools/inject_pvz2_ipa.py \
  --ipa "c:\Users\pc\Downloads\植物大战僵尸2-新手狂欢季_4.3.3_decrypted.ipa" \
  --dylib "dist\PvZ2Mod\PvZ2Mod_arm64.dylib" \
  --out "dist\PvZ2Mod\植物大战僵尸2_4.3.3_悬浮修改版.ipa"
```

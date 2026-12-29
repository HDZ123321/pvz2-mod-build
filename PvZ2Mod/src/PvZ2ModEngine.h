//
// PvZ2ModEngine.h
// 植物大战僵尸2 国服 v4.3.3 (com.popcap.ios.chs.PVZ2 arm64) 全功能生效加固 + 多存档/新开局引擎 v3.4
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_OPTIONS(uint32_t, PvZ2CheatFlags) {
    PvZ2CheatFlagNone                   = 0,
    // 核心战斗强化（已全部做过安全性审计，移除了会卡死教程/场景的 PopUpDisabled / AutoCompleteMode / FakePurchaseLoop）
    PvZ2CheatFlagFreePlanting           = 1u << 0,  // FreePlanting: 0阳光 + 无CD免费种植
    PvZ2CheatFlagUnlimitedPlantfood     = 1u << 1,  // UnlimitedPlantfood: 无限能量豆
    PvZ2CheatFlagInvinciblePlants       = 1u << 2,  // InvinciblePlants: 植物无敌
    PvZ2CheatFlagPlantfoodZombies       = 1u << 3,  // PlantfoodZombies: 僵尸必掉能量豆
    PvZ2CheatFlagSetPlantLevel5         = 1u << 4,  // SetPlantLevel5: 全植物临时5阶
    PvZ2CheatFlagSetPlantAvatar         = 1u << 5,  // SetPlantAvatar: 全植物装扮生效
    PvZ2CheatFlagFreezeBoardTimer       = 1u << 6,  // FreezeBoardTimer: 冻结关卡计时器
    PvZ2CheatFlagHealthBars             = 1u << 7,  // HealthBars: 全屏显示血条
    // bit 8 (PopUpDisabled) 已强制禁用以根治新手教程/地图弹窗卡死
    PvZ2CheatFlagEasyAdventure          = 1u << 9,  // EasyAdventure: 简单冒险模式
    PvZ2CheatFlagFastMotion             = 1u << 10, // FastMotion: 官方极速动画
    // 玩法与地图全家桶
    PvZ2CheatFlagForceFinishEndlessWave = 1u << 11, // ForceFinishEndlessWave: 无尽强制清波
    PvZ2CheatFlagSouDaCheMaxStability   = 1u << 12, // SouDaCheMaxStability: 秘境/搜打撤最大稳定度
    PvZ2CheatFlagSouDaCheNoConsumeCard  = 1u << 13, // SouDaCheNoConsumeCard: 秘境/搜打撤不耗卡
    PvZ2CheatFlagPennyClassroomCheat    = 1u << 14, // PennyClassroomCheat: 潘妮课堂作弊
    PvZ2CheatFlagAutoUnlockMode         = 1u << 15, // AutoUnlockMode: 点关直接解锁
    PvZ2CheatFlagAutoClearMode          = 1u << 16, // AutoClearMode: 点关自动普通通关
    PvZ2CheatFlagAutoHardClearMode      = 1u << 17, // AutoHardClearMode: 点关自动困难通关
    PvZ2CheatFlagAutoStarMode           = 1u << 18, // AutoStarMode: 点关自动满星
    PvZ2CheatFlagToggleZombossUnlocked  = 1u << 19, // ToggleZombossUnlocked: 强制解锁僵王
    PvZ2CheatFlagFakeLottery            = 1u << 20, // FakeLottery: 模拟抽奖/跳过动画
    PvZ2CheatFlagLeftSideCheatUI        = 1u << 21, // LeftSideCheatUI: 开启官方左侧调试菜单
    // bit 22 (AutoCompleteMode) / bit 23 (FakePurchaseLoop) 已强制禁用以防场景空指针/死循环卡死
};

typedef NS_ENUM(NSInteger, PvZ2PlantBatchOp) {
    PvZ2PlantBatchOpUnlockAll = 0,
    PvZ2PlantBatchOpMaxLevel5 = 1,
    PvZ2PlantBatchOpMaxPieces = 2,
    PvZ2PlantBatchOpMaxAvatarPieces = 3,
};

typedef struct {
    BOOL available;
    int32_t level;
    int32_t exp;
    int32_t points;
    int32_t isPrivilege;
    int32_t privilegeRank;
    int32_t seckillGem;
} PvZ2PassStatus;

#ifdef __cplusplus
extern "C" {
#endif

/// 启动最早阶段（constructor）调用：在游戏读取 pp.dat / users.dat 前安全落地待生效的新开局或切档事务
void pvz2_engine_apply_pending_save_switch_at_launch(void);

/// 检查游戏主引擎（gLawnApp）是否已经初始化完毕
BOOL pvz2_engine_is_app_ready(void);

/// 初始化运行时引擎
void pvz2_engine_init(void);

/// 是否检测到主二进制已写入 CheatManager 静态跳板补丁
BOOL pvz2_engine_is_cheat_bridge_active(void);

/// 新手教程防卡死自动护盾（仅在 activeTutorial > 0 真正播放教程引导步骤期间临时退避，平时 100% 放行全部功能）
BOOL pvz2_engine_get_tutorial_guard(void);
void pvz2_engine_set_tutorial_guard(BOOL enabled);

/// 新手教程状态查询与一键跳过/脱困急救
int32_t pvz2_engine_get_active_tutorial(void);
int32_t pvz2_engine_get_tutorial_state(void);
BOOL pvz2_engine_is_in_tutorial(void);
BOOL pvz2_engine_finish_current_tutorial(void);
BOOL pvz2_engine_skip_all_main_tutorials(void);

/// 获取/设置强化开关位图（自动过滤高危位并持久化）
PvZ2CheatFlags pvz2_engine_get_cheat_flags(void);
void pvz2_engine_set_cheat_flag(PvZ2CheatFlags flag, BOOL enabled);
void pvz2_engine_set_all_cheat_flags(PvZ2CheatFlags flags);

/// 当前是否处于「正在游玩中」的关卡对局（严格检查 Board != NULL && Board->state == 5）
BOOL pvz2_engine_in_board(void);

/// 局内阳光读写、增加与自动锁定 9900
int32_t pvz2_engine_get_sun(void);
BOOL pvz2_engine_add_sun(int32_t delta);
BOOL pvz2_engine_set_sun(int32_t targetSun);
BOOL pvz2_engine_get_lock_sun(void);
void pvz2_engine_set_lock_sun(BOOL enabled);

/// 零跳板纯运行时持续战斗护航开关（原版未打跳板 IPA 证书直签亦 100% 生效）
BOOL pvz2_engine_get_auto_kill_zombies(void);
void pvz2_engine_set_auto_kill_zombies(BOOL enabled);
BOOL pvz2_engine_get_auto_plantfood_loop(void);
void pvz2_engine_set_auto_plantfood_loop(BOOL enabled);

/// 局内战斗与沙盒操作（含自动防重置的全局变速锁定）
BOOL pvz2_engine_kill_all_zombies(void);
BOOL pvz2_engine_plantfood_all_plants(void);
BOOL pvz2_engine_spawn_random_plants(void);
BOOL pvz2_engine_kill_all_plants(void);
BOOL pvz2_engine_remove_mowers(void);
BOOL pvz2_engine_get_wave_paused(void);
BOOL pvz2_engine_set_wave_paused(BOOL paused);
BOOL pvz2_engine_next_wave(void);
float pvz2_engine_get_time_scale(void);
void pvz2_engine_set_time_scale(float scale);
BOOL pvz2_engine_toggle_fps(void);

/// 植物永久养成全家桶（官方 Getter 安全门控 + 分帧异步防卡顿 + 支持中断）
int32_t pvz2_engine_get_registered_plant_count(void);
BOOL pvz2_engine_is_plant_batch_running(void);
void pvz2_engine_cancel_plant_batch(void);
void pvz2_engine_run_plant_batch(PvZ2PlantBatchOp op,
                                 int32_t paramCount,
                                 void (^ _Nullable progress)(int32_t done, int32_t total),
                                 void (^ _Nullable completion)(int32_t processed, BOOL ok));
BOOL pvz2_engine_upgrade_single_plant(NSString *plantName, int32_t starLevel, int32_t pieceCount, int32_t avatarPieces);

/// 常规战令 / PVP 通行证读取、修改与「防联网冲掉持续满级锁定」
BOOL pvz2_engine_get_lock_max_passes(void);
void pvz2_engine_set_lock_max_passes(BOOL enabled);
PvZ2PassStatus pvz2_engine_get_battle_order_status(void);
BOOL pvz2_engine_set_battle_order_level(int32_t level);
BOOL pvz2_engine_set_battle_order_privilege(BOOL enabled);
BOOL pvz2_engine_max_battle_order(void);

PvZ2PassStatus pvz2_engine_get_pvp_pass_status(void);
BOOL pvz2_engine_set_pvp_pass_level(int32_t level);
BOOL pvz2_engine_set_pvp_pass_privilege(BOOL enabled);
BOOL pvz2_engine_max_pvp_pass(void);

/// 月卡与全特权卡位图（PlayerProfile + 0x183c）
uint32_t pvz2_engine_get_privilege_mask(void);
BOOL pvz2_engine_set_privilege_bits(uint32_t bits, BOOL enabled);

/// 档案货币、稀缺资源与万能发奖
BOOL pvz2_engine_has_profile(void);
int32_t pvz2_engine_get_coins(void);
BOOL pvz2_engine_set_coins(int32_t coins);
int32_t pvz2_engine_get_gems(void);
BOOL pvz2_engine_set_gems(int32_t gems);
BOOL pvz2_engine_set_recharge_gems(int32_t gems);
BOOL pvz2_engine_set_give_gems(int32_t gems);
BOOL pvz2_engine_add_stars(int32_t delta);
int32_t pvz2_engine_add_all_world_keys(int32_t count);
int32_t pvz2_engine_unlock_all_powerups(void);
BOOL pvz2_engine_add_reward(NSString *typeName, NSString *itemName, int32_t count);
BOOL pvz2_engine_save_profile(void);
BOOL pvz2_engine_unlock_all_levels(void);

/// 多槽位存档管理器 & 一键新开局（全量存档目录镜像含 users.dat/<uid>.dat + NSUserDefaults 隔离 + 启动前置事务）
BOOL pvz2_engine_get_reset_account_on_new_game(void);
void pvz2_engine_set_reset_account_on_new_game(BOOL enabled);
NSArray<NSDictionary<NSString *, id> *> *pvz2_engine_list_save_slots(void);
NSString * _Nullable pvz2_engine_get_active_slot_id(void);
NSString *pvz2_engine_get_save_dir_summary(void);
BOOL pvz2_engine_save_current_to_active_slot(NSString * _Nullable * _Nullable outMsg);
BOOL pvz2_engine_create_snapshot_slot(NSString * _Nullable customName, NSString * _Nullable * _Nullable outMsg);
BOOL pvz2_engine_start_new_game_slot(NSString * _Nullable customName, BOOL restartNow, NSString * _Nullable * _Nullable outMsg);
BOOL pvz2_engine_switch_to_slot(NSString *slotId, BOOL restartNow, NSString * _Nullable * _Nullable outMsg);
BOOL pvz2_engine_rename_save_slot(NSString *slotId, NSString *newName, NSString * _Nullable * _Nullable outMsg);
BOOL pvz2_engine_delete_save_slot(NSString *slotId, NSString * _Nullable * _Nullable outMsg);
void pvz2_engine_restart_app_cleanly(void);

/// 兼容旧接口
NSString *pvz2_engine_get_backup_summary(void);
BOOL pvz2_engine_backup_save(NSString * _Nullable * _Nullable outMsg);
BOOL pvz2_engine_restore_save(NSString * _Nullable * _Nullable outMsg);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END

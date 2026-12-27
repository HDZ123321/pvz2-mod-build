//
// PvZ2ModEngine.h
// 植物大战僵尸2 国服 v4.3.3 (com.popcap.ios.chs.PVZ2 arm64) 终极全家桶运行时引擎 v3.0
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_OPTIONS(uint32_t, PvZ2CheatFlags) {
    PvZ2CheatFlagNone                   = 0,
    // 核心战斗强化
    PvZ2CheatFlagFreePlanting           = 1u << 0,  // FreePlanting: 0阳光 + 无CD免费种植
    PvZ2CheatFlagUnlimitedPlantfood     = 1u << 1,  // UnlimitedPlantfood: 无限能量豆
    PvZ2CheatFlagInvinciblePlants       = 1u << 2,  // InvinciblePlants: 植物无敌
    PvZ2CheatFlagPlantfoodZombies       = 1u << 3,  // PlantfoodZombies: 僵尸必掉能量豆
    PvZ2CheatFlagSetPlantLevel5         = 1u << 4,  // SetPlantLevel5: 全植物5阶
    PvZ2CheatFlagSetPlantAvatar         = 1u << 5,  // SetPlantAvatar: 全植物装扮
    PvZ2CheatFlagFreezeBoardTimer       = 1u << 6,  // FreezeBoardTimer: 冻结关卡计时器
    PvZ2CheatFlagHealthBars             = 1u << 7,  // HealthBars: 全屏显示血条
    PvZ2CheatFlagPopUpDisabled          = 1u << 8,  // PopUpDisabled: 屏蔽弹窗
    PvZ2CheatFlagEasyAdventure          = 1u << 9,  // EasyAdventure: 简单冒险模式
    PvZ2CheatFlagFastMotion             = 1u << 10, // FastMotion: 官方极速动画
    // 玩法、地图与实验性全家桶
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
    PvZ2CheatFlagAutoCompleteMode       = 1u << 22, // AutoCompleteMode: 自动秒过关卡
    PvZ2CheatFlagFakePurchaseLoop       = 1u << 23, // FakePurchaseLoop: 实验性伪内购循环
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

/// 初始化运行时引擎（注册 CheatManager 桥接回调、加载持久化开关、启动阳光维持定时器）
void pvz2_engine_init(void);

/// 是否检测到主二进制已写入 CheatManager 静态跳板补丁
BOOL pvz2_engine_is_cheat_bridge_active(void);

/// 获取/设置强化开关位图（自动持久化）
PvZ2CheatFlags pvz2_engine_get_cheat_flags(void);
void pvz2_engine_set_cheat_flag(PvZ2CheatFlags flag, BOOL enabled);
void pvz2_engine_set_all_cheat_flags(PvZ2CheatFlags flags);

/// 当前是否处于关卡对局中（Board* 非空）
BOOL pvz2_engine_in_board(void);

/// 局内阳光读写、增加与自动锁定 9900
int32_t pvz2_engine_get_sun(void);
BOOL pvz2_engine_add_sun(int32_t delta);
BOOL pvz2_engine_set_sun(int32_t targetSun);
BOOL pvz2_engine_get_lock_sun(void);
void pvz2_engine_set_lock_sun(BOOL enabled);

/// 局内战斗与沙盒操作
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

/// 植物永久养成全家桶（遍历 PlantTypeMgr 全量红黑树）
int32_t pvz2_engine_get_registered_plant_count(void);
int32_t pvz2_engine_unlock_all_plants(void);
int32_t pvz2_engine_max_all_plants_level5(void);
int32_t pvz2_engine_max_all_plant_pieces(int32_t count);
int32_t pvz2_engine_max_all_avatar_pieces(int32_t count);
BOOL pvz2_engine_upgrade_single_plant(NSString *plantName, int32_t starLevel, int32_t pieceCount, int32_t avatarPieces);

/// 常规战令 / 通行证（BattleOrderManager）读取与修改
PvZ2PassStatus pvz2_engine_get_battle_order_status(void);
BOOL pvz2_engine_set_battle_order_level(int32_t level);
BOOL pvz2_engine_set_battle_order_privilege(BOOL enabled);
BOOL pvz2_engine_max_battle_order(void);

/// PVP 赛季通行证（NewPVPBattlePassManager）读取与修改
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

/// 本地存档（pp.dat）一键备份与还原
NSString *pvz2_engine_get_backup_summary(void);
BOOL pvz2_engine_backup_save(NSString * _Nullable * _Nullable outMsg);
BOOL pvz2_engine_restore_save(NSString * _Nullable * _Nullable outMsg);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END

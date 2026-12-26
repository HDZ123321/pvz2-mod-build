//
// PvZ2ModEngine.h
// 植物大战僵尸2 国服 v4.3.3 (com.popcap.ios.chs.PVZ2 arm64) 运行时桥接与修改引擎
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_OPTIONS(uint32_t, PvZ2CheatFlags) {
    PvZ2CheatFlagNone               = 0,
    PvZ2CheatFlagFreePlanting       = 1u << 0, // FreePlanting: 0阳光 + 无CD免费种植
    PvZ2CheatFlagUnlimitedPlantfood = 1u << 1, // UnlimitedPlantfood: 无限能量豆
    PvZ2CheatFlagInvinciblePlants   = 1u << 2, // InvinciblePlants: 植物无敌
    PvZ2CheatFlagPlantfoodZombies   = 1u << 3, // PlantfoodZombies: 僵尸必掉能量豆
    PvZ2CheatFlagSetPlantLevel5     = 1u << 4, // SetPlantLevel5: 全植物5阶
    PvZ2CheatFlagSetPlantAvatar     = 1u << 5, // SetPlantAvatar: 全植物装扮
    PvZ2CheatFlagFreezeBoardTimer   = 1u << 6, // FreezeBoardTimer: 冻结关卡计时器
    PvZ2CheatFlagHealthBars         = 1u << 7, // HealthBars: 全屏显示血条
    PvZ2CheatFlagPopUpDisabled      = 1u << 8, // PopUpDisabled: 屏蔽弹窗
};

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

/// 局内一键清屏（秒杀全屏僵尸）
BOOL pvz2_engine_kill_all_zombies(void);

/// 局内全场植物释放能量豆大招
BOOL pvz2_engine_plantfood_all_plants(void);

/// 僵尸波次暂停开关与立即触发下一波
BOOL pvz2_engine_get_wave_paused(void);
BOOL pvz2_engine_set_wave_paused(BOOL paused);
BOOL pvz2_engine_next_wave(void);

/// 全局变速（0.5 ~ 5.0）
float pvz2_engine_get_time_scale(void);
void pvz2_engine_set_time_scale(float scale);

/// 显示/隐藏 FPS 性能浮标
BOOL pvz2_engine_toggle_fps(void);

/// 档案货币读取、修改与立即存档
BOOL pvz2_engine_has_profile(void);
int32_t pvz2_engine_get_coins(void);
BOOL pvz2_engine_set_coins(int32_t coins);
int32_t pvz2_engine_get_gems(void);
BOOL pvz2_engine_set_gems(int32_t gems);
BOOL pvz2_engine_save_profile(void);

/// 一键解锁全部关卡并存档
BOOL pvz2_engine_unlock_all_levels(void);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END

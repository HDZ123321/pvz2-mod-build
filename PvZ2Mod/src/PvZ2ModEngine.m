//
// PvZ2ModEngine.m
// 植物大战僵尸2 国服 v4.3.3 (com.popcap.ios.chs.PVZ2 arm64) 全家桶运行时引擎 v2.0
//
// 逆向实锤核心虚拟地址（未加 ASLR slide，基址 0x100000000）：
//   gLawnApp                  = 0x106667f50  (Board* = *(LawnApp + 0xa80))
//   gTimeScaleMgr             = 0x10633b518  (float scale = *(mgr + 0x38))
//   gBattleOrderMgr           = 0x10633b980  (BattleOrderData 内嵌在 +0x188: +0x19c plevel, +0x1a0 ev, +0x1a4 pn, +0x1a8 is_privilege, +0x228 pln, +0x280 seckill_gem, +0x284 privilege_rank)
//   gNewPVPBattlePassMgr      = 0x10633c3e0  (NewPVPBattlePassData 内嵌在 +0x180: +0x194 plevel, +0x198 ev, +0x19c pn, +0x1a0 is_privilege)
//   CheatManager::GetInst     = 0x100043dc8  (gCheatMgr = *(0x10633b5d0))
//   CheatManager::IsEnabled   = 0x10123aa64  (静态跳板调用 *(0x1066aff00))
//   gCheatBridgeSlot          = 0x1066aff00  (__DATA.__common 末尾空闲 8 字节槽)
//   Board::AddSun             = 0x101824fbc  (阳光加密字段 Board+0x32c / 密钥 Board+0x330)
//   Board::GetMaxSun          = 0x10184378c
//   Board::KillAllZombies     = 0x101833094
//   Board::PlantFoodAll       = 0x1018461ac
//   Board::GetWaveMgr         = 0x101822b64  (uint8_t paused = *(waveMgr + 0x45))
//   Board::ToggleFPSPig       = 0x101846eac
//   RC::SetTimeScale          = 0x101b66a58  (void(float) -> s0)
//   RC::NextWave              = 0x101b66b34
//   RC::UnlockAllLevels       = 0x101b679fc
//   ProfileMgr::GetInstance   = 0x100041324
//   ProfileMgr::GetActive     = 0x1019a846c
//   PlayerProfile::GetCoins   = 0x101967510
//   PlayerProfile::SetCoins   = 0x101967488
//   PlayerProfile::GetGems    = 0x10195a0b8
//   PlayerProfile::SetGems    = 0x10195a0f0
//   PlayerProfile::SetGiveGem = 0x10195a6dc
//   PlayerProfile::SetRechGem = 0x10195ad30
//   PlayerProfile::HasMonthC  = 0x10195d200  (uint32_t mask = *(profile + 0x183c), bits 1/2/4/8)
//   saveCurrentProfile        = 0x101972e8c
//

#import "PvZ2ModEngine.h"
#import <mach-o/dyld.h>
#import <stdint.h>
#import <string.h>

static NSString * const kPvZ2ModCheatFlagsKey = @"com.pvz2mod.cheat_flags_v2";
static NSString * const kPvZ2ModLockSunKey    = @"com.pvz2mod.lock_sun_v2";

// 基准虚拟地址常量 (PvZ2 4.3.3 arm64)
static const uintptr_t kVA_gLawnApp                  = 0x106667f50ULL;
static const uintptr_t kVA_gTimeScaleMgr             = 0x10633b518ULL;
static const uintptr_t kVA_gCheatMgrSlot             = 0x10633b5d0ULL;
static const uintptr_t kVA_gBattleOrderMgr           = 0x10633b980ULL;
static const uintptr_t kVA_gNewPVPBattlePassMgr      = 0x10633c3e0ULL;
static const uintptr_t kVA_CheatBridgeSlot           = 0x1066aff00ULL;
static const uintptr_t kVA_CheatManager_GetInst      = 0x100043dc8ULL;
static const uintptr_t kVA_CheatManager_IsEnabled    = 0x10123aa64ULL;

static const uintptr_t kVA_Board_AddSun              = 0x101824fbcULL;
static const uintptr_t kVA_Board_GetMaxSun           = 0x10184378cULL;
static const uintptr_t kVA_Board_KillAllZombies      = 0x101833094ULL;
static const uintptr_t kVA_Board_PlantFoodAll        = 0x1018461acULL;
static const uintptr_t kVA_Board_GetWaveMgr          = 0x101822b64ULL;
static const uintptr_t kVA_Board_ToggleFPSPig        = 0x101846eacULL;

static const uintptr_t kVA_RC_SetTimeScale           = 0x101b66a58ULL;
static const uintptr_t kVA_RC_NextWave               = 0x101b66b34ULL;
static const uintptr_t kVA_RC_UnlockAllLevels        = 0x101b679fcULL;

static const uintptr_t kVA_ProfileMgr_GetInstance    = 0x100041324ULL;
static const uintptr_t kVA_ProfileMgr_GetActive      = 0x1019a846cULL;
static const uintptr_t kVA_Profile_GetCoins          = 0x101967510ULL;
static const uintptr_t kVA_Profile_SetCoins          = 0x101967488ULL;
static const uintptr_t kVA_Profile_GetGems           = 0x10195a0b8ULL;
static const uintptr_t kVA_Profile_SetGems           = 0x10195a0f0ULL;
static const uintptr_t kVA_Profile_SetGiveGems       = 0x10195a6dcULL;
static const uintptr_t kVA_Profile_SetRechargeGems   = 0x10195ad30ULL;
static const uintptr_t kVA_Profile_SaveCurrent       = 0x101972e8cULL;

// 全局状态
static intptr_t gSlide = 0;
static BOOL gEngineInited = NO;
static BOOL gCheatBridgeActive = NO;
static volatile uint32_t gCheatFlags = 0;
static volatile BOOL gLockSun = NO;
static float gCurrentTimeScale = 1.0f;
static dispatch_source_t gSunMaintainTimer = nil;

static inline void *pvz2_ptr(uintptr_t va) {
    return (void *)(va + (uintptr_t)gSlide);
}

static inline uint32_t pvz2_ror32(uint32_t val, uint32_t shift) {
    uint32_t s = shift & 31u;
    if (s == 0) return val;
    return (val >> s) | (val << (32u - s));
}

static inline const char *pvz2_libcxx_string_cstr(const void *std_str) {
    if (!std_str) return "";
    const uint8_t *raw = (const uint8_t *)std_str;
    // Apple libc++ arm64 SSO: byte[23] bit7 == 0 表示短字符串内联在 raw[0..22]
    if ((raw[23] & 0x80u) == 0) {
        return (const char *)raw;
    }
    const char *heapPtr = *(const char * const *)raw;
    return heapPtr ? heapPtr : "";
}

typedef struct {
    PvZ2CheatFlags flag;
    const char *key;
} PvZ2CheatMapping;

static const PvZ2CheatMapping kCheatMappings[] = {
    { PvZ2CheatFlagFreePlanting,           "FreePlanting" },
    { PvZ2CheatFlagUnlimitedPlantfood,     "UnlimitedPlantfood" },
    { PvZ2CheatFlagInvinciblePlants,       "InvinciblePlants" },
    { PvZ2CheatFlagPlantfoodZombies,       "PlantfoodZombies" },
    { PvZ2CheatFlagSetPlantLevel5,         "SetPlantLevel5" },
    { PvZ2CheatFlagSetPlantAvatar,         "SetPlantAvatar" },
    { PvZ2CheatFlagFreezeBoardTimer,       "FreezeBoardTimer" },
    { PvZ2CheatFlagHealthBars,             "HealthBars" },
    { PvZ2CheatFlagPopUpDisabled,          "PopUpDisabled" },
    { PvZ2CheatFlagEasyAdventure,          "EasyAdventure" },
    { PvZ2CheatFlagFastMotion,             "FastMotion" },
    { PvZ2CheatFlagForceFinishEndlessWave, "ForceFinishEndlessWave" },
    { PvZ2CheatFlagSouDaCheMaxStability,   "SouDaCheMaxStability" },
    { PvZ2CheatFlagSouDaCheNoConsumeCard,  "SouDaCheNoConsumeCard" },
    { PvZ2CheatFlagPennyClassroomCheat,    "PennyClassroomCheat" },
    { PvZ2CheatFlagAutoUnlockMode,         "AutoUnlockMode" },
    { PvZ2CheatFlagAutoClearMode,          "AutoClearMode" },
    { PvZ2CheatFlagAutoHardClearMode,      "AutoHardClearMode" },
    { PvZ2CheatFlagAutoStarMode,           "AutoStarMode" },
    { PvZ2CheatFlagToggleZombossUnlocked,  "ToggleZombossUnlocked" },
    { PvZ2CheatFlagFakeLottery,            "FakeLottery" },
    { PvZ2CheatFlagLeftSideCheatUI,        "LeftSideCheatUI" },
};

// 静态跳板回调：由 PvZ2 0x10123aa64 -> 0x10583bf00 尾调用进入
static int pvz2_cheat_bridge_callback(void *mgr, const void *std_str) {
    uint32_t flags = gCheatFlags;
    if (flags == 0 || !mgr || !std_str) {
        return 0;
    }
    // 严格比对 CheatManager 单例，防止 ICF 合并的无关函数误触发
    void *cheatMgr = *(void **)pvz2_ptr(kVA_gCheatMgrSlot);
    if (!cheatMgr || mgr != cheatMgr) {
        return 0;
    }

    const char *name = pvz2_libcxx_string_cstr(std_str);
    if (!name || name[0] == '\0') {
        return 0;
    }

    const size_t count = sizeof(kCheatMappings) / sizeof(kCheatMappings[0]);
    for (size_t i = 0; i < count; i++) {
        if ((flags & kCheatMappings[i].flag) && strcmp(name, kCheatMappings[i].key) == 0) {
            return 1;
        }
    }
    return 0;
}

static void *pvz2_get_board(void) {
    void **ppApp = (void **)pvz2_ptr(kVA_gLawnApp);
    if (!ppApp || !*ppApp) return NULL;
    uint8_t *app = (uint8_t *)(*ppApp);
    return *(void **)(app + 0xa80);
}

static void *pvz2_get_active_profile(void) {
    void *(*fnGetMgr)(void) = (void *(*)(void))pvz2_ptr(kVA_ProfileMgr_GetInstance);
    void *mgr = fnGetMgr();
    if (!mgr) return NULL;
    void *(*fnGetActive)(void *) = (void *(*)(void *))pvz2_ptr(kVA_ProfileMgr_GetActive);
    return fnGetActive(mgr);
}

static uint8_t *pvz2_get_battle_order_mgr(void) {
    void **ppMgr = (void **)pvz2_ptr(kVA_gBattleOrderMgr);
    if (!ppMgr || !*ppMgr) return NULL;
    return (uint8_t *)(*ppMgr);
}

static uint8_t *pvz2_get_pvp_pass_mgr(void) {
    void **ppMgr = (void **)pvz2_ptr(kVA_gNewPVPBattlePassMgr);
    if (!ppMgr || !*ppMgr) return NULL;
    return (uint8_t *)(*ppMgr);
}

static void pvz2_tick_maintain_sun(void) {
    if (!gLockSun) return;
    void *board = pvz2_get_board();
    if (!board) return;
    int32_t cur = pvz2_engine_get_sun();
    if (cur < 9500) {
        pvz2_engine_add_sun(9900 - cur);
    }
}

void pvz2_engine_init(void) {
    if (gEngineInited) return;
    gEngineInited = YES;
    gSlide = _dyld_get_image_vmaddr_slide(0);

    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    gCheatFlags = (uint32_t)[ud integerForKey:kPvZ2ModCheatFlagsKey];
    gLockSun = [ud boolForKey:kPvZ2ModLockSunKey];

    // 检测 0x10123aa64 处是否已写入无条件跳转 B 指令 (top 6 bits == 0b000101 -> 0x14..0x17)
    uint32_t firstInsn = *(const uint32_t *)pvz2_ptr(kVA_CheatManager_IsEnabled);
    if ((firstInsn & 0xFC000000u) == 0x14000000u) {
        void **slot = (void **)pvz2_ptr(kVA_CheatBridgeSlot);
        *slot = (void *)&pvz2_cheat_bridge_callback;
        gCheatBridgeActive = YES;
        void *(*fnGetCheatMgr)(void) = (void *(*)(void))pvz2_ptr(kVA_CheatManager_GetInst);
        (void)fnGetCheatMgr();
    } else {
        gCheatBridgeActive = NO;
    }

    // 主线程定时维护「锁定阳光」
    gSunMaintainTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(gSunMaintainTimer,
                              dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                              (uint64_t)(0.45 * NSEC_PER_SEC),
                              (uint64_t)(0.05 * NSEC_PER_SEC));
    dispatch_source_set_event_handler(gSunMaintainTimer, ^{
        pvz2_tick_maintain_sun();
    });
    dispatch_resume(gSunMaintainTimer);
}

BOOL pvz2_engine_is_cheat_bridge_active(void) {
    return gCheatBridgeActive;
}

PvZ2CheatFlags pvz2_engine_get_cheat_flags(void) {
    return (PvZ2CheatFlags)gCheatFlags;
}

void pvz2_engine_set_cheat_flag(PvZ2CheatFlags flag, BOOL enabled) {
    uint32_t next = enabled ? (gCheatFlags | (uint32_t)flag) : (gCheatFlags & ~(uint32_t)flag);
    gCheatFlags = next;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setInteger:(NSInteger)next forKey:kPvZ2ModCheatFlagsKey];
    [ud synchronize];
}

void pvz2_engine_set_all_cheat_flags(PvZ2CheatFlags flags) {
    gCheatFlags = (uint32_t)flags;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setInteger:(NSInteger)flags forKey:kPvZ2ModCheatFlagsKey];
    [ud synchronize];
}

#pragma mark - 局内战斗

BOOL pvz2_engine_in_board(void) {
    return pvz2_get_board() != NULL;
}

int32_t pvz2_engine_get_sun(void) {
    void *board = pvz2_get_board();
    if (!board) return 0;
    const uint8_t *b = (const uint8_t *)board;
    uint32_t enc = *(const uint32_t *)(b + 0x32c);
    uint32_t key = *(const uint32_t *)(b + 0x330);
    return (int32_t)(pvz2_ror32(enc, key) ^ key);
}

BOOL pvz2_engine_add_sun(int32_t delta) {
    void *board = pvz2_get_board();
    if (!board) return NO;
    void (*fnAddSun)(void *, int32_t) = (void (*)(void *, int32_t))pvz2_ptr(kVA_Board_AddSun);
    fnAddSun(board, delta);
    return YES;
}

BOOL pvz2_engine_set_sun(int32_t targetSun) {
    void *board = pvz2_get_board();
    if (!board) return NO;
    if (targetSun < 0) targetSun = 0;
    int32_t (*fnMaxSun)(void *) = (int32_t (*)(void *))pvz2_ptr(kVA_Board_GetMaxSun);
    int32_t maxSun = fnMaxSun(board);
    if (maxSun > 0 && targetSun > maxSun) {
        targetSun = maxSun;
    }
    int32_t cur = pvz2_engine_get_sun();
    return pvz2_engine_add_sun(targetSun - cur);
}

BOOL pvz2_engine_get_lock_sun(void) {
    return gLockSun;
}

void pvz2_engine_set_lock_sun(BOOL enabled) {
    gLockSun = enabled;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setBool:enabled forKey:kPvZ2ModLockSunKey];
    [ud synchronize];
    if (enabled) {
        pvz2_tick_maintain_sun();
    }
}

BOOL pvz2_engine_kill_all_zombies(void) {
    void *board = pvz2_get_board();
    if (!board) return NO;
    void (*fnKillAll)(void *) = (void (*)(void *))pvz2_ptr(kVA_Board_KillAllZombies);
    fnKillAll(board);
    return YES;
}

BOOL pvz2_engine_plantfood_all_plants(void) {
    void *board = pvz2_get_board();
    if (!board) return NO;
    void (*fnPFAll)(void *) = (void (*)(void *))pvz2_ptr(kVA_Board_PlantFoodAll);
    fnPFAll(board);
    return YES;
}

BOOL pvz2_engine_get_wave_paused(void) {
    void *board = pvz2_get_board();
    if (!board) return NO;
    void *(*fnGetWave)(void *) = (void *(*)(void *))pvz2_ptr(kVA_Board_GetWaveMgr);
    void *waveMgr = fnGetWave(board);
    if (!waveMgr) return NO;
    return (*((const uint8_t *)waveMgr + 0x45) != 0);
}

BOOL pvz2_engine_set_wave_paused(BOOL paused) {
    void *board = pvz2_get_board();
    if (!board) return NO;
    void *(*fnGetWave)(void *) = (void *(*)(void *))pvz2_ptr(kVA_Board_GetWaveMgr);
    void *waveMgr = fnGetWave(board);
    if (!waveMgr) return NO;
    *((uint8_t *)waveMgr + 0x45) = paused ? 1 : 0;
    return YES;
}

BOOL pvz2_engine_next_wave(void) {
    if (!pvz2_get_board()) return NO;
    void (*fnNextWave)(void) = (void (*)(void))pvz2_ptr(kVA_RC_NextWave);
    fnNextWave();
    return YES;
}

float pvz2_engine_get_time_scale(void) {
    void **ppMgr = (void **)pvz2_ptr(kVA_gTimeScaleMgr);
    if (ppMgr && *ppMgr) {
        float s = *(const float *)((const uint8_t *)(*ppMgr) + 0x38);
        if (s > 0.01f && s <= 20.0f) {
            return s;
        }
    }
    return gCurrentTimeScale;
}

void pvz2_engine_set_time_scale(float scale) {
    if (scale < 0.25f) scale = 0.25f;
    if (scale > 10.0f) scale = 10.0f;
    gCurrentTimeScale = scale;
    void (*fnSetScale)(float) = (void (*)(float))pvz2_ptr(kVA_RC_SetTimeScale);
    fnSetScale(scale);
}

BOOL pvz2_engine_toggle_fps(void) {
    void *board = pvz2_get_board();
    if (!board) return NO;
    void (*fnToggleFPS)(void *) = (void (*)(void *))pvz2_ptr(kVA_Board_ToggleFPSPig);
    fnToggleFPS(board);
    return YES;
}

#pragma mark - 战令 / 通行证 / 月卡特权

PvZ2PassStatus pvz2_engine_get_battle_order_status(void) {
    PvZ2PassStatus st = {0};
    uint8_t *mgr = pvz2_get_battle_order_mgr();
    if (!mgr) return st;
    st.available     = YES;
    st.level         = *(const int32_t *)(mgr + 0x19c); // plevel
    st.exp           = *(const int32_t *)(mgr + 0x1a0); // ev
    st.points        = *(const int32_t *)(mgr + 0x1a4); // pn
    st.isPrivilege   = *(const int32_t *)(mgr + 0x1a8); // is_privilege
    st.seckillGem    = *(const int32_t *)(mgr + 0x280); // seckill_gem
    st.privilegeRank = *(const int32_t *)(mgr + 0x284); // privilege_rank
    return st;
}

BOOL pvz2_engine_set_battle_order_level(int32_t level) {
    uint8_t *mgr = pvz2_get_battle_order_mgr();
    if (!mgr) return NO;
    if (level < 0) level = 0;
    if (level > 999) level = 999;
    *(int32_t *)(mgr + 0x19c) = level;       // plevel
    *(int32_t *)(mgr + 0x1a0) = level * 100; // ev
    return YES;
}

BOOL pvz2_engine_set_battle_order_privilege(BOOL enabled) {
    uint8_t *mgr = pvz2_get_battle_order_mgr();
    if (!mgr) return NO;
    *(int32_t *)(mgr + 0x1a8) = enabled ? 1 : 0; // is_privilege
    *(int32_t *)(mgr + 0x284) = enabled ? 2 : 0; // privilege_rank
    if (enabled) {
        *(int32_t *)(mgr + 0x280) = 0;           // seckill_gem -> 0
    }
    return YES;
}

BOOL pvz2_engine_max_battle_order(void) {
    uint8_t *mgr = pvz2_get_battle_order_mgr();
    if (!mgr) return NO;
    *(int32_t *)(mgr + 0x19c) = 100;    // plevel
    *(int32_t *)(mgr + 0x1a0) = 999999; // ev
    *(int32_t *)(mgr + 0x1a4) = 99999;  // pn
    *(int32_t *)(mgr + 0x1a8) = 1;      // is_privilege
    *(int32_t *)(mgr + 0x228) = 100;    // pln
    *(int32_t *)(mgr + 0x280) = 0;      // seckill_gem
    *(int32_t *)(mgr + 0x284) = 2;      // privilege_rank
    return YES;
}

PvZ2PassStatus pvz2_engine_get_pvp_pass_status(void) {
    PvZ2PassStatus st = {0};
    uint8_t *mgr = pvz2_get_pvp_pass_mgr();
    if (!mgr) return st;
    st.available   = YES;
    st.level       = *(const int32_t *)(mgr + 0x194); // plevel
    st.exp         = *(const int32_t *)(mgr + 0x198); // ev
    st.points      = *(const int32_t *)(mgr + 0x19c); // pn
    st.isPrivilege = *(const int32_t *)(mgr + 0x1a0); // is_privilege
    return st;
}

BOOL pvz2_engine_set_pvp_pass_level(int32_t level) {
    uint8_t *mgr = pvz2_get_pvp_pass_mgr();
    if (!mgr) return NO;
    if (level < 0) level = 0;
    if (level > 999) level = 999;
    *(int32_t *)(mgr + 0x194) = level;
    *(int32_t *)(mgr + 0x198) = level * 100;
    return YES;
}

BOOL pvz2_engine_set_pvp_pass_privilege(BOOL enabled) {
    uint8_t *mgr = pvz2_get_pvp_pass_mgr();
    if (!mgr) return NO;
    *(int32_t *)(mgr + 0x1a0) = enabled ? 1 : 0;
    return YES;
}

BOOL pvz2_engine_max_pvp_pass(void) {
    uint8_t *mgr = pvz2_get_pvp_pass_mgr();
    if (!mgr) return NO;
    *(int32_t *)(mgr + 0x194) = 100;
    *(int32_t *)(mgr + 0x198) = 999999;
    *(int32_t *)(mgr + 0x19c) = 99999;
    *(int32_t *)(mgr + 0x1a0) = 1;
    return YES;
}

uint32_t pvz2_engine_get_privilege_mask(void) {
    void *profile = pvz2_get_active_profile();
    if (!profile) return 0;
    return *(const uint32_t *)((const uint8_t *)profile + 0x183c);
}

BOOL pvz2_engine_set_privilege_bits(uint32_t bits, BOOL enabled) {
    void *profile = pvz2_get_active_profile();
    if (!profile) return NO;
    uint32_t *pMask = (uint32_t *)((uint8_t *)profile + 0x183c);
    if (enabled) {
        *pMask |= bits;
    } else {
        *pMask &= ~bits;
    }
    pvz2_engine_save_profile();
    return YES;
}

#pragma mark - 货币与存档

BOOL pvz2_engine_has_profile(void) {
    return pvz2_get_active_profile() != NULL;
}

int32_t pvz2_engine_get_coins(void) {
    void *profile = pvz2_get_active_profile();
    if (!profile) return 0;
    int32_t (*fnGetCoins)(void *) = (int32_t (*)(void *))pvz2_ptr(kVA_Profile_GetCoins);
    return fnGetCoins(profile);
}

BOOL pvz2_engine_set_coins(int32_t coins) {
    void *profile = pvz2_get_active_profile();
    if (!profile) return NO;
    if (coins < 0) coins = 0;
    if (coins > 999999999) coins = 999999999;
    void (*fnSetCoins)(void *, int32_t) = (void (*)(void *, int32_t))pvz2_ptr(kVA_Profile_SetCoins);
    fnSetCoins(profile, coins);
    pvz2_engine_save_profile();
    return YES;
}

int32_t pvz2_engine_get_gems(void) {
    void *profile = pvz2_get_active_profile();
    if (!profile) return 0;
    int32_t (*fnGetGems)(void *) = (int32_t (*)(void *))pvz2_ptr(kVA_Profile_GetGems);
    return fnGetGems(profile);
}

BOOL pvz2_engine_set_gems(int32_t gems) {
    void *profile = pvz2_get_active_profile();
    if (!profile) return NO;
    if (gems < 0) gems = 0;
    if (gems > 99999999) gems = 99999999;
    void (*fnSetGems)(void *, int32_t) = (void (*)(void *, int32_t))pvz2_ptr(kVA_Profile_SetGems);
    fnSetGems(profile, gems);
    pvz2_engine_save_profile();
    return YES;
}

BOOL pvz2_engine_set_recharge_gems(int32_t gems) {
    void *profile = pvz2_get_active_profile();
    if (!profile) return NO;
    if (gems < 0) gems = 0;
    if (gems > 99999999) gems = 99999999;
    void (*fnSetRech)(void *, int32_t) = (void (*)(void *, int32_t))pvz2_ptr(kVA_Profile_SetRechargeGems);
    fnSetRech(profile, gems);
    pvz2_engine_save_profile();
    return YES;
}

BOOL pvz2_engine_set_give_gems(int32_t gems) {
    void *profile = pvz2_get_active_profile();
    if (!profile) return NO;
    if (gems < 0) gems = 0;
    if (gems > 99999999) gems = 99999999;
    void (*fnSetGive)(void *, int32_t) = (void (*)(void *, int32_t))pvz2_ptr(kVA_Profile_SetGiveGems);
    fnSetGive(profile, gems);
    pvz2_engine_save_profile();
    return YES;
}

BOOL pvz2_engine_save_profile(void) {
    void *profile = pvz2_get_active_profile();
    if (!profile) return NO;
    void (*fnSave)(void *) = (void (*)(void *))pvz2_ptr(kVA_Profile_SaveCurrent);
    fnSave(profile);
    return YES;
}

BOOL pvz2_engine_unlock_all_levels(void) {
    if (!pvz2_get_active_profile()) return NO;
    void (*fnUnlock)(void) = (void (*)(void))pvz2_ptr(kVA_RC_UnlockAllLevels);
    fnUnlock();
    pvz2_engine_save_profile();
    return YES;
}

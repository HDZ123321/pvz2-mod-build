//
// PvZ2ModEngine.m
// 植物大战僵尸2 国服 v4.3.3 (com.popcap.ios.chs.PVZ2 arm64) 终极防卡死稳定引擎 v3.1
//
// 重点根治的 7 大卡死隐患：
//   1. 强制清洗并禁用 PopUpDisabled / AutoCompleteMode / FakePurchaseLoop（根治新手教程/地图弹窗/商城卡死）
//   2. 严格核验 Board->mBoardState (+0x21c) == 5（与官方 RC::IsPlaying 0x101b6799c 100% 一致），过场/加载/对话/结算绝不误触发
//   3. 内置「新手教程自动防卡死护盾」：实时监测 PlayerProfile+0x48 (GetActiveTutorial) 与 +0x4e0 (GetCurrentTutorialState)，
//      教程期间自动暂停阳光锁定与干扰教程的强化开关，教程结束后瞬时恢复
//   4. 新增一键「跳过/急救卡住的教程」：直调 PlayerProfile::CompleteTutorial (0x10196b178) + PostTutorialFinish (0x101efb140)
//   5. 全植物批量养成改为分帧异步切片（每 25ms 处理 4 株），彻底消除 400 次同步 saveCurrentProfile 写盘导致的主线程冻结；
//      同时过滤内部/教程/占位植物名并核验双表 ID >= 0，杜绝脏数据损坏存档
//   6. 移除启动期主动调用 CheatManager::GetInst()，改为纯被动跳板挂载；强化回调指针与字符串边界检查
//   7. 全局变速安全上限约束在 0.5x ~ 5.0x，防止物理帧穿透卡死
//

#import "PvZ2ModEngine.h"
#import <mach-o/dyld.h>
#import <stdint.h>
#import <string.h>

static NSString * const kPvZ2ModCheatFlagsKey    = @"com.pvz2mod.cheat_flags_v31";
static NSString * const kPvZ2ModLockSunKey       = @"com.pvz2mod.lock_sun_v31";
static NSString * const kPvZ2ModTutorialGuardKey = @"com.pvz2mod.tutorial_guard_v31";

// 旧版持久化键（升级时自动清理，防止残留 PopUpDisabled / AutoCompleteMode）
static NSString * const kLegacyFlagsV1 = @"com.pvz2mod.cheat_flags_v1";
static NSString * const kLegacyFlagsV2 = @"com.pvz2mod.cheat_flags_v2";
static NSString * const kLegacyFlagsV3 = @"com.pvz2mod.cheat_flags_v3";

// 允许的安全开关总掩码（严格排除 bit8 PopUpDisabled、bit22 AutoCompleteMode、bit23 FakePurchaseLoop）
static const uint32_t kSafeCheatMask =
    PvZ2CheatFlagFreePlanting |
    PvZ2CheatFlagUnlimitedPlantfood |
    PvZ2CheatFlagInvinciblePlants |
    PvZ2CheatFlagPlantfoodZombies |
    PvZ2CheatFlagSetPlantLevel5 |
    PvZ2CheatFlagSetPlantAvatar |
    PvZ2CheatFlagFreezeBoardTimer |
    PvZ2CheatFlagHealthBars |
    PvZ2CheatFlagEasyAdventure |
    PvZ2CheatFlagFastMotion |
    PvZ2CheatFlagForceFinishEndlessWave |
    PvZ2CheatFlagSouDaCheMaxStability |
    PvZ2CheatFlagSouDaCheNoConsumeCard |
    PvZ2CheatFlagPennyClassroomCheat |
    PvZ2CheatFlagAutoUnlockMode |
    PvZ2CheatFlagAutoClearMode |
    PvZ2CheatFlagAutoHardClearMode |
    PvZ2CheatFlagAutoStarMode |
    PvZ2CheatFlagToggleZombossUnlocked |
    PvZ2CheatFlagFakeLottery |
    PvZ2CheatFlagLeftSideCheatUI;

// 在新手教程期间应自动临时退避的开关掩码（避免跳过教学触发事件导致卡死）
static const uint32_t kTutorialSensitiveMask =
    PvZ2CheatFlagFreePlanting |
    PvZ2CheatFlagUnlimitedPlantfood |
    PvZ2CheatFlagPlantfoodZombies |
    PvZ2CheatFlagFastMotion |
    PvZ2CheatFlagAutoUnlockMode |
    PvZ2CheatFlagAutoClearMode |
    PvZ2CheatFlagAutoHardClearMode |
    PvZ2CheatFlagAutoStarMode |
    PvZ2CheatFlagLeftSideCheatUI;

// 基准虚拟地址常量 (PvZ2 4.3.3 arm64)
static const uintptr_t kVA_StdString_Init            = 0x100004dd8ULL;
static const uintptr_t kVA_OperatorDelete            = 0x104747404ULL;

static const uintptr_t kVA_gLawnApp                  = 0x106667f50ULL;
static const uintptr_t kVA_gTimeScaleMgr             = 0x10633b518ULL;
static const uintptr_t kVA_gCheatMgrSlot             = 0x10633b5d0ULL;
static const uintptr_t kVA_gBattleOrderMgr           = 0x10633b980ULL;
static const uintptr_t kVA_gNewPVPBattlePassMgr      = 0x10633c3e0ULL;
static const uintptr_t kVA_CheatBridgeSlot           = 0x1066aff00ULL;
static const uintptr_t kVA_CheatManager_IsEnabled    = 0x10123aa64ULL;
static const uintptr_t kVA_PlantTypeMgr_GetInstance  = 0x1000a1724ULL;
static const uintptr_t kVA_PlantPieceMgr_GetInstance = 0x100058a8cULL;
static const uintptr_t kVA_PlantMap_GetId            = 0x1021684c0ULL;

static const uintptr_t kVA_Board_AddSun              = 0x101824fbcULL;
static const uintptr_t kVA_Board_GetMaxSun           = 0x10184378cULL;
static const uintptr_t kVA_Board_KillAllZombies      = 0x101833094ULL;
static const uintptr_t kVA_Board_PlantFoodAll        = 0x1018461acULL;
static const uintptr_t kVA_Board_SpawnRandomPlants   = 0x101846be4ULL;
static const uintptr_t kVA_Board_KillAllPlants       = 0x10184423cULL;
static const uintptr_t kVA_Board_RemoveMowers        = 0x1018229dcULL;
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
static const uintptr_t kVA_Profile_AddStars          = 0x10195c6c8ULL;
static const uintptr_t kVA_Profile_AddKeys           = 0x10195b2e8ULL;
static const uintptr_t kVA_Profile_AddRewardByType   = 0x10195fab8ULL;
static const uintptr_t kVA_Profile_UnlockPlant       = 0x101966f94ULL;
static const uintptr_t kVA_Profile_SetPlantStarLevel = 0x10196615cULL;
static const uintptr_t kVA_Profile_SetPlantPieces    = 0x101971dbcULL;
static const uintptr_t kVA_Profile_SetAvatarPieces   = 0x1019621a4ULL;
static const uintptr_t kVA_Profile_SetPowerupUnlock  = 0x101967748ULL;
static const uintptr_t kVA_Profile_CompleteTutorial  = 0x10196b178ULL;
static const uintptr_t kVA_Profile_SaveCurrent       = 0x101972e8cULL;

static const uintptr_t kVA_PostTutorialFinish        = 0x101efb140ULL;
static const uintptr_t kVA_PostWorldMapTutorialFin   = 0x101efe400ULL;

// 全局状态
static intptr_t gSlide = 0;
static BOOL gEngineInited = NO;
static BOOL gCheatBridgeActive = NO;
static volatile uint32_t gCheatFlags = 0;
static volatile BOOL gLockSun = NO;
static volatile BOOL gTutorialGuard = YES;
static BOOL gPlantBatchRunning = NO;
static float gCurrentTimeScale = 1.0f;
static dispatch_source_t gSunMaintainTimer = nil;

static inline void *pvz2_ptr(uintptr_t va) {
    return (void *)(va + (uintptr_t)gSlide);
}

static inline BOOL pvz2_is_plausible_ptr(const void *p) {
    uintptr_t v = (uintptr_t)p;
    return (v >= 0x100000000ULL && v < 0x0000800000000000ULL);
}

static inline uint32_t pvz2_ror32(uint32_t val, uint32_t shift) {
    uint32_t s = shift & 31u;
    if (s == 0) return val;
    return (val >> s) | (val << (32u - s));
}

typedef struct {
    uint8_t bytes[24];
} PvZ2StdString;

static inline void pvz2_stdstr_init(PvZ2StdString *s, const char *cstr) {
    memset(s, 0, sizeof(*s));
    void (*fnInit)(void *, const char *) = (void (*)(void *, const char *))pvz2_ptr(kVA_StdString_Init);
    fnInit(s, cstr ? cstr : "");
}

static inline void pvz2_stdstr_destroy(PvZ2StdString *s) {
    if (((int8_t)s->bytes[23]) < 0) {
        void *heapPtr = *(void **)s->bytes;
        if (heapPtr) {
            void (*fnDel)(void *) = (void (*)(void *))pvz2_ptr(kVA_OperatorDelete);
            fnDel(heapPtr);
        }
    }
}

static inline const char *pvz2_safe_libcxx_cstr(const void *std_str, size_t maxLen) {
    if (!pvz2_is_plausible_ptr(std_str)) return NULL;
    const uint8_t *raw = (const uint8_t *)std_str;
    uint8_t tag = raw[23];
    if ((tag & 0x80u) == 0) {
        if (tag == 0 || tag > 22) return NULL;
        if (raw[tag] != '\0') return NULL;
        return (const char *)raw;
    }
    const char *heapPtr = *(const char * const *)raw;
    size_t len = *(const size_t *)(raw + 8);
    if (!pvz2_is_plausible_ptr(heapPtr) || len == 0 || len > maxLen) {
        return NULL;
    }
    return heapPtr;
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

static void *pvz2_get_active_profile_fast(void) {
    // 仅在 ProfileMgr 单例已初始化后读取，避免启动期提前触发构造
    void **ppMgr = (void **)pvz2_ptr(0x10633b5c8ULL);
    if (!ppMgr || !pvz2_is_plausible_ptr(*ppMgr)) return NULL;
    void *(*fnGetActive)(void *) = (void *(*)(void *))pvz2_ptr(kVA_ProfileMgr_GetActive);
    void *prof = fnGetActive(*ppMgr);
    return pvz2_is_plausible_ptr(prof) ? prof : NULL;
}

static void *pvz2_get_active_profile(void) {
    void *(*fnGetMgr)(void) = (void *(*)(void))pvz2_ptr(kVA_ProfileMgr_GetInstance);
    void *mgr = fnGetMgr();
    if (!pvz2_is_plausible_ptr(mgr)) return NULL;
    void *(*fnGetActive)(void *) = (void *(*)(void *))pvz2_ptr(kVA_ProfileMgr_GetActive);
    void *prof = fnGetActive(mgr);
    return pvz2_is_plausible_ptr(prof) ? prof : NULL;
}

static BOOL pvz2_is_tutorial_active_fast(void) {
    void *prof = pvz2_get_active_profile_fast();
    if (!prof) return NO;
    const uint8_t *p = (const uint8_t *)prof;
    int32_t activeTut = *(const int32_t *)(p + 0x48);
    if (activeTut != 0) return YES;
    return NO;
}

// 静态跳板回调：由 PvZ2 0x10123aa64 -> 0x10583bf00 尾调用进入
static int pvz2_cheat_bridge_callback(void *mgr, const void *std_str) {
    uint32_t flags = gCheatFlags & kSafeCheatMask;
    if (flags == 0 || !mgr || !std_str) {
        return 0;
    }
    // 严格比对 CheatManager 单例，100% 屏蔽所有 ICF 折叠的非 CheatManager 函数
    void *cheatMgr = *(void **)pvz2_ptr(kVA_gCheatMgrSlot);
    if (!cheatMgr || mgr != cheatMgr) {
        return 0;
    }
    const char *name = pvz2_safe_libcxx_cstr(std_str, 48);
    if (!name || name[0] == '\0') {
        return 0;
    }
    // 新手教程防卡死护盾：处于活跃新手教程引导期间自动临时屏蔽可能干扰教程触发的开关
    if (gTutorialGuard && pvz2_is_tutorial_active_fast()) {
        flags &= ~kTutorialSensitiveMask;
        if (flags == 0) return 0;
    }

    const size_t count = sizeof(kCheatMappings) / sizeof(kCheatMappings[0]);
    for (size_t i = 0; i < count; i++) {
        if ((flags & kCheatMappings[i].flag) && strcmp(name, kCheatMappings[i].key) == 0) {
            return 1;
        }
    }
    return 0;
}

/// 严格判断 Board 是否存在且处于真正的游玩状态（state == 5，与官方 RC::IsPlaying 一致）
static void *pvz2_get_playing_board(void) {
    void **ppApp = (void **)pvz2_ptr(kVA_gLawnApp);
    if (!ppApp || !pvz2_is_plausible_ptr(*ppApp)) return NULL;
    uint8_t *app = (uint8_t *)(*ppApp);
    void *board = *(void **)(app + 0xa80);
    if (!pvz2_is_plausible_ptr(board)) return NULL;
    int32_t state = *(const int32_t *)((const uint8_t *)board + 0x21c);
    if (state != 5) return NULL;
    return board;
}

static uint8_t *pvz2_get_battle_order_mgr(void) {
    void **ppMgr = (void **)pvz2_ptr(kVA_gBattleOrderMgr);
    if (!ppMgr || !pvz2_is_plausible_ptr(*ppMgr)) return NULL;
    return (uint8_t *)(*ppMgr);
}

static uint8_t *pvz2_get_pvp_pass_mgr(void) {
    void **ppMgr = (void **)pvz2_ptr(kVA_gNewPVPBattlePassMgr);
    if (!ppMgr || !pvz2_is_plausible_ptr(*ppMgr)) return NULL;
    return (uint8_t *)(*ppMgr);
}

// libc++ std::__tree 节点遍历（PlantTypeMgr + 0x08）
typedef struct PvZ2RBNode {
    struct PvZ2RBNode *left;
    struct PvZ2RBNode *right;
    struct PvZ2RBNode *parent;
    uint8_t is_black;
    uint8_t pad[7];
    PvZ2StdString key;
    int32_t value;
} PvZ2RBNode;

static PvZ2RBNode *pvz2_rbtree_next(PvZ2RBNode *node) {
    if (!pvz2_is_plausible_ptr(node)) return NULL;
    if (pvz2_is_plausible_ptr(node->right)) {
        PvZ2RBNode *cur = node->right;
        int guard = 0;
        while (pvz2_is_plausible_ptr(cur->left) && guard < 128) {
            cur = cur->left;
            guard++;
        }
        return cur;
    }
    PvZ2RBNode *cur = node;
    int guard = 0;
    while (pvz2_is_plausible_ptr(cur->parent) && cur->parent->left != cur && guard < 128) {
        cur = cur->parent;
        guard++;
    }
    return cur->parent;
}

static BOOL pvz2_is_safe_playable_plant_name(NSString *name) {
    if (name.length < 2 || name.length > 44) return NO;
    NSString *low = name.lowercaseString;
    static NSArray<NSString *> *kBlockedSubstrings = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        kBlockedSubstrings = @[
            @"tutorial", @"test", @"dummy", @"debug", @"placeholder",
            @"blank", @"fake", @"temp", @"zombie", @"boss", @"gargantuar",
            @"imp", @"grave", @"griditem", @"projectile", @"powerup", @"sprout",
            @"marigold_fake", @"invalid", @"none", @"null", @"empty"
        ];
    });
    for (NSString *bad in kBlockedSubstrings) {
        if ([low containsString:bad]) return NO;
    }
    return YES;
}

static int32_t pvz2_lookup_map_id(void *mgr, const PvZ2StdString *s) {
    if (!pvz2_is_plausible_ptr(mgr)) return -1;
    int32_t (*fnGetId)(void *, const void *) = (int32_t (*)(void *, const void *))pvz2_ptr(kVA_PlantMap_GetId);
    return fnGetId(mgr, s);
}

static NSArray<NSString *> *pvz2_collect_safe_plant_names(void) {
    void *(*fnGetMgr)(void) = (void *(*)(void))pvz2_ptr(kVA_PlantTypeMgr_GetInstance);
    uint8_t *mgr = (uint8_t *)fnGetMgr();
    if (!pvz2_is_plausible_ptr(mgr)) return @[];

    PvZ2RBNode *beginNode = *(PvZ2RBNode **)(mgr + 0x08);
    PvZ2RBNode *endNode   = (PvZ2RBNode *)(mgr + 0x10);
    size_t mapSize        = *(const size_t *)(mgr + 0x18);
    if (!pvz2_is_plausible_ptr(beginNode) || beginNode == endNode || mapSize == 0 || mapSize > 4096) {
        return @[];
    }

    NSMutableArray<NSString *> *names = [NSMutableArray arrayWithCapacity:(NSUInteger)mapSize];
    PvZ2RBNode *cur = beginNode;
    size_t guard = 0;
    while (pvz2_is_plausible_ptr(cur) && cur != endNode && guard < mapSize + 8) {
        const char *cstr = pvz2_safe_libcxx_cstr(&cur->key, 64);
        if (cstr && cstr[0] != '\0' && cur->value >= 0) {
            NSString *ns = [NSString stringWithUTF8String:cstr];
            if (ns && pvz2_is_safe_playable_plant_name(ns)) {
                [names addObject:ns];
            }
        }
        cur = pvz2_rbtree_next(cur);
        guard++;
    }
    return names;
}

static void pvz2_tick_maintain_sun(void) {
    if (!gLockSun) return;
    if (gTutorialGuard && pvz2_is_tutorial_active_fast()) {
        return; // 新手教程期间绝不干扰阳光，防止教程卡死
    }
    void *board = pvz2_get_playing_board();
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
    // 清理旧版可能残留的 PopUpDisabled / AutoCompleteMode / FakePurchaseLoop 开关
    [ud removeObjectForKey:kLegacyFlagsV1];
    [ud removeObjectForKey:kLegacyFlagsV2];
    [ud removeObjectForKey:kLegacyFlagsV3];

    uint32_t savedFlags = (uint32_t)[ud integerForKey:kPvZ2ModCheatFlagsKey];
    gCheatFlags = savedFlags & kSafeCheatMask;
    gLockSun = [ud boolForKey:kPvZ2ModLockSunKey];

    if ([ud objectForKey:kPvZ2ModTutorialGuardKey] == nil) {
        gTutorialGuard = YES;
        [ud setBool:YES forKey:kPvZ2ModTutorialGuardKey];
    } else {
        gTutorialGuard = [ud boolForKey:kPvZ2ModTutorialGuardKey];
    }
    [ud synchronize];

    // 纯被动挂载跳板槽，不提前调用 CheatManager::GetInst()，零启动时序干扰
    uint32_t firstInsn = *(const uint32_t *)pvz2_ptr(kVA_CheatManager_IsEnabled);
    if ((firstInsn & 0xFC000000u) == 0x14000000u) {
        void **slot = (void **)pvz2_ptr(kVA_CheatBridgeSlot);
        *slot = (void *)&pvz2_cheat_bridge_callback;
        gCheatBridgeActive = YES;
    } else {
        gCheatBridgeActive = NO;
    }

    gSunMaintainTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(gSunMaintainTimer,
                              dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)),
                              (uint64_t)(0.5 * NSEC_PER_SEC),
                              (uint64_t)(0.1 * NSEC_PER_SEC));
    dispatch_source_set_event_handler(gSunMaintainTimer, ^{
        pvz2_tick_maintain_sun();
    });
    dispatch_resume(gSunMaintainTimer);
}

BOOL pvz2_engine_is_cheat_bridge_active(void) {
    return gCheatBridgeActive;
}

BOOL pvz2_engine_get_tutorial_guard(void) {
    return gTutorialGuard;
}

void pvz2_engine_set_tutorial_guard(BOOL enabled) {
    gTutorialGuard = enabled;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setBool:enabled forKey:kPvZ2ModTutorialGuardKey];
    [ud synchronize];
}

int32_t pvz2_engine_get_active_tutorial(void) {
    void *prof = pvz2_get_active_profile_fast();
    if (!prof) return 0;
    return *(const int32_t *)((const uint8_t *)prof + 0x48);
}

int32_t pvz2_engine_get_tutorial_state(void) {
    void *prof = pvz2_get_active_profile_fast();
    if (!prof) return 0;
    return *(const int32_t *)((const uint8_t *)prof + 0x4e0);
}

BOOL pvz2_engine_is_in_tutorial(void) {
    return pvz2_engine_get_active_tutorial() != 0;
}

BOOL pvz2_engine_finish_current_tutorial(void) {
    void *prof = pvz2_get_active_profile();
    if (!prof) return NO;
    int32_t activeId = *(const int32_t *)((const uint8_t *)prof + 0x48);
    void (*fnComplete)(void *, int32_t) = (void (*)(void *, int32_t))pvz2_ptr(kVA_Profile_CompleteTutorial);
    if (activeId != 0) {
        fnComplete(prof, activeId);
    } else {
        *(int32_t *)((uint8_t *)prof + 0x48) = 0;
    }
    void (*fnPostTut)(void) = (void (*)(void))pvz2_ptr(kVA_PostTutorialFinish);
    void (*fnPostMap)(void) = (void (*)(void))pvz2_ptr(kVA_PostWorldMapTutorialFin);
    fnPostTut();
    fnPostMap();
    pvz2_engine_save_profile();
    return YES;
}

BOOL pvz2_engine_skip_all_main_tutorials(void) {
    void *prof = pvz2_get_active_profile();
    if (!prof) return NO;
    void (*fnComplete)(void *, int32_t) = (void (*)(void *, int32_t))pvz2_ptr(kVA_Profile_CompleteTutorial);
    int32_t activeId = *(const int32_t *)((const uint8_t *)prof + 0x48);
    if (activeId != 0) {
        fnComplete(prof, activeId);
    }
    // 推进主线教程状态至完成态 (18) 并清零活跃教程 ID
    int32_t *pState = (int32_t *)((uint8_t *)prof + 0x4e0);
    if (*pState < 18) {
        *pState = 18;
    }
    *(int32_t *)((uint8_t *)prof + 0x48) = 0;

    void (*fnPostTut)(void) = (void (*)(void))pvz2_ptr(kVA_PostTutorialFinish);
    void (*fnPostMap)(void) = (void (*)(void))pvz2_ptr(kVA_PostWorldMapTutorialFin);
    fnPostTut();
    fnPostMap();
    pvz2_engine_save_profile();
    return YES;
}

PvZ2CheatFlags pvz2_engine_get_cheat_flags(void) {
    return (PvZ2CheatFlags)(gCheatFlags & kSafeCheatMask);
}

void pvz2_engine_set_cheat_flag(PvZ2CheatFlags flag, BOOL enabled) {
    uint32_t cleanFlag = (uint32_t)flag & kSafeCheatMask;
    uint32_t next = enabled ? ((gCheatFlags | cleanFlag) & kSafeCheatMask) : ((gCheatFlags & ~cleanFlag) & kSafeCheatMask);
    gCheatFlags = next;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setInteger:(NSInteger)next forKey:kPvZ2ModCheatFlagsKey];
    [ud synchronize];
}

void pvz2_engine_set_all_cheat_flags(PvZ2CheatFlags flags) {
    uint32_t next = (uint32_t)flags & kSafeCheatMask;
    gCheatFlags = next;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setInteger:(NSInteger)next forKey:kPvZ2ModCheatFlagsKey];
    [ud synchronize];
}

#pragma mark - 局内战斗与沙盒

BOOL pvz2_engine_in_board(void) {
    return pvz2_get_playing_board() != NULL;
}

int32_t pvz2_engine_get_sun(void) {
    void *board = pvz2_get_playing_board();
    if (!board) return 0;
    const uint8_t *b = (const uint8_t *)board;
    uint32_t enc = *(const uint32_t *)(b + 0x32c);
    uint32_t key = *(const uint32_t *)(b + 0x330);
    return (int32_t)(pvz2_ror32(enc, key) ^ key);
}

BOOL pvz2_engine_add_sun(int32_t delta) {
    void *board = pvz2_get_playing_board();
    if (!board) return NO;
    void (*fnAddSun)(void *, int32_t) = (void (*)(void *, int32_t))pvz2_ptr(kVA_Board_AddSun);
    fnAddSun(board, delta);
    return YES;
}

BOOL pvz2_engine_set_sun(int32_t targetSun) {
    void *board = pvz2_get_playing_board();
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
    void *board = pvz2_get_playing_board();
    if (!board) return NO;
    void (*fnKillAll)(void *) = (void (*)(void *))pvz2_ptr(kVA_Board_KillAllZombies);
    fnKillAll(board);
    return YES;
}

BOOL pvz2_engine_plantfood_all_plants(void) {
    void *board = pvz2_get_playing_board();
    if (!board) return NO;
    void (*fnPFAll)(void *) = (void (*)(void *))pvz2_ptr(kVA_Board_PlantFoodAll);
    fnPFAll(board);
    return YES;
}

BOOL pvz2_engine_spawn_random_plants(void) {
    void *board = pvz2_get_playing_board();
    if (!board) return NO;
    void (*fnSpawn)(void *) = (void (*)(void *))pvz2_ptr(kVA_Board_SpawnRandomPlants);
    fnSpawn(board);
    return YES;
}

BOOL pvz2_engine_kill_all_plants(void) {
    void *board = pvz2_get_playing_board();
    if (!board) return NO;
    void (*fnKill)(void *) = (void (*)(void *))pvz2_ptr(kVA_Board_KillAllPlants);
    fnKill(board);
    return YES;
}

BOOL pvz2_engine_remove_mowers(void) {
    void *board = pvz2_get_playing_board();
    if (!board) return NO;
    void (*fnRem)(void *) = (void (*)(void *))pvz2_ptr(kVA_Board_RemoveMowers);
    fnRem(board);
    return YES;
}

BOOL pvz2_engine_get_wave_paused(void) {
    void *board = pvz2_get_playing_board();
    if (!board) return NO;
    void *(*fnGetWave)(void *) = (void *(*)(void *))pvz2_ptr(kVA_Board_GetWaveMgr);
    void *waveMgr = fnGetWave(board);
    if (!pvz2_is_plausible_ptr(waveMgr)) return NO;
    return (*((const uint8_t *)waveMgr + 0x45) != 0);
}

BOOL pvz2_engine_set_wave_paused(BOOL paused) {
    void *board = pvz2_get_playing_board();
    if (!board) return NO;
    void *(*fnGetWave)(void *) = (void *(*)(void *))pvz2_ptr(kVA_Board_GetWaveMgr);
    void *waveMgr = fnGetWave(board);
    if (!pvz2_is_plausible_ptr(waveMgr)) return NO;
    *((uint8_t *)waveMgr + 0x45) = paused ? 1 : 0;
    return YES;
}

BOOL pvz2_engine_next_wave(void) {
    if (!pvz2_get_playing_board()) return NO;
    void (*fnNextWave)(void) = (void (*)(void))pvz2_ptr(kVA_RC_NextWave);
    fnNextWave();
    return YES;
}

float pvz2_engine_get_time_scale(void) {
    void **ppMgr = (void **)pvz2_ptr(kVA_gTimeScaleMgr);
    if (ppMgr && pvz2_is_plausible_ptr(*ppMgr)) {
        float s = *(const float *)((const uint8_t *)(*ppMgr) + 0x38);
        if (s > 0.01f && s <= 10.0f) {
            return s;
        }
    }
    return gCurrentTimeScale;
}

void pvz2_engine_set_time_scale(float scale) {
    if (scale < 0.5f) scale = 0.5f;
    if (scale > 5.0f) scale = 5.0f;
    gCurrentTimeScale = scale;
    void (*fnSetScale)(float) = (void (*)(float))pvz2_ptr(kVA_RC_SetTimeScale);
    fnSetScale(scale);
}

BOOL pvz2_engine_toggle_fps(void) {
    void *board = pvz2_get_playing_board();
    if (!board) return NO;
    void (*fnToggleFPS)(void *) = (void (*)(void *))pvz2_ptr(kVA_Board_ToggleFPSPig);
    fnToggleFPS(board);
    return YES;
}

#pragma mark - 植物永久养成全家桶（分帧异步切片，彻底防止主线程写盘卡死）

int32_t pvz2_engine_get_registered_plant_count(void) {
    return (int32_t)pvz2_collect_safe_plant_names().count;
}

BOOL pvz2_engine_is_plant_batch_running(void) {
    return gPlantBatchRunning;
}

static void pvz2_run_plant_batch_step(NSArray<NSString *> *names,
                                      NSUInteger idx,
                                      int32_t processed,
                                      PvZ2PlantBatchOp op,
                                      int32_t paramCount,
                                      void (^ _Nullable progress)(int32_t done, int32_t total),
                                      void (^ _Nullable completion)(int32_t processed, BOOL ok)) {
    void *profile = pvz2_get_active_profile();
    if (!profile || idx >= names.count) {
        gPlantBatchRunning = NO;
        if (profile && processed > 0) {
            pvz2_engine_save_profile();
        }
        if (completion) {
            completion(processed, profile != NULL && processed > 0);
        }
        return;
    }

    void *(*fnGetTypeMgr)(void)  = (void *(*)(void))pvz2_ptr(kVA_PlantTypeMgr_GetInstance);
    void *(*fnGetPieceMgr)(void) = (void *(*)(void))pvz2_ptr(kVA_PlantPieceMgr_GetInstance);
    void *typeMgr  = fnGetTypeMgr();
    void *pieceMgr = fnGetPieceMgr();

    void (*fnUnlock)(void *, const void *, bool) = (void (*)(void *, const void *, bool))pvz2_ptr(kVA_Profile_UnlockPlant);
    void (*fnSetStar)(void *, const void *, int32_t, bool, bool) = (void (*)(void *, const void *, int32_t, bool, bool))pvz2_ptr(kVA_Profile_SetPlantStarLevel);
    void (*fnSetPieces)(void *, const void *, int32_t, bool, bool, bool, bool) = (void (*)(void *, const void *, int32_t, bool, bool, bool, bool))pvz2_ptr(kVA_Profile_SetPlantPieces);
    void (*fnSetAvatar)(void *, const void *, int32_t, int32_t, bool, bool) = (void (*)(void *, const void *, int32_t, int32_t, bool, bool))pvz2_ptr(kVA_Profile_SetAvatarPieces);

    // 每帧最多处理 4 株植物，避免连续同步 saveCurrentProfile 阻塞主线程
    const NSUInteger kChunk = 4;
    NSUInteger end = MIN(names.count, idx + kChunk);
    for (NSUInteger i = idx; i < end; i++) {
        NSString *name = names[i];
        PvZ2StdString s;
        pvz2_stdstr_init(&s, name.UTF8String);

        if (pvz2_lookup_map_id(typeMgr, &s) >= 0) {
            switch (op) {
                case PvZ2PlantBatchOpUnlockAll:
                    fnUnlock(profile, &s, true);
                    processed++;
                    break;
                case PvZ2PlantBatchOpMaxLevel5:
                    fnUnlock(profile, &s, true);
                    fnSetStar(profile, &s, 5, false, true);
                    processed++;
                    break;
                case PvZ2PlantBatchOpMaxPieces:
                    if (pvz2_lookup_map_id(pieceMgr, &s) >= 0) {
                        fnSetPieces(profile, &s, paramCount, true, true, true, true);
                        processed++;
                    }
                    break;
                case PvZ2PlantBatchOpMaxAvatarPieces:
                    fnSetAvatar(profile, &s, 0, paramCount, true, true);
                    processed++;
                    break;
            }
        }
        pvz2_stdstr_destroy(&s);
    }

    if (progress) {
        progress((int32_t)end, (int32_t)names.count);
    }

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(25 * NSEC_PER_MSEC)),
                   dispatch_get_main_queue(), ^{
        pvz2_run_plant_batch_step(names, end, processed, op, paramCount, progress, completion);
    });
}

void pvz2_engine_run_plant_batch(PvZ2PlantBatchOp op,
                                 int32_t paramCount,
                                 void (^ _Nullable progress)(int32_t done, int32_t total),
                                 void (^ _Nullable completion)(int32_t processed, BOOL ok)) {
    if (gPlantBatchRunning) {
        if (completion) completion(0, NO);
        return;
    }
    if (!pvz2_get_active_profile()) {
        if (completion) completion(0, NO);
        return;
    }
    NSArray<NSString *> *names = pvz2_collect_safe_plant_names();
    if (names.count == 0) {
        if (completion) completion(0, NO);
        return;
    }
    if (paramCount < 0) paramCount = 0;
    if (paramCount > 99999) paramCount = 99999;

    gPlantBatchRunning = YES;
    pvz2_run_plant_batch_step(names, 0, 0, op, paramCount, progress, completion);
}

BOOL pvz2_engine_upgrade_single_plant(NSString *plantName, int32_t starLevel, int32_t pieceCount, int32_t avatarPieces) {
    void *profile = pvz2_get_active_profile();
    if (!profile || plantName.length == 0) return NO;

    void *(*fnGetTypeMgr)(void)  = (void *(*)(void))pvz2_ptr(kVA_PlantTypeMgr_GetInstance);
    void *(*fnGetPieceMgr)(void) = (void *(*)(void))pvz2_ptr(kVA_PlantPieceMgr_GetInstance);

    PvZ2StdString s;
    pvz2_stdstr_init(&s, plantName.UTF8String);

    if (pvz2_lookup_map_id(fnGetTypeMgr(), &s) < 0) {
        pvz2_stdstr_destroy(&s);
        return NO;
    }

    void (*fnUnlock)(void *, const void *, bool) = (void (*)(void *, const void *, bool))pvz2_ptr(kVA_Profile_UnlockPlant);
    fnUnlock(profile, &s, true);

    if (starLevel >= 1 && starLevel <= 5) {
        void (*fnSetStar)(void *, const void *, int32_t, bool, bool) = (void (*)(void *, const void *, int32_t, bool, bool))pvz2_ptr(kVA_Profile_SetPlantStarLevel);
        fnSetStar(profile, &s, starLevel, false, true);
    }
    if (pieceCount > 0 && pvz2_lookup_map_id(fnGetPieceMgr(), &s) >= 0) {
        void (*fnSetPieces)(void *, const void *, int32_t, bool, bool, bool, bool) =
            (void (*)(void *, const void *, int32_t, bool, bool, bool, bool))pvz2_ptr(kVA_Profile_SetPlantPieces);
        fnSetPieces(profile, &s, pieceCount, true, true, true, true);
    }
    if (avatarPieces > 0) {
        void (*fnSetAvatar)(void *, const void *, int32_t, int32_t, bool, bool) =
            (void (*)(void *, const void *, int32_t, int32_t, bool, bool))pvz2_ptr(kVA_Profile_SetAvatarPieces);
        fnSetAvatar(profile, &s, 0, avatarPieces, true, true);
    }

    pvz2_stdstr_destroy(&s);
    pvz2_engine_save_profile();
    return YES;
}

#pragma mark - 战令 / 通行证 / 月卡特权

PvZ2PassStatus pvz2_engine_get_battle_order_status(void) {
    PvZ2PassStatus st = {0};
    uint8_t *mgr = pvz2_get_battle_order_mgr();
    if (!mgr) return st;
    st.available     = YES;
    st.level         = *(const int32_t *)(mgr + 0x19c);
    st.exp           = *(const int32_t *)(mgr + 0x1a0);
    st.points        = *(const int32_t *)(mgr + 0x1a4);
    st.isPrivilege   = *(const int32_t *)(mgr + 0x1a8);
    st.seckillGem    = *(const int32_t *)(mgr + 0x280);
    st.privilegeRank = *(const int32_t *)(mgr + 0x284);
    return st;
}

BOOL pvz2_engine_set_battle_order_level(int32_t level) {
    uint8_t *mgr = pvz2_get_battle_order_mgr();
    if (!mgr) return NO;
    if (level < 0) level = 0;
    if (level > 999) level = 999;
    *(int32_t *)(mgr + 0x19c) = level;
    *(int32_t *)(mgr + 0x1a0) = level * 100;
    return YES;
}

BOOL pvz2_engine_set_battle_order_privilege(BOOL enabled) {
    uint8_t *mgr = pvz2_get_battle_order_mgr();
    if (!mgr) return NO;
    *(int32_t *)(mgr + 0x1a8) = enabled ? 1 : 0;
    *(int32_t *)(mgr + 0x284) = enabled ? 2 : 0;
    if (enabled) {
        *(int32_t *)(mgr + 0x280) = 0;
    }
    return YES;
}

BOOL pvz2_engine_max_battle_order(void) {
    uint8_t *mgr = pvz2_get_battle_order_mgr();
    if (!mgr) return NO;
    *(int32_t *)(mgr + 0x19c) = 100;
    *(int32_t *)(mgr + 0x1a0) = 999999;
    *(int32_t *)(mgr + 0x1a4) = 99999;
    *(int32_t *)(mgr + 0x1a8) = 1;
    *(int32_t *)(mgr + 0x228) = 100;
    *(int32_t *)(mgr + 0x280) = 0;
    *(int32_t *)(mgr + 0x284) = 2;
    return YES;
}

PvZ2PassStatus pvz2_engine_get_pvp_pass_status(void) {
    PvZ2PassStatus st = {0};
    uint8_t *mgr = pvz2_get_pvp_pass_mgr();
    if (!mgr) return st;
    st.available   = YES;
    st.level       = *(const int32_t *)(mgr + 0x194);
    st.exp         = *(const int32_t *)(mgr + 0x198);
    st.points      = *(const int32_t *)(mgr + 0x19c);
    st.isPrivilege = *(const int32_t *)(mgr + 0x1a0);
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
    void *profile = pvz2_get_active_profile_fast();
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

#pragma mark - 货币、稀缺资源与万能发奖

BOOL pvz2_engine_has_profile(void) {
    return pvz2_get_active_profile_fast() != NULL;
}

int32_t pvz2_engine_get_coins(void) {
    void *profile = pvz2_get_active_profile_fast();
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
    void *profile = pvz2_get_active_profile_fast();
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

BOOL pvz2_engine_add_stars(int32_t delta) {
    void *profile = pvz2_get_active_profile();
    if (!profile) return NO;
    void (*fnAddStars)(void *, int32_t) = (void (*)(void *, int32_t))pvz2_ptr(kVA_Profile_AddStars);
    fnAddStars(profile, delta);
    pvz2_engine_save_profile();
    return YES;
}

int32_t pvz2_engine_add_all_world_keys(int32_t count) {
    void *profile = pvz2_get_active_profile();
    if (!profile || count <= 0) return 0;

    static const char *kWorldKeys[] = {
        "egypt", "pirate", "cowboy", "kongfu", "future",
        "dark", "beach", "iceage", "lostcity", "skycity",
        "eighties", "dino", "modern", "steam", "renaissance",
        "heian", "fairy", "worldkey"
    };
    void (*fnAddKeys)(void *, const void *, int32_t) = (void (*)(void *, const void *, int32_t))pvz2_ptr(kVA_Profile_AddKeys);
    int32_t total = 0;
    for (size_t i = 0; i < sizeof(kWorldKeys) / sizeof(kWorldKeys[0]); i++) {
        PvZ2StdString s;
        pvz2_stdstr_init(&s, kWorldKeys[i]);
        fnAddKeys(profile, &s, count);
        pvz2_stdstr_destroy(&s);
        total++;
    }
    pvz2_engine_save_profile();
    return total;
}

int32_t pvz2_engine_unlock_all_powerups(void) {
    void *profile = pvz2_get_active_profile();
    if (!profile) return 0;

    static const char *kPowerups[] = {
        "pinch", "flick", "zap", "snowball", "flamethrower",
        "tacticalcuke", "powerup_pinch", "powerup_flick", "powerup_zap", "powerup_snowball"
    };
    void (*fnUnlockPowerup)(void *, const void *, bool) = (void (*)(void *, const void *, bool))pvz2_ptr(kVA_Profile_SetPowerupUnlock);
    int32_t total = 0;
    for (size_t i = 0; i < sizeof(kPowerups) / sizeof(kPowerups[0]); i++) {
        PvZ2StdString s;
        pvz2_stdstr_init(&s, kPowerups[i]);
        fnUnlockPowerup(profile, &s, true);
        pvz2_stdstr_destroy(&s);
        total++;
    }
    pvz2_engine_save_profile();
    return total;
}

BOOL pvz2_engine_add_reward(NSString *typeName, NSString *itemName, int32_t count) {
    void *profile = pvz2_get_active_profile();
    if (!profile || typeName.length == 0 || count <= 0) return NO;

    PvZ2StdString sType, sItem;
    pvz2_stdstr_init(&sType, typeName.UTF8String);
    pvz2_stdstr_init(&sItem, itemName.length ? itemName.UTF8String : "");

    void (*fnAddReward)(void *, const void *, const void *, int32_t, int32_t) =
        (void (*)(void *, const void *, const void *, int32_t, int32_t))pvz2_ptr(kVA_Profile_AddRewardByType);
    fnAddReward(profile, &sType, &sItem, count, 0);

    pvz2_stdstr_destroy(&sType);
    pvz2_stdstr_destroy(&sItem);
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
    void *profile = pvz2_get_active_profile();
    if (!profile) return NO;
    // 解锁全关卡前顺便推进主线教程完成态，避免世界地图引导手指错位卡死
    int32_t *pState = (int32_t *)((uint8_t *)profile + 0x4e0);
    if (*pState < 18) *pState = 18;
    *(int32_t *)((uint8_t *)profile + 0x48) = 0;

    void (*fnUnlock)(void) = (void (*)(void))pvz2_ptr(kVA_RC_UnlockAllLevels);
    fnUnlock();
    pvz2_engine_save_profile();
    return YES;
}

#pragma mark - 本地存档 (pp.dat) 一键备份与还原

static NSString * _Nullable pvz2_find_ppdat_path(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *home = NSHomeDirectory();
    NSArray<NSString *> *candidates = @[
        [home stringByAppendingPathComponent:@"Library/Application Support/No_Backup/pp.dat"],
        [home stringByAppendingPathComponent:@"Documents/No_Backup/pp.dat"],
        [home stringByAppendingPathComponent:@"Documents/pp.dat"],
        [home stringByAppendingPathComponent:@"Library/Caches/pp.dat"],
    ];
    for (NSString *p in candidates) {
        if ([fm fileExistsAtPath:p]) return p;
    }
    NSArray<NSString *> *roots = @[
        [home stringByAppendingPathComponent:@"Library/Application Support"],
        [home stringByAppendingPathComponent:@"Documents"],
    ];
    for (NSString *root in roots) {
        NSDirectoryEnumerator *en = [fm enumeratorAtPath:root];
        NSString *rel = nil;
        while ((rel = [en nextObject])) {
            if ([[rel lastPathComponent] isEqualToString:@"pp.dat"]) {
                return [root stringByAppendingPathComponent:rel];
            }
        }
    }
    return nil;
}

static NSString *pvz2_backup_file_path(void) {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject ?: NSTemporaryDirectory();
    return [docs stringByAppendingPathComponent:@"PvZ2Mod_pp_backup.dat"];
}

NSString *pvz2_engine_get_backup_summary(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *bak = pvz2_backup_file_path();
    if (![fm fileExistsAtPath:bak]) {
        return @"尚未创建本地存档备份";
    }
    NSDictionary *attr = [fm attributesOfItemAtPath:bak error:nil];
    unsigned long long sz = [attr fileSize];
    NSDate *mtime = [attr fileModificationDate];
    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.dateFormat = @"MM-dd HH:mm:ss";
    return [NSString stringWithFormat:@"已有备份：%@ (%.1f KB)", mtime ? [df stringFromDate:mtime] : @"未知", (double)sz / 1024.0];
}

BOOL pvz2_engine_backup_save(NSString * _Nullable * _Nullable outMsg) {
    pvz2_engine_save_profile();
    NSString *src = pvz2_find_ppdat_path();
    if (!src) {
        if (outMsg) *outMsg = @"未找到 pp.dat 存档文件";
        return NO;
    }
    NSString *dst = pvz2_backup_file_path();
    NSFileManager *fm = [NSFileManager defaultManager];
    NSError *err = nil;
    if ([fm fileExistsAtPath:dst]) {
        [fm removeItemAtPath:dst error:nil];
    }
    BOOL ok = [fm copyItemAtPath:src toPath:dst error:&err];
    if (outMsg) {
        *outMsg = ok ? @"已将 pp.dat 备份至 Documents/PvZ2Mod_pp_backup.dat" : (err.localizedDescription ?: @"备份失败");
    }
    return ok;
}

BOOL pvz2_engine_restore_save(NSString * _Nullable * _Nullable outMsg) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *bak = pvz2_backup_file_path();
    if (![fm fileExistsAtPath:bak]) {
        if (outMsg) *outMsg = @"没有找到可还原的备份文件";
        return NO;
    }
    NSString *dst = pvz2_find_ppdat_path();
    if (!dst) {
        dst = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/No_Backup/pp.dat"];
    }
    NSError *err = nil;
    if ([fm fileExistsAtPath:dst]) {
        [fm removeItemAtPath:dst error:nil];
    }
    BOOL ok = [fm copyItemAtPath:bak toPath:dst error:&err];
    if (outMsg) {
        *outMsg = ok ? @"存档已还原！请彻底划掉重启游戏加载旧存档" : (err.localizedDescription ?: @"还原失败");
    }
    return ok;
}

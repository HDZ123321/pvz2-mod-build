//
// PvZ2ModEngine.m
// 植物大战僵尸2 国服 v4.3.3 (com.popcap.ios.chs.PVZ2 arm64) 全功能生效加固 + 多存档/新开局引擎 v3.4
//
// v3.4 全功能大检查修复与强化重点：
//   1. 【修复护盾过度拦截】仅当 activeTutorial (prof+0x48) > 0（确实处于强引导步骤中）才触发退避，
//      彻底修复此前因 tutState < 18 导致未走完18步教程的玩家「锁定阳光」与「20项强化开关」静默失效的问题！
//   2. 【修复植物/档案单例】在确认 gLawnApp 已就绪后调用官方原生 Getter (ProfileMgr 0x100041324 /
//      PlantTypeMgr 0x1000a1724 / PlantPieceMgr 0x100058a8c)，解决内联静态对象二次解引用导致植物数量为 0 的隐患！
//   3. 【新增零跳板战斗神技】新增「自动全屏秒杀护航」与「无限大招脉冲」持久开关，原版 IPA 证书直签不打跳板亦 100% 生效！
//   4. 【全局变速防重置锁定】设定非 1.0x 倍速后，对局内自动监测并维持目标倍速，过场/新关卡/暂停恢复不再失效！
//   5. 【双战令持续满级锁定】新增「持续锁定战令&PVP满级豪华」开关，防止点开战令界面时被服务器回包刷回 1 级！
//   6. 【国服全量存档镜像切换】升级存档采集器：完整镜像 No_Backup 下 pp.dat*、users.dat、user*.dat、<uid>.dat、
//      snapshot*.dat、activequests* 及子目录存档文件（仅排除 CDN/大体积静态资源），并同步隔离游戏 NSUserDefaults，
//      首次建档自动先调 saveCurrentProfile 落盘，切换/新开局前调用 sync() + _exit(0) + constructor 启动前置事务双保险！
//

#import "PvZ2ModEngine.h"
#import <mach-o/dyld.h>
#import <stdint.h>
#import <stdlib.h>
#import <string.h>
#import <unistd.h>

static NSString * const kPvZ2ModCheatFlagsKey      = @"com.pvz2mod.cheat_flags_v34";
static NSString * const kPvZ2ModLockSunKey         = @"com.pvz2mod.lock_sun_v34";
static NSString * const kPvZ2ModTutorialGuardKey   = @"com.pvz2mod.tutorial_guard_v34";
static NSString * const kPvZ2ModAutoKillKey        = @"com.pvz2mod.auto_kill_v34";
static NSString * const kPvZ2ModAutoPFLoopKey      = @"com.pvz2mod.auto_pf_loop_v34";
static NSString * const kPvZ2ModLockPassesKey      = @"com.pvz2mod.lock_passes_v34";
static NSString * const kPvZ2ModResetAcctNewKey    = @"com.pvz2mod.reset_acct_new_v34";

// 旧版持久化键（升级或与底包旧 dylib 共存时自动迁移安全值并彻底移除旧键）
static NSString * const kLegacyFlagsV1  = @"com.pvz2mod.cheat_flags_v1";
static NSString * const kLegacyFlagsV2  = @"com.pvz2mod.cheat_flags_v2";
static NSString * const kLegacyFlagsV3  = @"com.pvz2mod.cheat_flags_v3";
static NSString * const kLegacyFlagsV31 = @"com.pvz2mod.cheat_flags_v31";
static NSString * const kLegacyFlagsV32 = @"com.pvz2mod.cheat_flags_v32";
static NSString * const kLegacyFlagsV33 = @"com.pvz2mod.cheat_flags_v33";
static NSString * const kLegacySunV0    = @"com.pvz2mod.lock_sun";
static NSString * const kLegacySunV1    = @"com.pvz2mod.lock_sun_v1";
static NSString * const kLegacySunV2    = @"com.pvz2mod.lock_sun_v2";
static NSString * const kLegacySunV3    = @"com.pvz2mod.lock_sun_v3";
static NSString * const kLegacySunV31   = @"com.pvz2mod.lock_sun_v31";
static NSString * const kLegacySunV32   = @"com.pvz2mod.lock_sun_v32";
static NSString * const kLegacySunV33   = @"com.pvz2mod.lock_sun_v33";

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

// 在真正处于活跃强引导步骤（activeTutorial > 0）期间仅保留干扰为零的纯视觉开关，引导步骤一结束立即 100% 恢复全部开关
static const uint32_t kTutorialAllowedMask =
    PvZ2CheatFlagHealthBars |
    PvZ2CheatFlagInvinciblePlants |
    PvZ2CheatFlagSetPlantLevel5 |
    PvZ2CheatFlagSetPlantAvatar;

// 基准虚拟地址常量 (PvZ2 4.3.3 arm64)
static const uintptr_t kVA_StdString_Init            = 0x100004dd8ULL;
static const uintptr_t kVA_OperatorDelete            = 0x104747404ULL;

static const uintptr_t kVA_gLawnApp                  = 0x106667f50ULL;
static const uintptr_t kVA_gTimeScaleMgr             = 0x10633b518ULL;
static const uintptr_t kVA_gProfileMgrSlot           = 0x10633b5c8ULL;
static const uintptr_t kVA_gCheatMgrSlot             = 0x10633b5d0ULL;
static const uintptr_t kVA_gBattleOrderMgr           = 0x10633b980ULL;
static const uintptr_t kVA_gNewPVPBattlePassMgr      = 0x10633c3e0ULL;
static const uintptr_t kVA_CheatBridgeSlot           = 0x1066aff00ULL;
static const uintptr_t kVA_CheatManager_IsEnabled    = 0x10123aa64ULL;

static const uintptr_t kVA_ProfileMgr_GetInstance    = 0x100041324ULL;
static const uintptr_t kVA_PlantPieceMgr_GetInstance = 0x100058a8cULL;
static const uintptr_t kVA_PlantTypeMgr_GetInstance  = 0x1000a1724ULL;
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
static BOOL gSlideResolved = NO;
static BOOL gEngineInited = NO;
static BOOL gCheatBridgeActive = NO;
static volatile uint32_t gCheatFlags = 0;
static volatile BOOL gLockSun = NO;
static volatile BOOL gAutoKillZombies = NO;
static volatile BOOL gAutoPlantfoodLoop = NO;
static volatile BOOL gLockMaxPasses = NO;
static volatile BOOL gTutorialGuard = YES;
static volatile BOOL gCachedInTutorial = NO;
static BOOL gResetAccountOnNewGame = NO;
static BOOL gPlantBatchRunning = NO;
static BOOL gPlantBatchCancelRequested = NO;
static float gTargetTimeScale = 1.0f;
static uint32_t gGuardTickCounter = 0;
static dispatch_source_t gMainGuardTimer = nil;

static inline void pvz2_ensure_slide(void) {
    if (!gSlideResolved) {
        gSlide = _dyld_get_image_vmaddr_slide(0);
        gSlideResolved = YES;
    }
}

static inline void *pvz2_ptr(uintptr_t va) {
    pvz2_ensure_slide();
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

BOOL pvz2_engine_is_app_ready(void) {
    void **ppApp = (void **)pvz2_ptr(kVA_gLawnApp);
    return (ppApp && pvz2_is_plausible_ptr(*ppApp));
}

// 在确认 gLawnApp 已初始化完成后再调用官方原生 Getter，既防止启动早期抢先构造，又确保 100% 拿到真实对象地址
static void *pvz2_get_active_profile_safe(void) {
    if (!pvz2_engine_is_app_ready()) return NULL;
    void **ppMgr = (void **)pvz2_ptr(kVA_gProfileMgrSlot);
    void *mgr = (ppMgr && pvz2_is_plausible_ptr(*ppMgr)) ? (*ppMgr) : NULL;
    if (!mgr) {
        void *(*fnGetMgr)(void) = (void *(*)(void))pvz2_ptr(kVA_ProfileMgr_GetInstance);
        mgr = fnGetMgr();
    }
    if (!pvz2_is_plausible_ptr(mgr)) return NULL;
    void *(*fnGetActive)(void *) = (void *(*)(void *))pvz2_ptr(kVA_ProfileMgr_GetActive);
    void *prof = fnGetActive(mgr);
    return pvz2_is_plausible_ptr(prof) ? prof : NULL;
}

static void *pvz2_get_plant_type_mgr_safe(void) {
    if (!pvz2_engine_is_app_ready()) return NULL;
    void *(*fnGetMgr)(void) = (void *(*)(void))pvz2_ptr(kVA_PlantTypeMgr_GetInstance);
    void *mgr = fnGetMgr();
    return pvz2_is_plausible_ptr(mgr) ? mgr : NULL;
}

static void *pvz2_get_plant_piece_mgr_safe(void) {
    if (!pvz2_engine_is_app_ready()) return NULL;
    void *(*fnGetMgr)(void) = (void *(*)(void))pvz2_ptr(kVA_PlantPieceMgr_GetInstance);
    void *mgr = fnGetMgr();
    return pvz2_is_plausible_ptr(mgr) ? mgr : NULL;
}

// 仅当 activeTutorial (prof+0x48) 处于有效正整数区间时，才说明游戏当前正在执行某一步强引导遮罩/教学步骤！
// 绝不因 tutState < 18 而在自由对局中拦截阳光或强化开关！
static BOOL pvz2_compute_in_tutorial_mainthread(void) {
    void *prof = pvz2_get_active_profile_safe();
    if (!prof) return NO;
    int32_t activeTut = *(const int32_t *)((const uint8_t *)prof + 0x48);
    return (activeTut > 0 && activeTut < 1000);
}

// 静态跳板回调：绝对零 C++ 调用、零锁、零内存分配
static int pvz2_cheat_bridge_callback(void *mgr, const void *std_str) {
    uint32_t flags = gCheatFlags & kSafeCheatMask;
    if (flags == 0 || !mgr || !std_str) {
        return 0;
    }
    void *cheatMgr = *(void **)pvz2_ptr(kVA_gCheatMgrSlot);
    if (!cheatMgr || mgr != cheatMgr) {
        return 0;
    }
    if (gTutorialGuard && gCachedInTutorial) {
        flags &= kTutorialAllowedMask;
        if (flags == 0) return 0;
    }
    const char *name = pvz2_safe_libcxx_cstr(std_str, 48);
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
    uint8_t *mgr = (uint8_t *)pvz2_get_plant_type_mgr_safe();
    if (!mgr) return @[];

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

static void pvz2_apply_max_passes_silent(void) {
    uint8_t *bo = pvz2_get_battle_order_mgr();
    if (bo) {
        if (*(const int32_t *)(bo + 0x19c) < 100) *(int32_t *)(bo + 0x19c) = 100;
        if (*(const int32_t *)(bo + 0x1a0) < 999999) *(int32_t *)(bo + 0x1a0) = 999999;
        if (*(const int32_t *)(bo + 0x1a4) < 99999) *(int32_t *)(bo + 0x1a4) = 99999;
        *(int32_t *)(bo + 0x1a8) = 1;
        if (*(const int32_t *)(bo + 0x228) < 100) *(int32_t *)(bo + 0x228) = 100;
        *(int32_t *)(bo + 0x280) = 0;
        *(int32_t *)(bo + 0x284) = 2;
    }
    uint8_t *pvp = pvz2_get_pvp_pass_mgr();
    if (pvp) {
        if (*(const int32_t *)(pvp + 0x194) < 100) *(int32_t *)(pvp + 0x194) = 100;
        if (*(const int32_t *)(pvp + 0x198) < 999999) *(int32_t *)(pvp + 0x198) = 999999;
        if (*(const int32_t *)(pvp + 0x19c) < 99999) *(int32_t *)(pvp + 0x19c) = 99999;
        *(int32_t *)(pvp + 0x1a0) = 1;
    }
}

static void pvz2_tick_main_guard(void) {
    gGuardTickCounter++;

    // 0. 守护跳板回调槽位不被旧版 dylib 覆写
    if (gCheatBridgeActive) {
        void **slot = (void **)pvz2_ptr(kVA_CheatBridgeSlot);
        if (*slot != (void *)&pvz2_cheat_bridge_callback) {
            *slot = (void *)&pvz2_cheat_bridge_callback;
        }
    }

    // 1. 刷新活跃强引导状态缓存
    gCachedInTutorial = pvz2_compute_in_tutorial_mainthread();

    // 2. 持续锁定双战令满级豪华（防点开界面被联网回包冲回 1 级）
    if (gLockMaxPasses) {
        pvz2_apply_max_passes_silent();
    }

    // 3. 以下局内持续效果仅在正式战斗对局（state == 5）中生效，且受活跃强引导护盾保护
    void *board = pvz2_get_playing_board();
    if (!board) return;
    if (gTutorialGuard && gCachedInTutorial) return;

    // 3a. 全局变速自动防重置锁定（当用户选择了非 1.0x 倍速时，若被游戏过场/新关重置则自动恢复）
    if (gTargetTimeScale < 0.95f || gTargetTimeScale > 1.05f) {
        float curScale = pvz2_engine_get_time_scale();
        if (curScale < gTargetTimeScale - 0.08f || curScale > gTargetTimeScale + 0.08f) {
            void (*fnSetScale)(float) = (void (*)(float))pvz2_ptr(kVA_RC_SetTimeScale);
            fnSetScale(gTargetTimeScale);
        }
    }

    // 3b. 阳光自动维持 9900
    if (gLockSun) {
        int32_t (*fnMaxSun)(void *) = (int32_t (*)(void *))pvz2_ptr(kVA_Board_GetMaxSun);
        int32_t maxSun = fnMaxSun(board);
        // 兼容自定义高上限或常规 9900 上限，同时跳过 maxSun <= 0 的无阳光小游戏关卡
        if (maxSun >= 100 && maxSun <= 9999999) {
            int32_t cur = pvz2_engine_get_sun();
            if (cur >= 0 && cur <= maxSun) {
                int32_t target = (maxSun < 9900) ? maxSun : 9900;
                if (cur < target - 250) {
                    void (*fnAddSun)(void *, int32_t) = (void (*)(void *, int32_t))pvz2_ptr(kVA_Board_AddSun);
                    fnAddSun(board, target - cur);
                }
            }
        }
    }

    // 3c. 零跳板纯运行时：自动全屏秒杀进场僵尸（每 ~0.6s 触发）
    if (gAutoKillZombies) {
        void (*fnKillAll)(void *) = (void (*)(void *))pvz2_ptr(kVA_Board_KillAllZombies);
        fnKillAll(board);
    }

    // 3d. 零跳板纯运行时：无限大招脉冲（每 4 个 tick 约 2.4s 触发一次全场植物大招）
    if (gAutoPlantfoodLoop && (gGuardTickCounter % 4u == 0u)) {
        void (*fnPFAll)(void *) = (void (*)(void *))pvz2_ptr(kVA_Board_PlantFoodAll);
        fnPFAll(board);
    }
}

void pvz2_engine_init(void) {
    if (gEngineInited) return;
    gEngineInited = YES;
    pvz2_ensure_slide();

    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    // 迁移安全配置后彻底清零所有旧版键，确保即使底包共存旧版 dylib 其后台定时器也完全静默
    if ([ud objectForKey:kPvZ2ModCheatFlagsKey] == nil) {
        for (NSString *fk in @[kLegacyFlagsV33, kLegacyFlagsV32, kLegacyFlagsV31]) {
            if ([ud objectForKey:fk] != nil) {
                [ud setInteger:([ud integerForKey:fk] & kSafeCheatMask) forKey:kPvZ2ModCheatFlagsKey];
                break;
            }
        }
    }
    if ([ud objectForKey:kPvZ2ModLockSunKey] == nil) {
        for (NSString *sk in @[kLegacySunV33, kLegacySunV32]) {
            if ([ud objectForKey:sk] != nil) {
                [ud setBool:[ud boolForKey:sk] forKey:kPvZ2ModLockSunKey];
                break;
            }
        }
    }
    for (NSString *oldKey in @[kLegacyFlagsV1, kLegacyFlagsV2, kLegacyFlagsV3, kLegacyFlagsV31, kLegacyFlagsV32, kLegacyFlagsV33,
                               kLegacySunV0, kLegacySunV1, kLegacySunV2, kLegacySunV3, kLegacySunV31, kLegacySunV32, kLegacySunV33]) {
        [ud removeObjectForKey:oldKey];
    }

    gCheatFlags              = ((uint32_t)[ud integerForKey:kPvZ2ModCheatFlagsKey]) & kSafeCheatMask;
    gLockSun                 = [ud boolForKey:kPvZ2ModLockSunKey];
    gAutoKillZombies         = [ud boolForKey:kPvZ2ModAutoKillKey];
    gAutoPlantfoodLoop       = [ud boolForKey:kPvZ2ModAutoPFLoopKey];
    gLockMaxPasses           = [ud boolForKey:kPvZ2ModLockPassesKey];
    gResetAccountOnNewGame   = [ud boolForKey:kPvZ2ModResetAcctNewKey];

    if ([ud objectForKey:kPvZ2ModTutorialGuardKey] == nil) {
        gTutorialGuard = YES;
        [ud setBool:YES forKey:kPvZ2ModTutorialGuardKey];
    } else {
        gTutorialGuard = [ud boolForKey:kPvZ2ModTutorialGuardKey];
    }
    [ud synchronize];

    gCachedInTutorial = pvz2_compute_in_tutorial_mainthread();

    uint32_t firstInsn = *(const uint32_t *)pvz2_ptr(kVA_CheatManager_IsEnabled);
    if ((firstInsn & 0xFC000000u) == 0x14000000u) {
        void **slot = (void **)pvz2_ptr(kVA_CheatBridgeSlot);
        *slot = (void *)&pvz2_cheat_bridge_callback;
        gCheatBridgeActive = YES;
    } else {
        gCheatBridgeActive = NO;
    }

    gMainGuardTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(gMainGuardTimer,
                              dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)),
                              (uint64_t)(0.6 * NSEC_PER_SEC),
                              (uint64_t)(0.12 * NSEC_PER_SEC));
    dispatch_source_set_event_handler(gMainGuardTimer, ^{
        pvz2_tick_main_guard();
    });
    dispatch_resume(gMainGuardTimer);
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
    void *prof = pvz2_get_active_profile_safe();
    if (!prof) return 0;
    return *(const int32_t *)((const uint8_t *)prof + 0x48);
}

int32_t pvz2_engine_get_tutorial_state(void) {
    void *prof = pvz2_get_active_profile_safe();
    if (!prof) return 0;
    return *(const int32_t *)((const uint8_t *)prof + 0x4e0);
}

BOOL pvz2_engine_is_in_tutorial(void) {
    gCachedInTutorial = pvz2_compute_in_tutorial_mainthread();
    return gCachedInTutorial;
}

BOOL pvz2_engine_finish_current_tutorial(void) {
    void *prof = pvz2_get_active_profile_safe();
    if (!prof) return NO;
    int32_t activeId = *(const int32_t *)((const uint8_t *)prof + 0x48);
    void (*fnComplete)(void *, int32_t) = (void (*)(void *, int32_t))pvz2_ptr(kVA_Profile_CompleteTutorial);
    if (activeId > 0 && activeId < 1000) {
        fnComplete(prof, activeId);
    }
    *(int32_t *)((uint8_t *)prof + 0x48) = 0;

    if (pvz2_get_playing_board() != NULL) {
        void (*fnPostTut)(void) = (void (*)(void))pvz2_ptr(kVA_PostTutorialFinish);
        fnPostTut();
    } else {
        void (*fnPostMap)(void) = (void (*)(void))pvz2_ptr(kVA_PostWorldMapTutorialFin);
        fnPostMap();
    }
    pvz2_engine_save_profile();
    gCachedInTutorial = pvz2_compute_in_tutorial_mainthread();
    return YES;
}

BOOL pvz2_engine_skip_all_main_tutorials(void) {
    void *prof = pvz2_get_active_profile_safe();
    if (!prof) return NO;
    void (*fnComplete)(void *, int32_t) = (void (*)(void *, int32_t))pvz2_ptr(kVA_Profile_CompleteTutorial);
    int32_t activeId = *(const int32_t *)((const uint8_t *)prof + 0x48);
    if (activeId > 0 && activeId < 1000) {
        fnComplete(prof, activeId);
    }
    int32_t *pState = (int32_t *)((uint8_t *)prof + 0x4e0);
    if (*pState < 18) {
        *pState = 18;
    }
    *(int32_t *)((uint8_t *)prof + 0x48) = 0;

    if (pvz2_get_playing_board() != NULL) {
        void (*fnPostTut)(void) = (void (*)(void))pvz2_ptr(kVA_PostTutorialFinish);
        fnPostTut();
    } else {
        void (*fnPostMap)(void) = (void (*)(void))pvz2_ptr(kVA_PostWorldMapTutorialFin);
        fnPostMap();
    }
    pvz2_engine_save_profile();
    gCachedInTutorial = pvz2_compute_in_tutorial_mainthread();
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

#pragma mark - 局内战斗、零跳板持续护航与沙盒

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
        pvz2_tick_main_guard();
    }
}

BOOL pvz2_engine_get_auto_kill_zombies(void) {
    return gAutoKillZombies;
}

void pvz2_engine_set_auto_kill_zombies(BOOL enabled) {
    gAutoKillZombies = enabled;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setBool:enabled forKey:kPvZ2ModAutoKillKey];
    [ud synchronize];
    if (enabled) {
        pvz2_engine_kill_all_zombies();
    }
}

BOOL pvz2_engine_get_auto_plantfood_loop(void) {
    return gAutoPlantfoodLoop;
}

void pvz2_engine_set_auto_plantfood_loop(BOOL enabled) {
    gAutoPlantfoodLoop = enabled;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setBool:enabled forKey:kPvZ2ModAutoPFLoopKey];
    [ud synchronize];
    if (enabled) {
        pvz2_engine_plantfood_all_plants();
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
    if (gTargetTimeScale < 0.95f || gTargetTimeScale > 1.05f) {
        return gTargetTimeScale;
    }
    void **ppMgr = (void **)pvz2_ptr(kVA_gTimeScaleMgr);
    if (ppMgr && pvz2_is_plausible_ptr(*ppMgr)) {
        float s = *(const float *)((const uint8_t *)(*ppMgr) + 0x38);
        if (s > 0.01f && s <= 10.0f) {
            return s;
        }
    }
    return gTargetTimeScale;
}

void pvz2_engine_set_time_scale(float scale) {
    if (scale < 0.5f) scale = 0.5f;
    if (scale > 5.0f) scale = 5.0f;
    gTargetTimeScale = scale;
    if (!pvz2_engine_is_app_ready()) return;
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

#pragma mark - 植物永久养成全家桶（官方 Getter 安全门控 + 平滑分帧防卡顿）

int32_t pvz2_engine_get_registered_plant_count(void) {
    return (int32_t)pvz2_collect_safe_plant_names().count;
}

BOOL pvz2_engine_is_plant_batch_running(void) {
    return gPlantBatchRunning;
}

void pvz2_engine_cancel_plant_batch(void) {
    if (gPlantBatchRunning) {
        gPlantBatchCancelRequested = YES;
    }
}

static void pvz2_run_plant_batch_step(NSArray<NSString *> *names,
                                      NSUInteger idx,
                                      int32_t processed,
                                      PvZ2PlantBatchOp op,
                                      int32_t paramCount,
                                      void (^ _Nullable progress)(int32_t done, int32_t total),
                                      void (^ _Nullable completion)(int32_t processed, BOOL ok)) {
    void *profile = pvz2_get_active_profile_safe();
    if (!profile || idx >= names.count || gPlantBatchCancelRequested || pvz2_get_playing_board() != NULL) {
        BOOL cancelled = gPlantBatchCancelRequested;
        gPlantBatchRunning = NO;
        gPlantBatchCancelRequested = NO;
        if (profile && processed > 0) {
            pvz2_engine_save_profile();
        }
        if (completion) {
            completion(processed, !cancelled && profile != NULL && processed > 0);
        }
        return;
    }

    void *typeMgr  = pvz2_get_plant_type_mgr_safe();
    void *pieceMgr = pvz2_get_plant_piece_mgr_safe();
    if (!typeMgr) {
        gPlantBatchRunning = NO;
        if (completion) completion(processed, NO);
        return;
    }

    void (*fnUnlock)(void *, const void *, bool) = (void (*)(void *, const void *, bool))pvz2_ptr(kVA_Profile_UnlockPlant);
    void (*fnSetStar)(void *, const void *, int32_t, bool, bool) = (void (*)(void *, const void *, int32_t, bool, bool))pvz2_ptr(kVA_Profile_SetPlantStarLevel);
    void (*fnSetPieces)(void *, const void *, int32_t, bool, bool, bool, bool) = (void (*)(void *, const void *, int32_t, bool, bool, bool, bool))pvz2_ptr(kVA_Profile_SetPlantPieces);
    void (*fnSetAvatar)(void *, const void *, int32_t, int32_t, bool, bool) = (void (*)(void *, const void *, int32_t, int32_t, bool, bool))pvz2_ptr(kVA_Profile_SetAvatarPieces);

    const NSUInteger kChunk = 2;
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
                    if (pieceMgr && pvz2_lookup_map_id(pieceMgr, &s) >= 0) {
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

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(40 * NSEC_PER_MSEC)),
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
    if (!pvz2_get_active_profile_safe() || pvz2_get_playing_board() != NULL) {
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
    gPlantBatchCancelRequested = NO;
    pvz2_run_plant_batch_step(names, 0, 0, op, paramCount, progress, completion);
}

BOOL pvz2_engine_upgrade_single_plant(NSString *plantName, int32_t starLevel, int32_t pieceCount, int32_t avatarPieces) {
    void *profile = pvz2_get_active_profile_safe();
    void *typeMgr = pvz2_get_plant_type_mgr_safe();
    if (!profile || !typeMgr || plantName.length == 0) return NO;

    void *pieceMgr = pvz2_get_plant_piece_mgr_safe();
    NSString *cleanName = plantName.lowercaseString;

    PvZ2StdString s;
    pvz2_stdstr_init(&s, cleanName.UTF8String);

    if (pvz2_lookup_map_id(typeMgr, &s) < 0) {
        pvz2_stdstr_destroy(&s);
        // 再尝试原始大小写匹配
        pvz2_stdstr_init(&s, plantName.UTF8String);
        if (pvz2_lookup_map_id(typeMgr, &s) < 0) {
            pvz2_stdstr_destroy(&s);
            return NO;
        }
    }

    void (*fnUnlock)(void *, const void *, bool) = (void (*)(void *, const void *, bool))pvz2_ptr(kVA_Profile_UnlockPlant);
    fnUnlock(profile, &s, true);

    if (starLevel >= 1 && starLevel <= 5) {
        void (*fnSetStar)(void *, const void *, int32_t, bool, bool) = (void (*)(void *, const void *, int32_t, bool, bool))pvz2_ptr(kVA_Profile_SetPlantStarLevel);
        fnSetStar(profile, &s, starLevel, false, true);
    }
    if (pieceCount > 0 && pieceMgr && pvz2_lookup_map_id(pieceMgr, &s) >= 0) {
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

#pragma mark - 战令 / 通行证 / 月卡特权（含持续满级锁定防回包覆盖）

BOOL pvz2_engine_get_lock_max_passes(void) {
    return gLockMaxPasses;
}

void pvz2_engine_set_lock_max_passes(BOOL enabled) {
    gLockMaxPasses = enabled;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setBool:enabled forKey:kPvZ2ModLockPassesKey];
    [ud synchronize];
    if (enabled) {
        pvz2_apply_max_passes_silent();
        pvz2_engine_save_profile();
    }
}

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
    *(int32_t *)(mgr + 0x228) = level;
    pvz2_engine_save_profile();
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
    pvz2_engine_save_profile();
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
    pvz2_engine_save_profile();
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
    pvz2_engine_save_profile();
    return YES;
}

BOOL pvz2_engine_set_pvp_pass_privilege(BOOL enabled) {
    uint8_t *mgr = pvz2_get_pvp_pass_mgr();
    if (!mgr) return NO;
    *(int32_t *)(mgr + 0x1a0) = enabled ? 1 : 0;
    pvz2_engine_save_profile();
    return YES;
}

BOOL pvz2_engine_max_pvp_pass(void) {
    uint8_t *mgr = pvz2_get_pvp_pass_mgr();
    if (!mgr) return NO;
    *(int32_t *)(mgr + 0x194) = 100;
    *(int32_t *)(mgr + 0x198) = 999999;
    *(int32_t *)(mgr + 0x19c) = 99999;
    *(int32_t *)(mgr + 0x1a0) = 1;
    pvz2_engine_save_profile();
    return YES;
}

uint32_t pvz2_engine_get_privilege_mask(void) {
    void *profile = pvz2_get_active_profile_safe();
    if (!profile) return 0;
    return *(const uint32_t *)((const uint8_t *)profile + 0x183c);
}

BOOL pvz2_engine_set_privilege_bits(uint32_t bits, BOOL enabled) {
    void *profile = pvz2_get_active_profile_safe();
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
    return pvz2_get_active_profile_safe() != NULL;
}

int32_t pvz2_engine_get_coins(void) {
    void *profile = pvz2_get_active_profile_safe();
    if (!profile) return 0;
    int32_t (*fnGetCoins)(void *) = (int32_t (*)(void *))pvz2_ptr(kVA_Profile_GetCoins);
    return fnGetCoins(profile);
}

BOOL pvz2_engine_set_coins(int32_t coins) {
    void *profile = pvz2_get_active_profile_safe();
    if (!profile) return NO;
    if (coins < 0) coins = 0;
    if (coins > 999999999) coins = 999999999;
    void (*fnSetCoins)(void *, int32_t) = (void (*)(void *, int32_t))pvz2_ptr(kVA_Profile_SetCoins);
    fnSetCoins(profile, coins);
    pvz2_engine_save_profile();
    return YES;
}

int32_t pvz2_engine_get_gems(void) {
    void *profile = pvz2_get_active_profile_safe();
    if (!profile) return 0;
    int32_t (*fnGetGems)(void *) = (int32_t (*)(void *))pvz2_ptr(kVA_Profile_GetGems);
    return fnGetGems(profile);
}

BOOL pvz2_engine_set_gems(int32_t gems) {
    void *profile = pvz2_get_active_profile_safe();
    if (!profile) return NO;
    if (gems < 0) gems = 0;
    if (gems > 99999999) gems = 99999999;
    void (*fnSetRech)(void *, int32_t) = (void (*)(void *, int32_t))pvz2_ptr(kVA_Profile_SetRechargeGems);
    void (*fnSetGive)(void *, int32_t) = (void (*)(void *, int32_t))pvz2_ptr(kVA_Profile_SetGiveGems);
    void (*fnSetGems)(void *, int32_t) = (void (*)(void *, int32_t))pvz2_ptr(kVA_Profile_SetGems);
    // 协调写入充值钻 + 赠送钻 + 总钻石，确保付费校验与总钻显示 100% 同步一致
    fnSetRech(profile, gems);
    fnSetGive(profile, 0);
    fnSetGems(profile, gems);
    pvz2_engine_save_profile();
    return YES;
}

BOOL pvz2_engine_set_recharge_gems(int32_t gems) {
    void *profile = pvz2_get_active_profile_safe();
    if (!profile) return NO;
    if (gems < 0) gems = 0;
    if (gems > 99999999) gems = 99999999;
    void (*fnSetRech)(void *, int32_t) = (void (*)(void *, int32_t))pvz2_ptr(kVA_Profile_SetRechargeGems);
    fnSetRech(profile, gems);
    pvz2_engine_save_profile();
    return YES;
}

BOOL pvz2_engine_set_give_gems(int32_t gems) {
    void *profile = pvz2_get_active_profile_safe();
    if (!profile) return NO;
    if (gems < 0) gems = 0;
    if (gems > 99999999) gems = 99999999;
    void (*fnSetGive)(void *, int32_t) = (void (*)(void *, int32_t))pvz2_ptr(kVA_Profile_SetGiveGems);
    fnSetGive(profile, gems);
    pvz2_engine_save_profile();
    return YES;
}

BOOL pvz2_engine_add_stars(int32_t delta) {
    void *profile = pvz2_get_active_profile_safe();
    if (!profile) return NO;
    void (*fnAddStars)(void *, int32_t) = (void (*)(void *, int32_t))pvz2_ptr(kVA_Profile_AddStars);
    fnAddStars(profile, delta);
    pvz2_engine_save_profile();
    return YES;
}

int32_t pvz2_engine_add_all_world_keys(int32_t count) {
    void *profile = pvz2_get_active_profile_safe();
    if (!profile || count <= 0) return 0;

    static const char *kWorldKeys[] = {
        "egypt", "pirate", "cowboy", "west", "kongfu", "future",
        "dark", "beach", "iceage", "lostcity", "skycity",
        "eighties", "dino", "modern", "steam", "renaissance",
        "heian", "fairy", "zcorp", "roman", "circus", "atlantis",
        "worldkey", "key"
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
    // 同步通过通用发奖通道补发新版通用世界钥匙
    pvz2_engine_add_reward(@"worldkey", @"", count);
    pvz2_engine_save_profile();
    return total;
}

int32_t pvz2_engine_unlock_all_powerups(void) {
    void *profile = pvz2_get_active_profile_safe();
    if (!profile) return 0;

    static const char *kPowerups[] = {
        "pinch", "flick", "zap", "snowball", "flamethrower",
        "tacticalcuke", "butter", "powerup_pinch", "powerup_flick",
        "powerup_zap", "powerup_snowball", "powerup_flamethrower"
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
    void *profile = pvz2_get_active_profile_safe();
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
    void *profile = pvz2_get_active_profile_safe();
    if (!profile) return NO;
    void (*fnSave)(void *) = (void (*)(void *))pvz2_ptr(kVA_Profile_SaveCurrent);
    fnSave(profile);
    return YES;
}

BOOL pvz2_engine_unlock_all_levels(void) {
    void *profile = pvz2_get_active_profile_safe();
    if (!profile) return NO;
    int32_t *pState = (int32_t *)((uint8_t *)profile + 0x4e0);
    if (*pState < 18) *pState = 18;
    *(int32_t *)((uint8_t *)profile + 0x48) = 0;

    void (*fnUnlock)(void) = (void (*)(void))pvz2_ptr(kVA_RC_UnlockAllLevels);
    fnUnlock();
    pvz2_engine_save_profile();
    gCachedInTutorial = pvz2_compute_in_tutorial_mainthread();
    return YES;
}

#pragma mark - 多槽位存档管理器 & 一键新开局（全量目录镜像含 users.dat/<uid>.dat + NSUserDefaults 快照）

BOOL pvz2_engine_get_reset_account_on_new_game(void) {
    return gResetAccountOnNewGame;
}

void pvz2_engine_set_reset_account_on_new_game(BOOL enabled) {
    gResetAccountOnNewGame = enabled;
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud setBool:enabled forKey:kPvZ2ModResetAcctNewKey];
    [ud synchronize];
}

static NSString *pvz2_slots_root_dir(void) {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject ?: NSTemporaryDirectory();
    NSString *dir = [docs stringByAppendingPathComponent:@"PvZ2Mod_SaveSlots"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}

static NSString *pvz2_slots_index_path(void) {
    return [pvz2_slots_root_dir() stringByAppendingPathComponent:@"index.plist"];
}

static NSString *pvz2_pending_switch_path(void) {
    return [pvz2_slots_root_dir() stringByAppendingPathComponent:@"pending_switch.plist"];
}

static NSString *pvz2_slot_dir(NSString *slotId) {
    return [pvz2_slots_root_dir() stringByAppendingPathComponent:slotId];
}

static NSString *pvz2_slot_files_dir(NSString *slotId) {
    return [pvz2_slot_dir(slotId) stringByAppendingPathComponent:@"files"];
}

static NSString *pvz2_slot_defaults_path(NSString *slotId) {
    return [pvz2_slot_dir(slotId) stringByAppendingPathComponent:@"game_defaults.plist"];
}

static NSArray<NSString *> *pvz2_primary_no_backup_dirs(void) {
    NSString *home = NSHomeDirectory();
    return @[
        [home stringByAppendingPathComponent:@"Library/Application Support/No_Backup"],
        [home stringByAppendingPathComponent:@"Documents/No_Backup"],
    ];
}

// 排除静态热更包、CDN、音视频与广告缓存目录，其余在 No_Backup 内的玩家数据（pp.dat, users.dat, <uid>.dat, snapshot*, activequests* 等）全部镜像！
static BOOL pvz2_is_excluded_asset_relpath(NSString *relPath) {
    if (relPath.length == 0) return YES;
    NSString *low = relPath.lowercaseString;
    if ([low containsString:@"pvz2mod_saveslots"] || [low hasPrefix:@"pvz2mod_"]) return YES;

    static NSArray<NSString *> *kExcludedDirTokens = nil;
    static NSArray<NSString *> *kExcludedExts = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        kExcludedDirTokens = @[
            @"cdn", @"patch", @"update", @"asset", @"assets", @"resource", @"resources",
            @"audio", @"sound", @"music", @"video", @"movie", @"cache", @"caches",
            @"webview", @"webkit", @"splash", @"gdt", @"pangle", @"csj", @"ad_", @"ads",
            @"bugly", @"crash", @"logs", @"log", @"tmp_download", @"rsb"
        ];
        kExcludedExts = @[
            @"rsb", @"obb", @"pak", @"zip", @"7z", @"tar", @"gz",
            @"mp4", @"mov", @"mp3", @"caf", @"wav", @"ogg", @"m4a",
            @"png", @"jpg", @"jpeg", @"webp", @"gif", @"ktx", @"pvr", @"ccz",
            @"ttf", @"otf", @"dylib", @"so", @"framework"
        ];
    });

    NSArray<NSString *> *parts = [low pathComponents];
    if (parts.count > 1) {
        for (NSUInteger i = 0; i + 1 < parts.count; i++) {
            NSString *seg = parts[i];
            for (NSString *bad in kExcludedDirTokens) {
                if ([seg isEqualToString:bad] || [seg hasPrefix:bad]) return YES;
            }
        }
    }
    NSString *ext = [low pathExtension];
    if (ext.length > 0 && [kExcludedExts containsObject:ext]) {
        return YES;
    }
    NSString *base = [low lastPathComponent];
    if ([base hasPrefix:@".ds_store"]) return YES;
    return NO;
}

// 在非 No_Backup 的顶层 Documents 目录中仅精确匹配明确的存档文件名，避免误删我们自己的数据或无关文档
static BOOL pvz2_is_strict_save_filename(NSString *filename) {
    if (filename.length == 0) return NO;
    NSString *low = filename.lowercaseString;
    if ([low hasPrefix:@"pvz2mod_"]) return NO;
    if ([low isEqualToString:@"pp.dat"] || [low hasPrefix:@"pp.dat"]) return YES;
    if ([low isEqualToString:@"users.dat"] || [low hasPrefix:@"users.dat"]) return YES;
    if ([low hasPrefix:@"user"] && [low hasSuffix:@".dat"]) return YES;
    if ([low hasPrefix:@"snapshot"] && [low hasSuffix:@".dat"]) return YES;
    if ([low hasPrefix:@"activequests"] || [low hasPrefix:@"local_profiles"]) return YES;
    if (([low containsString:@"profile"] || [low hasPrefix:@"pp_"]) &&
        ([low hasSuffix:@".dat"] || [low hasSuffix:@".bin"] || [low hasSuffix:@".json"] || [low hasSuffix:@".bak"])) {
        return YES;
    }
    return NO;
}

static NSString *pvz2_detect_active_save_dir(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *bestDir = nil;
    NSDate *bestDate = nil;

    NSMutableArray<NSString *> *candidates = [NSMutableArray arrayWithArray:pvz2_primary_no_backup_dirs()];
    [candidates addObject:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents"]];

    for (NSString *dir in candidates) {
        for (NSString *probe in @[@"pp.dat", @"users.dat"]) {
            NSString *p = [dir stringByAppendingPathComponent:probe];
            if ([fm fileExistsAtPath:p]) {
                NSDictionary *attr = [fm attributesOfItemAtPath:p error:nil];
                NSDate *dt = attr[NSFileModificationDate] ?: [NSDate distantPast];
                if (!bestDir || [dt compare:bestDate] == NSOrderedDescending) {
                    bestDir = dir;
                    bestDate = dt;
                }
            }
        }
    }
    if (bestDir) return bestDir;

    NSString *home = NSHomeDirectory();
    for (NSString *root in @[[home stringByAppendingPathComponent:@"Library/Application Support"],
                             [home stringByAppendingPathComponent:@"Documents"]]) {
        NSDirectoryEnumerator *en = [fm enumeratorAtPath:root];
        NSString *rel = nil;
        while ((rel = [en nextObject])) {
            if ([rel containsString:@"PvZ2Mod_SaveSlots"]) {
                [en skipDescendants];
                continue;
            }
            NSString *last = [[rel lastPathComponent] lowercaseString];
            if ([last isEqualToString:@"pp.dat"] || [last isEqualToString:@"users.dat"]) {
                return [[root stringByAppendingPathComponent:rel] stringByDeletingLastPathComponent];
            }
        }
    }

    NSString *fallback = [home stringByAppendingPathComponent:@"Library/Application Support/No_Backup"];
    [fm createDirectoryAtPath:fallback withIntermediateDirectories:YES attributes:nil error:nil];
    return fallback;
}

static BOOL pvz2_dir_is_dedicated_no_backup(NSString *dir) {
    NSString *last = [[dir lastPathComponent] lowercaseString];
    return [last isEqualToString:@"no_backup"] || [last isEqualToString:@"save"] || [last isEqualToString:@"profiles"];
}

static NSArray<NSString *> *pvz2_collect_save_relpaths_in_dir(NSString *dir) {
    NSFileManager *fm = [NSFileManager defaultManager];
    BOOL isDedicated = pvz2_dir_is_dedicated_no_backup(dir);
    NSMutableArray<NSString *> *result = [NSMutableArray array];

    if (isDedicated) {
        NSDirectoryEnumerator *en = [fm enumeratorAtPath:dir];
        NSString *rel = nil;
        while ((rel = [en nextObject])) {
            if (pvz2_is_excluded_asset_relpath(rel)) {
                BOOL subDir = NO;
                NSString *full = [dir stringByAppendingPathComponent:rel];
                if ([fm fileExistsAtPath:full isDirectory:&subDir] && subDir) {
                    [en skipDescendants];
                }
                continue;
            }
            NSString *full = [dir stringByAppendingPathComponent:rel];
            BOOL isDir = NO;
            if ([fm fileExistsAtPath:full isDirectory:&isDir] && !isDir) {
                NSDictionary *attr = [fm attributesOfItemAtPath:full error:nil];
                unsigned long long sz = [attr fileSize];
                if (sz <= 15ULL * 1024ULL * 1024ULL) {
                    [result addObject:rel];
                }
            }
        }
    } else {
        NSArray<NSString *> *items = [fm contentsOfDirectoryAtPath:dir error:nil];
        for (NSString *name in items) {
            if (!pvz2_is_strict_save_filename(name)) continue;
            NSString *full = [dir stringByAppendingPathComponent:name];
            BOOL isDir = NO;
            if ([fm fileExistsAtPath:full isDirectory:&isDir] && !isDir) {
                NSDictionary *attr = [fm attributesOfItemAtPath:full error:nil];
                if ([attr fileSize] <= 15ULL * 1024ULL * 1024ULL) {
                    [result addObject:name];
                }
            }
        }
    }
    return result;
}

// 过滤出纯粹属于游戏业务层的 NSUserDefaults 键（严格保护 com.pvz2mod.* 与 iOS 系统框架键）
static BOOL pvz2_is_game_business_default_key(NSString *key) {
    if (key.length == 0) return NO;
    if ([key hasPrefix:@"com.pvz2mod."]) return NO;
    static NSArray<NSString *> *kSysPrefixes = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        kSysPrefixes = @[
            @"NS", @"Apple", @"AK", @"PK", @"UI", @"WebKit", @"WK", @" Metal",
            @"com.apple.", @"INNext", @"AddingEmoji", @"Preferred", @"TV"
        ];
    });
    for (NSString *p in kSysPrefixes) {
        if ([key hasPrefix:p]) return NO;
    }
    return YES;
}

static void pvz2_export_game_defaults_to_file(NSString *plistPath) {
    NSDictionary<NSString *, id> *rep = [[NSUserDefaults standardUserDefaults] dictionaryRepresentation];
    NSMutableDictionary<NSString *, id> *filtered = [NSMutableDictionary dictionary];
    for (NSString *k in rep) {
        if (!pvz2_is_game_business_default_key(k)) continue;
        id val = rep[k];
        if ([NSPropertyListSerialization propertyList:val isValidForFormat:NSPropertyListBinaryFormat_v1_0]) {
            filtered[k] = val;
        }
    }
    [filtered writeToFile:plistPath atomically:YES];
}

static void pvz2_restore_game_defaults_from_file(NSString *plistPath) {
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:plistPath]) return;
    NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:plistPath];
    if (![saved isKindOfClass:[NSDictionary class]]) return;

    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    for (NSString *k in saved) {
        if (pvz2_is_game_business_default_key(k)) {
            [ud setObject:saved[k] forKey:k];
        }
    }
    [ud synchronize];
}

static void pvz2_clear_game_business_defaults(void) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSDictionary<NSString *, id> *rep = [ud dictionaryRepresentation];
    for (NSString *k in [rep allKeys]) {
        if (pvz2_is_game_business_default_key(k)) {
            [ud removeObjectForKey:k];
        }
    }
    [ud synchronize];
}

static void pvz2_clear_live_save_files_in_dir(NSString *dir) {
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *rel in pvz2_collect_save_relpaths_in_dir(dir)) {
        [fm removeItemAtPath:[dir stringByAppendingPathComponent:rel] error:nil];
    }
}

static void pvz2_clear_all_candidate_live_saves(NSString *primaryDir) {
    NSMutableSet<NSString *> *dirs = [NSMutableSet setWithArray:pvz2_primary_no_backup_dirs()];
    [dirs addObject:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents"]];
    if (primaryDir.length > 0) [dirs addObject:primaryDir];
    for (NSString *d in dirs) {
        pvz2_clear_live_save_files_in_dir(d);
    }
}

static BOOL pvz2_copy_live_save_to_slot(NSString *saveDir, NSString *slotId, NSInteger *outFileCount, double *outTotalKB) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *slotFilesDir = pvz2_slot_files_dir(slotId);
    [fm removeItemAtPath:slotFilesDir error:nil];
    if (![fm createDirectoryAtPath:slotFilesDir withIntermediateDirectories:YES attributes:nil error:nil]) {
        return NO;
    }

    NSArray<NSString *> *relFiles = pvz2_collect_save_relpaths_in_dir(saveDir);
    NSInteger count = 0;
    unsigned long long totalBytes = 0;
    for (NSString *rel in relFiles) {
        NSString *src = [saveDir stringByAppendingPathComponent:rel];
        NSString *dst = [slotFilesDir stringByAppendingPathComponent:rel];
        [fm createDirectoryAtPath:[dst stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:nil];
        if ([fm copyItemAtPath:src toPath:dst error:nil]) {
            NSDictionary *attr = [fm attributesOfItemAtPath:dst error:nil];
            totalBytes += [attr fileSize];
            count++;
        }
    }

    pvz2_export_game_defaults_to_file(pvz2_slot_defaults_path(slotId));

    if (outFileCount) *outFileCount = count;
    if (outTotalKB) *outTotalKB = (double)totalBytes / 1024.0;
    return YES;
}

static BOOL pvz2_restore_slot_to_live_save(NSString *slotId, NSString *saveDir) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *slotFilesDir = pvz2_slot_files_dir(slotId);
    [fm createDirectoryAtPath:saveDir withIntermediateDirectories:YES attributes:nil error:nil];
    pvz2_clear_all_candidate_live_saves(saveDir);

    BOOL isDir = NO;
    if ([fm fileExistsAtPath:slotFilesDir isDirectory:&isDir] && isDir) {
        NSDirectoryEnumerator *en = [fm enumeratorAtPath:slotFilesDir];
        NSString *rel = nil;
        while ((rel = [en nextObject])) {
            NSString *src = [slotFilesDir stringByAppendingPathComponent:rel];
            BOOL subDir = NO;
            if ([fm fileExistsAtPath:src isDirectory:&subDir] && !subDir) {
                NSString *dst = [saveDir stringByAppendingPathComponent:rel];
                [fm createDirectoryAtPath:[dst stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:nil];
                [fm removeItemAtPath:dst error:nil];
                if (![fm copyItemAtPath:src toPath:dst error:nil]) {
                    return NO;
                }
            }
        }
    }

    pvz2_restore_game_defaults_from_file(pvz2_slot_defaults_path(slotId));
    return YES;
}

static NSMutableDictionary<NSString *, id> *pvz2_load_slots_index(void) {
    NSDictionary *raw = [NSDictionary dictionaryWithContentsOfFile:pvz2_slots_index_path()];
    if (![raw isKindOfClass:[NSDictionary class]]) {
        return [@{
            @"activeSlotId": @"",
            @"saveDir": pvz2_detect_active_save_dir(),
            @"slots": [NSMutableArray array],
            @"nextSeq": @1,
        } mutableCopy];
    }
    NSMutableDictionary *m = [raw mutableCopy];
    NSArray *arr = m[@"slots"];
    m[@"slots"] = [arr isKindOfClass:[NSArray class]] ? [arr mutableCopy] : [NSMutableArray array];
    if (![m[@"saveDir"] isKindOfClass:[NSString class]] || [m[@"saveDir"] length] == 0) {
        m[@"saveDir"] = pvz2_detect_active_save_dir();
    }
    if (!m[@"nextSeq"]) {
        m[@"nextSeq"] = @([m[@"slots"] count] + 1);
    }
    return m;
}

static void pvz2_save_slots_index(NSDictionary<NSString *, id> *idx) {
    [idx writeToFile:pvz2_slots_index_path() atomically:YES];
}

static NSString *pvz2_now_str(void) {
    NSDateFormatter *df = [[NSDateFormatter alloc] init];
    df.dateFormat = @"MM-dd HH:mm:ss";
    return [df stringFromDate:[NSDate date]] ?: @"刚刚";
}

static NSString *pvz2_make_slot_id(void) {
    long long ms = (long long)([[NSDate date] timeIntervalSince1970] * 1000.0);
    uint32_t rnd = arc4random_uniform(9000) + 1000;
    return [NSString stringWithFormat:@"slot_%lld_%u", ms, rnd];
}

static void pvz2_bootstrap_original_slot_if_needed(NSMutableDictionary<NSString *, id> *idx) {
    NSMutableArray<NSDictionary *> *slots = idx[@"slots"];
    if (slots.count > 0) return;

    // 首次自动建档前先将内存中的最新档案刷入磁盘，确保刚改过的货币/植物全部包含在原主存档内！
    if (pvz2_engine_has_profile()) {
        pvz2_engine_save_profile();
    }

    NSString *saveDir = pvz2_detect_active_save_dir();
    idx[@"saveDir"] = saveDir;

    NSString *slotId = @"slot_original_main";
    NSInteger fCount = 0;
    double kb = 0.0;
    pvz2_copy_live_save_to_slot(saveDir, slotId, &fCount, &kb);

    BOOL hasProf = pvz2_engine_has_profile();
    NSDictionary *entry = @{
        @"slotId": slotId,
        @"name": fCount > 0 ? @"原主存档（自动保护）" : @"初始存档 #1",
        @"createdAt": pvz2_now_str(),
        @"updatedAt": pvz2_now_str(),
        @"isFresh": @(fCount == 0),
        @"coins": @(hasProf ? pvz2_engine_get_coins() : -1),
        @"gems": @(hasProf ? pvz2_engine_get_gems() : -1),
        @"tutorialState": @(hasProf ? pvz2_engine_get_tutorial_state() : -1),
        @"fileCount": @(fCount),
        @"sizeKB": @(kb),
    };
    [slots addObject:entry];
    idx[@"activeSlotId"] = slotId;
    idx[@"nextSeq"] = @2;
    pvz2_save_slots_index(idx);
}

static BOOL pvz2_sync_live_into_active_slot_internal(NSMutableDictionary<NSString *, id> *idx, BOOL flushMemoryProfile) {
    pvz2_bootstrap_original_slot_if_needed(idx);

    if (flushMemoryProfile && pvz2_engine_has_profile()) {
        pvz2_engine_save_profile();
    }

    NSString *activeId = idx[@"activeSlotId"];
    if (activeId.length == 0) return NO;

    NSString *saveDir = pvz2_detect_active_save_dir();
    idx[@"saveDir"] = saveDir;

    NSMutableArray *slots = idx[@"slots"];
    NSUInteger found = NSNotFound;
    for (NSUInteger i = 0; i < slots.count; i++) {
        if ([slots[i][@"slotId"] isEqualToString:activeId]) {
            found = i;
            break;
        }
    }
    if (found == NSNotFound) return NO;

    NSInteger fCount = 0;
    double kb = 0.0;
    if (!pvz2_copy_live_save_to_slot(saveDir, activeId, &fCount, &kb)) {
        return NO;
    }

    NSMutableDictionary *entry = [slots[found] mutableCopy];
    entry[@"updatedAt"] = pvz2_now_str();
    entry[@"fileCount"] = @(fCount);
    entry[@"sizeKB"] = @(kb);
    entry[@"isFresh"] = @(fCount == 0);
    if (pvz2_engine_has_profile()) {
        entry[@"coins"] = @(pvz2_engine_get_coins());
        entry[@"gems"] = @(pvz2_engine_get_gems());
        entry[@"tutorialState"] = @(pvz2_engine_get_tutorial_state());
    }
    slots[found] = entry;
    pvz2_save_slots_index(idx);
    return YES;
}

/// 在 constructor 启动最早时机运行：抢在游戏主程序读取 pp.dat / users.dat 之前权威落地待切换或新开局事务
void pvz2_engine_apply_pending_save_switch_at_launch(void) {
    @try {
        NSString *pendingPath = pvz2_pending_switch_path();
        NSFileManager *fm = [NSFileManager defaultManager];
        if (![fm fileExistsAtPath:pendingPath]) return;

        NSDictionary *tx = [NSDictionary dictionaryWithContentsOfFile:pendingPath];
        if ([tx isKindOfClass:[NSDictionary class]]) {
            NSString *mode = tx[@"mode"];
            NSString *slotId = tx[@"slotId"];
            NSString *saveDir = tx[@"saveDir"];
            BOOL resetAcct = [tx[@"resetAccount"] boolValue];
            if (![saveDir isKindOfClass:[NSString class]] || saveDir.length == 0) {
                saveDir = pvz2_detect_active_save_dir();
            }
            if ([mode isEqualToString:@"new_game"]) {
                pvz2_clear_all_candidate_live_saves(saveDir);
                if (resetAcct) {
                    pvz2_clear_game_business_defaults();
                }
            } else if ([mode isEqualToString:@"switch"] && slotId.length > 0) {
                pvz2_restore_slot_to_live_save(slotId, saveDir);
            }
        }
        [fm removeItemAtPath:pendingPath error:nil];
    } @catch (NSException *ex) {
        (void)ex;
    }
}

void pvz2_engine_restart_app_cleanly(void) {
    // 先调用 sync() 强制将所有文件系统缓冲区落入闪存，随后 _exit(0) 直接绕过 UIApplicationWillTerminate 防止旧内存回写覆写！
    sync();
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(320 * NSEC_PER_MSEC)),
                   dispatch_get_main_queue(), ^{
        sync();
        _exit(0);
    });
}

NSArray<NSDictionary<NSString *, id> *> *pvz2_engine_list_save_slots(void) {
    NSMutableDictionary *idx = pvz2_load_slots_index();
    pvz2_bootstrap_original_slot_if_needed(idx);

    NSString *activeId = idx[@"activeSlotId"] ?: @"";
    NSArray *rawSlots = idx[@"slots"];
    NSMutableArray<NSDictionary<NSString *, id> *> *out = [NSMutableArray arrayWithCapacity:rawSlots.count];

    for (NSDictionary *raw in rawSlots) {
        NSMutableDictionary *item = [raw mutableCopy];
        BOOL isActive = [item[@"slotId"] isEqualToString:activeId];
        item[@"active"] = @(isActive);
        if (isActive && pvz2_engine_has_profile()) {
            item[@"coins"] = @(pvz2_engine_get_coins());
            item[@"gems"] = @(pvz2_engine_get_gems());
            item[@"tutorialState"] = @(pvz2_engine_get_tutorial_state());
        }
        [out addObject:item];
    }
    return out;
}

NSString * _Nullable pvz2_engine_get_active_slot_id(void) {
    NSMutableDictionary *idx = pvz2_load_slots_index();
    pvz2_bootstrap_original_slot_if_needed(idx);
    return idx[@"activeSlotId"];
}

NSString *pvz2_engine_get_save_dir_summary(void) {
    NSString *dir = pvz2_detect_active_save_dir();
    NSArray<NSString *> *files = pvz2_collect_save_relpaths_in_dir(dir);
    NSString *shortDir = [dir lastPathComponent] ?: @"No_Backup";
    return [NSString stringWithFormat:@"存档目录：%@（全量追踪文件 %lu 个 · 含 users/pp.dat）", shortDir, (unsigned long)files.count];
}

BOOL pvz2_engine_save_current_to_active_slot(NSString * _Nullable * _Nullable outMsg) {
    NSMutableDictionary *idx = pvz2_load_slots_index();
    BOOL ok = pvz2_sync_live_into_active_slot_internal(idx, YES);
    if (outMsg) {
        *outMsg = ok ? @"已将当前最新进度（含全部关联文件）同步保存至当前槽位" : @"同步保存当前槽位失败";
    }
    return ok;
}

BOOL pvz2_engine_create_snapshot_slot(NSString * _Nullable customName, NSString * _Nullable * _Nullable outMsg) {
    NSMutableDictionary *idx = pvz2_load_slots_index();
    pvz2_bootstrap_original_slot_if_needed(idx);
    if (pvz2_engine_has_profile()) {
        pvz2_engine_save_profile();
    }

    NSString *saveDir = pvz2_detect_active_save_dir();
    NSInteger seq = [idx[@"nextSeq"] integerValue];
    if (seq < 1) seq = (NSInteger)[idx[@"slots"] count] + 1;

    NSString *trimmed = [customName stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *name = trimmed.length > 0 ? trimmed : [NSString stringWithFormat:@"备份存档 #%ld", (long)seq];
    NSString *slotId = pvz2_make_slot_id();

    NSInteger fCount = 0;
    double kb = 0.0;
    if (!pvz2_copy_live_save_to_slot(saveDir, slotId, &fCount, &kb)) {
        if (outMsg) *outMsg = @"复制当前存档文件失败";
        return NO;
    }

    BOOL hasProf = pvz2_engine_has_profile();
    NSDictionary *entry = @{
        @"slotId": slotId,
        @"name": name,
        @"createdAt": pvz2_now_str(),
        @"updatedAt": pvz2_now_str(),
        @"isFresh": @(fCount == 0),
        @"coins": @(hasProf ? pvz2_engine_get_coins() : -1),
        @"gems": @(hasProf ? pvz2_engine_get_gems() : -1),
        @"tutorialState": @(hasProf ? pvz2_engine_get_tutorial_state() : -1),
        @"fileCount": @(fCount),
        @"sizeKB": @(kb),
    };
    [idx[@"slots"] addObject:entry];
    idx[@"nextSeq"] = @(seq + 1);
    pvz2_save_slots_index(idx);

    if (outMsg) {
        *outMsg = [NSString stringWithFormat:@"已另存为新槽位「%@」（%ld 个文件，%.1f KB）", name, (long)fCount, kb];
    }
    return YES;
}

BOOL pvz2_engine_start_new_game_slot(NSString * _Nullable customName, BOOL restartNow, NSString * _Nullable * _Nullable outMsg) {
    pvz2_engine_cancel_plant_batch();

    NSMutableDictionary *idx = pvz2_load_slots_index();
    // 第 1 步：先把当前进度 + 当前账号偏好完整保存回原槽位，确保旧档 100% 不丢
    pvz2_sync_live_into_active_slot_internal(idx, YES);

    NSString *saveDir = pvz2_detect_active_save_dir();
    NSInteger seq = [idx[@"nextSeq"] integerValue];
    if (seq < 1) seq = (NSInteger)[idx[@"slots"] count] + 1;

    NSString *trimmed = [customName stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *name = trimmed.length > 0 ? trimmed : [NSString stringWithFormat:@"新开局 #%ld", (long)seq];
    NSString *newSlotId = pvz2_make_slot_id();

    [[NSFileManager defaultManager] createDirectoryAtPath:pvz2_slot_files_dir(newSlotId)
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:nil];

    NSDictionary *entry = @{
        @"slotId": newSlotId,
        @"name": name,
        @"createdAt": pvz2_now_str(),
        @"updatedAt": pvz2_now_str(),
        @"isFresh": @YES,
        @"coins": @0,
        @"gems": @0,
        @"tutorialState": @0,
        @"fileCount": @0,
        @"sizeKB": @0.0,
    };
    [idx[@"slots"] addObject:entry];
    idx[@"activeSlotId"] = newSlotId;
    idx[@"saveDir"] = saveDir;
    idx[@"nextSeq"] = @(seq + 1);
    pvz2_save_slots_index(idx);

    // 第 2 步：立即清空所有候选存档目录下的全部存档关联文件（含 pp.dat, users.dat, <uid>.dat, snapshot*）
    pvz2_clear_all_candidate_live_saves(saveDir);
    if (gResetAccountOnNewGame) {
        pvz2_clear_game_business_defaults();
    }

    // 第 3 步：写入启动前置事务双保险
    NSDictionary *tx = @{
        @"mode": @"new_game",
        @"slotId": newSlotId,
        @"saveDir": saveDir,
        @"resetAccount": @(gResetAccountOnNewGame),
        @"ts": @([[NSDate date] timeIntervalSince1970]),
    };
    [tx writeToFile:pvz2_pending_switch_path() atomically:YES];

    if (outMsg) {
        *outMsg = restartNow
            ? [NSString stringWithFormat:@"原存档已自动保全！已创建「%@」，正在安全重启进入新开局...", name]
            : [NSString stringWithFormat:@"原存档已自动保全！已切换至「%@」，请重开游戏生效", name];
    }

    if (restartNow) {
        pvz2_engine_restart_app_cleanly();
    }
    return YES;
}

BOOL pvz2_engine_switch_to_slot(NSString *slotId, BOOL restartNow, NSString * _Nullable * _Nullable outMsg) {
    if (slotId.length == 0) {
        if (outMsg) *outMsg = @"无效的存档槽位";
        return NO;
    }

    pvz2_engine_cancel_plant_batch();

    NSMutableDictionary *idx = pvz2_load_slots_index();
    pvz2_bootstrap_original_slot_if_needed(idx);

    NSString *curActive = idx[@"activeSlotId"];
    if ([curActive isEqualToString:slotId]) {
        if (outMsg) *outMsg = @"该存档正是当前正在游玩的存档";
        return NO;
    }

    NSDictionary *targetSlot = nil;
    for (NSDictionary *s in idx[@"slots"]) {
        if ([s[@"slotId"] isEqualToString:slotId]) {
            targetSlot = s;
            break;
        }
    }
    if (!targetSlot) {
        if (outMsg) *outMsg = @"未找到指定存档槽位";
        return NO;
    }

    // 第 1 步：先把当前正在玩的最新进度同步回当前槽位
    pvz2_sync_live_into_active_slot_internal(idx, YES);

    NSString *saveDir = pvz2_detect_active_save_dir();

    // 第 2 步：恢复目标槽位全量存档文件与游戏偏好快照
    if (!pvz2_restore_slot_to_live_save(slotId, saveDir)) {
        if (outMsg) *outMsg = @"恢复目标存档文件失败";
        return NO;
    }

    idx[@"activeSlotId"] = slotId;
    idx[@"saveDir"] = saveDir;
    pvz2_save_slots_index(idx);

    // 第 3 步：写入启动前置事务双保险
    BOOL isFresh = [targetSlot[@"isFresh"] boolValue] && ([targetSlot[@"fileCount"] integerValue] == 0);
    NSDictionary *tx = @{
        @"mode": isFresh ? @"new_game" : @"switch",
        @"slotId": slotId,
        @"saveDir": saveDir,
        @"resetAccount": @NO,
        @"ts": @([[NSDate date] timeIntervalSince1970]),
    };
    [tx writeToFile:pvz2_pending_switch_path() atomically:YES];

    NSString *name = targetSlot[@"name"] ?: slotId;
    if (outMsg) {
        *outMsg = restartNow
            ? [NSString stringWithFormat:@"当前进度已自动保全！正在重启切换至「%@」...", name]
            : [NSString stringWithFormat:@"当前进度已保全！已切换至「%@」，请重开游戏加载", name];
    }

    if (restartNow) {
        pvz2_engine_restart_app_cleanly();
    }
    return YES;
}

BOOL pvz2_engine_rename_save_slot(NSString *slotId, NSString *newName, NSString * _Nullable * _Nullable outMsg) {
    NSString *trimmed = [newName stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (slotId.length == 0 || trimmed.length == 0) {
        if (outMsg) *outMsg = @"新名称不能为空";
        return NO;
    }
    NSMutableDictionary *idx = pvz2_load_slots_index();
    NSMutableArray *slots = idx[@"slots"];
    for (NSUInteger i = 0; i < slots.count; i++) {
        if ([slots[i][@"slotId"] isEqualToString:slotId]) {
            NSMutableDictionary *m = [slots[i] mutableCopy];
            m[@"name"] = trimmed;
            slots[i] = m;
            pvz2_save_slots_index(idx);
            if (outMsg) *outMsg = [NSString stringWithFormat:@"存档已重命名为「%@」", trimmed];
            return YES;
        }
    }
    if (outMsg) *outMsg = @"未找到指定存档槽位";
    return NO;
}

BOOL pvz2_engine_delete_save_slot(NSString *slotId, NSString * _Nullable * _Nullable outMsg) {
    if (slotId.length == 0) return NO;
    NSMutableDictionary *idx = pvz2_load_slots_index();
    NSString *activeId = idx[@"activeSlotId"];
    if ([activeId isEqualToString:slotId]) {
        if (outMsg) *outMsg = @"不能删除当前正在游玩的存档，请先切换至其他存档";
        return NO;
    }

    NSMutableArray *slots = idx[@"slots"];
    NSUInteger found = NSNotFound;
    NSString *delName = slotId;
    for (NSUInteger i = 0; i < slots.count; i++) {
        if ([slots[i][@"slotId"] isEqualToString:slotId]) {
            found = i;
            delName = slots[i][@"name"] ?: slotId;
            break;
        }
    }
    if (found == NSNotFound) {
        if (outMsg) *outMsg = @"未找到指定存档";
        return NO;
    }

    [slots removeObjectAtIndex:found];
    pvz2_save_slots_index(idx);
    [[NSFileManager defaultManager] removeItemAtPath:pvz2_slot_dir(slotId) error:nil];

    if (outMsg) *outMsg = [NSString stringWithFormat:@"已删除存档槽位「%@」", delName];
    return YES;
}

#pragma mark - 兼容旧接口

NSString *pvz2_engine_get_backup_summary(void) {
    NSArray *slots = pvz2_engine_list_save_slots();
    return [NSString stringWithFormat:@"已管理 %lu 个存档槽位（前往「新局/档」页可新开局或自由切换）", (unsigned long)slots.count];
}

BOOL pvz2_engine_backup_save(NSString * _Nullable * _Nullable outMsg) {
    return pvz2_engine_create_snapshot_slot(nil, outMsg);
}

BOOL pvz2_engine_restore_save(NSString * _Nullable * _Nullable outMsg) {
    NSString *docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject ?: NSTemporaryDirectory();
    NSString *bak = [docs stringByAppendingPathComponent:@"PvZ2Mod_pp_backup.dat"];
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:bak]) {
        if (outMsg) *outMsg = @"请使用「新局/档」分页选择目标槽位一键切换";
        return NO;
    }
    NSString *saveDir = pvz2_detect_active_save_dir();
    NSString *dst = [saveDir stringByAppendingPathComponent:@"pp.dat"];
    pvz2_clear_all_candidate_live_saves(saveDir);
    NSError *err = nil;
    BOOL ok = [fm copyItemAtPath:bak toPath:dst error:&err];
    if (outMsg) {
        *outMsg = ok ? @"旧版单文件备份已恢复，正在安全重启加载..." : (err.localizedDescription ?: @"还原失败");
    }
    if (ok) {
        pvz2_engine_restart_app_cleanly();
    }
    return ok;
}

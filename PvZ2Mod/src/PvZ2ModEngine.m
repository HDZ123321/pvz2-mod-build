//
// PvZ2ModEngine.m
// 植物大战僵尸2 国服 v4.3.3 (com.popcap.ios.chs.PVZ2 arm64) 终极全家桶运行时引擎 v3.0
//
// 逆向实锤核心虚拟地址（未加 ASLR slide，基址 0x100000000）：
//   std::string(const char*)    = 0x100004dd8  (operator delete = 0x104747404)
//   gLawnApp                    = 0x106667f50  (Board* = *(LawnApp + 0xa80))
//   gTimeScaleMgr               = 0x10633b518  (float scale = *(mgr + 0x38))
//   gBattleOrderMgr             = 0x10633b980  (BattleOrderData 内嵌在 +0x188)
//   gNewPVPBattlePassMgr        = 0x10633c3e0  (NewPVPBattlePassData 内嵌在 +0x180)
//   PlantTypeMgr::GetInstance   = 0x1000a1724  (std::map<std::string,int> @ mgr+0x08, node+0x20 key)
//   CheatManager::GetInst       = 0x100043dc8  (gCheatMgr = *(0x10633b5d0))
//   CheatManager::IsEnabled     = 0x10123aa64  (静态跳板调用 *(0x1066aff00))
//   gCheatBridgeSlot            = 0x1066aff00  (__DATA.__common 末尾空闲 8 字节槽)
//   Board::AddSun               = 0x101824fbc  (阳光加密字段 Board+0x32c / 密钥 Board+0x330)
//   Board::GetMaxSun            = 0x10184378c
//   Board::KillAllZombies       = 0x101833094
//   Board::PlantFoodAll         = 0x1018461ac
//   Board::SpawnRandomPlants    = 0x101846be4
//   Board::KillAllPlants        = 0x10184423c
//   Board::RemoveMowers         = 0x1018229dc
//   Board::GetWaveMgr           = 0x101822b64  (uint8_t paused = *(waveMgr + 0x45))
//   Board::ToggleFPSPig         = 0x101846eac
//   RC::SetTimeScale            = 0x101b66a58  (void(float) -> s0)
//   RC::NextWave                = 0x101b66b34
//   RC::UnlockAllLevels         = 0x101b679fc
//   ProfileMgr::GetInstance     = 0x100041324
//   ProfileMgr::GetActive       = 0x1019a846c
//   PlayerProfile::GetCoins     = 0x101967510
//   PlayerProfile::SetCoins     = 0x101967488
//   PlayerProfile::GetGems      = 0x10195a0b8
//   PlayerProfile::SetGems      = 0x10195a0f0
//   PlayerProfile::SetGiveGems  = 0x10195a6dc
//   PlayerProfile::SetRechGems  = 0x10195ad30
//   PlayerProfile::AddStars     = 0x10195c6c8
//   PlayerProfile::AddKeys      = 0x10195b2e8
//   PlayerProfile::AddReward    = 0x10195fab8
//   PlayerProfile::UnlockPlant  = 0x101966f94
//   PlayerProfile::SetStarLevel = 0x10196615c
//   PlayerProfile::SetPieces    = 0x101971dbc
//   PlayerProfile::SetAvatarPcs = 0x1019621a4
//   PlayerProfile::SetPowerup   = 0x101967748
//   PlayerProfile::HasMonthCard = 0x10195d200  (uint32_t mask = *(profile + 0x183c), bits 1/2/4/8)
//   saveCurrentProfile          = 0x101972e8c
//

#import "PvZ2ModEngine.h"
#import <mach-o/dyld.h>
#import <stdint.h>
#import <string.h>

static NSString * const kPvZ2ModCheatFlagsKey = @"com.pvz2mod.cheat_flags_v3";
static NSString * const kPvZ2ModLockSunKey    = @"com.pvz2mod.lock_sun_v3";

// 基准虚拟地址常量 (PvZ2 4.3.3 arm64)
static const uintptr_t kVA_StdString_Init            = 0x100004dd8ULL;
static const uintptr_t kVA_OperatorDelete            = 0x104747404ULL;

static const uintptr_t kVA_gLawnApp                  = 0x106667f50ULL;
static const uintptr_t kVA_gTimeScaleMgr             = 0x10633b518ULL;
static const uintptr_t kVA_gCheatMgrSlot             = 0x10633b5d0ULL;
static const uintptr_t kVA_gBattleOrderMgr           = 0x10633b980ULL;
static const uintptr_t kVA_gNewPVPBattlePassMgr      = 0x10633c3e0ULL;
static const uintptr_t kVA_CheatBridgeSlot           = 0x1066aff00ULL;
static const uintptr_t kVA_CheatManager_GetInst      = 0x100043dc8ULL;
static const uintptr_t kVA_CheatManager_IsEnabled    = 0x10123aa64ULL;
static const uintptr_t kVA_PlantTypeMgr_GetInstance  = 0x1000a1724ULL;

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

static inline const char *pvz2_libcxx_string_cstr(const void *std_str) {
    if (!std_str) return "";
    const uint8_t *raw = (const uint8_t *)std_str;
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
    { PvZ2CheatFlagAutoCompleteMode,       "AutoCompleteMode" },
    { PvZ2CheatFlagFakePurchaseLoop,       "FakePurchaseLoop" },
};

// 静态跳板回调：由 PvZ2 0x10123aa64 -> 0x10583bf00 尾调用进入
static int pvz2_cheat_bridge_callback(void *mgr, const void *std_str) {
    uint32_t flags = gCheatFlags;
    if (flags == 0 || !mgr || !std_str) {
        return 0;
    }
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
    if (!node) return NULL;
    if (node->right) {
        PvZ2RBNode *cur = node->right;
        while (cur->left) cur = cur->left;
        return cur;
    }
    PvZ2RBNode *cur = node;
    while (cur->parent && cur->parent->left != cur) {
        cur = cur->parent;
    }
    return cur->parent;
}

static NSArray<NSString *> *pvz2_collect_all_plant_names(void) {
    void *(*fnGetMgr)(void) = (void *(*)(void))pvz2_ptr(kVA_PlantTypeMgr_GetInstance);
    uint8_t *mgr = (uint8_t *)fnGetMgr();
    if (!mgr) return @[];

    PvZ2RBNode *beginNode = *(PvZ2RBNode **)(mgr + 0x08);
    PvZ2RBNode *endNode   = (PvZ2RBNode *)(mgr + 0x10);
    size_t mapSize        = *(const size_t *)(mgr + 0x18);
    if (!beginNode || beginNode == endNode || mapSize == 0 || mapSize > 4096) {
        return @[];
    }

    NSMutableArray<NSString *> *names = [NSMutableArray arrayWithCapacity:(NSUInteger)mapSize];
    PvZ2RBNode *cur = beginNode;
    size_t guard = 0;
    while (cur && cur != endNode && guard < mapSize + 16) {
        const char *cstr = pvz2_libcxx_string_cstr(&cur->key);
        if (cstr && cstr[0] != '\0') {
            NSString *ns = [NSString stringWithUTF8String:cstr];
            if (ns.length > 0) {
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

#pragma mark - 局内战斗与沙盒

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

BOOL pvz2_engine_spawn_random_plants(void) {
    void *board = pvz2_get_board();
    if (!board) return NO;
    void (*fnSpawn)(void *) = (void (*)(void *))pvz2_ptr(kVA_Board_SpawnRandomPlants);
    fnSpawn(board);
    return YES;
}

BOOL pvz2_engine_kill_all_plants(void) {
    void *board = pvz2_get_board();
    if (!board) return NO;
    void (*fnKill)(void *) = (void (*)(void *))pvz2_ptr(kVA_Board_KillAllPlants);
    fnKill(board);
    return YES;
}

BOOL pvz2_engine_remove_mowers(void) {
    void *board = pvz2_get_board();
    if (!board) return NO;
    void (*fnRem)(void *) = (void (*)(void *))pvz2_ptr(kVA_Board_RemoveMowers);
    fnRem(board);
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

#pragma mark - 植物永久养成全家桶

int32_t pvz2_engine_get_registered_plant_count(void) {
    return (int32_t)pvz2_collect_all_plant_names().count;
}

int32_t pvz2_engine_unlock_all_plants(void) {
    void *profile = pvz2_get_active_profile();
    if (!profile) return 0;
    NSArray<NSString *> *names = pvz2_collect_all_plant_names();
    if (names.count == 0) return 0;

    void (*fnUnlock)(void *, const void *, bool) = (void (*)(void *, const void *, bool))pvz2_ptr(kVA_Profile_UnlockPlant);
    int32_t count = 0;
    for (NSString *name in names) {
        PvZ2StdString s;
        pvz2_stdstr_init(&s, name.UTF8String);
        fnUnlock(profile, &s, true);
        pvz2_stdstr_destroy(&s);
        count++;
    }
    pvz2_engine_save_profile();
    return count;
}

int32_t pvz2_engine_max_all_plants_level5(void) {
    void *profile = pvz2_get_active_profile();
    if (!profile) return 0;
    NSArray<NSString *> *names = pvz2_collect_all_plant_names();
    if (names.count == 0) return 0;

    void (*fnUnlock)(void *, const void *, bool) = (void (*)(void *, const void *, bool))pvz2_ptr(kVA_Profile_UnlockPlant);
    void (*fnSetStar)(void *, const void *, int32_t, bool, bool) = (void (*)(void *, const void *, int32_t, bool, bool))pvz2_ptr(kVA_Profile_SetPlantStarLevel);
    int32_t count = 0;
    for (NSString *name in names) {
        PvZ2StdString s;
        pvz2_stdstr_init(&s, name.UTF8String);
        fnUnlock(profile, &s, true);
        fnSetStar(profile, &s, 5, false, true);
        pvz2_stdstr_destroy(&s);
        count++;
    }
    pvz2_engine_save_profile();
    return count;
}

int32_t pvz2_engine_max_all_plant_pieces(int32_t pieceCount) {
    void *profile = pvz2_get_active_profile();
    if (!profile) return 0;
    NSArray<NSString *> *names = pvz2_collect_all_plant_names();
    if (names.count == 0) return 0;
    if (pieceCount < 0) pieceCount = 0;
    if (pieceCount > 99999) pieceCount = 99999;

    void (*fnSetPieces)(void *, const void *, int32_t, bool, bool, bool, bool) =
        (void (*)(void *, const void *, int32_t, bool, bool, bool, bool))pvz2_ptr(kVA_Profile_SetPlantPieces);
    int32_t count = 0;
    for (NSString *name in names) {
        PvZ2StdString s;
        pvz2_stdstr_init(&s, name.UTF8String);
        fnSetPieces(profile, &s, pieceCount, true, true, true, true);
        pvz2_stdstr_destroy(&s);
        count++;
    }
    pvz2_engine_save_profile();
    return count;
}

int32_t pvz2_engine_max_all_avatar_pieces(int32_t pieceCount) {
    void *profile = pvz2_get_active_profile();
    if (!profile) return 0;
    NSArray<NSString *> *names = pvz2_collect_all_plant_names();
    if (names.count == 0) return 0;
    if (pieceCount < 0) pieceCount = 0;
    if (pieceCount > 99999) pieceCount = 99999;

    void (*fnSetAvatar)(void *, const void *, int32_t, int32_t, bool, bool) =
        (void (*)(void *, const void *, int32_t, int32_t, bool, bool))pvz2_ptr(kVA_Profile_SetAvatarPieces);
    int32_t count = 0;
    for (NSString *name in names) {
        PvZ2StdString s;
        pvz2_stdstr_init(&s, name.UTF8String);
        fnSetAvatar(profile, &s, 0, pieceCount, true, true);
        pvz2_stdstr_destroy(&s);
        count++;
    }
    pvz2_engine_save_profile();
    return count;
}

BOOL pvz2_engine_upgrade_single_plant(NSString *plantName, int32_t starLevel, int32_t pieceCount, int32_t avatarPieces) {
    void *profile = pvz2_get_active_profile();
    if (!profile || plantName.length == 0) return NO;

    PvZ2StdString s;
    pvz2_stdstr_init(&s, plantName.UTF8String);

    void (*fnUnlock)(void *, const void *, bool) = (void (*)(void *, const void *, bool))pvz2_ptr(kVA_Profile_UnlockPlant);
    fnUnlock(profile, &s, true);

    if (starLevel >= 1 && starLevel <= 5) {
        void (*fnSetStar)(void *, const void *, int32_t, bool, bool) = (void (*)(void *, const void *, int32_t, bool, bool))pvz2_ptr(kVA_Profile_SetPlantStarLevel);
        fnSetStar(profile, &s, starLevel, false, true);
    }
    if (pieceCount > 0) {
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

#pragma mark - 货币、稀缺资源与万能发奖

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
    if (!pvz2_get_active_profile()) return NO;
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
    // 兜底深度扫描 Library/Application Support 与 Documents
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

using { /Fortnite.com/Devices }
using { /Verse.org/Simulation }

# =============================================================================
# player_persistence.verse
# Elemental Sanctum: Roguelike (original Four-Element IP) - persistent player save data.
#
# Compile-readiness pass (Dec 26, 2026):
#   - Fixed <constructor> archetype override order (overridden fields BEFORE
#     MakePlayerSaveData<constructor>(Old) per Epic's Verse Persistence Best Practices).
#   - Replaced O(N) IntQuotient subtraction loop with built-in O(1) Quotient[Mask, P].
#   - Added RevivalTier bounds (0..10) + GetRevivalDropChancePercent (8%..38%) and
#     included RevivalTier reset in RecordRebirth.
#   - Added persistent redeemed-code perk helpers derived from RedeemedCodesMask
#     (starter weapon unlocks, permanent starting gold bonus, hub/lounge perks).
#   - Added Bulk Buy Max Affordable calculation helpers (GetMaxAffordableTiers,
#     CostForMaxAffordableTiers) for +1 / +5 / Max hub table UIs.
#
# VERIFIED against official Epic docs (dev.epicgames.com, Dec 26, 2026):
#   - "Using Persistable Data in Verse": module-scoped
#       var X:weak_map(player, t) = map{}
#     persists per player across sessions; t must be a persistable type.
#     A persistable class must be declared <final><persistable>, have no
#     superclass, not be unique or parametric, contain only persistable
#     members, and have NO variable (var) members.
#     Only classes can gain new fields after publishing (new fields need
#     default values). Max 256 KB per player record; max four persistent
#     weak_map(player, ...) variables per island.
#   - "Verse Persistence Best Practices":
#       player_save_data{Field := NewVal, MakePlayerSaveData<constructor>(Old)}
#   - "Quotient function" (/Verse.org/Verse): Quotient[X, Y] is <computes><decides>.
#
# NOT COMPILED YET: compile in UEFN (Verse > Build Verse Code) on first AirGPU session.
# =============================================================================

# Saved per player, per island. Add new fields only at the END and always with
# a default value, so saves from earlier published versions still load.
player_save_data<public> := class<final><persistable>:
    Version<public>:int = 1
    # Run currency: gold earned inside the current run. Reset when a run ends.
    RunGold<public>:int = 0
    # Persistent meta-currency (Spirit Shards). Banked per cleared room (crash-safe).
    SpiritShards<public>:int = 0
    # Permanent hub upgrade tiers (0 = not purchased).
    HPTier<public>:int = 0
    DamageTier<public>:int = 0
    SpeedTier<public>:int = 0
    LuckTier<public>:int = 0
    ShieldTier<public>:int = 0
    ShardMagnetTier<public>:int = 0
    RerollTier<public>:int = 0
    # Progress counters.
    Escapes<public>:int = 0          # full clears of the final Sanctum boss
    Rebirths<public>:int = 0         # optional prestige resets after an escape
    RunsStarted<public>:int = 0
    BestRoomReached<public>:int = 0  # 1..25
    # Shards earned during the run in progress but not yet banked. With crash-safe
    # auto-banking this is normally 0, because each cleared room banks its shards
    # immediately. Kept so older saves and any leftover amount still settle.
    PendingRunShards<public>:int = 0
    # --- Appended fields (always append at the end with defaults) ---
    # Bitmask of redeemed terminal code IDs 0..30 (bit N set = code N redeemed once).
    RedeemedCodesMask<public>:int = 0
    # Bitmask of boss milestones this player has unlocked (revealed their code):
    # bit 1 = Room 5, bit 2 = Room 10, bit 3 = Room 15, bit 4 = Room 20, bit 5 = Room 25.
    UnlockedMilestonesMask<public>:int = 0
    # Last room whose Spirit Shards were auto-banked in the current run (0 = none).
    LastCheckpointRoom<public>:int = 0
    # "Elemental Revival" hub upgrade tier (0..10): 8% base + 3% per tier = max 38%.
    RevivalTier<public>:int = 0
    # 1 once the Starter Elementalist Bundle's 150 bonus Spirit Shards were granted.
    StarterBundleBonusClaimed<public>:int = 0
    # "Elemental Synergy" hub booth tier (0..10): +2% synergy effect strength per tier.
    SynergyTier<public>:int = 0
    # Daily Rewards Treasure Alcove: UTC day index (epoch seconds / 86400) of the last claim, 0 = never.
    DailyLastClaimDay<public>:int = 0
    # Daily Rewards Treasure Alcove: consecutive-day streak (0 = never claimed).
    DailyStreak<public>:int = 0

# The one persistent map for this island (limit is four per island).
var SavedPlayers<public>:weak_map(player, player_save_data) = map{}

# Revival upgrade bounds: 0..10 tiers (8% base + 3%/tier = 38% cap).
MaxRevivalTier<public>:int = 10

# Copy constructor (Epic best practice for partial updates).
# Always place overridden fields BEFORE MakePlayerSaveData<constructor>(Old).
MakePlayerSaveData<constructor>(Src:player_save_data)<transacts> := player_save_data:
    Version := Src.Version
    RunGold := Src.RunGold
    SpiritShards := Src.SpiritShards
    HPTier := Src.HPTier
    DamageTier := Src.DamageTier
    SpeedTier := Src.SpeedTier
    LuckTier := Src.LuckTier
    ShieldTier := Src.ShieldTier
    ShardMagnetTier := Src.ShardMagnetTier
    RerollTier := Src.RerollTier
    Escapes := Src.Escapes
    Rebirths := Src.Rebirths
    RunsStarted := Src.RunsStarted
    BestRoomReached := Src.BestRoomReached
    PendingRunShards := Src.PendingRunShards
    RedeemedCodesMask := Src.RedeemedCodesMask
    UnlockedMilestonesMask := Src.UnlockedMilestonesMask
    LastCheckpointRoom := Src.LastCheckpointRoom
    RevivalTier := Src.RevivalTier
    StarterBundleBonusClaimed := Src.StarterBundleBonusClaimed
    SynergyTier := Src.SynergyTier
    DailyLastClaimDay := Src.DailyLastClaimDay
    DailyStreak := Src.DailyStreak

# -----------------------------------------------------------------------------
# Read / initialize
# -----------------------------------------------------------------------------

# Returns the player's saved data, creating a fresh record on first visit.
GetOrInitSave<public>(Player:player)<transacts>:player_save_data =
    if (Existing := SavedPlayers[Player]):
        return Existing
    Fresh := player_save_data{}
    if (set SavedPlayers[Player] = Fresh) {}
    return Fresh

GetSave<public>(Player:player)<transacts>:player_save_data =
    if (Existing := SavedPlayers[Player]):
        return Existing
    player_save_data{}

# -----------------------------------------------------------------------------
# Run currency (gold inside a run)
# -----------------------------------------------------------------------------

AddRunGold<public>(Player:player, Amount:int)<transacts>:void =
    Old := GetOrInitSave(Player)
    NewGold := Max(0, Old.RunGold + Amount)
    if (set SavedPlayers[Player] = player_save_data{
        RunGold := NewGold
        MakePlayerSaveData<constructor>(Old)
    }) {}

ResetRunGold<public>(Player:player)<transacts>:void =
    Old := GetOrInitSave(Player)
    if (set SavedPlayers[Player] = player_save_data{
        RunGold := 0
        MakePlayerSaveData<constructor>(Old)
    }) {}

# -----------------------------------------------------------------------------
# Meta-currency (Spirit Shards)
# -----------------------------------------------------------------------------

AddPendingRunShards<public>(Player:player, Amount:int)<transacts>:void =
    Old := GetOrInitSave(Player)
    NewPending := Max(0, Old.PendingRunShards + Amount)
    if (set SavedPlayers[Player] = player_save_data{
        PendingRunShards := NewPending
        MakePlayerSaveData<constructor>(Old)
    }) {}

# Moves shards earned this run into the permanent balance. Multiplier is 2 when
# the player owns the durable 2x Spirit Shards boost (see in_island_shop.verse),
# otherwise 1.
BankRunShards<public>(Player:player, Multiplier:int)<transacts>:int =
    Old := GetOrInitSave(Player)
    Gained := Old.PendingRunShards * Max(1, Multiplier)
    if (set SavedPlayers[Player] = player_save_data{
        SpiritShards := Old.SpiritShards + Gained
        PendingRunShards := 0
        MakePlayerSaveData<constructor>(Old)
    }) {}
    return Gained

AddSpiritShards<public>(Player:player, Amount:int)<transacts>:void =
    Old := GetOrInitSave(Player)
    if (set SavedPlayers[Player] = player_save_data{
        SpiritShards := Max(0, Old.SpiritShards + Amount)
        MakePlayerSaveData<constructor>(Old)
    }) {}

# Spends shards if the player can afford Cost. Returns true on success.
TrySpendSpiritShards<public>(Player:player, Cost:int)<transacts>:logic =
    Old := GetOrInitSave(Player)
    if (Cost >= 0, Old.SpiritShards >= Cost):
        if (set SavedPlayers[Player] = player_save_data{
            SpiritShards := Old.SpiritShards - Cost
            MakePlayerSaveData<constructor>(Old)
        }) {}
        return true
    return false

# -----------------------------------------------------------------------------
# Permanent hub upgrades
# -----------------------------------------------------------------------------

# Reroll = "Sigil Insight" line. Revival = "Elemental Revival" line.
upgrade_track<public> := enum<persistable>{HP, Damage, Speed, Luck, Shield, ShardMagnet, Reroll, Revival, Synergy}

GetUpgradeTier<public>(Player:player, Track:upgrade_track)<transacts>:int =
    Save := GetSave(Player)
    case (Track):
        upgrade_track.HP => Save.HPTier
        upgrade_track.Damage => Save.DamageTier
        upgrade_track.Speed => Save.SpeedTier
        upgrade_track.Luck => Save.LuckTier
        upgrade_track.Shield => Save.ShieldTier
        upgrade_track.ShardMagnet => Save.ShardMagnetTier
        upgrade_track.Reroll => Save.RerollTier
        upgrade_track.Revival => Save.RevivalTier
        upgrade_track.Synergy => Save.SynergyTier

SetUpgradeTier<public>(Player:player, Track:upgrade_track, NewTier:int)<transacts>:void =
    Old := GetOrInitSave(Player)
    Tier := Max(0, NewTier)
    NewData := case (Track):
        upgrade_track.HP => player_save_data{HPTier := Tier, MakePlayerSaveData<constructor>(Old)}
        upgrade_track.Damage => player_save_data{DamageTier := Tier, MakePlayerSaveData<constructor>(Old)}
        upgrade_track.Speed => player_save_data{SpeedTier := Tier, MakePlayerSaveData<constructor>(Old)}
        upgrade_track.Luck => player_save_data{LuckTier := Tier, MakePlayerSaveData<constructor>(Old)}
        upgrade_track.Shield => player_save_data{ShieldTier := Tier, MakePlayerSaveData<constructor>(Old)}
        upgrade_track.ShardMagnet => player_save_data{ShardMagnetTier := Tier, MakePlayerSaveData<constructor>(Old)}
        upgrade_track.Reroll => player_save_data{RerollTier := Tier, MakePlayerSaveData<constructor>(Old)}
        upgrade_track.Revival => player_save_data{RevivalTier := Min(MaxRevivalTier, Tier), MakePlayerSaveData<constructor>(Old)}
        upgrade_track.Synergy => player_save_data{SynergyTier := Min(10, Tier), MakePlayerSaveData<constructor>(Old)}
    if (set SavedPlayers[Player] = NewData) {}

# Returns the percent chance (8..38) that a Free Revive card appears in the
# room-clear reward pool: 8% base + 3% per RevivalTier (max tier 10 = 38%).
GetRevivalDropChancePercent<public>(Player:player)<transacts>:int =
    ClampedTier := Min(MaxRevivalTier, Max(0, GetSave(Player).RevivalTier))
    8 + ClampedTier * 3

# -----------------------------------------------------------------------------
# Progress: rooms, escapes, rebirths
# -----------------------------------------------------------------------------

RecordRoomReached<public>(Player:player, Room:int)<transacts>:void =
    Old := GetOrInitSave(Player)
    if (Room > Old.BestRoomReached):
        if (set SavedPlayers[Player] = player_save_data{
            BestRoomReached := Room
            MakePlayerSaveData<constructor>(Old)
        }) {}

RecordRunStarted<public>(Player:player)<transacts>:void =
    Old := GetOrInitSave(Player)
    # New run: reset the crash-safe checkpoint so rooms 1..25 can bank again.
    if (set SavedPlayers[Player] = player_save_data{
        RunsStarted := Old.RunsStarted + 1
        RunGold := 0
        PendingRunShards := 0
        LastCheckpointRoom := 0
        MakePlayerSaveData<constructor>(Old)
    }) {}

RecordEscape<public>(Player:player)<transacts>:void =
    Old := GetOrInitSave(Player)
    if (set SavedPlayers[Player] = player_save_data{
        Escapes := Old.Escapes + 1
        MakePlayerSaveData<constructor>(Old)
    }) {}

# Optional prestige: after an escape, a rebirth resets hub upgrade tiers in
# exchange for a permanent rebirth bonus (bonus applied by the manager).
# Shards, escapes, best room, redeemed codes, and milestones are kept.
RecordRebirth<public>(Player:player)<transacts>:void =
    Old := GetOrInitSave(Player)
    if (set SavedPlayers[Player] = player_save_data{
        Rebirths := Old.Rebirths + 1
        HPTier := 0
        DamageTier := 0
        SpeedTier := 0
        LuckTier := 0
        ShieldTier := 0
        ShardMagnetTier := 0
        RerollTier := 0
        RevivalTier := 0
        SynergyTier := 0
        MakePlayerSaveData<constructor>(Old)
    }) {}

# -----------------------------------------------------------------------------
# Crash-safe per-room Spirit Shard auto-banking
# -----------------------------------------------------------------------------
# Called when a room is cleared. Banks that room's shards straight into the
# permanent SpiritShards balance and records the room as the checkpoint, so a
# crash, disconnect, or server hiccup never erases shards from cleared rooms.
# Idempotent: a room at or below LastCheckpointRoom is not banked twice.
# Multiplier is 2 when the player owns the durable 2x Spirit Shards boost.
AutoBankRoomShards<public>(Player:player, Room:int, Shards:int, Multiplier:int)<transacts>:int =
    Old := GetOrInitSave(Player)
    if (Room <= Old.LastCheckpointRoom):
        return 0
    Gained := Max(0, Shards) * Max(1, Multiplier)
    if (set SavedPlayers[Player] = player_save_data{
        SpiritShards := Old.SpiritShards + Gained
        LastCheckpointRoom := Room
        MakePlayerSaveData<constructor>(Old)
    }) {}
    return Gained

GetLastCheckpointRoom<public>(Player:player)<transacts>:int =
    GetSave(Player).LastCheckpointRoom

# End of run (wipe, escape, or leaving): settle any leftover pending shards, then
# clear the checkpoint. Rooms already auto-banked are not paid again.
SettleRunEnd<public>(Player:player, Multiplier:int)<transacts>:int =
    Old := GetOrInitSave(Player)
    Gained := Old.PendingRunShards * Max(1, Multiplier)
    if (set SavedPlayers[Player] = player_save_data{
        SpiritShards := Old.SpiritShards + Gained
        PendingRunShards := 0
        LastCheckpointRoom := 0
        MakePlayerSaveData<constructor>(Old)
    }) {}
    Gained

# -----------------------------------------------------------------------------
# Bitmask helpers (codes and milestones). Bits 0..30.
# -----------------------------------------------------------------------------

PowerOfTwo<public>(Bit:int)<transacts>:int =
    var Value:int = 1
    if (Bit > 0):
        for (I := 1..Bit):
            set Value *= 2
    Value

HasMaskBit<public>(Mask:int, Bit:int)<transacts>:logic =
    if (Bit < 0 or Bit > 30 or Mask < 0):
        return false
    P := PowerOfTwo(Bit)
    if (Q := Quotient[Mask, P], Mod[Q, 2] = 1):
        return true
    false

SetMaskBit<public>(Mask:int, Bit:int)<transacts>:int =
    if (Bit < 0 or Bit > 30 or HasMaskBit(Mask, Bit)?):
        return Mask
    Mask + PowerOfTwo(Bit)

HasRedeemedCode<public>(Player:player, CodeID:int)<transacts>:logic =
    HasMaskBit(GetSave(Player).RedeemedCodesMask, CodeID)

MarkCodeRedeemed<public>(Player:player, CodeID:int)<transacts>:void =
    Old := GetOrInitSave(Player)
    NewMask := SetMaskBit(Old.RedeemedCodesMask, CodeID)
    if (set SavedPlayers[Player] = player_save_data{
        RedeemedCodesMask := NewMask
        MakePlayerSaveData<constructor>(Old)
    }) {}

HasUnlockedMilestone<public>(Player:player, MilestoneID:int)<transacts>:logic =
    HasMaskBit(GetSave(Player).UnlockedMilestonesMask, MilestoneID)

# Marks a milestone unlocked. Returns true only the first time (so the reveal
# popup plays once per milestone per player).
UnlockMilestone<public>(Player:player, MilestoneID:int)<transacts>:logic =
    Old := GetOrInitSave(Player)
    if (HasMaskBit(Old.UnlockedMilestonesMask, MilestoneID)?):
        return false
    NewMask := SetMaskBit(Old.UnlockedMilestonesMask, MilestoneID)
    if (set SavedPlayers[Player] = player_save_data{
        UnlockedMilestonesMask := NewMask
        MakePlayerSaveData<constructor>(Old)
    }) {}
    true

# Milestone ID for a boss room, or 0 if the room is not a boss room.
# Unified boss schedule: Rooms 5, 10, 15, 20 (wing masters) and 25 (finale).
MilestoneForBossRoom<public>(Room:int)<transacts>:int =
    if (Room = 5):
        return 1
    if (Room = 10):
        return 2
    if (Room = 15):
        return 3
    if (Room = 20):
        return 4
    if (Room = 25):
        return 5
    0

# -----------------------------------------------------------------------------
# Persistent perks derived cleanly from RedeemedCodesMask
# (Matches CodeIDs in code_terminal_keypad.verse so perks survive reconnects)
#   ID 1  ("4092", Room 5 Boss):  +40 permanent starting Run Gold every run
#   ID 3  ("2684", Room 15 Boss): Starter weapon 1 unlock (Ember Pike)
#   ID 4  ("5319", Room 20 Boss): Starter weapon 2 unlock (Gale Chakram) + lounge seat glow
#   ID 5  ("8046", Room 25 Boss): +75 Spirit Shards + Convergence hub banner
#   ID 12 ("6621", Community):    Starter weapon 3 unlock (Tide Staff)
#   ID 13 ("9753", Community):    Lounge perk unlocked
# -----------------------------------------------------------------------------

# Permanent starting Run Gold bonus granted at the start of every run from
# redeemed codes (CodeID 1 -> +40 Run Gold).
GetStartingGoldBonusFromCodes<public>(Player:player)<transacts>:int =
    var Bonus:int = 0
    if (HasRedeemedCode(Player, 1)?):
        set Bonus += 40
    Bonus

# Returns true if the player has persistently unlocked the given starter weapon
# via terminal codes: 1 = Ember Pike (ID 3), 2 = Gale Chakram (ID 4),
# 3 = Tide Staff (ID 12).
HasStarterWeaponUnlockFromCodes<public>(Player:player, WeaponIndex:int)<transacts>:logic =
    if (WeaponIndex = 1):
        return HasRedeemedCode(Player, 3)
    if (WeaponIndex = 2):
        return HasRedeemedCode(Player, 4)
    if (WeaponIndex = 3):
        return HasRedeemedCode(Player, 12)
    false

# Total number of code-unlocked starter weapons owned by this player (0..3).
GetUnlockedStarterWeaponCountFromCodes<public>(Player:player)<transacts>:int =
    var Count:int = 0
    if (HasStarterWeaponUnlockFromCodes(Player, 1)?):
        set Count += 1
    if (HasStarterWeaponUnlockFromCodes(Player, 2)?):
        set Count += 1
    if (HasStarterWeaponUnlockFromCodes(Player, 3)?):
        set Count += 1
    Count

HasLoungeSeatGlowFromCodes<public>(Player:player)<transacts>:logic =
    HasRedeemedCode(Player, 4)

HasConvergenceBannerFromCodes<public>(Player:player)<transacts>:logic =
    HasRedeemedCode(Player, 5)

HasLoungePerkFromCodes<public>(Player:player)<transacts>:logic =
    HasRedeemedCode(Player, 13)

# -----------------------------------------------------------------------------
# Starter Elementalist Bundle bonus (once per player, persisted)
# -----------------------------------------------------------------------------

TryClaimStarterBundleBonus<public>(Player:player, Bonus:int)<transacts>:logic =
    Old := GetOrInitSave(Player)
    if (Old.StarterBundleBonusClaimed = 0):
        if (set SavedPlayers[Player] = player_save_data{
            StarterBundleBonusClaimed := 1
            SpiritShards := Old.SpiritShards + Max(0, Bonus)
            MakePlayerSaveData<constructor>(Old)
        }) {}
        return true
    false

# -----------------------------------------------------------------------------
# Bulk buy on the hub Upgrade Tables: +1, +5, or Max Affordable.
# Buys as many tiers as requested while shards cover the next tier and the tier
# is below MaxTier. Returns the number of tiers actually bought.
# -----------------------------------------------------------------------------

BulkBuyUpgrade<public>(Player:player, Track:upgrade_track, Costs:[]int, RequestedTiers:int, MaxTier:int)<transacts>:int =
    if (RequestedTiers <= 0):
        return 0
    var Bought:int = 0
    loop:
        if (Bought >= RequestedTiers):
            break
        Tier := GetUpgradeTier(Player, Track)
        if (Tier >= MaxTier):
            break
        if (Cost := Costs[Tier]):
            if (TrySpendSpiritShards(Player, Cost)?):
                SetUpgradeTier(Player, Track, Tier + 1)
                set Bought += 1
            else:
                break
        else:
            break
    Bought

# Cost of buying up to Count tiers from the current tier (for +1 / +5 table labels).
CostForNextTiers<public>(Player:player, Track:upgrade_track, Costs:[]int, Count:int, MaxTier:int)<transacts>:int =
    if (Count <= 0):
        return 0
    Tier := GetUpgradeTier(Player, Track)
    var Total:int = 0
    var Steps:int = 0
    loop:
        if (Steps >= Count or Tier + Steps >= MaxTier):
            break
        if (Cost := Costs[Tier + Steps]):
            set Total += Cost
        else:
            break
        set Steps += 1
    Total

# Number of tiers the player can currently afford on Track (for "Max Affordable" UI).
GetMaxAffordableTiers<public>(Player:player, Track:upgrade_track, Costs:[]int, MaxTier:int)<transacts>:int =
    Save := GetSave(Player)
    Tier := GetUpgradeTier(Player, Track)
    var RemainingShards:int = Save.SpiritShards
    var Affordable:int = 0
    loop:
        if (Tier + Affordable >= MaxTier):
            break
        if (Cost := Costs[Tier + Affordable], Cost >= 0, RemainingShards >= Cost):
            set RemainingShards -= Cost
            set Affordable += 1
        else:
            break
    Affordable

# Total Spirit Shard cost of buying all currently affordable tiers on Track.
CostForMaxAffordableTiers<public>(Player:player, Track:upgrade_track, Costs:[]int, MaxTier:int)<transacts>:int =
    Affordable := GetMaxAffordableTiers(Player, Track, Costs, MaxTier)
    CostForNextTiers(Player, Track, Costs, Affordable, MaxTier)

# -----------------------------------------------------------------------------
# Daily Rewards Treasure Alcove (walk-in claim, persistent streak)
# -----------------------------------------------------------------------------
# DayIdx is the UTC day index: Floor[GetSecondsSinceEpoch()] / 86400.
# Returns the streak to pay for (1..) when the claim succeeds, or 0 when the
# player already claimed today. Claiming on the next consecutive day raises the
# streak by 1 (capped at 8); any longer gap restarts the streak at 1.

GetDailyStreak<public>(Player:player)<transacts>:int =
    GetSave(Player).DailyStreak

GetDailyLastClaimDay<public>(Player:player)<transacts>:int =
    GetSave(Player).DailyLastClaimDay

TryClaimDaily<public>(Player:player, DayIdx:int)<transacts>:int =
    Old := GetOrInitSave(Player)
    if (DayIdx <= 0):
        return 0
    if (Old.DailyLastClaimDay = DayIdx):
        return 0
    var NewStreak:int = 1
    if (Old.DailyLastClaimDay > 0, DayIdx = Old.DailyLastClaimDay + 1):
        set NewStreak = Old.DailyStreak + 1
    if (NewStreak > 8):
        set NewStreak = 8
    if (NewStreak < 1):
        set NewStreak = 1
    if (set SavedPlayers[Player] = player_save_data{
        DailyLastClaimDay := DayIdx
        DailyStreak := NewStreak
        MakePlayerSaveData<constructor>(Old)
    }) {}
    NewStreak

# Spirit Shards paid for a streak: 50 on day 1, +10 per streak day, capped at 120.
DailyRewardForStreak<public>(Streak:int)<transacts>:int =
    if (Streak <= 0):
        return 0
    Reward := 50 + (Streak - 1) * 10
    if (Reward > 120):
        return 120
    Reward

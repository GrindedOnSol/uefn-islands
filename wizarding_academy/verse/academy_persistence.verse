using { /Fortnite.com/Devices }
using { /Verse.org/Simulation }

# =============================================================================
# academy_persistence.verse
# Wizarding Academy: Roguelike (original IP) - persistent player save data.
#
# UEFN 44.10 verified patterns:
#   - <final><persistable> class with immutable fields only; overridden fields
#     placed BEFORE MakeAcademySaveData<constructor>(Old).
#   - Pure <transacts> helpers (no Print, no <suspends>, no disallowed effects).
#   - O(1) Quotient[Mask, P] bitmask helpers.
#   - Includes HouseID (0=Unsorted, 1=Emberfell, 2=Stormhollow, 3=Nightbriar,
#     4=Gildedroot) and StarspireTrophyPoints for the Grand Hall Starspire Trophy leaderboard.
# =============================================================================

academy_save_data<public> := class<final><persistable>:
    Version<public>:int = 1
    # Run currency: Spell Gold earned inside the current run. Reset when a run ends.
    SpellGold<public>:int = 0
    # Persistent meta-currency: Arcane Shards, banked per cleared room (crash-safe).
    ArcaneShards<public>:int = 0
    # Permanent Grand Hall lectern upgrade tiers (0..10).
    HPTier<public>:int = 0
    DamageTier<public>:int = 0
    SpeedTier<public>:int = 0
    LuckTier<public>:int = 0
    ShieldTier<public>:int = 0
    ShardMagnetTier<public>:int = 0
    RerollTier<public>:int = 0
    # Progress counters.
    Escapes<public>:int = 0
    Rebirths<public>:int = 0
    RunsStarted<public>:int = 0
    BestRoomReached<public>:int = 0
    PendingRunShards<public>:int = 0
    # Bitmask of redeemed Rune Terminal code IDs (0..30).
    RedeemedCodesMask<public>:int = 0
    # Bitmask of boss milestones unlocked:
    # bit 1 = Room 5, bit 2 = Room 10, bit 3 = Room 15, bit 4 = Room 20, bit 5 = Room 25.
    UnlockedMilestonesMask<public>:int = 0
    # Last room whose Arcane Shards were auto-banked in the current run (0 = none).
    LastCheckpointRoom<public>:int = 0
    # Phoenix Revival tier (0..10): 8% base + 3% per tier = max 38%.
    RevivalTier<public>:int = 0
    # Tracks one-time 150 Arcane Shard bonus from Apprentice Starter Bundle.
    StarterBundleBonusClaimed<public>:logic = false
    # Academy House ID: 0=Unsorted, 1=Emberfell, 2=Stormhollow, 3=Nightbriar, 4=Gildedroot.
    HouseID<public>:int = 0
    # Lifetime Starspire Trophy points contributed by this player (earned only by playing).
    StarspireTrophyPoints<public>:int = 0
    # UTC day index of the last Daily Rewards claim (0 = never).
    DailyLastClaimDay<public>:int = 0
    # Consecutive daily reward claims.
    DailyStreak<public>:int = 0
    # Code reward Spell Gold saved for the next run.
    PendingNextRunGold<public>:int = 0

MakeAcademySaveData<public><constructor>(Old:academy_save_data)<transacts> := academy_save_data:
    Version := Old.Version
    SpellGold := Old.SpellGold
    ArcaneShards := Old.ArcaneShards
    HPTier := Old.HPTier
    DamageTier := Old.DamageTier
    SpeedTier := Old.SpeedTier
    LuckTier := Old.LuckTier
    ShieldTier := Old.ShieldTier
    ShardMagnetTier := Old.ShardMagnetTier
    RerollTier := Old.RerollTier
    Escapes := Old.Escapes
    Rebirths := Old.Rebirths
    RunsStarted := Old.RunsStarted
    BestRoomReached := Old.BestRoomReached
    PendingRunShards := Old.PendingRunShards
    RedeemedCodesMask := Old.RedeemedCodesMask
    UnlockedMilestonesMask := Old.UnlockedMilestonesMask
    LastCheckpointRoom := Old.LastCheckpointRoom
    RevivalTier := Old.RevivalTier
    StarterBundleBonusClaimed := Old.StarterBundleBonusClaimed
    HouseID := Old.HouseID
    StarspireTrophyPoints := Old.StarspireTrophyPoints
    DailyLastClaimDay := Old.DailyLastClaimDay
    DailyStreak := Old.DailyStreak
    PendingNextRunGold := Old.PendingNextRunGold

# Module-scoped persistent weak_map (1 of 4 allowed per island).
var AcademySaves:weak_map(player, academy_save_data) = map{}

upgrade_track<public> := enum{HP, Damage, Speed, Luck, Shield, ShardMagnet, Reroll, Revival}

# --- Core read/write ---------------------------------------------------------

GetOrInitSave<public>(Player:player)<transacts>:academy_save_data =
    if (Existing := AcademySaves[Player]):
        return Existing
    Fresh := academy_save_data{}
    if (set AcademySaves[Player] = Fresh) {}
    Fresh

SavePlayerData<public>(Player:player, Data:academy_save_data)<transacts>:void =
    if (set AcademySaves[Player] = Data) {}

# --- House & Starspire Trophy helpers -----------------------------------------------

SetPlayerHouse<public>(Player:player, NewHouseID:int)<transacts>:academy_save_data =
    Old := GetOrInitSave(Player)
    var Clamped:int = NewHouseID
    if (Clamped < 0):
        set Clamped = 0
    if (Clamped > 4):
        set Clamped = 4
    Updated := academy_save_data{
        HouseID := Clamped
        MakeAcademySaveData<constructor>(Old)
    }
    SavePlayerData(Player, Updated)
    Updated

GetPlayerHouse<public>(Player:player)<transacts>:int =
    GetOrInitSave(Player).HouseID

AddStarspireTrophyPoints<public>(Player:player, Points:int)<transacts>:academy_save_data =
    Old := GetOrInitSave(Player)
    if (Points <= 0):
        return Old
    Updated := academy_save_data{
        StarspireTrophyPoints := Old.StarspireTrophyPoints + Points
        MakeAcademySaveData<constructor>(Old)
    }
    SavePlayerData(Player, Updated)
    Updated

GetStarspireTrophyPoints<public>(Player:player)<transacts>:int =
    GetOrInitSave(Player).StarspireTrophyPoints

# --- Currency helpers --------------------------------------------------------

AddArcaneShards<public>(Player:player, Amount:int)<transacts>:academy_save_data =
    Old := GetOrInitSave(Player)
    if (Amount <= 0):
        return Old
    Updated := academy_save_data{
        ArcaneShards := Old.ArcaneShards + Amount
        MakeAcademySaveData<constructor>(Old)
    }
    SavePlayerData(Player, Updated)
    Updated

SpendArcaneShards<public>(Player:player, Cost:int)<transacts><decides>:academy_save_data =
    Old := GetOrInitSave(Player)
    Cost >= 0
    Old.ArcaneShards >= Cost
    Updated := academy_save_data{
        ArcaneShards := Old.ArcaneShards - Cost
        MakeAcademySaveData<constructor>(Old)
    }
    SavePlayerData(Player, Updated)
    Updated

SetSpellGold<public>(Player:player, Gold:int)<transacts>:academy_save_data =
    Old := GetOrInitSave(Player)
    var SafeGold:int = Gold
    if (SafeGold < 0):
        set SafeGold = 0
    Updated := academy_save_data{
        SpellGold := SafeGold
        MakeAcademySaveData<constructor>(Old)
    }
    SavePlayerData(Player, Updated)
    Updated

AddSpellGold<public>(Player:player, Amount:int)<transacts>:academy_save_data =
    Old := GetOrInitSave(Player)
    if (Amount <= 0):
        return Old
    SetSpellGold(Player, Old.SpellGold + Amount)

SpendSpellGold<public>(Player:player, Cost:int)<transacts><decides>:academy_save_data =
    Old := GetOrInitSave(Player)
    Cost >= 0
    Old.SpellGold >= Cost
    Updated := academy_save_data{
        SpellGold := Old.SpellGold - Cost
        MakeAcademySaveData<constructor>(Old)
    }
    SavePlayerData(Player, Updated)
    Updated

# Crash-safe room-clear banking: deposits Arcane Shards immediately and updates checkpoint.
BankRoomCheckpoint<public>(Player:player, RoomNumber:int, ShardsToBank:int)<transacts>:academy_save_data =
    Old := GetOrInitSave(Player)
    if (RoomNumber <= Old.LastCheckpointRoom):
        return Old
    var SafeShards:int = ShardsToBank
    if (SafeShards < 0):
        set SafeShards = 0
    var NewBest:int = Old.BestRoomReached
    if (RoomNumber > NewBest):
        set NewBest = RoomNumber
    Updated := academy_save_data{
        ArcaneShards := Old.ArcaneShards + SafeShards
        BestRoomReached := NewBest
        LastCheckpointRoom := RoomNumber
        PendingRunShards := 0
        MakeAcademySaveData<constructor>(Old)
    }
    SavePlayerData(Player, Updated)
    Updated

# Settles any leftover PendingRunShards and resets run-only state when a run ends.
FinalizeRun<public>(Player:player, Escaped:logic)<transacts>:academy_save_data =
    Old := GetOrInitSave(Player)
    var NewEscapes:int = Old.Escapes
    if (Escaped?):
        set NewEscapes += 1
    Updated := academy_save_data{
        SpellGold := 0
        ArcaneShards := Old.ArcaneShards + Old.PendingRunShards
        PendingRunShards := 0
        LastCheckpointRoom := 0
        Escapes := NewEscapes
        MakeAcademySaveData<constructor>(Old)
    }
    SavePlayerData(Player, Updated)
    Updated

RecordRunStart<public>(Player:player, StartingGold:int)<transacts>:academy_save_data =
    Old := GetOrInitSave(Player)
    var SafeGold:int = StartingGold
    if (SafeGold < 0):
        set SafeGold = 0
    Updated := academy_save_data{
        RunsStarted := Old.RunsStarted + 1
        SpellGold := SafeGold
        LastCheckpointRoom := 0
        ArcaneShards := Old.ArcaneShards + Old.PendingRunShards
        PendingRunShards := 0
        MakeAcademySaveData<constructor>(Old)
    }
    SavePlayerData(Player, Updated)
    Updated

RecordRebirth<public>(Player:player)<transacts>:academy_save_data =
    Old := GetOrInitSave(Player)
    Updated := academy_save_data{
        Rebirths := Old.Rebirths + 1
        HPTier := 0
        DamageTier := 0
        SpeedTier := 0
        LuckTier := 0
        ShieldTier := 0
        ShardMagnetTier := 0
        RerollTier := 0
        RevivalTier := 0
        MakeAcademySaveData<constructor>(Old)
    }
    SavePlayerData(Player, Updated)
    Updated

# --- Upgrade tier getters/setters & Bulk Buy ---------------------------------

GetUpgradeTier<public>(Data:academy_save_data, Track:upgrade_track)<transacts>:int =
    case (Track):
        upgrade_track.HP => Data.HPTier
        upgrade_track.Damage => Data.DamageTier
        upgrade_track.Speed => Data.SpeedTier
        upgrade_track.Luck => Data.LuckTier
        upgrade_track.Shield => Data.ShieldTier
        upgrade_track.ShardMagnet => Data.ShardMagnetTier
        upgrade_track.Reroll => Data.RerollTier
        upgrade_track.Revival => Data.RevivalTier

WithUpgradeTier<public>(Old:academy_save_data, Track:upgrade_track, NewTier:int)<transacts>:academy_save_data =
    var Clamped:int = NewTier
    if (Clamped < 0):
        set Clamped = 0
    if (Clamped > 10):
        set Clamped = 10
    case (Track):
        upgrade_track.HP => academy_save_data{HPTier := Clamped, MakeAcademySaveData<constructor>(Old)}
        upgrade_track.Damage => academy_save_data{DamageTier := Clamped, MakeAcademySaveData<constructor>(Old)}
        upgrade_track.Speed => academy_save_data{SpeedTier := Clamped, MakeAcademySaveData<constructor>(Old)}
        upgrade_track.Luck => academy_save_data{LuckTier := Clamped, MakeAcademySaveData<constructor>(Old)}
        upgrade_track.Shield => academy_save_data{ShieldTier := Clamped, MakeAcademySaveData<constructor>(Old)}
        upgrade_track.ShardMagnet => academy_save_data{ShardMagnetTier := Clamped, MakeAcademySaveData<constructor>(Old)}
        upgrade_track.Reroll => academy_save_data{RerollTier := Clamped, MakeAcademySaveData<constructor>(Old)}
        upgrade_track.Revival => academy_save_data{RevivalTier := Clamped, MakeAcademySaveData<constructor>(Old)}

# Phoenix Revival chance: 8% base + 3% per tier, capped at 38%.
GetRevivalDropChancePercent<public>(Player:player)<transacts>:int =
    Tier := GetOrInitSave(Player).RevivalTier
    var Chance:int = 8 + (Tier * 3)
    if (Chance > 38):
        set Chance = 38
    Chance

GetMaxAffordableTiers<public>(CurrentTier:int, Shards:int, Costs:[]int, MaxTier:int)<transacts>:int =
    var Bought:int = 0
    var Remaining:int = Shards
    var TierIdx:int = CurrentTier
    loop:
        if (TierIdx >= MaxTier):
            break
        if (TierCost := Costs[TierIdx]):
            if (Remaining >= TierCost):
                set Remaining -= TierCost
                set Bought += 1
                set TierIdx += 1
            else:
                break
        else:
            break
    Bought

CostForTiers<public>(CurrentTier:int, Count:int, Costs:[]int, MaxTier:int)<transacts>:int =
    var Total:int = 0
    var Added:int = 0
    var TierIdx:int = CurrentTier
    loop:
        if (Added >= Count or TierIdx >= MaxTier):
            break
        if (TierCost := Costs[TierIdx]):
            set Total += TierCost
            set Added += 1
            set TierIdx += 1
        else:
            break
    Total

CostForMaxAffordableTiers<public>(CurrentTier:int, Shards:int, Costs:[]int, MaxTier:int)<transacts>:int =
    Affordable := GetMaxAffordableTiers(CurrentTier, Shards, Costs, MaxTier)
    CostForTiers(CurrentTier, Affordable, Costs, MaxTier)

# Purchases up to RequestedCount tiers (use RequestedCount >= MaxTier for Max Affordable).
# Returns number of tiers actually purchased (0 if cannot afford even 1 or already maxed).
BulkBuyUpgrade<public>(Player:player, Track:upgrade_track, RequestedCount:int, Costs:[]int, MaxTier:int)<transacts>:int =
    if (RequestedCount <= 0):
        return 0
    Old := GetOrInitSave(Player)
    CurTier := GetUpgradeTier(Old, Track)
    MaxAff := GetMaxAffordableTiers(CurTier, Old.ArcaneShards, Costs, MaxTier)
    if (MaxAff <= 0):
        return 0
    var ToBuy:int = RequestedCount
    if (ToBuy > MaxAff):
        set ToBuy = MaxAff
    TotalCost := CostForTiers(CurTier, ToBuy, Costs, MaxTier)
    if (Old.ArcaneShards < TotalCost):
        return 0
    WithTier := WithUpgradeTier(Old, Track, CurTier + ToBuy)
    FinalSave := academy_save_data{
        ArcaneShards := Old.ArcaneShards - TotalCost
        MakeAcademySaveData<constructor>(WithTier)
    }
    SavePlayerData(Player, FinalSave)
    ToBuy

# --- Bitmask helpers (O(1) Quotient) -----------------------------------------

Pow2<public>(BitIndex:int)<transacts>:int =
    if (BitIndex <= 0):
        return 1
    var Val:int = 1
    for (Step := 1..BitIndex):
        set Val *= 2
    Val

HasBit<public>(Mask:int, BitIndex:int)<transacts><decides>:void =
    BitIndex >= 0
    BitIndex <= 30
    P := Pow2(BitIndex)
    Q := Quotient[Mask, P]
    Mod[Q, 2] = 1

SetBit<public>(Mask:int, BitIndex:int)<transacts>:int =
    if (BitIndex < 0 or BitIndex > 30):
        return Mask
    if (HasBit[Mask, BitIndex]):
        return Mask
    Mask + Pow2(BitIndex)

# --- Rune Terminal code & milestone helpers ----------------------------------

HasRedeemedCode<public>(Player:player, CodeID:int)<transacts><decides>:void =
    Data := GetOrInitSave(Player)
    HasBit[Data.RedeemedCodesMask, CodeID]

MarkCodeRedeemed<public>(Player:player, CodeID:int)<transacts>:academy_save_data =
    Old := GetOrInitSave(Player)
    NewMask := SetBit(Old.RedeemedCodesMask, CodeID)
    Updated := academy_save_data{
        RedeemedCodesMask := NewMask
        MakeAcademySaveData<constructor>(Old)
    }
    SavePlayerData(Player, Updated)
    Updated

HasUnlockedMilestone<public>(Player:player, MilestoneBit:int)<transacts><decides>:void =
    Data := GetOrInitSave(Player)
    HasBit[Data.UnlockedMilestonesMask, MilestoneBit]

UnlockMilestone<public>(Player:player, MilestoneBit:int)<transacts>:academy_save_data =
    Old := GetOrInitSave(Player)
    NewMask := SetBit(Old.UnlockedMilestonesMask, MilestoneBit)
    Updated := academy_save_data{
        UnlockedMilestonesMask := NewMask
        MakeAcademySaveData<constructor>(Old)
    }
    SavePlayerData(Player, Updated)
    Updated

# --- Derived code-reward perk helpers ----------------------------------------

# Code 1 (2718, Room 5 Thornmaw) grants +40 permanent starting Spell Gold every run.
GetPermanentStartingGoldBonus<public>(Player:player)<transacts>:int =
    if (HasRedeemedCode[Player, 1]):
        return 40
    0

# Code 3 (8492) unlocks Stormglass Wand; Code 4 (1573) unlocks Nightbriar Wand;
# Code 12 (2864) unlocks Gildedroot Wand.
HasUnlockedStormglassWand<public>(Player:player)<transacts><decides>:void =
    HasRedeemedCode[Player, 3]

HasUnlockedNightbriarWand<public>(Player:player)<transacts><decides>:void =
    HasRedeemedCode[Player, 4]

HasUnlockedGildedrootWand<public>(Player:player)<transacts><decides>:void =
    HasRedeemedCode[Player, 12]

# Code 4 (1573) or Code 13 (9137) unlocks the Grand Hall Lounge seat glow.
HasLoungeSeatGlow<public>(Player:player)<transacts><decides>:void =
    HasRedeemedCode[Player, 4] or HasRedeemedCode[Player, 13]

# Code 5 (9264, Room 25 Dark Archmage) unlocks the Academy Champion Banner.
HasChampionBanner<public>(Player:player)<transacts><decides>:void =
    HasRedeemedCode[Player, 5]

# --- Starter bundle one-time bonus guard -------------------------------------

HasClaimedStarterBundleBonus<public>(Player:player)<transacts><decides>:void =
    GetOrInitSave(Player).StarterBundleBonusClaimed?

MarkStarterBundleBonusClaimed<public>(Player:player)<transacts>:academy_save_data =
    Old := GetOrInitSave(Player)
    Updated := academy_save_data{
        StarterBundleBonusClaimed := true
        MakeAcademySaveData<constructor>(Old)
    }
    SavePlayerData(Player, Updated)
    Updated

# --- Daily Rewards and persistent code rewards --------------------------------

DailyRewardForStreak<public>(Streak:int)<transacts>:int =
    if (Streak <= 0):
        return 0
    Min(120, 50 + (Streak - 1) * 10)

# Returns the new streak, or 0 if today's reward cannot be claimed.
# Currency and the claim record are written in one persistent update.
TryClaimDaily<public>(Player:player, DayIdx:int)<transacts>:int =
    Old := GetOrInitSave(Player)
    if (DayIdx <= 0 or DayIdx <= Old.DailyLastClaimDay):
        return 0
    var NewStreak:int = 1
    if (Old.DailyLastClaimDay > 0 and DayIdx = Old.DailyLastClaimDay + 1):
        set NewStreak = Old.DailyStreak + 1
    Updated := academy_save_data{
        DailyLastClaimDay := DayIdx
        DailyStreak := NewStreak
        ArcaneShards := Old.ArcaneShards + DailyRewardForStreak(NewStreak)
        MakeAcademySaveData<constructor>(Old)
    }
    SavePlayerData(Player, Updated)
    NewStreak

AddPendingNextRunGold<public>(Player:player, Amount:int)<transacts>:void =
    Old := GetOrInitSave(Player)
    if (Amount > 0):
        SavePlayerData(Player, academy_save_data{
            PendingNextRunGold := Old.PendingNextRunGold + Amount
            MakeAcademySaveData<constructor>(Old)
        })

TakePendingNextRunGold<public>(Player:player)<transacts>:int =
    Old := GetOrInitSave(Player)
    if (Old.PendingNextRunGold > 0):
        SavePlayerData(Player, academy_save_data{
            PendingNextRunGold := 0
            MakeAcademySaveData<constructor>(Old)
        })
    Old.PendingNextRunGold

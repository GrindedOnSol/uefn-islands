using { /Fortnite.com/Devices }
using { /Verse.org/Simulation }

# =============================================================================
# demon_rush_persistence.verse
# Demon Rush Endless (official KPop Demon Hunters UEFN brand template)
# Persistent per-player account data + shared Monster Part wallet helpers.
#
# Persisted (weak_map(player, demon_rush_save), module-scoped):
#   - LifetimeLevel (1..20) + LifetimeXP  (account rank, Demon Rush style)
#   - PermanentPerksMask                  (bitmask of account-level perk unlocks)
#   - BestEndlessWave, BestScore, LongestSurvivalSeconds (Endless leaderboard)
#   - BossClears, RunsPlayed, Victories
#   - BankedMonsterParts                  (lifetime Monster Parts earned)
#
# UEFN 44.10 patterns (same as the verified academy_persistence module):
#   - <final><persistable> class, immutable fields only.
#   - MakeDemonRushSave<constructor>(Old) copies every field; overrides go first.
#   - Pure <transacts> helpers: no Print, no Sleep, no device calls.
#   - O(1) bitmask helpers built on Quotient.
# =============================================================================

demon_rush_save<public> := class<final><persistable>:
    Version<public>:int = 1
    # Account rank 1..20 and the lifetime XP that drives it.
    LifetimeLevel<public>:int = 1
    LifetimeXP<public>:int = 0
    # Bitmask of permanent account-level perk unlocks (bit = unlock index 0..15).
    PermanentPerksMask<public>:int = 0
    # Endless Demon Rush leaderboard records.
    BestEndlessWave<public>:int = 0
    BestScore<public>:int = 0
    LongestSurvivalSeconds<public>:int = 0
    # Progress counters.
    BossClears<public>:int = 0
    RunsPlayed<public>:int = 0
    Victories<public>:int = 0
    BankedMonsterParts<public>:int = 0
    TotalEliminations<public>:int = 0

MakeDemonRushSave<public><constructor>(Old:demon_rush_save)<transacts> := demon_rush_save:
    Version := Old.Version
    LifetimeLevel := Old.LifetimeLevel
    LifetimeXP := Old.LifetimeXP
    PermanentPerksMask := Old.PermanentPerksMask
    BestEndlessWave := Old.BestEndlessWave
    BestScore := Old.BestScore
    LongestSurvivalSeconds := Old.LongestSurvivalSeconds
    BossClears := Old.BossClears
    RunsPlayed := Old.RunsPlayed
    Victories := Old.Victories
    BankedMonsterParts := Old.BankedMonsterParts
    TotalEliminations := Old.TotalEliminations

# Module-scoped persistent weak_map (counts toward the island persistable limit).
var DemonRushSaves:weak_map(player, demon_rush_save) = map{}

# --- Shared run wallet (session only, not persisted) -------------------------
# Monster Parts collected during the current run. Shared by the wave manager,
# the perk engine (paid rerolls) and the vending / ally module (purchases).
var DemonRushRunParts:[player]int = map{}

GetRunMonsterParts<public>(Player:player)<transacts>:int =
    if (Parts := DemonRushRunParts[Player]):
        return Parts
    0

AddRunMonsterParts<public>(Player:player, Amount:int)<transacts>:int =
    Current := GetRunMonsterParts(Player)
    if (Amount <= 0):
        return Current
    NewParts := Current + Amount
    if (set DemonRushRunParts[Player] = NewParts) {}
    NewParts

SpendRunMonsterParts<public>(Player:player, Cost:int)<transacts><decides>:int =
    Cost >= 0
    Current := GetRunMonsterParts(Player)
    Current >= Cost
    NewParts := Current - Cost
    if (set DemonRushRunParts[Player] = NewParts) {}
    NewParts

ResetRunMonsterParts<public>(Player:player)<transacts>:void =
    if (set DemonRushRunParts[Player] = 0) {}

# --- Core read/write ---------------------------------------------------------

GetOrInitDemonRushSave<public>(Player:player)<transacts>:demon_rush_save =
    if (Existing := DemonRushSaves[Player]):
        return Existing
    Fresh := demon_rush_save{}
    if (set DemonRushSaves[Player] = Fresh) {}
    Fresh

SaveDemonRushData<public>(Player:player, Data:demon_rush_save)<transacts>:void =
    if (set DemonRushSaves[Player] = Data) {}

# --- Bitmask helpers ---------------------------------------------------------

DemonRushBitPower<public>(Bit:int)<transacts>:int =
    var P:int = 1
    if (Bit > 0):
        for (I := 1..Bit):
            set P = P * 2
    P

DemonRushHasBit<public>(Mask:int, Bit:int)<transacts><decides>:void =
    Bit >= 0
    Bit <= 30
    P := DemonRushBitPower(Bit)
    Q := Quotient[Mask, P]
    Mod[Q, 2] = 1

DemonRushSetBit<public>(Mask:int, Bit:int)<transacts>:int =
    if (DemonRushHasBit[Mask, Bit]):
        return Mask
    if (Bit < 0 or Bit > 30):
        return Mask
    Mask + DemonRushBitPower(Bit)

# --- Lifetime Level (1..20) --------------------------------------------------
# XP needed to go from Level L to L+1: 400 + 150 * (L - 1).

DemonRushXPForNextLevel<public>(Level:int)<transacts>:int =
    var L:int = Level
    if (L < 1):
        set L = 1
    400 + 150 * (L - 1)

ComputeLifetimeLevel<public>(TotalXP:int)<transacts>:int =
    var Level:int = 1
    var Remaining:int = TotalXP
    loop:
        if (Level >= 20):
            break
        Need := DemonRushXPForNextLevel(Level)
        if (Remaining < Need):
            break
        set Remaining -= Need
        set Level += 1
    Level

GetLifetimeLevel<public>(Player:player)<transacts>:int =
    GetOrInitDemonRushSave(Player).LifetimeLevel

GetLifetimeXP<public>(Player:player)<transacts>:int =
    GetOrInitDemonRushSave(Player).LifetimeXP

# Permanent account-level unlock table (bit index -> Lifetime Level required):
#   0 AerialAffinity      L2   aerial perks +50% draft weight
#   1 StartingParts       L3   +25 Monster Parts at run start
#   2 ExtraFreeReroll     L4   +1 free reroll per perk draft
#   3 StartSpringleg      L5   start every run with Springleg x1
#   4 PartsBonus10        L6   +10% Monster Parts from eliminations
#   5 StartFeatherfall    L7   start every run with Featherfall Gravity x1
#   6 AllyDiscount        L8   HUNTR/X ally hiring -25%
#   7 StartBreathControl  L9   start every run with Breath Control x1
#   8 FourthChoice        L10  perk drafts offer 4 cards instead of 3
#   9 MythicHeadstart     L11  Rumi's Empowered Sword granted at run start
#  10 StartTripleAirDash  L12  start every run with Triple Air Dash x1
#  11 CheapRerolls        L13  paid rerolls cost 25% less
#  12 StartMaskstep       L14  start every run with Maskstep x1
#  13 PartsBonus20        L16  +20% Monster Parts from eliminations
#  14 StartSkyboundLeap   L18  start every run with Skybound Leap x1
#  15 HonmoonAscendant    L20  start every run with Sky Choir synergy active
GetPermanentUnlockLevel<public>(UnlockBit:int)<transacts>:int =
    case (UnlockBit):
        0 => 2
        1 => 3
        2 => 4
        3 => 5
        4 => 6
        5 => 7
        6 => 8
        7 => 9
        8 => 10
        9 => 11
        10 => 12
        11 => 13
        12 => 14
        13 => 16
        14 => 18
        15 => 20
        _ => 99

ComputePermanentUnlockMask<public>(Level:int)<transacts>:int =
    var Mask:int = 0
    for (Bit := 0..15):
        if (Level >= GetPermanentUnlockLevel(Bit)):
            set Mask = DemonRushSetBit(Mask, Bit)
    Mask

HasPermanentUnlock<public>(Player:player, UnlockBit:int)<transacts><decides>:void =
    DemonRushHasBit[GetOrInitDemonRushSave(Player).PermanentPerksMask, UnlockBit]

GetPermanentPerksMask<public>(Player:player)<transacts>:int =
    GetOrInitDemonRushSave(Player).PermanentPerksMask

AddLifetimeXP<public>(Player:player, Amount:int)<transacts>:demon_rush_save =
    Old := GetOrInitDemonRushSave(Player)
    if (Amount <= 0):
        return Old
    NewXP := Old.LifetimeXP + Amount
    NewLevel := ComputeLifetimeLevel(NewXP)
    NewMask := ComputePermanentUnlockMask(NewLevel)
    Updated := demon_rush_save{
        LifetimeXP := NewXP
        LifetimeLevel := NewLevel
        PermanentPerksMask := NewMask
        MakeDemonRushSave<constructor>(Old)
    }
    SaveDemonRushData(Player, Updated)
    Updated

# --- Run lifecycle -----------------------------------------------------------

RecordRunStarted<public>(Player:player)<transacts>:demon_rush_save =
    Old := GetOrInitDemonRushSave(Player)
    Updated := demon_rush_save{
        RunsPlayed := Old.RunsPlayed + 1
        MakeDemonRushSave<constructor>(Old)
    }
    SaveDemonRushData(Player, Updated)
    Updated

RecordBossClear<public>(Player:player)<transacts>:demon_rush_save =
    Old := GetOrInitDemonRushSave(Player)
    Updated := demon_rush_save{
        BossClears := Old.BossClears + 1
        Victories := Old.Victories + 1
        MakeDemonRushSave<constructor>(Old)
    }
    SaveDemonRushData(Player, Updated)
    Updated

# Records the end of a run (death in Endless, or leaving). Updates all records.
RecordRunEnded<public>(Player:player, Score:int, EndlessWave:int, SurvivalSeconds:int, Eliminations:int, PartsEarned:int)<transacts>:demon_rush_save =
    Old := GetOrInitDemonRushSave(Player)
    var NewBestScore:int = Old.BestScore
    if (Score > NewBestScore):
        set NewBestScore = Score
    var NewBestWave:int = Old.BestEndlessWave
    if (EndlessWave > NewBestWave):
        set NewBestWave = EndlessWave
    var NewLongest:int = Old.LongestSurvivalSeconds
    if (SurvivalSeconds > NewLongest):
        set NewLongest = SurvivalSeconds
    var SafeElims:int = Eliminations
    if (SafeElims < 0):
        set SafeElims = 0
    var SafeParts:int = PartsEarned
    if (SafeParts < 0):
        set SafeParts = 0
    Updated := demon_rush_save{
        BestScore := NewBestScore
        BestEndlessWave := NewBestWave
        LongestSurvivalSeconds := NewLongest
        TotalEliminations := Old.TotalEliminations + SafeElims
        BankedMonsterParts := Old.BankedMonsterParts + SafeParts
        MakeDemonRushSave<constructor>(Old)
    }
    SaveDemonRushData(Player, Updated)
    Updated

GetBestScore<public>(Player:player)<transacts>:int =
    GetOrInitDemonRushSave(Player).BestScore

GetBestEndlessWave<public>(Player:player)<transacts>:int =
    GetOrInitDemonRushSave(Player).BestEndlessWave

GetLongestSurvivalSeconds<public>(Player:player)<transacts>:int =
    GetOrInitDemonRushSave(Player).LongestSurvivalSeconds

GetBossClears<public>(Player:player)<transacts>:int =
    GetOrInitDemonRushSave(Player).BossClears

# Starting Monster Parts granted by the StartingParts unlock (bit 1).
GetStartingMonsterPartsBonus<public>(Player:player)<transacts>:int =
    if (HasPermanentUnlock[Player, 1]):
        return 25
    0

# Monster Part elimination bonus percent from unlocks (bits 4 and 13).
GetMonsterPartBonusPercent<public>(Player:player)<transacts>:int =
    var Pct:int = 0
    if (HasPermanentUnlock[Player, 4]):
        set Pct += 10
    if (HasPermanentUnlock[Player, 13]):
        set Pct += 20
    Pct

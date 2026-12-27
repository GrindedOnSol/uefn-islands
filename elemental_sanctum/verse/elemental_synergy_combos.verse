using { /Fortnite.com/Devices }
using { /Fortnite.com/Characters }
using { /Verse.org/Simulation }
using { /UnrealEngine.com/Temporary/Diagnostics }

# =============================================================================
# elemental_synergy_combos.verse
# Implements all 6 cross-element synergy combos for Elemental Sanctum: Roguelike:
#   1. Inferno Vortex   (Fire + Air)   : +15% damage bonus & fiery vortex burst on elim
#   2. Quicksand Snare  (Water + Earth): +25 max shield & +15 shield on room entry
#   3. Steam Veil       (Fire + Water) : +12 shield on elim & +20 shield on room clear
#   4. Shatter Step     (Earth + Air)  : +20 max HP & +15 shield burst on room entry
#   5. Magma Heart      (Fire + Earth) : +30 max HP & +20% damage bonus aura
#   6. Mistwalk         (Water + Air)  : +20 max shield & +25 shield on room clear
#
# Wired into elemental_roguelike_manager.verse via @editable SynergyController.
# =============================================================================

synergy_id<public> := enum:
    InfernoVortex
    QuicksandSnare
    SteamVeil
    ShatterStep
    MagmaHeart
    Mistwalk

synergy_def<public> := struct:
    ID:synergy_id
    Name:string
    ElementA:sanctum_element
    ElementB:sanctum_element
    Summary:string
    BonusMaxHP:float
    BonusMaxShield:float
    OnElimShield:float
    OnRoomEntryShield:float
    OnRoomClearShield:float
    DamageBonusPct:int

elemental_synergy_controller<public> := class(creative_device):

    # --- Devices (wire in UEFN) ----------------------------------------------
    @editable SynergyHUD:hud_message_device = hud_message_device{}
    @editable SynergyAudio:audio_player_device = audio_player_device{}
    # Optional VFX spawners (index 0..5 matching synergy_id order).
    @editable SynergyVFX:[]vfx_spawner_device = array{}

    # --- Catalog of all 6 cross-element combos -------------------------------
    Synergies:[]synergy_def = array{
        synergy_def{
            ID := synergy_id.InfernoVortex, Name := "Inferno Vortex",
            ElementA := sanctum_element.Fire, ElementB := sanctum_element.Air,
            Summary := "Fire + Air: +15% damage & fiery vortex burst on elimination",
            BonusMaxHP := 0.0, BonusMaxShield := 0.0, OnElimShield := 0.0,
            OnRoomEntryShield := 0.0, OnRoomClearShield := 0.0, DamageBonusPct := 15
        }
        synergy_def{
            ID := synergy_id.QuicksandSnare, Name := "Quicksand Snare",
            ElementA := sanctum_element.Water, ElementB := sanctum_element.Earth,
            Summary := "Water + Earth: +25 max shield & +15 shield at room start",
            BonusMaxHP := 0.0, BonusMaxShield := 25.0, OnElimShield := 0.0,
            OnRoomEntryShield := 15.0, OnRoomClearShield := 0.0, DamageBonusPct := 0
        }
        synergy_def{
            ID := synergy_id.SteamVeil, Name := "Steam Veil",
            ElementA := sanctum_element.Fire, ElementB := sanctum_element.Water,
            Summary := "Fire + Water: +12 shield per elimination & +20 shield on room clear",
            BonusMaxHP := 0.0, BonusMaxShield := 0.0, OnElimShield := 12.0,
            OnRoomEntryShield := 0.0, OnRoomClearShield := 20.0, DamageBonusPct := 0
        }
        synergy_def{
            ID := synergy_id.ShatterStep, Name := "Shatter Step",
            ElementA := sanctum_element.Earth, ElementB := sanctum_element.Air,
            Summary := "Earth + Air: +20 max HP & +15 shield burst at room start",
            BonusMaxHP := 20.0, BonusMaxShield := 0.0, OnElimShield := 0.0,
            OnRoomEntryShield := 15.0, OnRoomClearShield := 0.0, DamageBonusPct := 0
        }
        synergy_def{
            ID := synergy_id.MagmaHeart, Name := "Magma Heart",
            ElementA := sanctum_element.Fire, ElementB := sanctum_element.Earth,
            Summary := "Fire + Earth: +30 max HP & +20% bonus damage",
            BonusMaxHP := 30.0, BonusMaxShield := 0.0, OnElimShield := 0.0,
            OnRoomEntryShield := 0.0, OnRoomClearShield := 0.0, DamageBonusPct := 20
        }
        synergy_def{
            ID := synergy_id.Mistwalk, Name := "Mistwalk",
            ElementA := sanctum_element.Water, ElementB := sanctum_element.Air,
            Summary := "Water + Air: +20 max shield & +25 shield on room clear",
            BonusMaxHP := 0.0, BonusMaxShield := 20.0, OnElimShield := 0.0,
            OnRoomEntryShield := 0.0, OnRoomClearShield := 25.0, DamageBonusPct := 0
        }
    }

    # Active synergies per player during the current run (not persisted).
    var ActiveSynergies:[player][]synergy_id = map{}
    # Elemental Synergy booth tier per player (0..10). Each tier adds +2% to synergy effects.
    var SynergyPowerTier:[player]int = map{}

    # --- Element detection from boon IDs (E1..E6, W1..W6, F1..F6, A1..A6) ---

    HasElementInBoons(HeldBoons:[]string, Target:sanctum_element)<transacts>:logic =
        Prefix := ElementPrefix(Target)
        for (BoonID : HeldBoons):
            if (FirstChar := BoonID[0], PrefixChar := Prefix[0], FirstChar = PrefixChar):
                return true
        false

    ElementPrefix(E:sanctum_element)<transacts>:string =
        case (E):
            sanctum_element.Earth => "E"
            sanctum_element.Water => "W"
            sanctum_element.Fire => "F"
            sanctum_element.Air => "A"
            sanctum_element.Sanctum => "S"

    HasSynergyActive(Player:player, ID:synergy_id)<transacts>:logic =
        if (List := ActiveSynergies[Player]):
            for (Existing : List):
                if (Existing = ID):
                    return true
        false

    SynergyIndex(ID:synergy_id):int =
        case (ID):
            synergy_id.InfernoVortex => 0
            synergy_id.QuicksandSnare => 1
            synergy_id.SteamVeil => 2
            synergy_id.ShatterStep => 3
            synergy_id.MagmaHeart => 4
            synergy_id.Mistwalk => 5

    # --- Public lifecycle API (called by elemental_roguelike_manager) --------


    SetSynergyPowerTier<public>(Player:player, Tier:int):void =
        if (set SynergyPowerTier[Player] = Min(10, Max(0, Tier))) {}

    # 100 at tier 0, up to 120 at tier 10.
    SynergyScalePercent(Player:player)<transacts>:int =
        var Tier:int = 0
        if (Existing := SynergyPowerTier[Player]):
            set Tier = Existing
        100 + Tier * 2

    ScaleFloat(Value:float, Pct:int)<transacts>:float =
        Value * (Pct * 1.0) / 100.0

    ResetPlayerSynergies<public>(Player:player):void =
        if (set ActiveSynergies[Player] = array{}) {}

    # Evaluates held boons after a pick, activates any newly completed combos,
    # applies their immediate max HP / shield bonuses, and announces them on HUD.
    EvaluateSynergies<public>(Player:player, HeldBoons:[]string):[]synergy_id =
        var NewlyUnlocked:[]synergy_id = array{}
        var Current:[]synergy_id = array{}
        if (Existing := ActiveSynergies[Player]):
            set Current = Existing

        for (Def : Synergies):
            if (not HasSynergyActive(Player, Def.ID)?):
                if (HasElementInBoons(HeldBoons, Def.ElementA)?, HasElementInBoons(HeldBoons, Def.ElementB)?):
                    set Current += array{Def.ID}
                    set NewlyUnlocked += array{Def.ID}
                    ApplyImmediateSynergyStats(Player, Def, SynergyScalePercent(Player))
                    AnnounceSynergyUnlocked(Player, Def)

        if (set ActiveSynergies[Player] = Current) {}
        NewlyUnlocked

    # Returns the name of the first synergy that picking CandidateElement would complete,
    # or "" if none. Used to tag boon offer cards ("Completes Synergy: ...").
    WouldCompleteSynergy<public>(Player:player, HeldBoons:[]string, CandidateElement:sanctum_element):string =
        for (Def : Synergies):
            if (not HasSynergyActive(Player, Def.ID)?):
                if (Def.ElementA = CandidateElement, HasElementInBoons(HeldBoons, Def.ElementB)?):
                    return Def.Name
                if (Def.ElementB = CandidateElement, HasElementInBoons(HeldBoons, Def.ElementA)?):
                    return Def.Name
        ""

    OnPlayerEnteredRoom<public>(Player:player):void =
        if (List := ActiveSynergies[Player], FortChar := Player.GetFortCharacter[]):
            var ShieldGain:float = 0.0
            for (ID : List):
                for (Def : Synergies, Def.ID = ID):
                    set ShieldGain += ScaleFloat(Def.OnRoomEntryShield, SynergyScalePercent(Player))
            if (ShieldGain > 0.0):
                NewShield := Min(FortChar.GetMaxShield(), FortChar.GetShield() + ShieldGain)
                FortChar.SetShield(NewShield)

    OnPlayerEliminatedEnemy<public>(Player:player):void =
        if (List := ActiveSynergies[Player], FortChar := Player.GetFortCharacter[]):
            var ShieldGain:float = 0.0
            for (ID : List):
                for (Def : Synergies, Def.ID = ID):
                    set ShieldGain += ScaleFloat(Def.OnElimShield, SynergyScalePercent(Player))
                    if (Def.ID = synergy_id.InfernoVortex):
                        TriggerSynergyVFX(Def.ID)
            if (ShieldGain > 0.0):
                NewShield := Min(FortChar.GetMaxShield(), FortChar.GetShield() + ShieldGain)
                FortChar.SetShield(NewShield)

    OnPlayerRoomCleared<public>(Player:player):void =
        if (List := ActiveSynergies[Player], FortChar := Player.GetFortCharacter[]):
            var ShieldGain:float = 0.0
            for (ID : List):
                for (Def : Synergies, Def.ID = ID):
                    set ShieldGain += ScaleFloat(Def.OnRoomClearShield, SynergyScalePercent(Player))
            if (ShieldGain > 0.0):
                NewShield := Min(FortChar.GetMaxShield(), FortChar.GetShield() + ShieldGain)
                FortChar.SetShield(NewShield)

    GetActiveSynergyCount<public>(Player:player):int =
        if (List := ActiveSynergies[Player]):
            return List.Length
        0

    GetTotalDamageBonusPct<public>(Player:player):int =
        var Total:int = 0
        if (List := ActiveSynergies[Player]):
            for (ID : List):
                for (Def : Synergies, Def.ID = ID):
                    set Total += Def.DamageBonusPct
        if (Scaled := Quotient[Total * SynergyScalePercent(Player), 100]):
            return Scaled
        Total

    GetActiveSynergySummary<public>(Player:player):string =
        Count := GetActiveSynergyCount(Player)
        if (Count = 0):
            return "Synergies: 0/6"
        "Synergies: {Count}/6"

    # --- Internal effect helpers --------------------------------------------

    ApplyImmediateSynergyStats(Player:player, Def:synergy_def, ScalePct:int):void =
        if (FortChar := Player.GetFortCharacter[]):
            if (Def.BonusMaxHP > 0.0):
                BonusHP := ScaleFloat(Def.BonusMaxHP, ScalePct)
                NewMaxHP := FortChar.GetMaxHealth() + BonusHP
                FortChar.SetMaxHealth(NewMaxHP)
                FortChar.SetHealth(Min(NewMaxHP, FortChar.GetHealth() + BonusHP))
            if (Def.BonusMaxShield > 0.0):
                BonusShield := ScaleFloat(Def.BonusMaxShield, ScalePct)
                NewMaxShield := FortChar.GetMaxShield() + BonusShield
                FortChar.SetMaxShield(NewMaxShield)
                FortChar.SetShield(Min(NewMaxShield, FortChar.GetShield() + BonusShield))

    AnnounceSynergyUnlocked(Player:player, Def:synergy_def):void =
        SynergyHUD.Show(Player, SynergyText.ComboUnlocked(Def.Name, Def.Summary), ?DisplayTime := 5.0)
        SynergyAudio.Play()
        TriggerSynergyVFX(Def.ID)
        Print("Synergy unlocked: {Def.Name} ({Def.Summary})")

    TriggerSynergyVFX(ID:synergy_id):void =
        Idx := SynergyIndex(ID)
        if (VFX := SynergyVFX[Idx]):
            VFX.Enable()

SynergyText<public> := module:
    ComboUnlocked<public><localizes>(Name:string, Summary:string):message = "SYNERGY UNLOCKED: {Name} - {Summary}"

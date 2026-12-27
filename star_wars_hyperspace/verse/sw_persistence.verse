using { /Fortnite.com/Devices }
using { /Fortnite.com/Characters }
using { /Fortnite.com/UI }
using { /Verse.org/Simulation }
using { /Verse.org/SpatialMath }
using { /UnrealEngine.com/Temporary/UI }

# Unified Hyperspace V2. Exactly two persistent player maps (limit: four).
# Existing V1 field names are preserved; new fields have defaults.

sw_player_save<public> := class<final><persistable>:
    Version<public>:int = 1
    BeskarCredits<public>:int = 0
    Holocrons<public>:int = 0
    RunCredits<public>:int = 0
    LightForceXP<public>:int = 0
    DarkForceXP<public>:int = 0
    PathID<public>:int = 0
    ShieldTier<public>:int = 0
    SalvageTier<public>:int = 0
    DamageTier<public>:int = 0
    ThrusterTier<public>:int = 0
    HPTier<public>:int = 0
    LuckTier<public>:int = 0
    RevivalTier<public>:int = 0
    NavInsightTier<public>:int = 0
    BestRoomCleared<public>:int = 0
    BestEndlessWave<public>:int = 0
    RunsStarted<public>:int = 0
    GauntletClears<public>:int = 0
    DailyStreak<public>:int = 0
    BestDailyStreak<public>:int = 0
    LastDailyDay<public>:int = 0
    RedeemedCodesMask<public>:int = 0
    UnlockedMilestonesMask<public>:int = 0
    LastCheckpointRoom<public>:int = 0
    HolocronStarterClaimed<public>:logic = false
    LegendBundleClaimed<public>:logic = false
    ReviveTokens<public>:int = 0
    NextRunCredits<public>:int = 0
    NextRunShield<public>:int = 0
    HolocronMastery<public>:int = 0

MakeSWPlayerSave<public><constructor>(Old:sw_player_save)<transacts> := sw_player_save:
    Version := Old.Version
    BeskarCredits := Old.BeskarCredits
    Holocrons := Old.Holocrons
    RunCredits := Old.RunCredits
    LightForceXP := Old.LightForceXP
    DarkForceXP := Old.DarkForceXP
    PathID := Old.PathID
    ShieldTier := Old.ShieldTier
    SalvageTier := Old.SalvageTier
    DamageTier := Old.DamageTier
    ThrusterTier := Old.ThrusterTier
    HPTier := Old.HPTier
    LuckTier := Old.LuckTier
    RevivalTier := Old.RevivalTier
    NavInsightTier := Old.NavInsightTier
    BestRoomCleared := Old.BestRoomCleared
    BestEndlessWave := Old.BestEndlessWave
    RunsStarted := Old.RunsStarted
    GauntletClears := Old.GauntletClears
    DailyStreak := Old.DailyStreak
    BestDailyStreak := Old.BestDailyStreak
    LastDailyDay := Old.LastDailyDay
    RedeemedCodesMask := Old.RedeemedCodesMask
    UnlockedMilestonesMask := Old.UnlockedMilestonesMask
    LastCheckpointRoom := Old.LastCheckpointRoom
    HolocronStarterClaimed := Old.HolocronStarterClaimed
    LegendBundleClaimed := Old.LegendBundleClaimed
    ReviveTokens := Old.ReviveTokens
    NextRunCredits := Old.NextRunCredits
    NextRunShield := Old.NextRunShield
    HolocronMastery := Old.HolocronMastery

var SWPlayerSaves:weak_map(player, sw_player_save) = map{}

sw_ship_save<public> := class<final><persistable>:
    Version<public>:int = 1
    HyperdriveTier<public>:int = 0
    HullArmorTier<public>:int = 0
    QuadLaserTier<public>:int = 0
    AstromechTier<public>:int = 0
    CargoHoldTier<public>:int = 0
    PlanetsClearedMask<public>:int = 0
    DeathStarCleared<public>:logic = false
    BestEndlessJump<public>:int = 0
    HyperspaceJumps<public>:int = 0
    SmugglingStashClaimed<public>:logic = false
    ShipHolocronTier<public>:int = 0

MakeSWShipSave<public><constructor>(Old:sw_ship_save)<transacts> := sw_ship_save:
    Version := Old.Version
    HyperdriveTier := Old.HyperdriveTier
    HullArmorTier := Old.HullArmorTier
    QuadLaserTier := Old.QuadLaserTier
    AstromechTier := Old.AstromechTier
    CargoHoldTier := Old.CargoHoldTier
    PlanetsClearedMask := Old.PlanetsClearedMask
    DeathStarCleared := Old.DeathStarCleared
    BestEndlessJump := Old.BestEndlessJump
    HyperspaceJumps := Old.HyperspaceJumps
    SmugglingStashClaimed := Old.SmugglingStashClaimed
    ShipHolocronTier := Old.ShipHolocronTier

var SWShipSaves:weak_map(player, sw_ship_save) = map{}

SWText<public> := module:
    Dynamic<public><localizes>(Text:string):message = "{Text}"

SWLoad<public>(Player:player)<transacts>:sw_player_save =
    if (Existing := SWPlayerSaves[Player]):
        return Existing
    sw_player_save{}

SWSave<public>(Player:player, Data:sw_player_save)<transacts>:logic =
    if (set SWPlayerSaves[Player] = Data):
        return true
    false

SWLoadShip<public>(Player:player)<transacts>:sw_ship_save =
    if (Existing := SWShipSaves[Player]):
        return Existing
    sw_ship_save{}

SWSaveShip<public>(Player:player, Data:sw_ship_save)<transacts>:logic =
    if (set SWShipSaves[Player] = Data):
        return true
    false

SWF<public>(Value:int)<transacts>:float = 1.0 * Value

SWDiv<public>(A:float, B:float)<transacts>:float =
    if (B > 0.000001 or B < -0.000001):
        return (A / B) or 0.0
    0.0

SWInt<public>(Value:float)<transacts>:int =
    if (N := Floor[Value]):
        return N
    0

SWCeil<public>(Value:float)<transacts>:int =
    if (N := Ceil[Value]):
        return N
    0

SWPct<public>(Value:int, Percent:int)<transacts>:int =
    if (N := Quotient[Value * Percent, 100]):
        return N
    0

SWMod<public>(Value:int, Divisor:int)<transacts>:int =
    if (Divisor > 0, N := Mod[Value, Divisor]):
        return N
    0

SWClamp<public>(Value:int, Low:int, High:int)<transacts>:int = Max(Low, Min(High, Value))

SWV<public>(F:float, L:float, U:float)<transacts>:vector3 =
    vector3{Forward := F, Left := L, Up := U}

SWAdd<public>(A:vector3, B:vector3)<transacts>:vector3 =
    SWV(A.Forward + B.Forward, A.Left + B.Left, A.Up + B.Up)

SWSub<public>(A:vector3, B:vector3)<transacts>:vector3 =
    SWV(A.Forward - B.Forward, A.Left - B.Left, A.Up - B.Up)

SWMul<public>(A:vector3, S:float)<transacts>:vector3 =
    SWV(A.Forward * S, A.Left * S, A.Up * S)

SWUnit<public>(A:vector3)<transacts>:vector3 =
    Len := A.Length()
    if (Len > 0.001):
        return SWMul(A, SWDiv(1.0, Len))
    SWV(1.0, 0.0, 0.0)

SWPos<public>(C:fort_character)<transacts>:vector3 = C.GetGlobalTransform().Translation

SWNow<public>()<transacts>:float = GetSimulationElapsedTime()

SWDay<public>()<transacts>:int =
    if (D := Quotient[Floor[GetSecondsSinceEpoch()], 86400]):
        return D
    0

SWPathName<public>(PathID:int)<transacts>:string =
    case (PathID):
        2 => "Sith Marauder"
        3 => "Mandalorian Bounty Hunter"
        4 => "Rebel Tech"
        _ => "Jedi Sentinel"

SWPlanetName<public>(Planet:int)<transacts>:string =
    case (Planet):
        1 => "Tatooine"
        2 => "Hoth"
        3 => "Endor"
        4 => "Bespin"
        5 => "Death Star"
        6 => "Endless Outer Rim"
        _ => "Unknown"

SWAddCurrency<public>(Player:player, Beskar:int, Run:int, Holocrons:int)<transacts>:logic =
    Old := SWLoad(Player)
    Updated := sw_player_save{
        BeskarCredits := Max(0, Old.BeskarCredits + Beskar)
        RunCredits := Max(0, Old.RunCredits + Run)
        Holocrons := Max(0, Old.Holocrons + Holocrons)
        MakeSWPlayerSave<constructor>(Old)
    }
    SWSave(Player, Updated)

SWSpend<public>(Player:player, Currency:int, Amount:int)<transacts>:logic =
    if (Amount <= 0):
        return false
    Old := SWLoad(Player)
    if (Currency = 0):
        if (Old.BeskarCredits >= Amount):
            return SWAddCurrency(Player, -Amount, 0, 0)
    else if (Currency = 1):
        if (Old.RunCredits >= Amount):
            return SWAddCurrency(Player, 0, -Amount, 0)
    else if (Currency = 2):
        if (Old.Holocrons >= Amount):
            return SWAddCurrency(Player, 0, 0, -Amount)
    false

SWShowPanel<public>(Player:player, Lines:[]stack_box_slot, Height:float, Vertical:float, Interactive:logic)<decides><transacts>:canvas =
    PlayerUI := GetPlayerUI[Player]
    Panel := stack_box{Orientation := orientation.Vertical, Slots := Lines}
    Overlay := canvas:
        Slots := array:
            canvas_slot:
                Anchors := anchors{Minimum := vector2{X := 0.5, Y := Vertical}, Maximum := vector2{X := 0.5, Y := Vertical}}
                Offsets := margin{Top := 0.0, Left := 0.0, Right := 560.0, Bottom := Height}
                Alignment := vector2{X := 0.5, Y := 0.5}
                Widget := Panel
    if (Interactive?):
        PlayerUI.AddWidget(Overlay, player_ui_slot{InputMode := ui_input_mode.All})
    else:
        PlayerUI.AddWidget(Overlay, player_ui_slot{InputMode := ui_input_mode.None})
    Overlay

SWRemovePanel<public>(Player:player, Overlay:canvas)<transacts>:void =
    if (PlayerUI := GetPlayerUI[Player]):
        PlayerUI.RemoveWidget(Overlay)

SWLabel<public>(Text:string)<transacts>:stack_box_slot =
    stack_box_slot{Widget := text_block{DefaultText := SWText.Dynamic(Text)}}

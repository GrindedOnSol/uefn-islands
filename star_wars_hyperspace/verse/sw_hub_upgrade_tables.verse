using { /Fortnite.com/Devices }
using { /Fortnite.com/UI }
using { /Verse.org/Simulation }
using { /UnrealEngine.com/Temporary/UI }

sw_upgrade_quote<public> := struct:
    Count<public>:int
    Cost<public>:int

SWCharacterTier<public>(Save:sw_player_save, Track:int)<transacts>:int =
    case (Track):
        0 => Save.ShieldTier
        1 => Save.SalvageTier
        2 => Save.DamageTier
        3 => Save.ThrusterTier
        4 => Save.HPTier
        5 => Save.LuckTier
        6 => Save.RevivalTier
        7 => Save.NavInsightTier
        _ => 0

SWShipTier<public>(Save:sw_ship_save, Track:int)<transacts>:int =
    case (Track):
        0 => Save.HyperdriveTier
        1 => Save.HullArmorTier
        2 => Save.QuadLaserTier
        3 => Save.AstromechTier
        4 => Save.CargoHoldTier
        _ => 0

SWCharacterTrackName<public>(Track:int)<transacts>:string =
    case (Track):
        0 => "Shield (+10 starting and max shield)"
        1 => "Salvage (+5% Beskar Credits)"
        2 => "Damage (+5% damage)"
        3 => "Speed (+2% movement speed)"
        4 => "Health (+10 max health)"
        5 => "Luck (+loot chance and rare perk weight)"
        6 => "Revival (+revive card chance; extra revive at tier 5)"
        7 => "Nav Insight (cheaper paid rerolls)"
        _ => "Unknown"

SWShipTrackName<public>(Track:int)<transacts>:string =
    case (Track):
        0 => "Hyperdrive (-3s launch cooldown)"
        1 => "Hull Armor (+100 hull, -5% ship damage)"
        2 => "Quad Lasers (+20% gunnery damage)"
        3 => "Astromech (+2 hull repair per second)"
        4 => "Cargo Hold (+5% credits)"
        _ => "Unknown"

SWUpgradeCost<public>(Ship:logic, Track:int, Tier:int, Currency:int)<transacts>:int =
    var Base:int = 15
    if (Track = 1 or Track = 6):
        set Base = 12
    else if (Track = 2):
        set Base = 20
    else if (Track = 5):
        set Base = 18
    else if (Track = 7):
        set Base = 25
    var Cost:int = Base
    if (Ship?):
        ShipCosts:[]int = array{15, 30, 55, 90, 140}
        if (C := ShipCosts[Tier]):
            set Cost = C
        else:
            return 0
    else:
        if (Tier < 0 or Tier > 9):
            return 0
        for (I := 1..Tier):
            set Cost = SWPct(Cost, 150)
    if (Currency = 2):
        return Max(1, SWCeil(SWDiv(SWF(Cost), 25.0)))
    Cost

# Mode: 1 = one tier, 5 = up to five tiers, 0 = maximum affordable tiers.
SWQuote<public>(Player:player, Ship:logic, Track:int, Currency:int, Mode:int)<transacts>:sw_upgrade_quote =
    Save := SWLoad(Player)
    var Tier:int = SWCharacterTier(Save, Track)
    var Limit:int = 10
    if (Ship?):
        set Tier = SWShipTier(SWLoadShip(Player), Track)
        set Limit = 5
    var Wanted:int = Limit - Tier
    if (Mode > 0):
        set Wanted = Min(Wanted, Mode)
    var Balance:int = Save.BeskarCredits
    if (Currency = 2):
        set Balance = Save.Holocrons
    var Bought:int = 0
    var Total:int = 0
    var Stop:logic = false
    for (I := 0..9, not Stop?):
        if (I < Wanted):
            Cost := SWUpgradeCost(Ship, Track, Tier + I, Currency)
            if (Cost > 0, Total + Cost <= Balance):
                set Total += Cost
                set Bought += 1
            else:
                set Stop = true
    sw_upgrade_quote{Count := Bought, Cost := Total}

SWBuyUpgrade<public>(Player:player, Ship:logic, Track:int, Currency:int, Mode:int)<transacts>:int =
    if (Currency <> 0 and Currency <> 2):
        return 0
    if (Ship?):
        if (Track < 0 or Track > 4):
            return 0
    else:
        if (Track < 0 or Track > 7):
            return 0
    Q := SWQuote(Player, Ship, Track, Currency, Mode)
    if (Q.Count <= 0):
        return 0
    Save := SWLoad(Player)
    var Beskar:int = Save.BeskarCredits
    var Holo:int = Save.Holocrons
    if (Currency = 2):
        set Holo -= Q.Cost
    else:
        set Beskar -= Q.Cost

    if (Ship?):
        Old := SWLoadShip(Player)
        NewTier := SWShipTier(Old, Track) + Q.Count
        var Updated:sw_ship_save = Old
        if (Track = 0):
            set Updated = sw_ship_save{
                HyperdriveTier := NewTier
                MakeSWShipSave<constructor>(Old)
            }
        else if (Track = 1):
            set Updated = sw_ship_save{
                HullArmorTier := NewTier
                MakeSWShipSave<constructor>(Old)
            }
        else if (Track = 2):
            set Updated = sw_ship_save{
                QuadLaserTier := NewTier
                MakeSWShipSave<constructor>(Old)
            }
        else if (Track = 3):
            set Updated = sw_ship_save{
                AstromechTier := NewTier
                MakeSWShipSave<constructor>(Old)
            }
        else if (Track = 4):
            set Updated = sw_ship_save{
                CargoHoldTier := NewTier
                MakeSWShipSave<constructor>(Old)
            }
        Paid := sw_player_save{
            BeskarCredits := Beskar
            Holocrons := Holo
            MakeSWPlayerSave<constructor>(Save)
        }
        if (SWSave(Player, Paid)?):
            if (SWSaveShip(Player, Updated)?):
                return Q.Count
            if (SWSave(Player, Save)) {}
        return 0

    NewTier := SWCharacterTier(Save, Track) + Q.Count
    var Updated:sw_player_save = Save
    if (Track = 0):
        set Updated = sw_player_save{
            ShieldTier := NewTier
            BeskarCredits := Beskar
            Holocrons := Holo
            MakeSWPlayerSave<constructor>(Save)
        }
    else if (Track = 1):
        set Updated = sw_player_save{
            SalvageTier := NewTier
            BeskarCredits := Beskar
            Holocrons := Holo
            MakeSWPlayerSave<constructor>(Save)
        }
    else if (Track = 2):
        set Updated = sw_player_save{
            DamageTier := NewTier
            BeskarCredits := Beskar
            Holocrons := Holo
            MakeSWPlayerSave<constructor>(Save)
        }
    else if (Track = 3):
        set Updated = sw_player_save{
            ThrusterTier := NewTier
            BeskarCredits := Beskar
            Holocrons := Holo
            MakeSWPlayerSave<constructor>(Save)
        }
    else if (Track = 4):
        set Updated = sw_player_save{
            HPTier := NewTier
            BeskarCredits := Beskar
            Holocrons := Holo
            MakeSWPlayerSave<constructor>(Save)
        }
    else if (Track = 5):
        set Updated = sw_player_save{
            LuckTier := NewTier
            BeskarCredits := Beskar
            Holocrons := Holo
            MakeSWPlayerSave<constructor>(Save)
        }
    else if (Track = 6):
        set Updated = sw_player_save{
            RevivalTier := NewTier
            BeskarCredits := Beskar
            Holocrons := Holo
            MakeSWPlayerSave<constructor>(Save)
        }
    else if (Track = 7):
        set Updated = sw_player_save{
            NavInsightTier := NewTier
            BeskarCredits := Beskar
            Holocrons := Holo
            MakeSWPlayerSave<constructor>(Save)
        }
    if (SWSave(Player, Updated)?):
        return Q.Count
    0

SWShowUpgrades<public>(Combat:sw_combat_engine, R:sw_runner, Ship:logic):void =
    if (R.Active?):
        return
    Save := SWLoad(R.Player)
    var Base:int = 200
    var TrackCount:int = 8
    var Title:string = "Character Upgrades"
    if (Ship?):
        set Base = 300
        set TrackCount = 5
        set Title = "Ship Upgrades"
    Track := R.SelectedTrack
    Currency := R.SelectedCurrency
    var CurrencyName:string = "Beskar Credits"
    if (Currency = 2):
        set CurrencyName = "Holocrons"
    Combat.BeginModal(R)
    var Rows:[]stack_box_slot = array{SWLabel("{Title} | Beskar: {Save.BeskarCredits} | Holocrons: {Save.Holocrons} | Paying with: {CurrencyName}")}
    for (I := 0..TrackCount - 1):
        if (Ship?):
            set Rows += array{Combat.Button(R, "{SWShipTrackName(I)} - tier {SWShipTier(SWLoadShip(R.Player), I)}/5", Base, I)}
        else:
            set Rows += array{Combat.Button(R, "{SWCharacterTrackName(I)} - tier {SWCharacterTier(Save, I)}/10", Base, I)}
    var SelectedName:string = SWCharacterTrackName(Track)
    if (Ship?):
        set SelectedName = SWShipTrackName(Track)
    set Rows += array{SWLabel("Selected: {SelectedName}")}
    One := SWQuote(R.Player, Ship, Track, Currency, 1)
    Five := SWQuote(R.Player, Ship, Track, Currency, 5)
    All := SWQuote(R.Player, Ship, Track, Currency, 0)
    set Rows += array{Combat.Button(R, "+1 ({One.Count} tier, {One.Cost} {CurrencyName})", Base + 1, 1)}
    set Rows += array{Combat.Button(R, "+5 ({Five.Count} tiers, {Five.Cost} {CurrencyName})", Base + 1, 5)}
    set Rows += array{Combat.Button(R, "Max (+{All.Count}, {All.Cost} {CurrencyName})", Base + 1, 0)}
    set Rows += array{Combat.Button(R, "Switch payment between Beskar Credits and Holocrons", Base + 2, 0)}
    set Rows += array{Combat.Button(R, "Close", 134, 0)}
    Combat.PresentModal(R, 6, Rows)

SWHandleUpgrade<public>(Combat:sw_combat_engine, R:sw_runner, Ship:logic, Action:int, Value:int, SuccessAudio:audio_player_device):void =
    if (R.Active?):
        return
    var Base:int = 200
    var MaxTrack:int = 7
    if (Ship?):
        set Base = 300
        set MaxTrack = 4
    if (Action = Base):
        if (Value >= 0, Value <= MaxTrack):
            set R.SelectedTrack = Value
    else if (Action = Base + 1):
        if (Value = 0 or Value = 1 or Value = 5):
            Bought := SWBuyUpgrade(R.Player, Ship, R.SelectedTrack, R.SelectedCurrency, Value)
            if (Bought > 0):
                SuccessAudio.Play()
                Combat.Notify(R.Player, "Purchased {Bought} upgrade tier(s). Applied at the start of your next run.")
            else:
                Combat.Notify(R.Player, "Upgrade unavailable: maximum tier reached or insufficient currency.")
    else if (Action = Base + 2):
        if (R.SelectedCurrency = 0):
            set R.SelectedCurrency = 2
        else:
            set R.SelectedCurrency = 0
    SWShowUpgrades(Combat, R, Ship)

sw_character_upgrade_booth<public> := class(creative_device):
    @editable Combat:sw_combat_engine = sw_combat_engine{}
    @editable BoothZone:mutator_zone_device = mutator_zone_device{}
    @editable PurchaseAudio:audio_player_device = audio_player_device{}

    OnBegin<override>()<suspends>:void =
        BoothZone.AgentEntersEvent.Subscribe(OnEnter)

    OnEnter<public>(Agent:agent):void =
        if (P := player[Agent]):
            R := Combat.EnsureRunner(P)
            if (not R.Active?):
                set R.SelectedTrack = 0
                set R.SelectedCurrency = 0
                SWShowUpgrades(Combat, R, false)

    HandleAction<public>(R:sw_runner, Action:int, Value:int):void =
        SWHandleUpgrade(Combat, R, false, Action, Value, PurchaseAudio)

sw_ship_upgrade_booth<public> := class(creative_device):
    @editable Combat:sw_combat_engine = sw_combat_engine{}
    @editable BoothZone:mutator_zone_device = mutator_zone_device{}
    @editable PurchaseAudio:audio_player_device = audio_player_device{}

    OnBegin<override>()<suspends>:void =
        BoothZone.AgentEntersEvent.Subscribe(OnEnter)

    OnEnter<public>(Agent:agent):void =
        if (P := player[Agent]):
            R := Combat.EnsureRunner(P)
            if (not R.Active?):
                set R.SelectedTrack = 0
                set R.SelectedCurrency = 0
                SWShowUpgrades(Combat, R, true)

    HandleAction<public>(R:sw_runner, Action:int, Value:int):void =
        SWHandleUpgrade(Combat, R, true, Action, Value, PurchaseAudio)



using { /Fortnite.com/Devices }
using { /Fortnite.com/UI }
using { /Verse.org/Simulation }
using { /UnrealEngine.com/Temporary/UI }

# Earned-currency supply shop, disabled by default.
# No marketplace entitlements or custom texture imports are required.
sw_supply_shop<public> := class(creative_device):
    @editable ShopEnabled : logic = false
    @editable Combat:sw_combat_engine = sw_combat_engine{}
    @editable ShopZone:mutator_zone_device = mutator_zone_device{}

    OnBegin<override>()<suspends>:void =
        if (ShopEnabled?):
            ShopZone.AgentEntersEvent.Subscribe(OnEnter)

    OnEnter<public>(Agent:agent):void =
        if (ShopEnabled?, P := player[Agent]):
            R := Combat.EnsureRunner(P)
            if (not R.Active?):
                ShowShop(R)

    ShowShop<public>(R:sw_runner):void =
        if (not ShopEnabled? or R.Active?):
            return
        Save := SWLoad(R.Player)
        Ship := SWLoadShip(R.Player)
        Combat.BeginModal(R)
        var Rows:[]stack_box_slot = array{SWLabel("Freighter Supply Shop | Beskar: {Save.BeskarCredits} | Holocrons: {Save.Holocrons}")}
        if (not Save.HolocronStarterClaimed?):
            set Rows += array{Combat.Button(R, "Starter Bundle (once): 3 Holocrons + 1 Revive Token - 60 Beskar", 400, 0)}
        if (not Save.LegendBundleClaimed?):
            set Rows += array{Combat.Button(R, "Legend Bundle (once): 2 Holocron Mastery + 2 Revive Tokens - 12 Holocrons", 400, 1)}
        set Rows += array{Combat.Button(R, "Revive Token - 2 Holocrons", 400, 2)}
        set Rows += array{Combat.Button(R, "Exchange 1 Holocron for 25 Beskar Credits", 400, 3)}
        set Rows += array{Combat.Button(R, "Exchange 30 Beskar Credits for 1 Holocron", 400, 4)}
        set Rows += array{Combat.Button(R, "Next run: +100 Run Credits - 1 Holocron", 400, 5)}
        set Rows += array{Combat.Button(R, "Next run: +50 Overshield - 1 Holocron", 400, 6)}
        if (Save.HolocronMastery < 5):
            set Rows += array{Combat.Button(R, "Holocron Mastery {Save.HolocronMastery}/5: +5 health, +3% damage - 3 Holocrons", 400, 7)}
        if (Ship.ShipHolocronTier < 3):
            set Rows += array{Combat.Button(R, "Ship Holocron Core {Ship.ShipHolocronTier}/3: +50 hull, +25 ship shield - 3 Holocrons", 400, 8)}
        set Rows += array{Combat.Button(R, "Close", 134, 0)}
        Combat.PresentModal(R, 7, Rows)

    HandleAction<public>(R:sw_runner, Action:int, Value:int):void =
        if (not ShopEnabled? or R.Active? or Action <> 400):
            return
        P := R.Player
        Save := SWLoad(P)
        var Updated:sw_player_save = Save
        var Valid:logic = false

        if (Value = 0):
            if (not Save.HolocronStarterClaimed?, Save.BeskarCredits >= 60):
                set Updated = sw_player_save{
                    BeskarCredits := Save.BeskarCredits - 60
                    Holocrons := Save.Holocrons + 3
                    ReviveTokens := Save.ReviveTokens + 1
                    HolocronStarterClaimed := true
                    MakeSWPlayerSave<constructor>(Save)
                }
                set Valid = true
        else if (Value = 1):
            if (not Save.LegendBundleClaimed?, Save.Holocrons >= 12):
                set Updated = sw_player_save{
                    Holocrons := Save.Holocrons - 12
                    HolocronMastery := Min(5, Save.HolocronMastery + 2)
                    ReviveTokens := Save.ReviveTokens + 2
                    LegendBundleClaimed := true
                    MakeSWPlayerSave<constructor>(Save)
                }
                set Valid = true
        else if (Value = 2):
            if (Save.Holocrons >= 2):
                set Updated = sw_player_save{
                    Holocrons := Save.Holocrons - 2
                    ReviveTokens := Save.ReviveTokens + 1
                    MakeSWPlayerSave<constructor>(Save)
                }
                set Valid = true
        else if (Value = 3):
            if (Save.Holocrons >= 1):
                set Updated = sw_player_save{
                    Holocrons := Save.Holocrons - 1
                    BeskarCredits := Save.BeskarCredits + 25
                    MakeSWPlayerSave<constructor>(Save)
                }
                set Valid = true
        else if (Value = 4):
            if (Save.BeskarCredits >= 30):
                set Updated = sw_player_save{
                    BeskarCredits := Save.BeskarCredits - 30
                    Holocrons := Save.Holocrons + 1
                    MakeSWPlayerSave<constructor>(Save)
                }
                set Valid = true
        else if (Value = 5):
            if (Save.Holocrons >= 1, Save.NextRunCredits < 300):
                set Updated = sw_player_save{
                    Holocrons := Save.Holocrons - 1
                    NextRunCredits := Save.NextRunCredits + 100
                    MakeSWPlayerSave<constructor>(Save)
                }
                set Valid = true
        else if (Value = 6):
            if (Save.Holocrons >= 1, Save.NextRunShield < 100):
                set Updated = sw_player_save{
                    Holocrons := Save.Holocrons - 1
                    NextRunShield := Min(100, Save.NextRunShield + 50)
                    MakeSWPlayerSave<constructor>(Save)
                }
                set Valid = true
        else if (Value = 7):
            if (Save.HolocronMastery < 5, Save.Holocrons >= 3):
                set Updated = sw_player_save{
                    Holocrons := Save.Holocrons - 3
                    HolocronMastery := Save.HolocronMastery + 1
                    MakeSWPlayerSave<constructor>(Save)
                }
                set Valid = true
        else if (Value = 8):
            Ship := SWLoadShip(P)
            if (Save.Holocrons >= 3, Ship.ShipHolocronTier < 3):
                UpdatedShip := sw_ship_save{
                    ShipHolocronTier := Ship.ShipHolocronTier + 1
                    MakeSWShipSave<constructor>(Ship)
                }
                if (SWSpend(P, 2, 3)?):
                    if (SWSaveShip(P, UpdatedShip)?):
                        Combat.Notify(P, "Ship Holocron Core upgraded.")
                    else:
                        if (SWSave(P, Save)) {}
                        Combat.Notify(P, "Purchase failed; Holocrons refunded.")
                ShowShop(R)
                return

        if (Valid?, SWSave(P, Updated)?):
            Combat.Notify(P, "Purchase complete.")
        else:
            Combat.Notify(P, "Purchase unavailable: already claimed, at the limit, or insufficient currency.")
        ShowShop(R)

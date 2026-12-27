using { /Fortnite.com/Devices }
using { /Fortnite.com/Characters }
using { /Fortnite.com/Game }
using { /Verse.org/Simulation }
using { /Verse.org/Random }
using { /UnrealEngine.com/Temporary/Diagnostics }

# =============================================================================
# dr_vending_bench.verse - UEFN 44.10
# Demon Rush (October 2025) starting chests, rarity upgrade bench, intermission
# vendors and Monster Part Consumption. All payments use the shared run wallet
# in demon_rush_persistence.verse. No V-Bucks or in-island transactions.
# Wiring: BLUEPRINT_AND_WIRING.md
# =============================================================================

dr_vend_text<public> := module:
    dr_vend_dynamic<public><localizes>(Text:string):message = "{Text}"

dr_vend_weapon<public> := class<concrete>:
    @editable dr_vend_name:string = "Assault Rifle"
    @editable dr_vend_weight:int = 20
    # Five entries each: 0 Common, 1 Uncommon, 2 Rare, 3 Epic, 4 Legendary.
    @editable dr_vend_granters:[]item_granter_device = array{}
    @editable dr_vend_removers:[]item_remover_device = array{}
    # Detector 0 key items: Common, Uncommon, Rare.
    # Detector 1 key items: Epic, Legendary.
    @editable dr_vend_detectors:[]conditional_button_device = array{}
    @editable dr_vend_ammo:[]item_granter_device = array{}

dr_vend_offer<public> := class<concrete>:
    @editable dr_vend_catalog_id:int = 0
    @editable dr_vend_machines:[]vending_machine_device = array{}
    @editable dr_vend_buttons:[]button_device = array{}

dr_vend_arena<public> := class<concrete>:
    @editable dr_vend_offers:[]dr_vend_offer = array{}
    @editable dr_vend_upgrade_buttons:[]button_device = array{}
    @editable dr_vend_inspect_buttons:[]button_device = array{}
    @editable dr_vend_bench_props:[]creative_prop = array{}
    @editable dr_vend_billboards:[]billboard_device = array{}

dr_vend_chest<public> := class<concrete>:
    # 0 = general, 1 = close range, 2 = ranged. Every weapon is Common.
    @editable dr_vend_table:int = 0
    @editable dr_vend_buttons:[]button_device = array{}
    @editable dr_vend_props:[]creative_prop = array{}

dr_vend_state := class:
    var OpenedChests:[]int = array{}
    var StarterFamilies:[]int = array{}
    var Purchases:[]int = array{}
    var ManualConsumption:int = 0
    var Character:?fort_character = false
    var Subscriptions:[]cancelable = array{}
    var PreviousHealth:float = 0.0
    var Upgrades:int = 0

dr_vend_handler := class:
    Owner:dr_vend_controller
    Arena:int
    Index:int
    Kind:int

    OnButton(Agent:agent):void =
        Owner.HandleButton(Agent, Arena, Index, Kind)

    OnTrigger(MaybeAgent:?agent):void =
        Owner.HandleTrigger(Arena, Kind)

dr_vend_damage_listener := class:
    Owner:dr_vend_controller
    Player:player
    Run:int

    OnDamage(Result:damage_result):void =
        Owner.HandleDamage(Player, Run, Result.Amount)

dr_vend_controller<public> := class(creative_device):

    # --- Shared core devices --------------------------------------------------
    @editable dr_vend_perk_engine:stackable_perk_engine = stackable_perk_engine{}
    @editable dr_vend_use_core_perks:logic = true
    @editable dr_vend_auto_damage_detection:logic = true

    # --- Weapons, arenas and starting chests ----------------------------------
    # Weapons: 0 Assault Rifle, 1 Pump Shotgun, 2 SMG, 3 Pistol, 4 Sniper Rifle.
    @editable dr_vend_weapons:[]dr_vend_weapon = array{}
    @editable dr_vend_arenas:[]dr_vend_arena = array{}
    @editable dr_vend_chests:[]dr_vend_chest = array{}

    # 0 Rumi's Empowered Sword, 1 Zoey's Golden Bubble Shield,
    # 2 Tiger's Teleporting Mask, 3 Mira's X-tra Spicy Ramyeon,
    # 4 Bandages, 5 Med Kit, 6 Small Shield Potions, 7 Shield Potion,
    # 8 generic ammunition bundle.
    @editable dr_vend_item_granters:[]item_granter_device = array{}
    # One detector: key items 0 Rumi, 1 Zoey, 2 Tiger.
    @editable dr_vend_mythic_detectors:[]conditional_button_device = array{}
    # Removes Mythics, medical items and ammunition at the end of a run.
    @editable dr_vend_cleanup_removers:[]item_remover_device = array{}
    @editable dr_vend_hud:[]hud_message_device = array{}

    # --- Optional no-code lifecycle triggers ----------------------------------
    @editable dr_vend_start_triggers:[]trigger_device = array{}
    @editable dr_vend_combat_triggers:[]trigger_device = array{}
    # Five entries: entry 0 opens Arena 1, entry 4 opens Arena 5.
    @editable dr_vend_intermission_triggers:[]trigger_device = array{}
    @editable dr_vend_end_triggers:[]trigger_device = array{}

    # --- Output triggers for editor-side effects ------------------------------
    @editable dr_vend_purchase_outputs:[]trigger_device = array{}
    @editable dr_vend_upgrade_outputs:[]trigger_device = array{}
    @editable dr_vend_chest_outputs:[]trigger_device = array{}
    @editable dr_vend_consumption_outputs:[]trigger_device = array{}
    @editable dr_vend_intermission_closed_outputs:[]trigger_device = array{}

    # --- Tuning (design values) -----------------------------------------------
    # Costs from Common, Uncommon, Rare and Epic to the next rarity.
    @editable dr_vend_upgrade_costs:[]int = array{10, 20, 35, 50}
    # 13 catalog prices; see the pricing table in BLUEPRINT_AND_WIRING.md.
    @editable dr_vend_prices:[]int = array{120, 90, 80, 70, 70, 65, 80, 40, 8, 15, 12, 25, 15}
    @editable dr_vend_max_chests_per_player:int = 2
    @editable dr_vend_fallback_loadout:logic = true
    @editable dr_vend_medical_limit:int = 3
    # Health restored per consumed Monster Part, for 1, 2 and 3 perk stacks.
    @editable dr_vend_heal_per_part:[]float = array{5.0, 8.0, 10.0}
    @editable dr_vend_consumption_reserve:int = 0

    var States:[player]dr_vend_state = map{}
    var Participants:[]player = array{}
    var Handlers:[]dr_vend_handler = array{}
    var Running:logic = false
    # 0 idle, 1 starting preparation, 2 combat, 3 intermission.
    var Phase:int = 0
    var ActiveArena:int = -1
    var RunToken:int = 0
    var PhaseToken:int = 0
    var Deadline:float = 0.0
    var IntermissionSeconds:float = 60.0

    OnBegin<override>()<suspends>:void =
        BindControls()
        GetPlayspace().PlayerRemovedEvent().Subscribe(OnPlayerLeft)
        RefreshControls()
        BindingsReady := ValidateBindings()
        if (BindingsReady?):
            Print("dr_vend: bindings ready")
        loop:
            Sleep(0.1)
            if (Running?):
                for (P : Participants):
                    MonitorPlayer(P)

    # --- Binding and validation -----------------------------------------------

    BindButton(Button:button_device, Arena:int, Index:int, Kind:int):void =
        H := dr_vend_handler{Owner := Self, Arena := Arena, Index := Index, Kind := Kind}
        set Handlers += array{H}
        Button.InteractedWithEvent.Subscribe(H.OnButton)

    BindTrigger(Trigger:trigger_device, Arena:int, Kind:int):void =
        H := dr_vend_handler{Owner := Self, Arena := Arena, Index := 0, Kind := Kind}
        set Handlers += array{H}
        Trigger.TriggeredEvent.Subscribe(H.OnTrigger)

    BindControls():void =
        for (AI := 0..dr_vend_arenas.Length - 1, A := dr_vend_arenas[AI]):
            for (OI := 0..A.dr_vend_offers.Length - 1, O := A.dr_vend_offers[OI]):
                for (B : O.dr_vend_buttons):
                    BindButton(B, AI, OI, 0)
                    B.SetInteractionText(dr_vend_text.dr_vend_dynamic(ShortName(O.dr_vend_catalog_id)))
            for (B : A.dr_vend_upgrade_buttons):
                BindButton(B, AI, 0, 1)
                B.SetInteractionText(dr_vend_text.dr_vend_dynamic("Upgrade equipped weapon"))
            for (B : A.dr_vend_inspect_buttons):
                BindButton(B, AI, 0, 2)
                B.SetInteractionText(dr_vend_text.dr_vend_dynamic("Check upgrade cost"))
        for (CI := 0..dr_vend_chests.Length - 1, C := dr_vend_chests[CI]):
            for (B : C.dr_vend_buttons):
                BindButton(B, 0, CI, 3)
                B.SetInteractionText(dr_vend_text.dr_vend_dynamic("Open starting chest"))
        for (T : dr_vend_start_triggers):
            BindTrigger(T, 0, 0)
        for (T : dr_vend_combat_triggers):
            BindTrigger(T, 0, 1)
        for (AI := 0..dr_vend_intermission_triggers.Length - 1, T := dr_vend_intermission_triggers[AI]):
            BindTrigger(T, AI, 2)
        for (T : dr_vend_end_triggers):
            BindTrigger(T, 0, 3)

    dr_vend_validate<public>():logic =
        ValidateBindings()

    ValidateBindings():logic =
        var Valid:logic = true
        if (dr_vend_weapons.Length <> 5 or dr_vend_arenas.Length <> 5):
            Print("dr_vend: bind exactly 5 weapon families and 5 arenas")
            set Valid = false
        if (dr_vend_item_granters.Length <> 9 or dr_vend_mythic_detectors.Length <> 1):
            Print("dr_vend: bind 9 item granters and 1 Mythic detector")
            set Valid = false
        if (dr_vend_chests.Length = 0):
            Print("dr_vend: bind at least one starting chest")
            set Valid = false
        if (dr_vend_upgrade_costs.Length <> 4 or dr_vend_prices.Length <> 13):
            Print("dr_vend: expected 4 upgrade costs and 13 catalog prices")
            set Valid = false
        for (Cost : dr_vend_upgrade_costs, Cost <= 0):
            Print("dr_vend: upgrade costs must be positive")
            set Valid = false
        for (Cost : dr_vend_prices, Cost <= 0):
            Print("dr_vend: catalog prices must be positive")
            set Valid = false
        for (W : dr_vend_weapons):
            if (W.dr_vend_granters.Length <> 5 or W.dr_vend_removers.Length <> 5 or W.dr_vend_detectors.Length <> 2 or W.dr_vend_ammo.Length <> 1):
                Print("dr_vend: incomplete weapon bindings for {W.dr_vend_name}")
                set Valid = false
        for (AI := 0..dr_vend_arenas.Length - 1, A := dr_vend_arenas[AI]):
            if (A.dr_vend_upgrade_buttons.Length = 0 or A.dr_vend_offers.Length = 0):
                Print("dr_vend: arena {AI + 1} needs a bench and offers")
                set Valid = false
            for (O : A.dr_vend_offers):
                if (O.dr_vend_catalog_id < 0 or O.dr_vend_catalog_id > 12 or O.dr_vend_buttons.Length <> 1 or O.dr_vend_machines.Length <> 1):
                    Print("dr_vend: invalid offer in arena {AI + 1}")
                    set Valid = false
                if (O.dr_vend_catalog_id >= 0 and O.dr_vend_catalog_id <= 12):
                    if (AI + 1 < FirstArena(O.dr_vend_catalog_id)):
                        Print("dr_vend: offer {O.dr_vend_catalog_id} is locked in arena {AI + 1}")
                        set Valid = false
        for (C : dr_vend_chests):
            if (C.dr_vend_buttons.Length <> 1 or C.dr_vend_table < 0 or C.dr_vend_table > 2):
                Print("dr_vend: each starting chest needs one button and table 0, 1 or 2")
                set Valid = false
        if (dr_vend_heal_per_part.Length <> 3):
            Print("dr_vend: bind 3 consumption healing values")
            set Valid = false
        for (Heal : dr_vend_heal_per_part, Heal <= 0.0):
            Print("dr_vend: consumption healing values must be positive")
            set Valid = false
        Valid

    # --- Lifecycle -------------------------------------------------------------

    dr_vend_start_run<public>():void =
        if (Running?):
            return
        BindingsValid := ValidateBindings()
        if (not BindingsValid?):
            return
        set RunToken += 1
        set Running = true
        set States = map{}
        set Participants = array{}
        for (P : GetPlayspace().GetPlayers()):
            dr_vend_register_player(P)
        Restock()
        set Phase = 1
        set ActiveArena = 0
        BeginTimer()
        RefreshControls()
        Announce("Preparation: 60 seconds. Open up to {Max(1, dr_vend_max_chests_per_player)} starting chests for Common weapons.")

    dr_vend_register_player<public>(Player:player):void =
        if (not Running?):
            return
        if (States[Player]):
            return
        S := dr_vend_state{Purchases := ZeroPurchases()}
        if (set States[Player] = S):
            set Participants += array{Player}
            MonitorPlayer(Player)

    dr_vend_open_intermission<public>(ArenaNumber:int):void =
        if (not Running? or ArenaNumber < 1 or ArenaNumber > 5):
            return
        if (Phase = 3):
            return
        if (Phase = 1):
            FinishPreparation()
        Restock()
        for (P : Participants, S := States[P]):
            set S.Purchases = ZeroPurchases()
        set ActiveArena = ArenaNumber - 1
        set Phase = 3
        BeginTimer()
        RefreshControls()
        Announce("Arena {ArenaNumber}: Monster Part vendors and upgrade bench open for 60 seconds.")

    dr_vend_start_combat<public>():void =
        if (not Running?):
            return
        if (Phase = 2):
            return
        var WasIntermission:logic = false
        if (Phase = 3):
            set WasIntermission = true
        if (Phase = 1):
            FinishPreparation()
        set Phase = 2
        set PhaseToken += 1
        RefreshControls()
        if (WasIntermission?):
            for (T : dr_vend_intermission_closed_outputs):
                T.Trigger()

    FinishPreparation():void =
        if (dr_vend_fallback_loadout?):
            for (P : Participants, S := States[P]):
                if (S.StarterFamilies.Length = 0, IsAlive(P)?):
                    GiveStarterLoot(P, S, 0)
                    Notify(P, "Preparation ended: you received a Common starter loadout.")

    dr_vend_end_run<public>():void =
        if (not Running?):
            return
        for (P : Participants):
            ReleasePlayer(P)
        set Running = false
        set Phase = 0
        set ActiveArena = -1
        set PhaseToken += 1
        set RunToken += 1
        set Participants = array{}
        set States = map{}
        RefreshControls()

    BeginTimer():void =
        set PhaseToken += 1
        set Deadline = GetSimulationElapsedTime() + IntermissionSeconds
        spawn{WatchTimer(PhaseToken)}

    WatchTimer(Token:int)<suspends>:void =
        loop:
            if (Token <> PhaseToken or not Running?):
                break
            Remaining := Deadline - GetSimulationElapsedTime()
            if (Remaining <= 0.0):
                dr_vend_start_combat()
                break
            Sleep(Min(0.25, Remaining))

    dr_vend_remaining_seconds<public>():float =
        if (Phase = 1 or Phase = 3):
            return Max(0.0, Deadline - GetSimulationElapsedTime())
        0.0

    HandleTrigger(Arena:int, Kind:int):void =
        case (Kind):
            0 => dr_vend_start_run()
            1 => dr_vend_start_combat()
            2 => dr_vend_open_intermission(Arena + 1)
            3 => dr_vend_end_run()
            _ => false

    OnPlayerLeft(Player:player):void =
        dr_vend_remove_player(Player)

    dr_vend_remove_player<public>(Player:player):void =
        if (States[Player]):
            ReleasePlayer(Player)
            var Remaining:[player]dr_vend_state = map{}
            for (Other -> OtherState : States, Other <> Player):
                if (set Remaining[Other] = OtherState) {}
            set States = Remaining
            set Participants = for (P : Participants, P <> Player):
                P

    ReleasePlayer(Player:player):void =
        if (S := States[Player]):
            for (Sub : S.Subscriptions):
                Sub.Cancel()
            set S.Subscriptions = array{}
            for (W : dr_vend_weapons, Rarity := 0..4, R := W.dr_vend_removers[Rarity]):
                Count := WeaponCount(Player, W, Rarity)
                for (I := 1..Count):
                    R.Remove(Player)
            for (R : dr_vend_cleanup_removers):
                R.Remove(Player)

    RefreshControls():void =
        for (AI := 0..dr_vend_arenas.Length - 1, A := dr_vend_arenas[AI]):
            var Open:logic = false
            if (Running?, Phase = 3, AI = ActiveArena):
                set Open = true
            for (O : A.dr_vend_offers):
                for (B : O.dr_vend_buttons):
                    SetButton(B, Open)
                for (M : O.dr_vend_machines):
                    if (Open?):
                        M.Enable()
                    else:
                        M.Disable()
            for (B : A.dr_vend_upgrade_buttons):
                SetButton(B, Open)
            for (B : A.dr_vend_inspect_buttons):
                SetButton(B, Open)
            for (Prop : A.dr_vend_bench_props):
                if (Open?):
                    Prop.Show()
                else:
                    Prop.Hide()
            for (Board : A.dr_vend_billboards):
                if (Open?):
                    Board.SetText(dr_vend_text.dr_vend_dynamic("MONSTER PART MARKET - 60 second intermission"))
                    Board.ShowText()
                else:
                    Board.HideText()
        for (C : dr_vend_chests):
            var Open:logic = false
            if (Running?, Phase = 1):
                set Open = true
            for (B : C.dr_vend_buttons):
                SetButton(B, Open)
            for (Prop : C.dr_vend_props):
                if (Open?):
                    Prop.Show()
                else:
                    Prop.Hide()

    SetButton(Button:button_device, Open:logic):void =
        if (Open?):
            Button.Enable()
        else:
            Button.Disable()

    Restock():void =
        for (W : dr_vend_weapons):
            for (G : W.dr_vend_granters):
                G.Enable()
                G.RestockItems()
            for (G : W.dr_vend_ammo):
                G.Enable()
                G.RestockItems()
            for (R : W.dr_vend_removers):
                R.Enable()
            for (D : W.dr_vend_detectors):
                D.Enable()
        for (G : dr_vend_item_granters):
            G.Enable()
            G.RestockItems()
        for (D : dr_vend_mythic_detectors):
            D.Enable()
        for (R : dr_vend_cleanup_removers):
            R.Enable()

    # --- Shared helpers --------------------------------------------------------

    Contains(Values:[]int, Value:int)<transacts>:logic =
        for (V : Values):
            if (V = Value):
                return true
        false

    IsAlive(Player:player)<transacts>:logic =
        if (C := Player.GetFortCharacter[], C.IsActive[], C.GetHealth() > 0.0):
            if (C.IsDownButNotOut[]):
                return false
            return true
        false

    CanShop(Player:player, Arena:int):logic =
        if (Running?, Phase = 3, Arena = ActiveArena, GetSimulationElapsedTime() < Deadline, States[Player], IsAlive(Player)?):
            return true
        false

    Notify(Player:player, Text:string):void =
        for (H : dr_vend_hud):
            H.Show(dr_vend_text.dr_vend_dynamic(Text), ?Players := array{Player}, ?Duration := 3.0)

    Announce(Text:string):void =
        for (P : Participants):
            Notify(P, Text)

    Pay(Player:player, Cost:int):logic =
        if (Cost <= 0):
            return false
        if (SpendRunMonsterParts[Player, Cost]):
            return true
        Notify(Player, "Need {Cost} Monster Parts; you have {GetRunMonsterParts(Player)}.")
        false

    ZeroPurchases()<transacts>:[]int =
        for (I := 0..12):
            0

    WeaponCount(Player:player, W:dr_vend_weapon, Rarity:int):int =
        if (D := W.dr_vend_detectors[Quotient[Rarity, 3] or -1], Key := Mod[Rarity, 3]):
            return D.GetItemCount(Player, Key)
        0

    OwnsFamily(Player:player, W:dr_vend_weapon):logic =
        for (Rarity := 0..4):
            Count := WeaponCount(Player, W, Rarity)
            if (Count > 0):
                return true
        false

    IsHolding(Player:player, W:dr_vend_weapon, Rarity:int):logic =
        if (D := W.dr_vend_detectors[Quotient[Rarity, 3] or -1], Key := Mod[Rarity, 3]):
            if (D.IsHoldingItem[Player, Key]):
                return true
        false

    RarityName(Rarity:int)<transacts>:string =
        case (Rarity):
            0 => "Common"
            1 => "Uncommon"
            2 => "Rare"
            3 => "Epic"
            4 => "Legendary"
            5 => "Mythic"
            _ => "Unknown"

    # Encoded as family * 5 + rarity; -1 = none, -2 = ambiguous.
    HeldWeapon(Player:player):int =
        var Found:int = -1
        for (FI := 0..dr_vend_weapons.Length - 1, W := dr_vend_weapons[FI]):
            for (Rarity := 0..4):
                Holding := IsHolding(Player, W, Rarity)
                if (Holding?):
                    if (Found >= 0):
                        return -2
                    set Found = FI * 5 + Rarity
        Found

    HandleButton(Agent:agent, Arena:int, Index:int, Kind:int):void =
        if (Player := player[Agent]):
            case (Kind):
                0 => dr_vend_purchase(Player, Arena + 1, Index)
                1 => dr_vend_upgrade(Player, Arena + 1)
                2 => dr_vend_inspect(Player, Arena + 1)
                3 => dr_vend_open_chest(Player, Index)
                _ => false

    # --- Upgrade bench ---------------------------------------------------------

    dr_vend_inspect<public>(Player:player, ArenaNumber:int):void =
        CanShopNow := CanShop(Player, ArenaNumber - 1)
        if (not CanShopNow?):
            return
        Held := HeldWeapon(Player)
        if (Held < 0):
            Notify(Player, "Equip one supported weapon to check its upgrade cost.")
            return
        Rarity := Mod[Held, 5] or 0
        if (Rarity >= 4):
            Notify(Player, "This weapon is already Legendary, the bench maximum.")
            return
        if (W := dr_vend_weapons[Quotient[Held, 5] or -1], Cost := dr_vend_upgrade_costs[Rarity]):
            Notify(Player, "{RarityName(Rarity)} {W.dr_vend_name} to {RarityName(Rarity + 1)}: {Cost} Monster Parts. You have {GetRunMonsterParts(Player)}.")

    dr_vend_upgrade<public>(Player:player, ArenaNumber:int):void =
        CanShopNow := CanShop(Player, ArenaNumber - 1)
        if (not CanShopNow?):
            return
        Held := HeldWeapon(Player)
        if (Held < 0):
            Notify(Player, "Equip an Assault Rifle, Pump Shotgun, SMG, Pistol or Sniper Rifle to upgrade it.")
            return
        Rarity := Mod[Held, 5] or 0
        if (Rarity >= 4):
            Notify(Player, "This weapon is already Legendary, the bench maximum.")
            return
        if (S := States[Player], W := dr_vend_weapons[Quotient[Held, 5] or -1], Cost := dr_vend_upgrade_costs[Rarity], Old := W.dr_vend_removers[Rarity], New := W.dr_vend_granters[Rarity + 1]):
            CurCount := WeaponCount(Player, W, Rarity)
            if (CurCount <= 0):
                Notify(Player, "The equipped weapon is no longer in your inventory.")
                return
            NextCount := WeaponCount(Player, W, Rarity + 1)
            if (NextCount > 0):
                Notify(Player, "You already carry the next rarity of this weapon.")
                return
            Paid := Pay(Player, Cost)
            if (Paid?):
                Old.Remove(Player)
                New.GrantItem(Player)
                set S.Upgrades += 1
                for (T : dr_vend_upgrade_outputs):
                    T.Trigger(Player)
                Notify(Player, "Upgraded to {RarityName(Rarity + 1)} {W.dr_vend_name}. Monster Parts left: {GetRunMonsterParts(Player)}.")

    dr_vend_upgrade_count<public>(Player:player)<transacts>:int =
        if (S := States[Player]):
            return S.Upgrades
        0

    # --- Vending catalog -------------------------------------------------------

    CatalogName(ID:int)<transacts>:string =
        case (ID):
            0 => "Rumi's Empowered Sword"
            1 => "Zoey's Golden Bubble Shield"
            2 => "Tiger's Teleporting Mask"
            3 => "Legendary Assault Rifle"
            4 => "Legendary Pump Shotgun"
            5 => "Legendary SMG"
            6 => "Legendary Sniper Rifle"
            7 => "Mira's X-tra Spicy Ramyeon"
            8 => "Bandages"
            9 => "Med Kit"
            10 => "Small Shield Potions"
            11 => "Shield Potion"
            12 => "Ammunition Bundle"
            _ => "Unknown"

    ShortName(ID:int)<transacts>:string =
        Cost := Price(ID)
        case (ID):
            0 => "Rumi's Sword (Mythic) - {Cost} Parts"
            1 => "Zoey's Bubble (Mythic) - {Cost} Parts"
            2 => "Tiger's Mask (Mythic) - {Cost} Parts"
            3 => "Legendary Assault Rifle - {Cost} Parts"
            4 => "Legendary Pump Shotgun - {Cost} Parts"
            5 => "Legendary SMG - {Cost} Parts"
            6 => "Legendary Sniper Rifle - {Cost} Parts"
            7 => "Mira's Ramyeon (Mythic) - {Cost} Parts"
            8 => "Bandages x5 - {Cost} Parts"
            9 => "Med Kit - {Cost} Parts"
            10 => "Small Shield Potions x3 - {Cost} Parts"
            11 => "Shield Potion - {Cost} Parts"
            12 => "Ammunition Bundle - {Cost} Parts"
            _ => "Unavailable"

    Price(ID:int)<transacts>:int =
        if (Cost := dr_vend_prices[ID]):
            return Cost
        0

    FirstArena(ID:int)<transacts>:int =
        case (ID):
            5 => 2
            6 => 3
            _ => 1

    LegendaryFamily(ID:int)<transacts>:int =
        case (ID):
            3 => 0
            4 => 1
            5 => 2
            6 => 4
            _ => -1

    ItemIndex(ID:int)<transacts>:int =
        if (ID >= 0 and ID <= 2):
            return ID
        if (ID >= 7 and ID <= 12):
            return ID - 4
        -1

    dr_vend_purchase<public>(Player:player, ArenaNumber:int, OfferIndex:int):void =
        CanShopNow := CanShop(Player, ArenaNumber - 1)
        if (not CanShopNow?):
            return
        if (S := States[Player], A := dr_vend_arenas[ArenaNumber - 1], O := A.dr_vend_offers[OfferIndex]):
            ID := O.dr_vend_catalog_id
            if (ID < 0 or ID > 12 or ArenaNumber < FirstArena(ID)):
                return
            Cost := Price(ID)
            Bought := if (N := S.Purchases[ID]) then N else 0
            var Limit:int = 1
            if (ID >= 8):
                set Limit = Max(1, dr_vend_medical_limit)
            if (Bought >= Limit):
                Notify(Player, "Purchase limit reached for {CatalogName(ID)} this intermission.")
                return
            if (ID <= 2):
                if (D := dr_vend_mythic_detectors[0]):
                    if (D.GetItemCount(Player, ID) > 0):
                        Notify(Player, "You already carry {CatalogName(ID)}.")
                        return
                else:
                    return
            Family := LegendaryFamily(ID)
            if (Family >= 0):
                if (W := dr_vend_weapons[Family]):
                    AlreadyOwns := OwnsFamily(Player, W)
                    if (AlreadyOwns?):
                        Notify(Player, "You already carry this weapon. Use the upgrade bench or drop it first.")
                        return
                    if (W.dr_vend_ammo.Length <> 1):
                        return
                else:
                    return
            var Candidates:[]item_granter_device = array{}
            if (Family >= 0):
                if (W := dr_vend_weapons[Family], G := W.dr_vend_granters[4]):
                    set Candidates += array{G}
            else if (G := dr_vend_item_granters[ItemIndex(ID)]):
                set Candidates += array{G}
            if (G := Candidates[0]):
                Paid := Pay(Player, Cost)
                if (Paid?):
                    set S.Purchases = for (I := 0..S.Purchases.Length - 1):
                        if (I = ID):
                            Bought + 1
                        else if (N := S.Purchases[I]):
                            N
                        else:
                            0
                    G.GrantItem(Player)
                    if (Family >= 0, W := dr_vend_weapons[Family], Ammo := W.dr_vend_ammo[0]):
                        Ammo.GrantItem(Player)
                    for (T : dr_vend_purchase_outputs):
                        T.Trigger(Player)
                    Notify(Player, "Bought {CatalogName(ID)} for {Cost} Monster Parts. Left: {GetRunMonsterParts(Player)}.")
            else:
                Notify(Player, "This item is unavailable. No Monster Parts were spent.")

    # --- Starting chests -------------------------------------------------------

    ChestWeight(Table:int, Family:int)<transacts>:int =
        if (Table = 1):
            Weights := array{10, 40, 30, 15, 5}
            return Max(0, (Weights[Family] or 0))
        if (Table = 2):
            Weights := array{45, 5, 15, 15, 20}
            return Max(0, (Weights[Family] or 0))
        if (W := dr_vend_weapons[Family]):
            return Max(0, W.dr_vend_weight)
        0

    PickStarter(Table:int, Excluded:[]int):int =
        var Total:int = 0
        for (I := 0..dr_vend_weapons.Length - 1):
            if (not Contains(Excluded, I)?):
                set Total += ChestWeight(Table, I)
        if (Total <= 0):
            for (I := 0..dr_vend_weapons.Length - 1):
                if (not Contains(Excluded, I)?):
                    return I
            return -1
        var Roll:int = GetRandomInt(1, Total)
        for (I := 0..dr_vend_weapons.Length - 1):
            if (not Contains(Excluded, I)?):
                set Roll -= ChestWeight(Table, I)
                if (Roll <= 0):
                    return I
        -1

    GiveStarterLoot(Player:player, S:dr_vend_state, Table:int):logic =
        var Excluded:[]int = S.StarterFamilies
        for (I := 0..dr_vend_weapons.Length - 1, W := dr_vend_weapons[I]):
            AlreadyOwns := OwnsFamily(Player, W)
            if (AlreadyOwns?, not Contains(Excluded, I)?):
                set Excluded += array{I}
        Family := PickStarter(Table, Excluded)
        if (W := dr_vend_weapons[Family], G := W.dr_vend_granters[0], Ammo := W.dr_vend_ammo[0]):
            var Supply:int = 4
            if (S.StarterFamilies.Length > 0):
                Roll := GetRandomInt(1, 100)
                if (Roll <= 50):
                    set Supply = 6
                else if (Roll <= 80):
                    set Supply = 5
            if (Med := dr_vend_item_granters[Supply]):
                G.GrantItem(Player)
                Ammo.GrantItem(Player)
                Med.GrantItem(Player)
                set S.StarterFamilies += array{Family}
                Notify(Player, "Starting loot: Common {W.dr_vend_name}, ammunition and medical supplies.")
                return true
        false

    dr_vend_open_chest<public>(Player:player, ChestIndex:int):void =
        if (not Running? or Phase <> 1 or GetSimulationElapsedTime() >= Deadline or not IsAlive(Player)?):
            return
        if (S := States[Player], C := dr_vend_chests[ChestIndex]):
            if (Contains(S.OpenedChests, ChestIndex)?):
                Notify(Player, "You already opened this chest.")
                return
            if (S.OpenedChests.Length >= Max(1, dr_vend_max_chests_per_player)):
                Notify(Player, "You have opened your maximum number of starting chests.")
                return
            GaveLoot := GiveStarterLoot(Player, S, C.dr_vend_table)
            if (GaveLoot?):
                set S.OpenedChests += array{ChestIndex}
                for (T : dr_vend_chest_outputs):
                    T.Trigger(Player)
            else:
                Notify(Player, "No new starting weapon is available from this chest.")

    # --- Monster Part Consumption ---------------------------------------------

    MonitorPlayer(Player:player):void =
        if (S := States[Player], C := Player.GetFortCharacter[], C.IsActive[]):
            var NeedsBinding:logic = true
            if (Old := S.Character?):
                if (Old.IsActive[]):
                    set NeedsBinding = false
            if (NeedsBinding?):
                for (Sub : S.Subscriptions):
                    Sub.Cancel()
                L := dr_vend_damage_listener{Owner := Self, Player := Player, Run := RunToken}
                set S.Subscriptions = array{C.DamagedEvent().Subscribe(L.OnDamage)}
                set S.Character = option{C}
                set S.PreviousHealth = C.GetHealth()
            else:
                # Track healing and maximum-health changes between damage events.
                set S.PreviousHealth = C.GetHealth()

    HandleDamage(Player:player, Run:int, Amount:float):void =
        if (not Running? or Run <> RunToken):
            return
        if (S := States[Player], C := Player.GetFortCharacter[]):
            Current := C.GetHealth()
            Lost := S.PreviousHealth - Current
            set S.PreviousHealth = Current
            if (dr_vend_auto_damage_detection?, Amount > 0.0, Lost > 0.0):
                dr_vend_on_player_damaged(Player, Min(Amount, Lost))

    dr_vend_set_consumption_stacks<public>(Player:player, Stacks:int):void =
        if (S := States[Player]):
            set S.ManualConsumption = Min(3, Max(0, Stacks))

    dr_vend_consumption_stacks<public>(Player:player)<transacts>:int =
        if (S := States[Player]):
            if (dr_vend_use_core_perks?):
                return Min(3, Max(0, dr_vend_perk_engine.GetPerkStacks(Player, 26)))
            return S.ManualConsumption
        0

    # HealthDamage is actual health lost, excluding shield damage.
    # Returns the number of Monster Parts consumed.
    dr_vend_on_player_damaged<public>(Player:player, HealthDamage:float):int =
        if (not Running? or HealthDamage <= 0.0 or not IsAlive(Player)?):
            return 0
        Stacks := dr_vend_consumption_stacks(Player)
        if (Stacks <= 0):
            return 0
        if (S := States[Player], C := Player.GetFortCharacter[], Heal := dr_vend_heal_per_part[Stacks - 1], Heal > 0.0):
            Current := C.GetHealth()
            Missing := C.GetMaxHealth() - Current
            Target := Min(HealthDamage, Missing)
            if (Target <= 0.0):
                return 0
            Needed := Ceil[Target / Heal] or 0
            Available := Max(0, GetRunMonsterParts(Player) - Max(0, dr_vend_consumption_reserve))
            Count := Min(Needed, Available)
            if (Count <= 0):
                return 0
            if (SpendRunMonsterParts[Player, Count]):
                Restored := Min(C.GetMaxHealth(), Current + Heal * Count * 1.0)
                C.SetHealth(Restored)
                set S.PreviousHealth = C.GetHealth()
                for (T : dr_vend_consumption_outputs):
                    T.Trigger(Player)
                return Count
        0

    # Explicit award hook for standalone use. The core wave manager already
    # awards Monster Parts, so do not call this again for the same elimination.
    dr_vend_award_parts<public>(Player:player, Amount:int):int =
        if (Running?, States[Player], Amount > 0):
            return AddRunMonsterParts(Player, Amount)
        GetRunMonsterParts(Player)

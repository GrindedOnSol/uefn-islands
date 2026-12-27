using { /Fortnite.com/Devices }
using { /Fortnite.com/Characters }
using { /Verse.org/Simulation }
using { /UnrealEngine.com/Temporary/Diagnostics }

# =============================================================================
# demon_rush_vending_and_allies.verse
# Demon Rush Endless - Monster Part economy, 4 official KPop Demon Hunters
# Mythics, and hireable Rumi / Mira / Zoey allies.
#
# NO V-Bucks: Netflix / KPop Demon Hunters islands do not support in-island
# transactions ("In-island transactions are currently not supported by this
# IP."). Every purchase here is paid with Monster Parts earned in the run.
#
# Mythic granters (Item Granter devices holding the official items):
#   0 Rumi's Empowered Sword      (slice combo, Energy Slash, Falling Slam)
#   1 Zoey's Bubble Shield        (golden Honmoon dome, shield regen inside)
#   2 Mira's X-tra Spicy Ramyeon  (healing consumable)
#   3 Tiger's Teleporting Mask    (short-distance teleport)
#
# Allies: KPop Demon Hunters Character Spawner devices (Guard Spawner based,
# so typed guard_spawner_device). Hiring charges Monster Parts through Verse;
# the spawner's own built-in hire cost should be set to free.
# =============================================================================

mythic_id<public> := enum{RumiSword, ZoeyBubbleShield, MiraRamyeon, TigerMask}

ally_id<public> := enum{Rumi, Mira, Zoey}

shop_button_handler := class:
    Owner:demon_rush_vending_and_allies
    Index:int
    Kind:int # 0 = mythic, 1 = supply, 2 = ally

    OnInteract(Agent:agent):void =
        case (Kind):
            0 => Owner.HandleMythicPurchase(Agent, Index)
            1 => Owner.HandleSupplyPurchase(Agent, Index)
            _ => Owner.HandleAllyHire(Agent, Index)

VendingText<public> := module:
    Dynamic<public><localizes>(Text:string):message = "{Text}"
    Bought<public><localizes>(Name:string, Cost:int, Parts:int):message = "BOUGHT {Name} for {Cost} Monster Parts | Parts left: {Parts}"
    NotEnough<public><localizes>(Name:string, Cost:int, Parts:int):message = "Not enough Monster Parts for {Name}: need {Cost}, have {Parts}"
    Hired<public><localizes>(Name:string, Cost:int):message = "{Name} joins the hunt! (-{Cost} Monster Parts)"
    ShopOpen<public><localizes>:message = "MONSTER PART VENDORS OPEN"
    ShopClosed<public><localizes>:message = "MONSTER PART VENDORS CLOSED - the horde returns"

demon_rush_vending_and_allies<public> := class(creative_device):

    # Mythic granters in mythic_id order: 0 Sword, 1 Bubble Shield, 2 Ramyeon, 3 Mask.
    @editable MythicGranters:[]item_granter_device = array{}
    @editable MythicBuyButtons:[]button_device = array{}
    # Optional decorative KPop Demon Hunters Vending Machines (visual only;
    # purchases are authorised by Verse so Monster Parts stay consistent).
    @editable DisplayVendingMachines:[]vending_machine_device = array{}

    # Supply granters + buttons (index aligned): 0 Shield Potion, 1 Ammo Crate,
    # 2 Launch Pad / mobility, 3 Weapon Upgrade token.
    @editable SupplyGranters:[]item_granter_device = array{}
    @editable SupplyBuyButtons:[]button_device = array{}

    # Ally spawners in ally_id order: 0 Rumi, 1 Mira, 2 Zoey.
    @editable AllySpawners:[]guard_spawner_device = array{}
    @editable AllyHireButtons:[]button_device = array{}
    @editable MaxAlliesPerPlayer:int = 3

    @editable ShopHUD:hud_message_device = hud_message_device{}
    @editable ShopBillboard:billboard_device = billboard_device{}
    @editable PurchaseAudio:audio_player_device = audio_player_device{}
    @editable AllyHiredVFX:vfx_spawner_device = vfx_spawner_device{}

    @editable MythicSwordCost:int = 120
    @editable MythicBubbleCost:int = 90
    @editable MythicRamyeonCost:int = 40
    @editable MythicMaskCost:int = 80
    @editable AllyHireCost:int = 60

    var ShopOpen:logic = false
    var HiredAllies:[player]int = map{}
    var MythicOwnedMask:[player]int = map{}

    OnBegin<override>()<suspends>:void =
        for (Idx := 0..MythicBuyButtons.Length - 1):
            if (Btn := MythicBuyButtons[Idx]):
                H := shop_button_handler{Owner := Self, Index := Idx, Kind := 0}
                Btn.InteractedWithEvent.Subscribe(H.OnInteract)
        for (Idx := 0..SupplyBuyButtons.Length - 1):
            if (Btn := SupplyBuyButtons[Idx]):
                H := shop_button_handler{Owner := Self, Index := Idx, Kind := 1}
                Btn.InteractedWithEvent.Subscribe(H.OnInteract)
        for (Idx := 0..AllyHireButtons.Length - 1):
            if (Btn := AllyHireButtons[Idx]):
                H := shop_button_handler{Owner := Self, Index := Idx, Kind := 2}
                Btn.InteractedWithEvent.Subscribe(H.OnInteract)
        for (Ally : AllySpawners):
            Ally.HiredEvent.Subscribe(OnAllyHiredDirectly)
        CloseShopWindow()

    # --- Names & costs --------------------------------------------------------

    MythicName(Index:int)<transacts>:string =
        case (Index):
            0 => "Rumi's Empowered Sword"
            1 => "Zoey's Bubble Shield"
            2 => "Mira's X-tra Spicy Ramyeon"
            3 => "Tiger's Teleporting Mask"
            _ => "Mythic"

    MythicCost(Index:int)<transacts>:int =
        case (Index):
            0 => MythicSwordCost
            1 => MythicBubbleCost
            2 => MythicRamyeonCost
            3 => MythicMaskCost
            _ => 999

    SupplyName(Index:int)<transacts>:string =
        case (Index):
            0 => "Shield Potion"
            1 => "Ammo Crate"
            2 => "Launch Pad"
            _ => "Weapon Upgrade"

    SupplyCost(Index:int)<transacts>:int =
        case (Index):
            0 => 25
            1 => 15
            2 => 30
            _ => 50

    AllyName(Index:int)<transacts>:string =
        case (Index):
            0 => "Rumi"
            1 => "Mira"
            _ => "Zoey"

    GetAllyCost(Player:player)<transacts>:int =
        var Cost:int = AllyHireCost
        if (HasPermanentUnlock[Player, 6]):
            set Cost = Cost - (Quotient[Cost, 4] or 0)
        Cost

    # --- Shop window ----------------------------------------------------------

    OnRunStarted<public>():void =
        for (Player : GetPlayspace().GetPlayers()):
            if (set HiredAllies[Player] = 0) {}
            if (set MythicOwnedMask[Player] = 0) {}
            if (HasPermanentUnlock[Player, 9]):
                if (Sword := MythicGranters[0]):
                    Sword.GrantItem(Player)
                    if (set MythicOwnedMask[Player] = DemonRushSetBit(0, 0)) {}
        for (Ally : AllySpawners):
            Ally.DismissAllHiredGuards()
            Ally.Spawn()
            Ally.SetGuardsHireable()

    OpenShopWindow<public>():void =
        set ShopOpen = true
        for (Btn : MythicBuyButtons):
            Btn.Enable()
        for (Btn : SupplyBuyButtons):
            Btn.Enable()
        for (Btn : AllyHireButtons):
            Btn.Enable()
        for (VM : DisplayVendingMachines):
            VM.Enable()
        ShopBillboard.SetText(VendingText.ShopOpen)
        RefreshButtonLabels()

    CloseShopWindow<public>():void =
        set ShopOpen = false
        for (Btn : MythicBuyButtons):
            Btn.Disable()
        for (Btn : SupplyBuyButtons):
            Btn.Disable()
        for (Btn : AllyHireButtons):
            Btn.Disable()
        for (VM : DisplayVendingMachines):
            VM.Disable()
        ShopBillboard.SetText(VendingText.ShopClosed)

    RefreshButtonLabels():void =
        for (Idx := 0..MythicBuyButtons.Length - 1):
            if (Btn := MythicBuyButtons[Idx]):
                Btn.SetInteractionText(VendingText.Dynamic("Buy {MythicName(Idx)} - {MythicCost(Idx)} Monster Parts"))
        for (Idx := 0..SupplyBuyButtons.Length - 1):
            if (Btn := SupplyBuyButtons[Idx]):
                Btn.SetInteractionText(VendingText.Dynamic("Buy {SupplyName(Idx)} - {SupplyCost(Idx)} Monster Parts"))
        for (Idx := 0..AllyHireButtons.Length - 1):
            if (Btn := AllyHireButtons[Idx]):
                Btn.SetInteractionText(VendingText.Dynamic("Hire {AllyName(Idx)} - {AllyHireCost} Monster Parts"))

    NotifyNotEnough(Player:player, Name:string, Cost:int):void =
        ShopHUD.Show(VendingText.NotEnough(Name, Cost, GetRunMonsterParts(Player)), ?Players := array{Player}, ?Duration := 3.0)

    # --- Purchases ------------------------------------------------------------

    HandleMythicPurchase<public>(Agent:agent, Index:int):void =
        if (Player := player[Agent], ShopOpen?):
            Name := MythicName(Index)
            Cost := MythicCost(Index)
            if (SpendRunMonsterParts[Player, Cost]):
                if (Granter := MythicGranters[Index]):
                    Granter.GrantItem(Player)
                var Mask:int = 0
                if (Seen := MythicOwnedMask[Player]):
                    set Mask = Seen
                if (set MythicOwnedMask[Player] = DemonRushSetBit(Mask, Index)) {}
                ShopHUD.Show(VendingText.Bought(Name, Cost, GetRunMonsterParts(Player)), ?Players := array{Player}, ?Duration := 3.0)
                PurchaseAudio.Play()
            else:
                NotifyNotEnough(Player, Name, Cost)

    HandleSupplyPurchase<public>(Agent:agent, Index:int):void =
        if (Player := player[Agent], ShopOpen?):
            Name := SupplyName(Index)
            Cost := SupplyCost(Index)
            if (SpendRunMonsterParts[Player, Cost]):
                if (Granter := SupplyGranters[Index]):
                    Granter.GrantItem(Player)
                ShopHUD.Show(VendingText.Bought(Name, Cost, GetRunMonsterParts(Player)), ?Players := array{Player}, ?Duration := 3.0)
                PurchaseAudio.Play()
            else:
                NotifyNotEnough(Player, Name, Cost)

    HandleAllyHire<public>(Agent:agent, Index:int):void =
        if (Player := player[Agent], ShopOpen?):
            Name := AllyName(Index)
            Cost := GetAllyCost(Player)
            var Hired:int = 0
            if (Seen := HiredAllies[Player]):
                set Hired = Seen
            if (Hired >= MaxAlliesPerPlayer):
                ShopHUD.Show(VendingText.Dynamic("You already hunt with {MaxAlliesPerPlayer} allies"), ?Players := array{Player}, ?Duration := 3.0)
                return
            if (SpendRunMonsterParts[Player, Cost]):
                if (Spawner := AllySpawners[Index]):
                    Spawner.Hire(Player)
                if (set HiredAllies[Player] = Hired + 1) {}
                ShopHUD.Show(VendingText.Hired(Name, Cost), ?Players := array{Player}, ?Duration := 3.0)
                AllyHiredVFX.Enable()
                PurchaseAudio.Play()
            else:
                NotifyNotEnough(Player, Name, Cost)

    # If a player hires an ally directly through the spawner's own prompt,
    # keep the counter in sync (the prompt must be configured as free).
    OnAllyHiredDirectly(Result:device_ai_interaction_result):void =
        if (MaybeAgent := Result.Source, Agent := MaybeAgent?, Player := player[Agent]):
            var Hired:int = 0
            if (Seen := HiredAllies[Player]):
                set Hired = Seen
            if (set HiredAllies[Player] = Hired + 1) {}

    HasMythic<public>(Player:player, Index:int)<transacts><decides>:void =
        Mask := MythicOwnedMask[Player]
        DemonRushHasBit[Mask, Index]

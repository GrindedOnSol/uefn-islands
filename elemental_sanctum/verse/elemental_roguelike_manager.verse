using { /Fortnite.com/Devices }
using { /Fortnite.com/Characters }
using { /Verse.org/Simulation }
using { /Verse.org/Random }
using { /Fortnite.com/UI }
using { /UnrealEngine.com/Temporary/UI }
using { /UnrealEngine.com/Temporary/SpatialMath }
using { /UnrealEngine.com/Temporary/Diagnostics }

# =============================================================================
# elemental_roguelike_manager.verse
# Core loop for the ORIGINAL Elemental Sanctum: Roguelike (no third-party IP).
#
#   Elemental Hub -> Room 1 ... Room 25
#   UNIFIED BOSS SCHEDULE (all files agree):
#   Stone wing            rooms 1-4   + Stone Wing Master: Obsidian Colossus   (room 5)
#   Tide wing             rooms 6-9   + Tide Wing Master:  Abyssal Tidecaller  (room 10)
#   Ember wing            rooms 11-14 + Ember Wing Master: Cinder Warlord      (room 15)
#   Gale wing             rooms 16-19 + Gale Wing Master:  Tempest Archon      (room 20)
#   Convergence Gauntlet  rooms 21-24 (mixed-element combat, no boss)
#   Elemental Convergence room 25 (4-phase finale)
#
#   Mechanics:
#   - 5 free rerolls per room (reset every room), then paid rerolls 75/150/300 Run Gold,
#     discounted by the "Sigil Insight" hub line (saved RerollTier).
#   - Crash-safe per-room Spirit Shard auto-banking (LastCheckpointRoom).
#   - Plain-English HUD labels ("Spirit Shards (saved)", "Run Gold (this run)").
#   - Boss milestone code reveals at rooms 5, 10, 15, 20, 25 (Numeric Keypad Terminal).
#   - Per-run stackable Free Revives in the room-clear reward pool (8% base + 3%/tier,
#     max 38%), boosted by the "Elemental Revival" hub upgrade.
#   - Downed flow: Free Revive -> Teammate Revive -> Return to Sanctum (default solo focus);
#     paid Super Revive (50 V-Bucks, +15s invulnerability) is NEVER pre-selected.
#   - Bulk buy (+1 on table button, +5, Max Affordable) on the 6 hub Upgrade Tables.
#   - 6 cross-element synergy combos via elemental_synergy_controller.
# =============================================================================

# Internal element IDs (boon IDs E/W/F/A are unchanged). Display names are
# Stone, Tide, Ember, Gale (see WingDisplayName).
sanctum_element<public> := enum{Earth, Water, Fire, Air, Sanctum}

# What one of the three room-clear reward cards is.
reward_kind<public> := enum{Boon, FreeRevive}

boon_rarity<public> := enum{Common, Rare, Epic, Legendary}

# One boon definition. Effects are applied by ApplyBoon.
boon_def<public> := struct:
    ID:string
    Name:string
    Element:sanctum_element
    Rarity:boon_rarity
    Weight:int

run_phase<public> := enum{Hub, InRoom, BoonChoice, Finished}

# Handler object for 1-of-3 boon choice buttons (avoids invalid curried closures in Verse).
boon_slot_handler := class:
    Owner:elemental_roguelike_manager
    Slot:int

    OnInteract(Agent:agent):void =
        Owner.HandleBoonPick(Agent, Slot)

# Handler object for per-table Bulk Buy (+5 / Max Affordable) buttons.
upgrade_bulk_handler := class:
    Owner:elemental_roguelike_manager
    Track:upgrade_track
    IsMax:logic

    OnInteract(Agent:agent):void =
        Owner.HandlePerTableBulkBuy(Agent, Track, IsMax)

elemental_roguelike_manager<public> := class(creative_device):

    # --- Devices (wire in UEFN) ---------------------------------------------
    # Four elemental wing arenas, index 0 = Earth/Stone, 1 = Water/Tide, 2 = Fire/Ember, 3 = Air/Gale.
    # The 25-room run cycles through these four arenas.
    @editable WingArenaEntrances:[]teleporter_device = array{}
    # Grand Elemental Boss Arena entrance, used for rooms 5, 10, 15, 20, and 25.
    @editable BossArenaEntrance:teleporter_device = teleporter_device{}
    # Hub teleporter where players land between runs.
    @editable HubTeleporter:teleporter_device = teleporter_device{}
    # One creature spawner per wing arena, same index order as WingArenaEntrances.
    @editable WingSpawners:[]creature_spawner_device = array{}
    # Boss creature spawner in the Grand Elemental Boss Arena. Spawn count must be 1.
    @editable BossSpawner:creature_spawner_device = creature_spawner_device{}
    # Optional adds in the boss arena. Add deaths never clear a boss room.
    @editable BossAddSpawners:[]creature_spawner_device = array{}
    # Down-But-Not-Out device for downed state, teammate revives, and same-room revives.
    @editable DBNODevice:down_but_not_out_device = down_but_not_out_device{}
    # End-of-run elimination manager and escape portal.
    @editable WipeTrigger:elimination_manager_device = elimination_manager_device{}
    @editable EscapePortal:teleporter_device = teleporter_device{}

    # Hub start + 6 glowing upgrade table buttons (Vitality, Armory, Mobility, Fortune, Shield, Magnet + page 2).
    @editable StartRunButton:button_device = button_device{}
    # Four elemental hub portals. Each starts the same run at Room 1.
    @editable EarthPortalButton:button_device = button_device{}
    @editable WaterPortalButton:button_device = button_device{}
    @editable FirePortalButton:button_device = button_device{}
    @editable AirPortalButton:button_device = button_device{}
    # Optional legacy page-2 buttons stay available.
    @editable BuySynergyButton:button_device = button_device{}
    @editable BuyHPButton:button_device = button_device{}
    @editable BuyDamageButton:button_device = button_device{}
    @editable BuySpeedButton:button_device = button_device{}
    @editable BuyLuckButton:button_device = button_device{}
    @editable BuyShieldButton:button_device = button_device{}
    @editable BuyShardMagnetButton:button_device = button_device{}
    @editable BuySigilInsightButton:button_device = button_device{}
    @editable BuyRevivalButton:button_device = button_device{}
    # Shared bulk-buy kiosk buttons (act on the track the player last interacted with).
    @editable BulkBuyFiveButton:button_device = button_device{}
    @editable BulkBuyMaxButton:button_device = button_device{}
    # Optional per-table bulk-buy button arrays (order: 0=Shield, 1=ShardMagnet, 2=Damage,
    # 3=Speed, 4=HP, 5=Luck, 6=Revival, 7=SigilInsight). Wire either these OR the shared pair.
    @editable BulkBuyFiveButtons:[]button_device = array{}
    @editable BulkBuyMaxButtons:[]button_device = array{}
    # Billboards on the 6 hub upgrade tables (0=Stone, 1=Tide, 2=Ember, 3=Gale, 4=Vitality, 5=Armory).
    @editable HubTableBillboards:[]billboard_device = array{}

    # Room-clear weapon drops. Granted to each player when a room is cleared.
    @editable RoomRewardGranters:[]item_granter_device = array{}
    # Damage and speed devices used by boons and hub booths.
    @editable DamageAmplifier:damage_amplifier_powerup_device = damage_amplifier_powerup_device{}
    @editable SpeedModulator:movement_modulator_device = movement_modulator_device{}
    # Purchase feedback.
    @editable PurchaseVFX:vfx_spawner_device = vfx_spawner_device{}
    @editable PurchaseAudio:audio_player_device = audio_player_device{}

    # Optional starter weapon granters unlocked by codes (0 = Ember Pike, 1 = Gale Chakram, 2 = Tide Staff).
    @editable StarterWeaponGranters:[]item_granter_device = array{}

    # Per-player HUD message devices for plain-English status and milestone reveals.
    @editable StatusHUD:hud_message_device = hud_message_device{}
    @editable MilestoneHUD:hud_message_device = hud_message_device{}

    # Sibling Verse devices in the level.
    @editable Shop:in_island_shop = in_island_shop{}
    @editable CodeTerminal:code_terminal_keypad = code_terminal_keypad{}
    @editable CrystalMiner:lobby_crystal_miner = lobby_crystal_miner{}
    @editable SynergyController:elemental_synergy_controller = elemental_synergy_controller{}

    # --- Tuning -------------------------------------------------------------
    TotalRooms:int = 25
    MaxUpgradeTier:int = 10

    # Base enemy count per room (index 0..24); bosses at 5, 10, 15, 20, 25 have 1 boss target.
    RoomEnemyCounts:[]int = array{
        6, 7, 8, 9, 1,
        8, 9, 10, 11, 1,
        10, 11, 12, 13, 1,
        12, 13, 14, 15, 1,
        16, 17, 18, 20, 1
    }

    # Hub upgrade cost of the NEXT tier, index = current tier (0..9).
    HPCosts:[]int = array{15, 23, 34, 51, 76, 114, 171, 256, 384, 577}
    DamageCosts:[]int = array{20, 30, 45, 68, 101, 152, 228, 342, 513, 769}
    LuckCosts:[]int = array{18, 27, 41, 61, 91, 137, 205, 308, 461, 692}
    SpeedCosts:[]int = array{15, 23, 34, 51, 76, 114, 171, 256, 384, 577}
    RevivalCosts:[]int = array{12, 18, 27, 41, 61, 91, 137, 205, 308, 461}
    SynergyCosts:[]int = array{16, 24, 36, 54, 81, 122, 182, 273, 410, 615}
    ShieldCosts:[]int = array{15, 23, 34, 51, 76, 114, 171, 256, 384, 577}
    ShardMagnetCosts:[]int = array{12, 18, 27, 41, 61, 91, 137, 205, 308, 461}
    SigilInsightCosts:[]int = array{25, 38, 56, 84, 127, 190, 285, 427, 641, 961}

    # Run gold and Spirit Shards per cleared room, index = room - 1.
    # Boss payouts sit on rooms 5, 10, 15, 20, 25; rooms 21-24 are Convergence Gauntlet.
    RoomGold:[]int = array{20, 24, 28, 32, 90, 44, 48, 52, 56, 130, 68, 72, 76, 80, 170, 92, 96, 100, 104, 220, 116, 124, 132, 144, 400}
    RoomShards:[]int = array{2, 2, 2, 3, 12, 4, 4, 4, 5, 18, 6, 6, 6, 7, 26, 8, 8, 8, 9, 36, 10, 11, 12, 14, 60}

    # Rerolls.
    BaseFreeRerollsPerRoom:int = 5
    PaidRerollCosts:[]int = array{75, 150, 300}

    # Boon pool: 6 boons per element (24 total, IDs match blueprint/BOONS_AND_BALANCE.csv).
    BoonPool:[]boon_def = array{
        boon_def{ID := "E1", Name := "Pebble Guard", Element := sanctum_element.Earth, Rarity := boon_rarity.Common, Weight := 100}
        boon_def{ID := "E2", Name := "Stone Skin", Element := sanctum_element.Earth, Rarity := boon_rarity.Common, Weight := 100}
        boon_def{ID := "E3", Name := "Bedrock Stance", Element := sanctum_element.Earth, Rarity := boon_rarity.Rare, Weight := 60}
        boon_def{ID := "E4", Name := "Lodestone", Element := sanctum_element.Earth, Rarity := boon_rarity.Rare, Weight := 60}
        boon_def{ID := "E5", Name := "Mountainheart", Element := sanctum_element.Earth, Rarity := boon_rarity.Epic, Weight := 30}
        boon_def{ID := "E6", Name := "Obsidian Aegis", Element := sanctum_element.Earth, Rarity := boon_rarity.Legendary, Weight := 12}
        boon_def{ID := "W1", Name := "Dewdrop", Element := sanctum_element.Water, Rarity := boon_rarity.Common, Weight := 100}
        boon_def{ID := "W2", Name := "Tidepool Reserve", Element := sanctum_element.Water, Rarity := boon_rarity.Common, Weight := 100}
        boon_def{ID := "W3", Name := "Healing Current", Element := sanctum_element.Water, Rarity := boon_rarity.Rare, Weight := 60}
        boon_def{ID := "W4", Name := "Riptide", Element := sanctum_element.Water, Rarity := boon_rarity.Rare, Weight := 60}
        boon_def{ID := "W5", Name := "Moonwell Blessing", Element := sanctum_element.Water, Rarity := boon_rarity.Epic, Weight := 30}
        boon_def{ID := "W6", Name := "Abyssal Grace", Element := sanctum_element.Water, Rarity := boon_rarity.Legendary, Weight := 12}
        boon_def{ID := "F1", Name := "Kindling Touch", Element := sanctum_element.Fire, Rarity := boon_rarity.Common, Weight := 100}
        boon_def{ID := "F2", Name := "Searing Rounds", Element := sanctum_element.Fire, Rarity := boon_rarity.Common, Weight := 100}
        boon_def{ID := "F3", Name := "Blazing Tempo", Element := sanctum_element.Fire, Rarity := boon_rarity.Rare, Weight := 60}
        boon_def{ID := "F4", Name := "Cinderburst", Element := sanctum_element.Fire, Rarity := boon_rarity.Rare, Weight := 60}
        boon_def{ID := "F5", Name := "Wildfire Heart", Element := sanctum_element.Fire, Rarity := boon_rarity.Epic, Weight := 30}
        boon_def{ID := "F6", Name := "Phoenix Resolve", Element := sanctum_element.Fire, Rarity := boon_rarity.Legendary, Weight := 12}
        boon_def{ID := "A1", Name := "Breeze Step", Element := sanctum_element.Air, Rarity := boon_rarity.Common, Weight := 100}
        boon_def{ID := "A2", Name := "Featherfall", Element := sanctum_element.Air, Rarity := boon_rarity.Common, Weight := 100}
        boon_def{ID := "A3", Name := "Gale Dash", Element := sanctum_element.Air, Rarity := boon_rarity.Rare, Weight := 60}
        boon_def{ID := "A4", Name := "Zephyr Focus", Element := sanctum_element.Air, Rarity := boon_rarity.Rare, Weight := 60}
        boon_def{ID := "A5", Name := "Skystride", Element := sanctum_element.Air, Rarity := boon_rarity.Epic, Weight := 30}
        boon_def{ID := "A6", Name := "Tempest Form", Element := sanctum_element.Air, Rarity := boon_rarity.Legendary, Weight := 12}
    }

    # --- Session state (not saved) ------------------------------------------
    var Phase:run_phase = run_phase.Hub
    var CurrentRoom:int = 0
    var AliveEnemies:int = 0
    var RunBoons:[player][]string = map{}
    var OfferedBoons:[player][]int = map{}
    var FreeRerollsRemaining:[player]int = map{}
    var PaidRerollsThisRoom:[player]int = map{}
    var PreviousOffers:[player][]int = map{}
    var OfferedKinds:[player][]reward_kind = map{}
    var FreeRevives:[player]int = map{}
    var DownedPlayers:[player]logic = map{}
    var LastTouchedTrack:[player]upgrade_track = map{}
    var ShardsBankedThisRun:[player]int = map{}
    var PendingRunStartGold:[player]int = map{}
    var ExpectedSpawns:int = 0
    var SpawnedCount:int = 0
    var EliminatedCount:int = 0
    var RoomClearLocked:logic = false
    var BoonChoiceToken:int = 0
    var LastSpawnTime:float = 0.0
    var BoonCanvas:[player]?canvas = map{}
    var DownedCanvas:[player]?canvas = map{}
    var PhoenixUsed:[player]logic = map{}

    OnBegin<override>()<suspends>:void =
        for (Player : GetPlayspace().GetPlayers()):
            GetOrInitSave(Player)
        GetPlayspace().PlayerAddedEvent().Subscribe(OnPlayerJoined)

        StartRunButton.InteractedWithEvent.Subscribe(OnStartRun)
        EarthPortalButton.InteractedWithEvent.Subscribe(OnStartRun)
        WaterPortalButton.InteractedWithEvent.Subscribe(OnStartRun)
        FirePortalButton.InteractedWithEvent.Subscribe(OnStartRun)
        AirPortalButton.InteractedWithEvent.Subscribe(OnStartRun)
        BuySynergyButton.InteractedWithEvent.Subscribe(OnBuySynergy)
        BuyHPButton.InteractedWithEvent.Subscribe(OnBuyHP)
        BuyDamageButton.InteractedWithEvent.Subscribe(OnBuyDamage)
        BuySpeedButton.InteractedWithEvent.Subscribe(OnBuySpeed)
        BuyLuckButton.InteractedWithEvent.Subscribe(OnBuyLuck)
        BuyShieldButton.InteractedWithEvent.Subscribe(OnBuyShield)
        BuyShardMagnetButton.InteractedWithEvent.Subscribe(OnBuyShardMagnet)
        BuySigilInsightButton.InteractedWithEvent.Subscribe(OnBuySigilInsight)
        BuyRevivalButton.InteractedWithEvent.Subscribe(OnBuyRevival)
        BulkBuyFiveButton.InteractedWithEvent.Subscribe(OnBulkBuyFive)
        BulkBuyMaxButton.InteractedWithEvent.Subscribe(OnBulkBuyMax)


        for (Index -> Btn : BulkBuyFiveButtons):
            if (Track := TrackForBulkIndex(Index)?):
                Handler := upgrade_bulk_handler{Owner := Self, Track := Track, IsMax := false}
                Btn.InteractedWithEvent.Subscribe(Handler.OnInteract)
        for (Index -> Btn : BulkBuyMaxButtons):
            if (Track := TrackForBulkIndex(Index)?):
                Handler := upgrade_bulk_handler{Owner := Self, Track := Track, IsMax := true}
                Btn.InteractedWithEvent.Subscribe(Handler.OnInteract)

        DBNODevice.AgentDownedEvent.Subscribe(OnAgentDowned)
        DBNODevice.AgentRevivedEvent.Subscribe(OnAgentRevived)
        WipeTrigger.EliminatedEvent.Subscribe(OnPlayerEliminated)
        EscapePortal.EnterEvent.Subscribe(OnEscapePortalUsed)
        CodeTerminal.RegisterRewardCallback(GrantCodeReward)
        InitHubTableBillboards()

        for (Spawner : WingSpawners):
            Spawner.SpawnedEvent.Subscribe(OnWingEnemySpawned)
            Spawner.EliminatedEvent.Subscribe(OnWingEnemyEliminated)
        BossSpawner.SpawnedEvent.Subscribe(OnBossSpawned)
        BossSpawner.EliminatedEvent.Subscribe(OnBossEliminated)
        for (AddSpawner : BossAddSpawners):
            AddSpawner.EliminatedEvent.Subscribe(OnBossAddEliminated)
        GetPlayspace().PlayerRemovedEvent().Subscribe(OnPlayerLeft)

        Print("Elemental roguelike manager ready.")

    OnPlayerJoined(Player:player):void =
        GetOrInitSave(Player)
        # Crash recovery: shards from cleared rooms were auto-banked as each room
        # was cleared, so nothing earned is lost.
        Checkpoint := GetLastCheckpointRoom(Player)
        if (Checkpoint > 0, Phase = run_phase.Hub):
            ShowStatus(Player, "Welcome back. Your Spirit Shards from cleared rooms were saved.")
            SettleRunEnd(Player, 1)
        # Join-in-progress: drop late joiners into the current room, otherwise the hub.
        if ((Phase = run_phase.InRoom or Phase = run_phase.BoonChoice), CurrentRoom > 0):
            ApplyHubUpgrades(Player)
            TeleportPlayerToCurrentArena(Player)
            if (Phase = run_phase.BoonChoice):
                OfferThreeBoons(Player, IsBossRoom(CurrentRoom))
                if (set FreeRerollsRemaining[Player] = BaseFreeRerollsPerRoom) {}
                ShowBoonOverlay(Player)
                set BoonChoiceToken += 1
                spawn{BoonChoiceTimeout(BoonChoiceToken, CurrentRoom)}
        else:
            HubTeleporter.Teleport(Player)

    # --- Safe map & math helpers --------------------------------------------

    GetPlayerInt(PlayerTable:[player]int, Player:player):int =
        if (Val := PlayerTable[Player]):
            return Val
        0

    IsPlayerDownedPublic<public>(Player:player)<transacts>:logic =
        IsPlayerDowned(Player)

    IsHubPhase<public>()<transacts>:logic =
        if (Phase = run_phase.Hub):
            return true
        false

    IsPlayerDowned(Player:player)<transacts>:logic =
        if (Flag := DownedPlayers[Player], Flag?):
            return true
        false

    PercentOf(Value:int, Pct:int)<transacts>:int =
        if (Result := Quotient[Value * Pct, 100]):
            return Result
        0

    IntToFloat(N:int):float =
        var Acc:float = 0.0
        for (I := 1..N):
            set Acc += 1.0
        Acc

    # --- Layout helpers -----------------------------------------------------

    # Unified schedule: bosses on 5, 10, 15, 20, 25 only. Rooms 21-24 are gauntlet combat.
    IsBossRoom<public>(Room:int)<transacts>:logic =
        if (Room = 5 or Room = 10 or Room = 15 or Room = 20 or Room = 25):
            return true
        false

    IsGauntletRoom<public>(Room:int):logic =
        if (Room >= 21, Room <= 24):
            return true
        false

    WingForRoom<public>(Room:int):sanctum_element =
        if (Room <= 5):
            return sanctum_element.Earth
        if (Room <= 10):
            return sanctum_element.Water
        if (Room <= 15):
            return sanctum_element.Fire
        if (Room <= 20):
            return sanctum_element.Air
        sanctum_element.Sanctum

    WingDisplayName<public>(Room:int):string =
        if (Room <= 5):
            return "Stone Wing"
        if (Room <= 10):
            return "Tide Wing"
        if (Room <= 15):
            return "Ember Wing"
        if (Room <= 20):
            return "Gale Wing"
        if (Room <= 24):
            return "Convergence Gauntlet"
        "Elemental Convergence"

    # --- Run flow -----------------------------------------------------------

    OnStartRun(Agent:agent):void =
        if (Phase = run_phase.Hub):
            set Phase = run_phase.InRoom
        CrystalMiner.SetHubPhase(false)
            for (Player : GetPlayspace().GetPlayers()):
                RecordRunStarted(Player)
                if (set RunBoons[Player] = array{}) {}
                if (set FreeRevives[Player] = 0) {}
                if (set DownedPlayers[Player] = false) {}
                if (set ShardsBankedThisRun[Player] = 0) {}
                SynergyController.ResetPlayerSynergies(Player)
                ApplyHubUpgrades(Player)
                GrantUnlockedStarterWeapons(Player)
                StartGold := StartingGoldFromCodes(Player)
                if (StartGold > 0):
                    AddRunGold(Player, StartGold)
            EnterRoom(1)

    GrantUnlockedStarterWeapons(Player:player):void =
        for (Index -> Granter : StarterWeaponGranters):
            if (HasStarterWeaponUnlockFromCodes(Player, Index + 1)?):
                Granter.GrantItem(Player)

    EnterRoom(Room:int):void =
        set CurrentRoom = Room
        set Phase = run_phase.InRoom
        CrystalMiner.SetHubPhase(false)

        # Calculate enemy count for this room (scaled gently by party size on non-boss rooms).
        var BaseEnemies:int = 8
        if (Count := RoomEnemyCounts[Room - 1]):
            set BaseEnemies = Count
        PartySize := Max(1, GetPlayspace().GetPlayers().Length)
        if (IsBossRoom(Room)?):
            set AliveEnemies = BaseEnemies
        else:
            Extra := (PartySize - 1) * 2
            set AliveEnemies = BaseEnemies + Extra

        set SpawnedCount = 0
        set EliminatedCount = 0
        set RoomClearLocked = false
        set LastSpawnTime = GetSimulationElapsedTime()
        set ExpectedSpawns = AliveEnemies

        for (Player : GetPlayspace().GetPlayers()):
            TeleportPlayerToCurrentArena(Player)
            RecordRoomReached(Player, Room)
            SynergyController.OnPlayerEnteredRoom(Player)
            ApplyRoomStartBoons(Player)
            ShowRoomBanner(Player, Room)
            CloseBoonOverlay(Player)
            CloseDownedOverlay(Player)

        DisableEncounterSpawners()
        if (IsBossRoom(Room)?):
            BossSpawner.Enable()
            for (AddSpawner : BossAddSpawners):
                AddSpawner.Enable()
            Print("Boss room {Room} active.")
        else if (WingSpawner := CurrentWingSpawner()?):
            WingSpawner.Enable()
        spawn{WatchSpawnStall(Room)}

    OnWingEnemySpawned(Agent:agent):void =
        if (Phase = run_phase.InRoom, not IsBossRoom(CurrentRoom)?):
            set SpawnedCount += 1
            set LastSpawnTime = GetSimulationElapsedTime()
            if (SpawnedCount >= ExpectedSpawns):
                if (WingSpawner := CurrentWingSpawner()?):
                    WingSpawner.Disable()

    OnWingEnemyEliminated(Result:device_ai_interaction_result):void =
        if (Phase = run_phase.InRoom, not IsBossRoom(CurrentRoom)?):
            if (SourceAgent := Result.Source?, Killer := player[SourceAgent]):
                OnEnemyKilledBy(Killer)
            set EliminatedCount += 1
            TryClearCombatRoom()

    OnBossSpawned(Agent:agent):void =
        if (Phase = run_phase.InRoom, IsBossRoom(CurrentRoom)?):
            set SpawnedCount += 1

    OnBossEliminated(Result:device_ai_interaction_result):void =
        if (Phase = run_phase.InRoom, IsBossRoom(CurrentRoom)?, not RoomClearLocked?):
            if (SourceAgent := Result.Source?, Killer := player[SourceAgent]):
                OnEnemyKilledBy(Killer)
            set RoomClearLocked = true
            DisableEncounterSpawners()
            spawn{OnRoomCleared()}

    # Adds never clear a boss room.
    OnBossAddEliminated(Result:device_ai_interaction_result):void =
        if (Phase = run_phase.InRoom, IsBossRoom(CurrentRoom)?):
            if (SourceAgent := Result.Source?, Killer := player[SourceAgent]):
                OnEnemyKilledBy(Killer)

    TryClearCombatRoom():void =
        if (RoomClearLocked?):
            return
        if (SpawnedCount <= 0):
            return
        if (EliminatedCount < SpawnedCount):
            return
        if (SpawnedCount < ExpectedSpawns):
            # Still waiting for the rest of the configured wave, unless spawning stalled.
            if (GetSimulationElapsedTime() - LastSpawnTime < 8.0):
                return
        set RoomClearLocked = true
        DisableEncounterSpawners()
        spawn{OnRoomCleared()}

    WatchSpawnStall(Room:int)<suspends>:void =
        Sleep(12.0)
        if (Phase = run_phase.InRoom, CurrentRoom = Room, not RoomClearLocked?, not IsBossRoom(Room)?):
            if (SpawnedCount > 0, EliminatedCount >= SpawnedCount, GetSimulationElapsedTime() - LastSpawnTime >= 8.0):
                TryClearCombatRoom()

    # Called when the last enemy in the current room is eliminated.
    OnRoomCleared()<suspends>:void =
        Room := CurrentRoom
        for (Player : GetPlayspace().GetPlayers()):
            if (Gold := RoomGold[Room - 1]):
                AddRunGold(Player, Gold + PercentOf(Gold, GoldBonusPercent(Player)))
            for (Granter : RoomRewardGranters):
                Granter.GrantItem(Player)
            # Crash-safe: bank this room's Spirit Shards immediately.
            if (Shards := RoomShards[Room - 1]):
                Mult := ShardMultiplier(Player)
                MagnetTier := GetUpgradeTier(Player, upgrade_track.ShardMagnet)
                WithMagnet := Shards + PercentOf(Shards, MagnetTier * 5)
                Gained := AutoBankRoomShards(Player, Room, WithMagnet, Mult)
                Prev := GetPlayerInt(ShardsBankedThisRun, Player)
                if (set ShardsBankedThisRun[Player] = Prev + Gained) {}
            SynergyController.OnPlayerRoomCleared(Player)
            ApplyRoomClearBoons(Player)
            ShowStatus(Player, StatusLine(Player))
            RevealMilestoneIfBoss(Player, Room)
        if (Room >= TotalRooms):
            OnEscape()
        else:
            StartBoonChoice(IsBossRoom(Room))

    # --- 1-of-3 boon picker -------------------------------------------------

    StartBoonChoice(BossBonus:logic):void =
        set Phase = run_phase.BoonChoice
        for (Player : GetPlayspace().GetPlayers()):
            # 5 free rerolls per room, for every player, every room.
            if (set FreeRerollsRemaining[Player] = BaseFreeRerollsPerRoom) {}
            if (set PaidRerollsThisRoom[Player] = 0) {}
            if (set PreviousOffers[Player] = array{}) {}
            OfferThreeBoons(Player, BossBonus)
            ShowOfferSummary(Player)
            ShowBoonOverlay(Player)
        set BoonChoiceToken += 1
        spawn{BoonChoiceTimeout(BoonChoiceToken, CurrentRoom)}

    # Rolls 3 distinct reward cards. One slot may become a Free Revive card.
    OfferThreeBoons(Player:player, BossBonus:logic):void =
        var Picks:[]int = array{}
        var Attempts:int = 0
        var Previous:[]int = array{}
        if (Prev := PreviousOffers[Player]):
            set Previous = Prev
        InsightTier := GetUpgradeTier(Player, upgrade_track.Reroll)
        LuckTier := GetUpgradeTier(Player, upgrade_track.Luck)
        loop:
            if (Picks.Length >= 3 or Attempts > 80):
                break
            set Attempts += 1
            Index := GetRandomInt(0, BoonPool.Length - 1)
            if (Boon := BoonPool[Index]):
                var Accept:logic = false
                if (GetRandomInt(1, 100) <= Boon.Weight):
                    set Accept = true
                # Luck hub tiers boost Rare+ odds (+2% per tier).
                if (LuckTier > 0, Boon.Rarity <> boon_rarity.Common):
                    if (GetRandomInt(1, 100) <= LuckTier * 2):
                        set Accept = true
                # Boss rooms double Epic+ odds.
                if (BossBonus?, (Boon.Rarity = boon_rarity.Epic or Boon.Rarity = boon_rarity.Legendary)):
                    set Accept = true
                # Sigil Insight tiers 4-10: +4% .. +28% Epic+ odds on rerolls.
                if (InsightTier >= 4, (Boon.Rarity = boon_rarity.Epic or Boon.Rarity = boon_rarity.Legendary)):
                    if (GetRandomInt(1, 100) <= (InsightTier - 3) * 4):
                        set Accept = true
                if (Accept?, not Picks.Find[Index]):
                    set Picks += array{Index}
        # Fallback if weights skipped too many rolls: fill remaining slots distinctly.
        var FillIdx:int = 0
        loop:
            if (Picks.Length >= 3 or FillIdx >= BoonPool.Length):
                break
            if (not Picks.Find[FillIdx]):
                set Picks += array{FillIdx}
            set FillIdx += 1

        # No immediate repeat of the exact previous three cards.
        if (Previous.Length = 3, Picks.Length = 3, SameThree(Picks, Previous)?, BoonPool.Length > 3):
            var Swap:int = GetRandomInt(0, BoonPool.Length - 1)
            var Guard:int = 0
            loop:
                if (not Picks.Find[Swap] or Guard > 40):
                    break
                set Guard += 1
                set Swap = GetRandomInt(0, BoonPool.Length - 1)
            if (set Picks[2] = Swap) {}

        if (set PreviousOffers[Player] = Picks) {}
        if (set OfferedBoons[Player] = Picks) {}

        var Kinds:[]reward_kind = array{}
        for (I := 0..Picks.Length - 1):
            set Kinds += array{reward_kind.Boon}
        # Free Revive card: 8% base + 3% per Elemental Revival tier, capped at 38%.
        if (Picks.Length = 3, GetRandomInt(1, 100) <= FreeReviveChance(Player)):
            Slot := GetRandomInt(0, 2)
            if (set Kinds[Slot] = reward_kind.FreeRevive) {}
        if (set OfferedKinds[Player] = Kinds) {}

    ShowOfferSummary(Player:player):void =
        var Held:[]string = array{}
        if (Existing := RunBoons[Player]):
            set Held = Existing
        var Summary:string = RerollLabel(Player)
        if (Choices := OfferedBoons[Player], Kinds := OfferedKinds[Player]):
            for (Slot -> Index : Choices):
                if (Kind := Kinds[Slot], Kind = reward_kind.FreeRevive):
                    set Summary = "{Summary} | [{Slot + 1}] Free Revive"
                else if (Boon := BoonPool[Index]):
                    Combo := SynergyController.WouldCompleteSynergy(Player, Held, Boon.Element)
                    if (Combo.Length > 0):
                        set Summary = "{Summary} | [{Slot + 1}] {Boon.Name} (Synergy: {Combo})"
                    else:
                        set Summary = "{Summary} | [{Slot + 1}] {Boon.Name}"
        ShowStatus(Player, Summary)

    SameThree(A:[]int, B:[]int)<transacts>:logic =
        for (X : A):
            if (not B.Find[X]):
                return false
        true

    FreeReviveChance<public>(Player:player)<transacts>:int =
        GetRevivalDropChancePercent(Player)

    HandleBoonPick(Agent:agent, Slot:int):void =
        if (Player := player[Agent], Phase = run_phase.BoonChoice):
            if (Choices := OfferedBoons[Player], Index := Choices[Slot]):
                var IsRevive:logic = false
                if (Kinds := OfferedKinds[Player], Kind := Kinds[Slot], Kind = reward_kind.FreeRevive):
                    set IsRevive = true
                if (IsRevive?):
                    Held := GetPlayerInt(FreeRevives, Player)
                    if (set FreeRevives[Player] = Held + 1) {}
                    ShowStatus(Player, "Free Revive added. Free Revives this run: {Held + 1}")
                    if (set OfferedBoons[Player] = array{}) {}
                    CloseBoonOverlay(Player)
                    MaybeAdvanceAfterPicks()
                else if (Boon := BoonPool[Index]):
                    ApplyBoon(Player, Boon)
                    if (set OfferedBoons[Player] = array{}) {}
                    CloseBoonOverlay(Player)
                    MaybeAdvanceAfterPicks()

    ApplyBoon(Player:player, Boon:boon_def):void =
        var Held:[]string = array{}
        if (Existing := RunBoons[Player]):
            set Held = Existing
        NewHeld := Held + array{Boon.ID}
        if (set RunBoons[Player] = NewHeld) {}

        ApplyBoonEffect(Player, Boon.ID)
        RefreshCombatStats(Player)

        # Check & activate any newly completed cross-element synergy combos.
        SynergyController.EvaluateSynergies(Player, NewHeld)
        ShowStatus(Player, "Picked {Boon.Name}. {SynergyController.GetActiveSynergySummary(Player)}")

    # Reroll: first 5 per room are free, then 75 / 150 / 300 Run Gold
    # (discounted by Sigil Insight tiers 1-3: -10% / -20% / -30%).
    OnReroll(Agent:agent):void =
        if (Player := player[Agent], Phase = run_phase.BoonChoice):
            Free := GetPlayerInt(FreeRerollsRemaining, Player)
            if (Free > 0):
                if (set FreeRerollsRemaining[Player] = Free - 1) {}
                OfferThreeBoons(Player, IsBossRoom(CurrentRoom))
                ShowBoonOverlay(Player)
            else:
                Cost := NextPaidRerollCost(Player)
                Gold := GetSave(Player).RunGold
                if (Gold >= Cost):
                    AddRunGold(Player, -Cost)
                    Paid := GetPlayerInt(PaidRerollsThisRoom, Player)
                    if (set PaidRerollsThisRoom[Player] = Paid + 1) {}
                    OfferThreeBoons(Player, IsBossRoom(CurrentRoom))
                    ShowBoonOverlay(Player)
            ShowOfferSummary(Player)

    NextPaidRerollCost(Player:player):int =
        Paid := GetPlayerInt(PaidRerollsThisRoom, Player)
        var Base:int = 300
        if (Paid < 2, C := PaidRerollCosts[Paid]):
            set Base = C
        InsightTier := GetUpgradeTier(Player, upgrade_track.Reroll)
        var DiscountPct:int = InsightTier * 10
        if (DiscountPct > 30):
            set DiscountPct = 30
        Base - PercentOf(Base, DiscountPct)

    RerollLabel(Player:player):string =
        Free := GetPlayerInt(FreeRerollsRemaining, Player)
        if (Free > 0):
            return "Free Rerolls: {Free}/5"
        Cost := NextPaidRerollCost(Player)
        Gold := GetSave(Player).RunGold
        if (Gold < Cost):
            return "Reroll: {Cost} Run Gold (need {Cost - Gold} more) | Run Gold: {Gold}"
        "Reroll: {Cost} Run Gold | Run Gold (this run): {Gold}"

    MaybeAdvanceAfterPicks():void =
        var Waiting:int = 0
        for (Player : GetPlayspace().GetPlayers()):
            if (Choices := OfferedBoons[Player], Choices.Length > 0):
                set Waiting += 1
        if (Waiting = 0):
            EnterRoom(CurrentRoom + 1)

    # --- Hub upgrades -------------------------------------------------------

    CostForTier(Costs:[]int, Tier:int)<transacts>:int =
        if (Cost := Costs[Tier]):
            return Cost
        -1

    TryBuyUpgrade(Player:player, Track:upgrade_track, Costs:[]int):void =
        if (set LastTouchedTrack[Player] = Track) {}
        Tier := GetUpgradeTier(Player, Track)
        if (Tier < MaxUpgradeTier):
            Cost := CostForTier(Costs, Tier)
            if (Cost >= 0, TrySpendSpiritShards(Player, Cost)?):
                SetUpgradeTier(Player, Track, Tier + 1)
        Label := TableLabel(Player, Track, Costs)
        RefreshHubTableBillboard(Track, BoothTitle(Track))
        PurchaseVFX.Enable()
        PurchaseAudio.Play()
        RefreshCombatStats(Player)
        ShowStatus(Player, Label)

    OnBuyHP(Agent:agent):void =
        if (Player := player[Agent], Phase = run_phase.Hub):
            TryBuyUpgrade(Player, upgrade_track.HP, HPCosts)

    OnBuyDamage(Agent:agent):void =
        if (Player := player[Agent], Phase = run_phase.Hub):
            TryBuyUpgrade(Player, upgrade_track.Damage, DamageCosts)

    OnBuySpeed(Agent:agent):void =
        if (Player := player[Agent], Phase = run_phase.Hub):
            TryBuyUpgrade(Player, upgrade_track.Speed, SpeedCosts)

    OnBuyLuck(Agent:agent):void =
        if (Player := player[Agent], Phase = run_phase.Hub):
            TryBuyUpgrade(Player, upgrade_track.Luck, LuckCosts)

    OnBuyShield(Agent:agent):void =
        if (Player := player[Agent], Phase = run_phase.Hub):
            TryBuyUpgrade(Player, upgrade_track.Shield, ShieldCosts)

    OnBuyShardMagnet(Agent:agent):void =
        if (Player := player[Agent], Phase = run_phase.Hub):
            TryBuyUpgrade(Player, upgrade_track.ShardMagnet, ShardMagnetCosts)

    OnBuySigilInsight(Agent:agent):void =
        if (Player := player[Agent], Phase = run_phase.Hub):
            TryBuyUpgrade(Player, upgrade_track.Reroll, SigilInsightCosts)

    OnBuyRevival(Agent:agent):void =
        if (Player := player[Agent], Phase = run_phase.Hub):
            TryBuyUpgrade(Player, upgrade_track.Revival, RevivalCosts)

    OnBuySynergy(Agent:agent):void =
        if (Player := player[Agent], Phase = run_phase.Hub):
            TryBuyUpgrade(Player, upgrade_track.Synergy, SynergyCosts)

    ApplyHubUpgrades(Player:player):void =
        HP := GetUpgradeTier(Player, upgrade_track.HP)
        Dmg := GetUpgradeTier(Player, upgrade_track.Damage)
        Spd := GetUpgradeTier(Player, upgrade_track.Speed)
        Luck := GetUpgradeTier(Player, upgrade_track.Luck)
        Shield := GetUpgradeTier(Player, upgrade_track.Shield)
        if (FortChar := Player.GetFortCharacter[]):
            MaxHP := 100.0 + IntToFloat(HP) * 4.0
            MaxShield := 50.0 + IntToFloat(Shield) * 5.0
            FortChar.SetMaxHealth(MaxHP)
            FortChar.SetHealth(MaxHP)
            FortChar.SetMaxShield(MaxShield)
            FortChar.SetShield(MaxShield)
        SynergyController.SetSynergyPowerTier(Player, GetUpgradeTier(Player, upgrade_track.Synergy))
        RefreshCombatStats(Player)
        Print("Applied hub tiers HP {HP} SHIELD {Shield} DMG {Dmg} SPD {Spd} LUCK {Luck}")

    # --- End of run: wipe or escape -> bank -> hub --------------------------

    ShardMultiplier(Player:player)<suspends>:int =
        if (Shop.OwnsShardBoost[Player]):
            return 2
        1

    EndRunForEveryone()<suspends>:void =
        DisableEncounterSpawners()
        for (Player : GetPlayspace().GetPlayers()):
            Mult := ShardMultiplier(Player)
            SettleRunEnd(Player, Mult)
            ResetRunGold(Player)
            if (set RunBoons[Player] = array{}) {}
            if (set FreeRevives[Player] = 0) {}
            if (set DownedPlayers[Player] = false) {}
            SynergyController.ResetPlayerSynergies(Player)
            CrystalMiner.ResetHubVisit(Player)
            HubTeleporter.Teleport(Player)
            ShowStatus(Player, "Back at the Sanctum. Spirit Shards saved: {GetSave(Player).SpiritShards}")
        set CurrentRoom = 0
        set AliveEnemies = 0
        set Phase = run_phase.Hub
        CrystalMiner.SetHubPhase(true)

    OnPlayerEliminated(Agent:agent):void =
        if (Player := player[Agent], (Phase = run_phase.InRoom or Phase = run_phase.BoonChoice)):
            if (set DownedPlayers[Player] = true) {}
            var AnyoneUp:logic = false
            for (Other : GetPlayspace().GetPlayers()):
                if (not IsPlayerDowned(Other)?):
                    set AnyoneUp = true
            if (not AnyoneUp?):
                spawn{OnWipe()}

    OnWipe<public>()<suspends>:void =
        if (Phase <> run_phase.Hub):
            EndRunForEveryone()

    OnEscapePortalUsed(Agent:agent):void =
        if (Phase = run_phase.InRoom, CurrentRoom >= TotalRooms):
            spawn{OnEscape()}

    OnEscape<public>()<suspends>:void =
        for (Player : GetPlayspace().GetPlayers()):
            RecordEscape(Player)
        EndRunForEveryone()

    # =========================================================================
    # Plain-English HUD
    # =========================================================================

    ShowStatus(Player:player, Text:string):void =
        StatusHUD.Show(Player, ManagerText.DynamicText(Text), ?DisplayTime := 5.0)
        Print("{Text}")

    StatusLine(Player:player):string =
        Save := GetSave(Player)
        Banked := GetPlayerInt(ShardsBankedThisRun, Player)
        Revives := GetPlayerInt(FreeRevives, Player)
        Wing := WingDisplayName(CurrentRoom)
        "Room {CurrentRoom}/25 - {Wing} | Spirit Shards (saved): {Save.SpiritShards} (+{Banked} this run) | Run Gold: {Save.RunGold} | Free Revives: {Revives}"

    ShowRoomBanner(Player:player, Room:int):void =
        Wing := WingDisplayName(Room)
        if (IsBossRoom(Room)?):
            ShowStatus(Player, "Room {Room} of 25 - {Wing} Boss. Defeat the boss to unlock a Code Terminal code.")
        else:
            ShowStatus(Player, "Room {Room} of 25 - {Wing}. Clear the room, then pick 1 of 3 rewards.")

    # =========================================================================
    # Boss milestone code reveals (Rooms 5, 10, 15, 20, 25)
    # =========================================================================

    MilestoneCodeText(MilestoneID:int):string =
        if (MilestoneID = 1):
            return "4092"
        if (MilestoneID = 2):
            return "7150"
        if (MilestoneID = 3):
            return "2684"
        if (MilestoneID = 4):
            return "5319"
        if (MilestoneID = 5):
            return "8046"
        ""

    RevealMilestoneIfBoss(Player:player, Room:int):void =
        MilestoneID := MilestoneForBossRoom(Room)
        if (MilestoneID > 0):
            if (UnlockMilestone(Player, MilestoneID)?):
                Code := MilestoneCodeText(MilestoneID)
                MilestoneHUD.Show(Player, ManagerText.DynamicText("New Code unlocked: {Code}. Enter it at the Code Terminal in the Sanctum hub."), ?DisplayTime := 6.0)
                CodeTerminal.RefreshPlaques(Player)

    # =========================================================================
    # Code rewards (called by code_terminal_keypad on a successful redemption)
    # =========================================================================

    StartingGoldFromCodes(Player:player):int =
        Permanent := GetStartingGoldBonusFromCodes(Player)
        OneRun := GetPlayerInt(PendingRunStartGold, Player)
        if (set PendingRunStartGold[Player] = 0) {}
        Total := Permanent + OneRun
        if (Total > 100):
            return 100
        Total

    # Reward kinds: 1 permanent start gold (persisted via RedeemedCodesMask),
    # 2 shards, 3 starter weapon unlock (persisted via RedeemedCodesMask),
    # 4 one-run start gold, 5 lounge perk (persisted via RedeemedCodesMask).
    GrantCodeReward<public>(Player:player, RewardKind:int, Amount:int):void =
        if (RewardKind = 1):
            Print("Permanent starting Run Gold bonus active (+{GetStartingGoldBonusFromCodes(Player)} per run).")
        else if (RewardKind = 2):
            AddSpiritShards(Player, Amount)
        else if (RewardKind = 3):
            if (Granter := StarterWeaponGranters[Amount - 1]):
                Granter.GrantItem(Player)
        else if (RewardKind = 4):
            OneRun := GetPlayerInt(PendingRunStartGold, Player)
            if (set PendingRunStartGold[Player] = OneRun + Amount) {}
        else if (RewardKind = 5):
            Print("Lounge perk {Amount} unlocked.")
        ShowStatus(Player, StatusLine(Player))

    # =========================================================================
    # Hub Upgrade Tables: bulk buy (+1 / +5 / Max Affordable)
    # =========================================================================

    CostsForTrack(Track:upgrade_track):[]int =
        case (Track):
            upgrade_track.HP => HPCosts
            upgrade_track.Damage => DamageCosts
            upgrade_track.Speed => SpeedCosts
            upgrade_track.Luck => LuckCosts
            upgrade_track.Shield => ShieldCosts
            upgrade_track.ShardMagnet => ShardMagnetCosts
            upgrade_track.Reroll => SigilInsightCosts
            upgrade_track.Revival => RevivalCosts
            upgrade_track.Synergy => SynergyCosts

    TrackForBulkIndex(Index:int)<transacts>:?upgrade_track =
        if (Index = 0):
            return option{upgrade_track.Shield}
        if (Index = 1):
            return option{upgrade_track.Synergy}
        if (Index = 2):
            return option{upgrade_track.Damage}
        if (Index = 3):
            return option{upgrade_track.Speed}
        if (Index = 4):
            return option{upgrade_track.HP}
        if (Index = 5):
            return option{upgrade_track.Revival}
        if (Index = 6):
            return option{upgrade_track.ShardMagnet}
        if (Index = 7):
            return option{upgrade_track.Reroll}
        if (Index = 8):
            return option{upgrade_track.Luck}
        false

    BillboardIndexForTrack(Track:upgrade_track):int =
        case (Track):
            upgrade_track.Shield => 0
            upgrade_track.ShardMagnet => 1
            upgrade_track.Synergy => 1
            upgrade_track.Damage => 2
            upgrade_track.Speed => 3
            upgrade_track.HP => 4
            upgrade_track.Revival => 5
            upgrade_track.Luck => 5
            upgrade_track.Reroll => 5

    InitHubTableBillboards():void =
        Defaults:[]string = array{
            "Max Shield Booth (+1 / +5 / Max)"
            "Elemental Synergy Booth (+1 / +5 / Max)"
            "Damage Booth (+1 / +5 / Max)"
            "Movement Speed Booth (+1 / +5 / Max)"
            "Max Health Booth (+1 / +5 / Max)"
            "Elemental Revival Booth (+1 / +5 / Max)"
        }
        for (Index -> Board : HubTableBillboards):
            if (Text := Defaults[Index]):
                Board.SetText(ManagerText.DynamicText(Text))

    RefreshHubTableBillboard(Track:upgrade_track, Label:string):void =
        Idx := BillboardIndexForTrack(Track)
        if (Board := HubTableBillboards[Idx]):
            Board.SetText(ManagerText.DynamicText(Label))

    OnBulkBuyFive(Agent:agent):void =
        BulkBuyLastTrack(Agent, false)

    OnBulkBuyMax(Agent:agent):void =
        BulkBuyLastTrack(Agent, true)

    HandlePerTableBulkBuy(Agent:agent, Track:upgrade_track, IsMax:logic):void =
        if (Player := player[Agent], Phase = run_phase.Hub):
            if (set LastTouchedTrack[Player] = Track) {}
            ExecuteBulkBuy(Player, Track, IsMax)

    BulkBuyLastTrack(Agent:agent, IsMax:logic):void =
        if (Player := player[Agent], Phase = run_phase.Hub):
            if (Track := LastTouchedTrack[Player]):
                ExecuteBulkBuy(Player, Track, IsMax)
            else:
                ShowStatus(Player, "Touch any upgrade table first, then press +5 or Max Affordable.")

    ExecuteBulkBuy(Player:player, Track:upgrade_track, IsMax:logic):void =
        Costs := CostsForTrack(Track)
        var Count:int = 5
        if (IsMax?):
            set Count = GetMaxAffordableTiers(Player, Track, Costs, MaxUpgradeTier)
        Bought := BulkBuyUpgrade(Player, Track, Costs, Count, MaxUpgradeTier)
        Label := TableLabel(Player, Track, Costs)
        RefreshHubTableBillboard(Track, BoothTitle(Track))
        if (Bought > 0):
            PurchaseVFX.Enable()
            PurchaseAudio.Play()
            RefreshCombatStats(Player)
            ShowStatus(Player, "Bought {Bought} tiers. {Label}")
        else:
            ShowStatus(Player, "Not enough Spirit Shards. {Label}")

    TableLabel(Player:player, Track:upgrade_track, Costs:[]int):string =
        Tier := GetUpgradeTier(Player, Track)
        if (Tier >= MaxUpgradeTier):
            return "Tier {Tier}/10 - MAX"
        Shards := GetSave(Player).SpiritShards
        if (Cost := Costs[Tier]):
            FiveCost := CostForNextTiers(Player, Track, Costs, 5, MaxUpgradeTier)
            MaxTiers := GetMaxAffordableTiers(Player, Track, Costs, MaxUpgradeTier)
            MaxCost := CostForMaxAffordableTiers(Player, Track, Costs, MaxUpgradeTier)
            if (Shards >= Cost):
                return "Tier {Tier}/10 - Next: {Cost} Shards - AFFORDABLE! | +5: {FiveCost} | Max (+{MaxTiers}): {MaxCost}"
            return "Tier {Tier}/10 - Next: {Cost} Spirit Shards - Need {Cost - Shards} more"
        "Tier {Tier}/10"

    # =========================================================================
    # Downed / revive flow
    # Order shown: Use Free Revive (if any) -> Teammate Revive (co-op, free) ->
    # Return to Sanctum (default focus in solo) -> Super Revive (paid, NEVER
    # pre-selected or highlighted).
    # =========================================================================

    OnAgentDowned(Agent:agent):void =
        if (Player := player[Agent]):
            OnPlayerDowned(Player)

    OnAgentRevived(Agent:agent):void =
        if (Player := player[Agent]):
            if (set DownedPlayers[Player] = false) {}
            CloseDownedOverlay(Player)
            ShowStatus(Player, "Revived! Back in the fight.")

    OnPlayerDowned<public>(Player:player):void =
        if (set DownedPlayers[Player] = true) {}
        Revives := GetPlayerInt(FreeRevives, Player)
        if (Revives > 0):
            ShowStatus(Player, "You are down. Free Revives left: {Revives}. Use Free Revive, wait for a teammate, or Return to Sanctum.")
        else:
            ShowStatus(Player, "You are down. Wait for a teammate, or Return to Sanctum. Your Spirit Shards are saved.")
        # Paid Super Revive is NEVER pre-selected or auto-prompted here.
        ShowDownedOverlay(Player)

    OnUseFreeRevive(Agent:agent):void =
        if (Player := player[Agent], IsPlayerDowned(Player)?):
            Revives := GetPlayerInt(FreeRevives, Player)
            if (Revives > 0):
                if (set FreeRevives[Player] = Revives - 1) {}
                if (set DownedPlayers[Player] = false) {}
                ReviveInSameRoom(Player, 3.0)
                ShowStatus(Player, "Free Revive used. Free Revives left: {Revives - 1}")

    # Called by in_island_shop when entitlement change confirms a Super Revive was consumed.
    OnSuperReviveConsumed<public>(Player:player):void =
        if (set DownedPlayers[Player] = false) {}
        CloseDownedOverlay(Player)
        ReviveInSameRoom(Player, 15.0)
        ShowStatus(Player, "Super Revive active! 15 seconds of invulnerability.")

    ReviveInSameRoom(Player:player, InvulnerableSeconds:float):void =
        DBNODevice.Revive(Player)
        if (FortChar := Player.GetFortCharacter[]):
            FortChar.SetHealth(FortChar.GetMaxHealth())
            FortChar.SetShield(FortChar.GetMaxShield())
        spawn{ApplyTemporaryInvulnerability(Player, InvulnerableSeconds)}
        Print("Revived player in room {CurrentRoom} with {InvulnerableSeconds}s invulnerability.")

    ApplyTemporaryInvulnerability(Player:player, Seconds:float)<suspends>:void =
        if (FortChar := Player.GetFortCharacter[]):
            FortChar.SetVulnerability(false)
            Sleep(Seconds)
            if (FortChar.IsActive[]):
                FortChar.SetVulnerability(true)

    OnReturnToSanctum(Agent:agent):void =
        if (Player := player[Agent]):
            spawn{ReturnPlayerToSanctum(Player)}

    ReturnPlayerToSanctum(Player:player)<suspends>:void =
        Mult := ShardMultiplier(Player)
        SettleRunEnd(Player, Mult)
        ResetRunGold(Player)
        if (set RunBoons[Player] = array{}) {}
        if (set FreeRevives[Player] = 0) {}
        if (set DownedPlayers[Player] = false) {}
        SynergyController.ResetPlayerSynergies(Player)
        CrystalMiner.ResetHubVisit(Player)
        HubTeleporter.Teleport(Player)
        ShowStatus(Player, "Run over. Spirit Shards kept: {GetSave(Player).SpiritShards}. Back to the Sanctum.")

        # If nobody is left fighting, end the run for everyone.
        var AnyoneUp:logic = false
        for (Other : GetPlayspace().GetPlayers()):
            if (Other <> Player, not IsPlayerDowned(Other)?, (Phase = run_phase.InRoom or Phase = run_phase.BoonChoice)):
                set AnyoneUp = true
        if (not AnyoneUp?):
            EndRunForEveryone()


    # =========================================================================
    # Arena routing: 25 logical rooms across 4 wing arenas + 1 boss arena
    # =========================================================================

    WingIndexForRoom(Room:int)<transacts>:int =
        if (Room <= 5):
            return 0
        if (Room <= 10):
            return 1
        if (Room <= 15):
            return 2
        if (Room <= 20):
            return 3
        if (Room = 21):
            return 0
        if (Room = 22):
            return 1
        if (Room = 23):
            return 2
        3

    CurrentWingSpawner()<transacts>:?creature_spawner_device =
        Idx := WingIndexForRoom(CurrentRoom)
        if (Spawner := WingSpawners[Idx]):
            return option{Spawner}
        false

    TeleportPlayerToCurrentArena(Player:player):void =
        if (IsBossRoom(CurrentRoom)?):
            BossArenaEntrance.Teleport(Player)
        else:
            Idx := WingIndexForRoom(CurrentRoom)
            if (Entrance := WingArenaEntrances[Idx]):
                Entrance.Teleport(Player)

    DisableEncounterSpawners():void =
        for (Spawner : WingSpawners):
            Spawner.Disable()
        BossSpawner.Disable()
        for (AddSpawner : BossAddSpawners):
            AddSpawner.Disable()

    OnPlayerLeft(Player:player):void =
        CloseBoonOverlay(Player)
        CloseDownedOverlay(Player)
        if (Phase = run_phase.BoonChoice):
            MaybeAdvanceAfterPicks()

    BoonChoiceTimeout(Token:int, Room:int)<suspends>:void =
        Sleep(20.0)
        if (Phase = run_phase.BoonChoice, BoonChoiceToken = Token, CurrentRoom = Room):
            for (Player : GetPlayspace().GetPlayers()):
                if (Choices := OfferedBoons[Player], Choices.Length > 0):
                    HandleBoonPick(Player, 0)
            MaybeAdvanceAfterPicks()

    RefreshBoothLabelsFor<public>(Player:player):void =
        ShowStatus(Player, "Spirit Shards (saved): {GetSave(Player).SpiritShards}")

    BoothTitle(Track:upgrade_track):string =
        case (Track):
            upgrade_track.Shield => "Max Shield Booth (+1 / +5 / Max)"
            upgrade_track.Synergy => "Elemental Synergy Booth (+1 / +5 / Max)"
            upgrade_track.ShardMagnet => "Shard Magnet (+1 / +5 / Max)"
            upgrade_track.Damage => "Damage Booth (+1 / +5 / Max)"
            upgrade_track.Speed => "Movement Speed Booth (+1 / +5 / Max)"
            upgrade_track.HP => "Max Health Booth (+1 / +5 / Max)"
            upgrade_track.Revival => "Elemental Revival Booth (+1 / +5 / Max)"
            upgrade_track.Luck => "Luck (+1 / +5 / Max)"
            upgrade_track.Reroll => "Sigil Insight (+1 / +5 / Max)"

    CountBoon(Player:player, ID:string)<transacts>:int =
        var Count:int = 0
        if (Held := RunBoons[Player]):
            for (BoonID : Held, BoonID = ID):
                set Count += 1
        Count

    GoldBonusPercent(Player:player):int =
        CountBoon(Player, "E4") * 15 + CountBoon(Player, "E6") * 20

    OnEnemyKilledBy(Killer:player):void =
        SynergyController.OnPlayerEliminatedEnemy(Killer)
        if (FortChar := Killer.GetFortCharacter[]):
            ShieldGain := CountBoon(Killer, "W1") * 6 + CountBoon(Killer, "F2") * 4 + CountBoon(Killer, "F4") * 6
            if (ShieldGain > 0):
                FortChar.SetShield(Min(FortChar.GetMaxShield(), FortChar.GetShield() + ShieldGain * 1.0))
        if (CountBoon(Killer, "A6") > 0):
            SpeedModulator.ApplyMovementSpeed(Killer, movement_modulator_speed{SpeedMultiplier := 1.25, Duration := 3.0})

    AddMaxHealth(Player:player, Amount:float):void =
        if (FortChar := Player.GetFortCharacter[]):
            NewMax := FortChar.GetMaxHealth() + Amount
            FortChar.SetMaxHealth(NewMax)
            FortChar.SetHealth(Min(NewMax, FortChar.GetHealth() + Amount))

    AddMaxShield(Player:player, Amount:float):void =
        if (FortChar := Player.GetFortCharacter[]):
            NewMax := FortChar.GetMaxShield() + Amount
            FortChar.SetMaxShield(NewMax)
            FortChar.SetShield(Min(NewMax, FortChar.GetShield() + Amount))

    AddShield(Player:player, Amount:float):void =
        if (FortChar := Player.GetFortCharacter[]):
            FortChar.SetShield(Min(FortChar.GetMaxShield(), FortChar.GetShield() + Amount))

    ApplyBoonEffect(Player:player, ID:string):void =
        if (ID = "E1"):
            AddMaxHealth(Player, 20.0)
        else if (ID = "E2"):
            AddMaxHealth(Player, 8.0)
            AddShield(Player, 6.0)
        else if (ID = "E3"):
            AddMaxHealth(Player, 35.0)
        else if (ID = "E4"):
            AddSpiritShards(Player, 2)
        else if (ID = "E5"):
            AddMaxHealth(Player, 50.0)
        else if (ID = "E6"):
            AddShield(Player, 40.0)
        else if (ID = "W1"):
            AddShield(Player, 6.0)
        else if (ID = "W2"):
            AddMaxShield(Player, 15.0)
        else if (ID = "W3"):
            AddShield(Player, 10.0)
        else if (ID = "W4"):
            AddMaxShield(Player, 8.0)
        else if (ID = "W5"):
            AddMaxShield(Player, 20.0)
            AddShield(Player, 40.0)
        else if (ID = "W6"):
            Held := GetPlayerInt(FreeRevives, Player)
            if (set FreeRevives[Player] = Held + 1) {}
        else if (ID = "F1"):
            AddShield(Player, 4.0)
        else if (ID = "F2"):
            AddShield(Player, 4.0)
        else if (ID = "F3"):
            AddMaxHealth(Player, 6.0)
        else if (ID = "F4"):
            AddShield(Player, 8.0)
        else if (ID = "F5"):
            AddMaxHealth(Player, 10.0)
        else if (ID = "F6"):
            Held := GetPlayerInt(FreeRevives, Player)
            if (set FreeRevives[Player] = Held + 1) {}
            if (set PhoenixUsed[Player] = true) {}
        else if (ID = "A1"):
            AddShield(Player, 3.0)
        else if (ID = "A2"):
            AddMaxHealth(Player, 5.0)
        else if (ID = "A3"):
            AddShield(Player, 5.0)
        else if (ID = "A4"):
            AddMaxShield(Player, 6.0)
        else if (ID = "A5"):
            AddMaxHealth(Player, 8.0)
        else if (ID = "A6"):
            AddShield(Player, 10.0)

    ApplyRoomStartBoons(Player:player):void =
        AddShield(Player, CountBoon(Player, "E3") * 10.0 + CountBoon(Player, "E6") * 40.0)

    ApplyRoomClearBoons(Player:player):void =
        AddShield(Player, CountBoon(Player, "W5") * 40.0)

    DamageBonusPercent(Player:player):int =
        Hub := GetUpgradeTier(Player, upgrade_track.Damage) * 3
        Boons := CountBoon(Player, "F1") * 8 + CountBoon(Player, "F3") * 12 + CountBoon(Player, "F5") * 20 + CountBoon(Player, "W4") * 15 + CountBoon(Player, "A6") * 5
        Synergy := SynergyController.GetTotalDamageBonusPct(Player)
        Hub + Boons + Synergy

    SpeedBonusPercent(Player:player):int =
        Hub := GetUpgradeTier(Player, upgrade_track.Speed) * 2
        Boons := CountBoon(Player, "A1") * 8 + CountBoon(Player, "A3") * 10 + CountBoon(Player, "A5") * 15
        Total := Hub + Boons
        if (Total > 35):
            return 35
        Total

    RefreshCombatStats(Player:player):void =
        Dmg := DamageBonusPercent(Player)
        DamageAmplifier.SetMagnitude(1.0 + IntToFloat(Dmg) / 100.0)
        DamageAmplifier.Pickup(Player)
        Spd := SpeedBonusPercent(Player)
        SpeedModulator.ApplyMovementSpeed(Player, movement_modulator_speed{SpeedMultiplier := 1.0 + IntToFloat(Spd) / 100.0, Duration := 3600.0})

    ShowBoonOverlay(Player:player):void =
        CloseBoonOverlay(Player)
        var Rows:[]stack_box_slot = array{}
        Title := text_block{DefaultText := ManagerText.DynamicText(RerollLabel(Player))}
        set Rows += array{stack_box_slot{Widget := Title}}
        if (Choices := OfferedBoons[Player], Kinds := OfferedKinds[Player]):
            for (Slot -> Index : Choices):
                var Label:string = "Reward"
                if (Kind := Kinds[Slot], Kind = reward_kind.FreeRevive):
                    set Label = "Free Revive"
                else if (Boon := BoonPool[Index]):
                    set Label = Boon.Name
                Btn := button_regular{DefaultText := ManagerText.DynamicText(Label)}
                Handler := boon_ui_handler{Owner := Self, Slot := Slot}
                Btn.OnClick().Subscribe(Handler.HandleClick)
                set Rows += array{stack_box_slot{Widget := Btn}}
        RerollBtn := button_loud{DefaultText := ManagerText.RerollButton}
        RerollBtn.OnClick().Subscribe(OnRerollClicked)
        set Rows += array{stack_box_slot{Widget := RerollBtn}}
        Panel := stack_box{Orientation := orientation.Vertical, Slots := Rows}
        Overlay := canvas:
            Slots := array:
                canvas_slot:
                    Anchors := anchors{Minimum := vector2{X := 0.5, Y := 0.5}, Maximum := vector2{X := 0.5, Y := 0.5}}
                    Offsets := margin{Top := 0.0, Left := 0.0, Right := 420.0, Bottom := 420.0}
                    Alignment := vector2{X := 0.5, Y := 0.5}
                    Widget := Panel
        if (PlayerUI := GetPlayerUI[Player]):
            PlayerUI.AddWidget(Overlay, player_ui_slot{InputMode := ui_input_mode.All})
            if (set BoonCanvas[Player] = option{Overlay}) {}

    CloseBoonOverlay(Player:player):void =
        if (Existing := BoonCanvas[Player]?, PlayerUI := GetPlayerUI[Player]):
            PlayerUI.RemoveWidget(Existing)
        if (set BoonCanvas[Player] = false) {}

    OnRerollClicked(Msg:widget_message):void =
        OnReroll(Msg.Player)

    ShowDownedOverlay(Player:player):void =
        CloseDownedOverlay(Player)
        var Rows:[]stack_box_slot = array{}
        Title := text_block{DefaultText := ManagerText.DownedTitle}
        set Rows += array{stack_box_slot{Widget := Title}}
        FreeBtn := button_regular{DefaultText := ManagerText.FreeReviveButton}
        FreeBtn.OnClick().Subscribe(OnFreeReviveClicked)
        set Rows += array{stack_box_slot{Widget := FreeBtn}}
        ReturnBtn := button_regular{DefaultText := ManagerText.ReturnButton}
        ReturnBtn.OnClick().Subscribe(OnReturnClicked)
        set Rows += array{stack_box_slot{Widget := ReturnBtn}}
        SuperBtn := button_quiet{DefaultText := ManagerText.SuperReviveButton}
        SuperBtn.OnClick().Subscribe(OnSuperReviveClicked)
        set Rows += array{stack_box_slot{Widget := SuperBtn}}
        Panel := stack_box{Orientation := orientation.Vertical, Slots := Rows}
        Overlay := canvas:
            Slots := array:
                canvas_slot:
                    Anchors := anchors{Minimum := vector2{X := 0.5, Y := 0.72}, Maximum := vector2{X := 0.5, Y := 0.72}}
                    Offsets := margin{Top := 0.0, Left := 0.0, Right := 420.0, Bottom := 280.0}
                    Alignment := vector2{X := 0.5, Y := 0.5}
                    Widget := Panel
        if (PlayerUI := GetPlayerUI[Player]):
            PlayerUI.AddWidget(Overlay, player_ui_slot{InputMode := ui_input_mode.All})
            if (set DownedCanvas[Player] = option{Overlay}) {}

    CloseDownedOverlay(Player:player):void =
        if (Existing := DownedCanvas[Player]?, PlayerUI := GetPlayerUI[Player]):
            PlayerUI.RemoveWidget(Existing)
        if (set DownedCanvas[Player] = false) {}

    OnFreeReviveClicked(Msg:widget_message):void =
        OnUseFreeRevive(Msg.Player)
        if (not IsPlayerDowned(Msg.Player)?):
            CloseDownedOverlay(Msg.Player)

    OnReturnClicked(Msg:widget_message):void =
        CloseDownedOverlay(Msg.Player)
        OnReturnToSanctum(Msg.Player)

    OnSuperReviveClicked(Msg:widget_message):void =
        if (IsPlayerDowned(Msg.Player)?):
            spawn{Shop.UseOrPromptSuperRevive(Msg.Player)}


boon_ui_handler := class:
    Owner:elemental_roguelike_manager
    Slot:int

    HandleClick(Msg:widget_message):void =
        Owner.HandleBoonPick(Msg.Player, Slot)

ManagerText<public> := module:
    DynamicText<public><localizes>(Text:string):message = "{Text}"
    RerollButton<public><localizes>:message = "Reroll"
    DownedTitle<public><localizes>:message = "You are down"
    FreeReviveButton<public><localizes>:message = "Use Free Revive"
    ReturnButton<public><localizes>:message = "Return to Sanctum"
    SuperReviveButton<public><localizes>:message = "Super Revive (50 V-Bucks, optional)"

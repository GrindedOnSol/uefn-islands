using { /Fortnite.com/Devices }
using { /Fortnite.com/Characters }
using { /Fortnite.com/Game }
using { /Fortnite.com/UI }
using { /UnrealEngine.com/Temporary/UI }
using { /UnrealEngine.com/Temporary/SpatialMath }
using { /Verse.org/Simulation }
using { /Verse.org/Random }
using { /UnrealEngine.com/Temporary/Diagnostics }

# Wizarding Academy: Roguelike - original IP.
# 25-room co-op run. Clears are based on enemies that actually spawned.
# Bosses, boss adds, and the Vault Serpent are tracked separately.

spell_discipline<public> := enum{Pyromancy, Storm, Hex, Runic}
reward_kind<public> := enum{Spell, PhoenixFeather}
spell_rarity<public> := enum{Common, Rare, Epic, Legendary}
run_phase<public> := enum{GrandHall, InRoom, SpellChoice, Finished}

spell_def<public> := struct:
    ID:string
    Name:string
    Discipline:spell_discipline
    Rarity:spell_rarity
    Weight:int
    MaxStacks:int

reward_card<public> := struct:
    Kind:reward_kind
    Spell:spell_def
    ComboHint:string

AcademyText<public> := module:
    Dynamic<public><localizes>(Text:string):message = "{Text}"

AcademyFloat(N:int)<transacts>:float = N * 1.0

AcademyPercent(Value:int, Pct:int)<transacts>:int =
    if (Q := Quotient[Value * Pct, 100]):
        return Q
    0

AcademyForward(C:fort_character)<transacts>:vector3 =
    TransformVectorNoScale(C.GetGlobalViewTransform(), vector3{X := 1.0, Y := 0.0, Z := 0.0})

# 0 = normal creature, 1 = normal guard, 2 = boss, 3 = boss add, 4 = Vault Serpent
academy_enemy := class:
    Agent:agent
    Character:fort_character
    Role:int
    Token:int
    var Alive:logic = true
    var LastPosition:vector3 = vector3{}
    var LastAttacker:?player = false
    var ApplyingBonus:logic = false
    var BurnUntil:float = -1.0
    var BurnDamage:float = 0.0
    var CurseUntil:float = -1.0
    var CurseReduction:float = 0.0
    var MarkUntil:float = -1.0
    var SlowUntil:float = -1.0
    var SlowMultiplier:float = 1.0
    var StunUntil:float = -1.0
    var Subscriptions:[]cancelable = array{}

academy_cloud := class:
    Center:vector3
    Until:float
    Token:int

academy_player := class:
    Player:player
    var Active:logic = false
    var Downed:logic = false
    var Out:logic = false
    var DownedSerial:int = 0
    var Spells:[]string = array{}
    var Offer:[]reward_card = array{}
    var OfferSerial:int = 0
    var Picked:logic = false
    var FreeRerolls:int = 5
    var PaidRerolls:int = 0
    var Feathers:int = 0
    var PactUsed:logic = false
    var Kills:int = 0
    var FirestormReady:float = 0.0
    var MoltenReady:float = 0.0
    var CastReady:float = 0.0
    var DashReady:float = 0.0
    var BurstUntil:float = -1.0
    var BurstSpeed:int = 0
    var TempestUntil:float = -1.0
    var MarkReadyUntil:float = -1.0
    var WardUntil:float = -1.0
    var WardCenter:vector3 = vector3{}
    var InvulnerableUntil:float = -1.0
    var LastAirTime:float = -100.0
    var ScriptedDamage:logic = false
    var Connected:logic = true
    var ArmoryGranted:logic = false
    var LastHealth:float = 100.0
    var LastShield:float = 50.0
    var Character:?fort_character = false
    var Subscriptions:[]cancelable = array{}
    var DraftUI:?canvas = false
    var DownedUI:?canvas = false
    var MenuUI:?canvas = false
    var PendingHub:logic = false

academy_spawner_listener := class:
    Owner:wizarding_roguelike_manager
    Index:int
    Role:int

    OnSpawned(Agent:agent):void =
        Owner.HandleEnemySpawned(Index, Role, Agent)

    OnEliminated(Result:device_ai_interaction_result):void =
        Owner.HandleSpawnerEliminated(Result)

academy_enemy_listener := class:
    Owner:wizarding_roguelike_manager
    Enemy:academy_enemy

    OnDamage(Result:damage_result):void =
        Owner.HandleEnemyDamaged(Enemy, Result)

    OnEliminated(Result:elimination_result):void =
        var Killer:?agent = false
        if (K := Result.EliminatingCharacter?, A := K.GetAgent[]):
            set Killer = option{A}
        Owner.HandleEnemyDeath(Enemy, Killer)

academy_player_listener := class:
    Owner:wizarding_roguelike_manager
    State:academy_player
    Character:fort_character

    OnDamage(Result:damage_result):void =
        Owner.HandlePlayerDamaged(State, Character, Result)

    OnEliminated(Result:elimination_result):void =
        Owner.HandlePlayerEliminated(State, Character)

    OnJump(C:fort_character):void =
        Owner.HandlePlayerJump(State)

    OnSprint(Data:tuple(fort_character, logic)):void =
        if (Data(1)?):
            Owner.HandlePlayerSprint(State)

academy_ui_handler := class:
    Owner:wizarding_roguelike_manager
    Action:int
    Slot:int
    Token:int

    OnClick(Msg:widget_message):void =
        Owner.HandleUI(Msg.Player, Action, Slot, Token)

academy_booth_handler := class:
    Owner:wizarding_roguelike_manager
    Track:upgrade_track
    Count:int

    OnInteract(Agent:agent):void =
        if (Player := player[Agent]):
            Owner.HandleBooth(Player, Track, Count)

academy_crystal_handler := class:
    Owner:wizarding_roguelike_manager
    Index:int

    OnDestroyed(Agent:agent):void =
        Owner.HandleCrystalDestroyed(Index)

wizarding_roguelike_manager<public> := class(creative_device):

    # --- Rooms: all 25-element arrays use index 0 for Room 1 -----------------
    @editable RoomEntrances:[]teleporter_device = array{}
    @editable GrandHallTeleporter:teleporter_device = teleporter_device{}
    # 20 creature spawners, one per normal room, in run order (boss rooms excluded).
    @editable RoomSpawners:[]creature_spawner_device = array{}
    # Optional: empty, or 20 guard spawners (normal rooms only). Normal rooms split spawns with guards.
    @editable RoomGuardSpawners:[]guard_spawner_device = array{}
    # Five boss entries: Rooms 5, 10, 15, 20, 25.
    @editable BossSpawners:[]creature_spawner_device = array{}
    @editable BossAddSpawners:[]creature_spawner_device = array{}
    @editable SerpentSpawner:creature_spawner_device = creature_spawner_device{}
    @editable WardCrystals:[]prop_manipulator_device = array{}
    @editable BossCoverZones:[]mutator_zone_device = array{}
    # Optional 25 room-center markers; room entrance is used when empty.
    @editable RoomCenters:[]mutator_zone_device = array{}
    # Optional 25 exit locks.
    @editable RoomExitLocks:[]lock_device = array{}
    # Optional 25 wing hazard volumes.
    @editable RoomHazards:[]damage_volume_device = array{}
    @editable DBNODevice:down_but_not_out_device = down_but_not_out_device{}
    @editable EscapePortal:teleporter_device = teleporter_device{}

    # --- Hub -----------------------------------------------------------------
    @editable HouseEmberfellButton:button_device = button_device{}
    @editable HouseStormhollowButton:button_device = button_device{}
    @editable HouseNightbriarButton:button_device = button_device{}
    @editable HouseGildedrootButton:button_device = button_device{}
    @editable AcademyChooseButton:button_device = button_device{}
    @editable HouseMenuButton:button_device = button_device{}
    @editable StarspireTrophyBillboard:billboard_device = billboard_device{}
    @editable SortingVFX:vfx_spawner_device = vfx_spawner_device{}
    @editable SortingAudio:audio_player_device = audio_player_device{}
    @editable ChampionBannerVFX:vfx_spawner_device = vfx_spawner_device{}
    @editable StartRunButton:button_device = button_device{}

    # --- Eight upgrade tracks, each with dedicated +1, +5 and Max ------------
    # Array order: 0 Shield, 1 Shard Magnet, 2 Damage, 3 Speed,
    #              4 HP, 5 Luck, 6 Revival, 7 Rune Insight.
    @editable UpgradeOneButtons:[]button_device = array{}
    @editable UpgradeFiveButtons:[]button_device = array{}
    @editable UpgradeMaxButtons:[]button_device = array{}
    @editable UpgradeMenuButtons:[]button_device = array{}
    @editable LecternBillboards:[]billboard_device = array{}

    # --- Weapons and loot ----------------------------------------------------
    @editable HouseWandGranters:[]item_granter_device = array{}
    @editable FallbackStarterWeapon:item_granter_device = item_granter_device{}
    @editable CodeWandGranters:[]item_granter_device = array{}
    @editable InventoryClearer:item_remover_device = item_remover_device{}
    @editable EliminationWeaponDrops:[]item_spawner_device = array{}
    @editable EliminationSupplyDrops:[]item_spawner_device = array{}
    @editable RoomClearWeaponGranter:item_granter_device = item_granter_device{}
    @editable RoomClearSupplyGranter:item_granter_device = item_granter_device{}
    @editable BossLootGranter:item_granter_device = item_granter_device{}
    @editable AmmoGranter:item_granter_device = item_granter_device{}

    # --- Movement and abilities ----------------------------------------------
    @editable PlayerSpeedModulator:movement_modulator_device = movement_modulator_device{}
    @editable EnemySpeedModulator:movement_modulator_device = movement_modulator_device{}
    @editable FeatherlightSettings:player_movement_settings_device = player_movement_settings_device{}
    @editable SafeLandingSettings:player_movement_settings_device = player_movement_settings_device{}
    @editable CastSpellInput:input_trigger_device = input_trigger_device{}
    @editable DashInput:input_trigger_device = input_trigger_device{}
    @editable RunMenuInput:input_trigger_device = input_trigger_device{}

    # --- HUD and sibling devices ---------------------------------------------
    @editable StatusHUD:hud_message_device = hud_message_device{}
    @editable MilestoneHUD:hud_message_device = hud_message_device{}
    @editable Shop:academy_in_island_shop = academy_in_island_shop{}
    @editable CodeTerminal:academy_code_terminal = academy_code_terminal{}
    @editable CauldronMiner:cauldron_crystal_miner = cauldron_crystal_miner{}
    @editable SynergyController:spell_synergy_controller = spell_synergy_controller{}

    @editable DraftTimeoutSeconds:float = 20.0
    @editable SpawnStallSeconds:float = 15.0
    @editable StragglerSeconds:float = 60.0
    @editable BaseEnemyHealth:float = 100.0

    TotalRooms:int = 25
    MaxUpgradeTier:int = 10
    BaseFreeRerollsPerRoom:int = 5
    PaidRerollCosts:[]int = array{75, 150, 300}

    RoomEnemyCounts:[]int = array{
        4, 4, 5, 5, 1,
        6, 6, 7, 7, 1,
        8, 8, 9, 9, 1,
        10, 10, 11, 11, 1,
        12, 13, 14, 15, 1
    }

    RoomGold:[]int = array{
        20, 24, 28, 32, 90,
        44, 48, 52, 56, 130,
        68, 72, 76, 80, 170,
        92, 96, 100, 104, 220,
        116, 124, 132, 144, 400
    }

    RoomShards:[]int = array{
        2, 2, 2, 3, 12,
        4, 4, 4, 5, 18,
        6, 6, 6, 7, 26,
        8, 8, 8, 9, 36,
        10, 11, 12, 14, 60
    }

    ShieldCosts:[]int = array{15, 23, 34, 51, 76, 114, 171, 256, 384, 577}
    ShardMagnetCosts:[]int = array{12, 18, 27, 41, 61, 91, 137, 205, 308, 461}
    DamageCosts:[]int = array{20, 30, 45, 68, 101, 152, 228, 342, 513, 769}
    SpeedCosts:[]int = array{15, 23, 34, 51, 76, 114, 171, 256, 384, 577}
    HPCosts:[]int = array{15, 23, 34, 51, 76, 114, 171, 256, 384, 577}
    LuckCosts:[]int = array{18, 27, 41, 61, 91, 137, 205, 308, 461, 692}
    RevivalCosts:[]int = array{12, 18, 27, 41, 61, 91, 137, 205, 308, 461}
    RuneInsightCosts:[]int = array{25, 38, 56, 84, 127, 190, 285, 427, 641, 961}

    # --- All 24 Spells (6 per House / discipline) ----------------------------
    SpellPool:[]spell_def = array{
        # House Emberfell - Pyromancy (P1-P6)
        spell_def{ID := "P1", Name := "Ember Spark", Discipline := spell_discipline.Pyromancy, Rarity := spell_rarity.Common, Weight := 100, MaxStacks := 3}
        spell_def{ID := "P2", Name := "Searing Hex-Fire", Discipline := spell_discipline.Pyromancy, Rarity := spell_rarity.Common, Weight := 100, MaxStacks := 3}
        spell_def{ID := "P3", Name := "Blazing Cadence", Discipline := spell_discipline.Pyromancy, Rarity := spell_rarity.Rare, Weight := 60, MaxStacks := 2}
        spell_def{ID := "P4", Name := "Cinder Nova", Discipline := spell_discipline.Pyromancy, Rarity := spell_rarity.Rare, Weight := 60, MaxStacks := 3}
        spell_def{ID := "P5", Name := "Furnace Heart", Discipline := spell_discipline.Pyromancy, Rarity := spell_rarity.Epic, Weight := 30, MaxStacks := 2}
        spell_def{ID := "P6", Name := "Phoenix Pact", Discipline := spell_discipline.Pyromancy, Rarity := spell_rarity.Legendary, Weight := 12, MaxStacks := 1}
        # House Stormhollow - Storm / Astral (S1-S6)
        spell_def{ID := "S1", Name := "Starlit Step", Discipline := spell_discipline.Storm, Rarity := spell_rarity.Common, Weight := 100, MaxStacks := 3}
        spell_def{ID := "S2", Name := "Featherlight Charm", Discipline := spell_discipline.Storm, Rarity := spell_rarity.Common, Weight := 100, MaxStacks := 1}
        spell_def{ID := "S3", Name := "Comet Dash", Discipline := spell_discipline.Storm, Rarity := spell_rarity.Rare, Weight := 60, MaxStacks := 2}
        spell_def{ID := "S4", Name := "Astral Focus", Discipline := spell_discipline.Storm, Rarity := spell_rarity.Rare, Weight := 60, MaxStacks := 3}
        spell_def{ID := "S5", Name := "Skyward Stride", Discipline := spell_discipline.Storm, Rarity := spell_rarity.Epic, Weight := 30, MaxStacks := 2}
        spell_def{ID := "S6", Name := "Tempest Form", Discipline := spell_discipline.Storm, Rarity := spell_rarity.Legendary, Weight := 12, MaxStacks := 1}
        # House Nightbriar - Hex / Shadow (H1-H6)
        spell_def{ID := "H1", Name := "Withering Touch", Discipline := spell_discipline.Hex, Rarity := spell_rarity.Common, Weight := 100, MaxStacks := 3}
        spell_def{ID := "H2", Name := "Shadow Veil", Discipline := spell_discipline.Hex, Rarity := spell_rarity.Common, Weight := 100, MaxStacks := 3}
        spell_def{ID := "H3", Name := "Binding Curse", Discipline := spell_discipline.Hex, Rarity := spell_rarity.Rare, Weight := 60, MaxStacks := 2}
        spell_def{ID := "H4", Name := "Soul Siphon", Discipline := spell_discipline.Hex, Rarity := spell_rarity.Rare, Weight := 60, MaxStacks := 3}
        spell_def{ID := "H5", Name := "Nightfall Shroud", Discipline := spell_discipline.Hex, Rarity := spell_rarity.Epic, Weight := 30, MaxStacks := 2}
        spell_def{ID := "H6", Name := "Umbral Bargain", Discipline := spell_discipline.Hex, Rarity := spell_rarity.Legendary, Weight := 12, MaxStacks := 1}
        # House Gildedroot - Runic / Alchemy (R1-R6)
        spell_def{ID := "R1", Name := "Stonebark Tonic", Discipline := spell_discipline.Runic, Rarity := spell_rarity.Common, Weight := 100, MaxStacks := 3}
        spell_def{ID := "R2", Name := "Runic Ward", Discipline := spell_discipline.Runic, Rarity := spell_rarity.Common, Weight := 100, MaxStacks := 3}
        spell_def{ID := "R3", Name := "Ironroot Brew", Discipline := spell_discipline.Runic, Rarity := spell_rarity.Rare, Weight := 60, MaxStacks := 2}
        spell_def{ID := "R4", Name := "Golden Distillate", Discipline := spell_discipline.Runic, Rarity := spell_rarity.Rare, Weight := 60, MaxStacks := 3}
        spell_def{ID := "R5", Name := "Golemheart Elixir", Discipline := spell_discipline.Runic, Rarity := spell_rarity.Epic, Weight := 30, MaxStacks := 2}
        spell_def{ID := "R6", Name := "Aegis Sigil", Discipline := spell_discipline.Runic, Rarity := spell_rarity.Legendary, Weight := 12, MaxStacks := 1}
    }

    FallbackSpell:spell_def = spell_def{
        ID := "P1", Name := "Ember Spark", Discipline := spell_discipline.Pyromancy, Rarity := spell_rarity.Common, Weight := 100, MaxStacks := 3
    }

    # Co-op enemies added per extra player, from SPELLS_AND_BALANCE.md.
    RoomCoopScaling:[]int = array{
        2, 2, 2, 2, 0,
        3, 3, 3, 3, 0,
        4, 4, 4, 4, 0,
        5, 5, 5, 5, 0,
        5, 5, 5, 5, 0
    }
    BossAddCounts:[]int = array{2, 3, 3, 4, 3}
    BossAddCoopScaling:[]int = array{1, 1, 2, 2, 1}
    BossHealthMultipliers:[]float = array{6.0, 9.0, 12.0, 15.0, 22.0}

    var Phase:run_phase = run_phase.GrandHall
    var CurrentRoom:int = 0
    var EncounterToken:int = 0
    var DraftToken:int = 0
    var RunToken:int = 0
    var States:[player]academy_player = map{}
    var Enemies:[]academy_enemy = array{}
    var Clouds:[]academy_cloud = array{}
    var NormalQuota:int = 0
    var CreatureQuota:int = 0
    var GuardQuota:int = 0
    var CreatureSpawned:int = 0
    var GuardSpawned:int = 0
    var AddQuota:int = 0
    var AddsSpawned:int = 0
    var BossSpawned:logic = false
    var BossDefeated:logic = false
    var BossPhase:int = 0
    var SerpentRequired:logic = false
    var SerpentDefeated:logic = false
    var CrystalsBroken:[]int = array{}
    var LastSpawnTime:float = 0.0
    var EncounterStartTime:float = 0.0
    var NextBossAttack:float = 0.0
    var NextSecondTick:float = 0.0
    var WipePending:logic = false
    var WeaponDropCursor:int = 0
    var SupplyDropCursor:int = 0
    var TotalKills:int = 0
    var PartySize:int = 1

    # --- General helpers -----------------------------------------------------

    Tracks()<transacts>:[]upgrade_track =
        array{upgrade_track.Shield, upgrade_track.ShardMagnet, upgrade_track.Damage, upgrade_track.Speed, upgrade_track.HP, upgrade_track.Luck, upgrade_track.Revival, upgrade_track.Reroll}

    StateFor<public>(Player:player)<transacts>:academy_player =
        if (S := States[Player]):
            return S
        NewState := academy_player{Player := Player}
        if (set States[Player] = NewState) {}
        NewState

    ActivePlayers()<transacts>:[]player =
        for (Player : GetPlayspace().GetPlayers(), S := States[Player], S.Active?):
            Player

    IsActive<public>(Player:player)<transacts><decides>:void =
        S := States[Player]
        S.Active?

    IsInHub<public>(Player:player)<transacts><decides>:void =
        var Hub:logic = true
        if (S := States[Player], S.Active?):
            set Hub = false
        Hub?

    BossIndex(Room:int)<transacts>:int =
        if (Q := Quotient[Room, 5]):
            return Q - 1
        -1

    IsBossRoom(Room:int)<transacts><decides>:void =
        Room = 5 or Room = 10 or Room = 15 or Room = 20 or Room = 25

    NormalIndex(Room:int)<transacts>:int =
        if (Q := Quotient[Room, 5]):
            return Room - 1 - Q
        Room - 1

    Stacks(S:academy_player, ID:string)<transacts>:int =
        var N:int = 0
        for (Item : S.Spells, Item = ID):
            set N += 1
        N

    SF(S:academy_player, ID:string)<transacts>:float = AcademyFloat(Stacks(S, ID))

    HasCombo(Player:player, ID:combo_id)<transacts>:logic =
        logic{SynergyController.HasActiveCombo[Player, ID]}

    Notify(Player:player, Text:string):void =
        StatusHUD.Show(Player, AcademyText.Dynamic(Text), ?DisplayTime := 4.0)

    Announce(Text:string):void =
        for (Player : ActivePlayers()):
            MilestoneHUD.Show(Player, AcademyText.Dynamic(Text), ?DisplayTime := 4.0)

    IsDowned<public>(Player:player)<transacts><decides>:void =
        S := States[Player]
        S.Active?
        not S.Out?
        S.Downed?
        C := Player.GetFortCharacter[]
        C.IsDownButNotOut[]

    Standing(S:academy_player)<transacts><decides>:fort_character =
        S.Active?
        not S.Downed?
        not S.Out?
        C := S.Player.GetFortCharacter[]
        C.IsActive[]
        not C.IsDownButNotOut[]
        C

    Pos(C:fort_character)<transacts>:vector3 = C.GetTransform().Translation

    RoomCenter(Room:int)<transacts>:vector3 =
        if (Center := RoomCenters[Room - 1]):
            return Center.GetTransform().Translation
        if (Entrance := RoomEntrances[Room - 1]):
            return Entrance.GetTransform().Translation
        GrandHallTeleporter.GetTransform().Translation

    AddShield(C:fort_character, Amount:float):void =
        C.SetShield(Min(C.GetMaxShield(), C.GetShield() + Amount))

    Heal(C:fort_character, Amount:float):void =
        if (C.IsActive[], not C.IsDownButNotOut[]):
            C.SetHealth(Min(C.GetMaxHealth(), C.GetHealth() + Amount))

    # --- Initialization ------------------------------------------------------

    OnBegin<override>()<suspends>:void =
        CodeTerminal.RegisterRefreshCallback(RefreshCodeRewards)
        CauldronMiner.SetHubPhase(true)
        HouseEmberfellButton.InteractedWithEvent.Subscribe(OnPickEmberfell)
        HouseStormhollowButton.InteractedWithEvent.Subscribe(OnPickStormhollow)
        HouseNightbriarButton.InteractedWithEvent.Subscribe(OnPickNightbriar)
        HouseGildedrootButton.InteractedWithEvent.Subscribe(OnPickGildedroot)
        AcademyChooseButton.InteractedWithEvent.Subscribe(OnAcademyChoose)
        HouseMenuButton.InteractedWithEvent.Subscribe(OnHouseMenu)
        StartRunButton.InteractedWithEvent.Subscribe(OnStartRun)

        for (Idx -> Track : Tracks()):
            if (B := UpgradeOneButtons[Idx]):
                H := academy_booth_handler{Owner := Self, Track := Track, Count := 1}
                B.InteractedWithEvent.Subscribe(H.OnInteract)
            if (B := UpgradeFiveButtons[Idx]):
                H := academy_booth_handler{Owner := Self, Track := Track, Count := 5}
                B.InteractedWithEvent.Subscribe(H.OnInteract)
            if (B := UpgradeMaxButtons[Idx]):
                H := academy_booth_handler{Owner := Self, Track := Track, Count := 10}
                B.InteractedWithEvent.Subscribe(H.OnInteract)
            if (B := UpgradeMenuButtons[Idx]):
                H := academy_booth_handler{Owner := Self, Track := Track, Count := 0}
                B.InteractedWithEvent.Subscribe(H.OnInteract)

        for (Idx -> Spawner : RoomSpawners):
            L := academy_spawner_listener{Owner := Self, Index := Idx, Role := 0}
            Spawner.SpawnedEvent.Subscribe(L.OnSpawned)
            Spawner.EliminatedEvent.Subscribe(L.OnEliminated)
        for (Idx -> Spawner : RoomGuardSpawners):
            L := academy_spawner_listener{Owner := Self, Index := Idx, Role := 1}
            Spawner.SpawnedEvent.Subscribe(L.OnSpawned)
            Spawner.EliminatedEvent.Subscribe(L.OnEliminated)
        for (Idx -> Spawner : BossSpawners):
            L := academy_spawner_listener{Owner := Self, Index := Idx, Role := 2}
            Spawner.SpawnedEvent.Subscribe(L.OnSpawned)
            Spawner.EliminatedEvent.Subscribe(L.OnEliminated)
        for (Idx -> Spawner : BossAddSpawners):
            L := academy_spawner_listener{Owner := Self, Index := Idx, Role := 3}
            Spawner.SpawnedEvent.Subscribe(L.OnSpawned)
            Spawner.EliminatedEvent.Subscribe(L.OnEliminated)
        SerpentListener := academy_spawner_listener{Owner := Self, Index := 4, Role := 4}
        SerpentSpawner.SpawnedEvent.Subscribe(SerpentListener.OnSpawned)
        SerpentSpawner.EliminatedEvent.Subscribe(SerpentListener.OnEliminated)

        for (Idx -> Crystal : WardCrystals):
            H := academy_crystal_handler{Owner := Self, Index := Idx}
            Crystal.DestroyedEvent.Subscribe(H.OnDestroyed)

        EscapePortal.TeleportedEvent.Subscribe(OnEscapePortalUsed)
        DBNODevice.AgentDownedEvent.Subscribe(OnPlayerDowned)
        DBNODevice.AgentRevivedEvent.Subscribe(OnPlayerRevived)
        CastSpellInput.PressedEvent.Subscribe(OnCastInput)
        DashInput.PressedEvent.Subscribe(OnDashInput)
        RunMenuInput.PressedEvent.Subscribe(OnRunMenuInput)

        DisableAllSpawners()
        EscapePortal.Disable()
        ResetCrystals(false)
        RefreshLecternBillboards()

        GetPlayspace().PlayerAddedEvent().Subscribe(OnPlayerJoined)
        GetPlayspace().PlayerRemovedEvent().Subscribe(OnPlayerLeft)
        for (Player : GetPlayspace().GetPlayers()):
            OnPlayerJoined(Player)

        loop:
            Sleep(0.25)
            Tick()

    MissingWiring()<transacts>:string =
        if (RoomEntrances.Length <> 25):
            return "RoomEntrances needs 25 teleporters"
        if (RoomSpawners.Length <> 20):
            return "RoomSpawners needs 20 creature spawners (normal rooms only)"
        if (RoomGuardSpawners.Length <> 0 and RoomGuardSpawners.Length <> 20):
            return "RoomGuardSpawners needs 0 or 20 guard spawners"
        if (BossSpawners.Length <> 5 or BossAddSpawners.Length <> 5):
            return "BossSpawners and BossAddSpawners need 5 spawners each"
        if (WardCrystals.Length <> 3):
            return "WardCrystals needs 3 prop manipulators"
        if (BossCoverZones.Length = 0):
            return "BossCoverZones needs cover zones"
        if (HouseWandGranters.Length <> 4):
            return "HouseWandGranters needs 4 starter weapon granters"
        if (EliminationWeaponDrops.Length = 0 or EliminationSupplyDrops.Length = 0):
            return "Elimination weapon and supply drops are not wired"
        if (UpgradeOneButtons.Length <> 8 or UpgradeFiveButtons.Length <> 8 or UpgradeMaxButtons.Length <> 8 or UpgradeMenuButtons.Length <> 8):
            return "Upgrade booths need 8 buttons in each of the four upgrade arrays"
        ""

    # --- Players and houses --------------------------------------------------

    OnPlayerJoined(Player:player):void =
        if (Existing := States[Player], Existing.Connected?):
            return
        GetOrInitSave(Player)
        S := StateFor(Player)
        set S.Connected = true
        set S.ArmoryGranted = false
        if (GetPlayerHouse(Player) = 0):
            SetPlayerHouse(Player, BalancedHouse())
        if (Phase = run_phase.InRoom or Phase = run_phase.SpellChoice):
            if (ActivePlayers().Length < 5):
                BeginPlayerRun(Player)
                if (Entrance := RoomEntrances[CurrentRoom - 1]):
                    Entrance.Teleport(Player)
                ApplyRoomStartEffects(S)
                if (Phase = run_phase.SpellChoice):
                    RollSpellOfferForPlayer(S, false)
                    ShowDraftUI(S)
            else:
                GrandHallTeleporter.Teleport(Player)
        else:
            GrantStarterWand(Player)
            ApplyStats(S, true)
        RefreshStarspireTrophyBoard()

    OnPlayerLeft(Player:player):void =
        if (S := States[Player]):
            CloseAllUI(S)
            if (S.Active?):
                FinalizeRun(Player, false)
            set S.Active = false
            for (Sub : S.Subscriptions):
                Sub.Cancel()
            set S.Subscriptions = array{}
            set S.Character = false
            set S.Connected = false
            set S.Downed = false
            set S.Out = false
            set S.Spells = array{}
            set S.Offer = array{}
        SynergyController.ResetPlayerCombos(Player)
        CheckPartyEnd()
        if (Phase = run_phase.SpellChoice):
            CheckAdvanceToNextRoom()

    HouseDisplayName(HouseID:int)<transacts>:string =
        case (HouseID):
            1 => "House Emberfell (Pyromancy)"
            2 => "House Stormhollow (Storm)"
            3 => "House Nightbriar (Hex)"
            4 => "House Gildedroot (Runic)"
            _ => "Unsorted"

    HouseDiscipline(HouseID:int)<transacts>:spell_discipline =
        case (HouseID):
            1 => spell_discipline.Pyromancy
            2 => spell_discipline.Storm
            3 => spell_discipline.Hex
            _ => spell_discipline.Runic

    TrophyTotals()<transacts>:[]int =
        var E:int = 0
        var St:int = 0
        var N:int = 0
        var G:int = 0
        for (Player : GetPlayspace().GetPlayers()):
            Save := GetOrInitSave(Player)
            case (Save.HouseID):
                1 => set E += Save.StarspireTrophyPoints
                2 => set St += Save.StarspireTrophyPoints
                3 => set N += Save.StarspireTrophyPoints
                4 => set G += Save.StarspireTrophyPoints
                _ => {}
        array{E, St, N, G}

    BalancedHouse()<transacts>:int =
        var Best:int = 1
        var BestPoints:int = 0
        for (Idx -> Points : TrophyTotals()):
            if (Idx = 0 or Points < BestPoints):
                set Best = Idx + 1
                set BestPoints = Points
        Best

    RefreshStarspireTrophyBoard():void =
        T := TrophyTotals()
        if (E := T[0], St := T[1], N := T[2], G := T[3]):
            StarspireTrophyBillboard.SetText(AcademyText.Dynamic("STARSPIRE TROPHY\nEmberfell: {E} | Stormhollow: {St}\nNightbriar: {N} | Gildedroot: {G}"))

    OnPickEmberfell(Agent:agent):void = AssignHouseFromAgent(Agent, 1)
    OnPickStormhollow(Agent:agent):void = AssignHouseFromAgent(Agent, 2)
    OnPickNightbriar(Agent:agent):void = AssignHouseFromAgent(Agent, 3)
    OnPickGildedroot(Agent:agent):void = AssignHouseFromAgent(Agent, 4)

    OnAcademyChoose(Agent:agent):void =
        AssignHouseFromAgent(Agent, BalancedHouse())

    OnHouseMenu(Agent:agent):void =
        if (Player := player[Agent]):
            if (IsInHub[Player]):
                ShowHouseUI(StateFor(Player))

    AssignHouseFromAgent(Agent:agent, NewHouseID:int):void =
        if (Player := player[Agent]):
            if (not IsInHub[Player]):
                Notify(Player, "You can change House only in the Grand Hall.")
                return
            if (NewHouseID < 1 or NewHouseID > 4):
                return
            SetPlayerHouse(Player, NewHouseID)
            S := StateFor(Player)
            CloseMenuUI(S)
            # Recompute from baseline: selecting a House replaces the old passive.
            ApplyStats(S, true)
            InventoryClearer.Remove(Player)
            GrantStarterWand(Player)
            SortingVFX.Enable()
            SortingAudio.Play()
            Notify(Player, "Sorted into {HouseDisplayName(NewHouseID)}. {HousePassiveText(NewHouseID)}")
            RefreshStarspireTrophyBoard()

    HousePassiveText(HouseID:int)<transacts>:string =
        case (HouseID):
            1 => "Kindled Edge: 25% chance on hit to burn the target."
            2 => "Static Step: +6% speed and a speed burst after dashing."
            3 => "Hex Mark: hits curse enemies, which take +8% damage from the whole party."
            4 => "Warding Brew: +15 starting shield and +10 max HP."
            _ => ""

    GrantStarterWand<public>(Player:player):void =
        HouseID := GetPlayerHouse(Player)
        var Granted:logic = false
        if (Shop.IsShopActive[Player], Shop.OwnsArmoryPass[Player]):
            if (Shop.GrantArmoryWand[Player, HouseID]):
                set Granted = true
        if (not Granted?):
            if (Granter := HouseWandGranters[HouseID - 1]):
                Granter.GrantItem(Player)
            else:
                FallbackStarterWeapon.GrantItem(Player)
        if (HasUnlockedStormglassWand[Player]):
            if (Granter := CodeWandGranters[0]):
                Granter.GrantItem(Player)
        if (HasUnlockedNightbriarWand[Player]):
            if (Granter := CodeWandGranters[1]):
                Granter.GrantItem(Player)
        if (HasUnlockedGildedrootWand[Player]):
            if (Granter := CodeWandGranters[2]):
                Granter.GrantItem(Player)
        AmmoGranter.GrantItem(Player)

    # --- Stats ---------------------------------------------------------------

    MaxHealthFor(S:academy_player)<transacts>:float =
        Save := GetOrInitSave(S.Player)
        var HP:float = 100.0 + AcademyFloat(Save.HPTier) * 4.0
        if (GetPlayerHouse(S.Player) = 4):
            set HP += 10.0
        if (S.Active?):
            set HP += SF(S, "R1") * 20.0 + SF(S, "R3") * 35.0 + SF(S, "R5") * 50.0
            if (SynergyController.HasActiveCombo[S.Player, combo_id.AstralWard]):
                set HP += 20.0
        HP

    MaxShieldFor(S:academy_player)<transacts>:float =
        Save := GetOrInitSave(S.Player)
        var Sh:float = 50.0 + AcademyFloat(Save.ShieldTier) * 5.0
        if (GetPlayerHouse(S.Player) = 4):
            set Sh += 15.0
        if (S.Active?):
            set Sh += SF(S, "R2") * 15.0
            # R6 Aegis Sigil adds a separate 40-point shield reserve.
            set Sh += SF(S, "R6") * 40.0
            if (SynergyController.HasActiveCombo[S.Player, combo_id.MoltenElixir]):
                set Sh += 25.0
            if (SynergyController.HasActiveCombo[S.Player, combo_id.UmbralComet]):
                set Sh += 20.0
            if (SynergyController.HasActiveCombo[S.Player, combo_id.WitheringBrew]):
                set Sh += 20.0
        Sh

    ApplyStats<public>(S:academy_player, FullRestore:logic):void =
        Player := S.Player
        if (C := Player.GetFortCharacter[], C.IsActive[]):
            OldHP := C.GetHealth()
            OldShield := C.GetShield()
            OldMaxHP := C.GetMaxHealth()
            OldMaxShield := C.GetMaxShield()
            NewHP := MaxHealthFor(S)
            NewShield := MaxShieldFor(S)
            C.SetMaxHealth(NewHP)
            C.SetMaxShield(NewShield)
            if (FullRestore?):
                C.SetHealth(NewHP)
                C.SetShield(NewShield)
            else:
                # Preserve missing health/shield; newly gained maximum is added.
                GainHP := Max(0.0, NewHP - OldMaxHP)
                GainShield := Max(0.0, NewShield - OldMaxShield)
                C.SetHealth(Max(1.0, Min(NewHP, OldHP + GainHP)))
                C.SetShield(Max(0.0, Min(NewShield, OldShield + GainShield)))
            set S.LastHealth = C.GetHealth()
            set S.LastShield = C.GetShield()
        ApplyMovement(S)

    SpeedBonus(S:academy_player)<transacts>:int =
        Save := GetOrInitSave(S.Player)
        Now := GetSimulationElapsedTime()
        var Bonus:int = Save.SpeedTier * 2
        if (GetPlayerHouse(S.Player) = 2):
            set Bonus += 6
        if (Shop.IsShopActive[S.Player], Shop.OwnsEnchantedBroom[S.Player]):
            set Bonus += 10
        if (S.Active?):
            set Bonus += Stacks(S, "S1") * 8 + Stacks(S, "S3") * 10 + Stacks(S, "S5") * 15
            if (Now < S.BurstUntil):
                set Bonus += S.BurstSpeed
            if (Now < S.TempestUntil):
                set Bonus += 25
        Min(35, Bonus)

    HasSafeLanding(S:academy_player)<transacts><decides>:void =
        var Safe:logic = false
        if (S.Active?, Stacks(S, "S2") > 0):
            set Safe = true
        if (Shop.IsShopActive[S.Player], Shop.OwnsEnchantedBroom[S.Player]):
            set Safe = true
        Safe?

    ApplyMovement(S:academy_player):void =
        Player := S.Player
        PlayerSpeedModulator.ClearMovementSpeed(Player)
        Bonus := SpeedBonus(S)
        if (Bonus > 0):
            PlayerSpeedModulator.ApplyMovementSpeed(Player, movement_modulator_speed{SpeedMultiplier := 1.0 + AcademyFloat(Bonus) / 100.0, Duration := 3600.0})
        if (FeatherlightSettings.RemoveFrom[Player]) {}
        if (SafeLandingSettings.RemoveFrom[Player]) {}
        if (S.Active?, Stacks(S, "S2") > 0):
            if (FeatherlightSettings.AddTo[Player]) {}
        else if (HasSafeLanding[S]):
            if (SafeLandingSettings.AddTo[Player]) {}

    DamageBonus(S:academy_player, C:fort_character, E:academy_enemy, Weakpoint:logic)<transacts>:float =
        Save := GetOrInitSave(S.Player)
        Now := GetSimulationElapsedTime()
        var Bonus:float = AcademyFloat(Save.DamageTier) * 0.03
        set Bonus += SF(S, "P1") * 0.08 + SF(S, "P3") * 0.12 + SF(S, "P5") * 0.20
        Burning := Now < E.BurnUntil
        Cursed := Now < E.CurseUntil
        if (Burning):
            set Bonus += SF(S, "P5") * 0.15
        if (Cursed):
            # Nightbriar Hex Mark benefits the whole party.
            if (HasNightbriarAlly[]):
                set Bonus += 0.08
        if (Now < S.TempestUntil):
            set Bonus += 0.15
        if (C.GetHealth() < C.GetMaxHealth() * 0.40):
            set Bonus += SF(S, "H6") * 0.30
        if (Stacks(S, "H5") > 0):
            EnemyForward := TransformVectorNoScale(E.Character.GetTransform(), vector3{X := 1.0, Y := 0.0, Z := 0.0})
            ToPlayer := Pos(C) - Pos(E.Character)
            if (DotProduct(EnemyForward, ToPlayer) < 0.0 or Weakpoint?):
                set Bonus += SF(S, "H5") * 0.10
        if (SynergyController.HasActiveCombo[S.Player, combo_id.FirestormSpiral]):
            set Bonus += 0.15
        if (SynergyController.HasActiveCombo[S.Player, combo_id.CursedFlame]):
            if (Burning or Cursed):
                set Bonus += 0.10
        if (Now < E.MarkUntil):
            set Bonus += 0.12
        Bonus

    HasNightbriarAlly()<transacts><decides>:void =
        var Found:logic = false
        for (Ally : ActivePlayers(), GetPlayerHouse(Ally) = 3):
            set Found = true
        Found?

    # --- Run lifecycle -------------------------------------------------------

    OnStartRun(Agent:agent):void =
        if (Player := player[Agent]):
            if (Phase <> run_phase.GrandHall):
                Notify(Player, "A run is already in progress.")
                return
            Missing := MissingWiring()
            if (Missing <> ""):
                Notify(Player, "Cannot start: {Missing}.")
                Print("Wizarding Academy cannot start: {Missing}")
                return
            StartCastleRun(Player)

    StartCastleRun(Starter:player):void =
        set RunToken += 1
        set Phase = run_phase.InRoom
        CauldronMiner.SetHubPhase(false)
        set CurrentRoom = 1
        set TotalKills = 0
        # The starter always joins; up to five players in the hub join together.
        BeginPlayerRun(Starter)
        for (Player : GetPlayspace().GetPlayers()):
            if (Player <> Starter, ActivePlayers().Length < 5):
                BeginPlayerRun(Player)
        EnterRoom(1)

    BeginPlayerRun(Player:player):void =
        S := StateFor(Player)
        CloseAllUI(S)
        if (GetPlayerHouse(Player) = 0):
            SetPlayerHouse(Player, BalancedHouse())
        StartingGold := GetPermanentStartingGoldBonus(Player) + CodeTerminal.ConsumePendingNextRunGold(Player)
        RecordRunStart(Player, StartingGold)
        set S.Active = true
        set S.Downed = false
        set S.Out = false
        set S.Spells = array{}
        set S.Offer = array{}
        set S.Picked = false
        set S.Feathers = 0
        set S.PactUsed = false
        set S.Kills = 0
        set S.BurstUntil = -1.0
        set S.TempestUntil = -1.0
        set S.MarkReadyUntil = -1.0
        set S.WardUntil = -1.0
        set S.CastReady = 0.0
        set S.DashReady = 0.0
        SynergyController.ResetPlayerCombos(Player)
        BindPlayerCharacter(S)
        ApplyStats(S, true)
        InventoryClearer.Remove(Player)
        GrantStarterWand(Player)

    EnterRoom(RoomNum:int):void =
        CleanupEncounter()
        set CurrentRoom = RoomNum
        set Phase = run_phase.InRoom
        CauldronMiner.SetHubPhase(false)
        set EncounterToken += 1
        set DraftToken += 1
        Now := GetSimulationElapsedTime()
        set EncounterStartTime = Now
        set LastSpawnTime = Now
        set NextBossAttack = Now + 6.0
        set BossSpawned = false
        set BossDefeated = false
        set BossPhase = 0
        set SerpentRequired = false
        set SerpentDefeated = false
        set CreatureSpawned = 0
        set GuardSpawned = 0
        set AddsSpawned = 0
        set AddQuota = 0
        set NormalQuota = 0
        set CreatureQuota = 0
        set GuardQuota = 0
        set CrystalsBroken = array{}
        EscapePortal.Disable()

        Players := ActivePlayers()
        set PartySize = Max(1, Players.Length)
        Extra := PartySize - 1

        CloseExit(RoomNum)
        if (Hazard := RoomHazards[RoomNum - 1]):
            Hazard.Enable()

        for (Player : Players):
            S := StateFor(Player)
            set S.FreeRerolls = BaseFreeRerollsPerRoom
            set S.PaidRerolls = 0
            set S.Picked = false
            set S.Offer = array{}
            CloseAllUI(S)
            if (S.Out?):
                if (C := Player.GetFortCharacter[], C.IsActive[]):
                    set S.Out = false
                    set S.Downed = false
                    InventoryClearer.Remove(Player)
                    ApplyStats(S, true)
                    GrantStarterWand(Player)
            if (not S.Out?):
                if (S.Downed?):
                    # A room transition revives teammates who were downed.
                    DBNODevice.Revive(Player)
                    set S.Downed = false
                if (Entrance := RoomEntrances[RoomNum - 1]):
                    Entrance.Teleport(Player)
                ApplyRoomStartEffects(S)
            if (IsBossRoom[RoomNum]):
                Notify(Player, "Room {RoomNum}/25 - BOSS: {BossNameForRoom(RoomNum)}")
            else:
                Notify(Player, "Room {RoomNum}/25 - {WingNameForRoom(RoomNum)} | {SynergyController.GetActiveComboSummary(Player)}")

        if (IsBossRoom[RoomNum]):
            set BossPhase = 1
            if (RoomNum = 25):
                ResetCrystals(true)
            if (Boss := BossSpawners[BossIndex(RoomNum)]):
                Boss.Enable()
            StartAddWave()
            if (RoomNum = 25):
                Announce("The Dark Archmage - Phase 1: destroy all three ward crystals to break his shield.")
        else:
            Base := if (B := RoomEnemyCounts[RoomNum - 1]) then B else 4
            Scale := if (K := RoomCoopScaling[RoomNum - 1]) then K else 2
            set NormalQuota = Base + Extra * Scale
            NI := NormalIndex(RoomNum)
            if (Guard := RoomGuardSpawners[NI]):
                set GuardQuota = if (Q := Quotient[NormalQuota, 3]) then Q else 0
                set CreatureQuota = NormalQuota - GuardQuota
                if (GuardQuota > 0):
                    Guard.Enable()
            else:
                set CreatureQuota = NormalQuota
            if (Spawner := RoomSpawners[NI]):
                Spawner.Enable()

    CloseExit(RoomNum:int):void =
        if (Lock := RoomExitLocks[RoomNum - 1], Player := ActivePlayers()[0]):
            Lock.Close(Player)
            Lock.Lock(Player)

    OpenExit(RoomNum:int):void =
        if (Lock := RoomExitLocks[RoomNum - 1], Player := ActivePlayers()[0]):
            Lock.Unlock(Player)
            Lock.Open(Player)

    ApplyRoomStartEffects(S:academy_player):void =
        if (C := Standing[S]):
            if (Stacks(S, "R3") > 0):
                AddShield(C, 10.0 * SF(S, "R3"))
            if (Stacks(S, "R6") > 0):
                AddShield(C, 40.0)
            if (SynergyController.HasActiveCombo[S.Player, combo_id.AstralWard]):
                set S.WardCenter = RoomCenter(CurrentRoom)
                set S.WardUntil = GetSimulationElapsedTime() + 20.0
                AddShield(C, 15.0)
                SynergyController.TriggerComboVFX(combo_id.AstralWard)
            ApplyMovement(S)

    BossNameForRoom(RoomNum:int)<transacts>:string =
        case (RoomNum):
            5 => "Thornmaw, the Greenhouse Guardian"
            10 => "The Brewmaster Golem"
            15 => "The Inkbound Archivist"
            20 => "The Clockwork Sentinel"
            25 => "The Dark Archmage"
            _ => ""

    WingNameForRoom(RoomNum:int)<transacts>:string =
        if (RoomNum <= 5):
            return "Moonlit Greenhouse"
        if (RoomNum <= 10):
            return "Potion Vaults"
        if (RoomNum <= 15):
            return "Forbidden Library"
        if (RoomNum <= 20):
            return "Clocktower"
        "Dark Sanctum"

    # --- Spawning and tracking -----------------------------------------------

    DisableAllSpawners():void =
        for (Spawner : RoomSpawners):
            Spawner.Disable()
        for (Spawner : RoomGuardSpawners):
            Spawner.Disable()
        for (Spawner : BossSpawners):
            Spawner.Disable()
        for (Spawner : BossAddSpawners):
            Spawner.Disable()
        SerpentSpawner.Disable()

    CleanupEncounter():void =
        DisableAllSpawners()
        # Mark first so cleanup eliminations cannot grant rewards or clear rooms.
        for (E : Enemies):
            set E.Alive = false
            for (Sub : E.Subscriptions):
                Sub.Cancel()
            set E.Subscriptions = array{}
            if (E.Character.IsActive[]):
                E.Character.ReleaseFromStasis()
                E.Character.SetVulnerability(true)
        if (CurrentRoom >= 1):
            if (IsBossRoom[CurrentRoom]):
                if (B := BossSpawners[BossIndex(CurrentRoom)]):
                    B.EliminateCreatures()
                if (A := BossAddSpawners[BossIndex(CurrentRoom)]):
                    A.EliminateCreatures()
                if (CurrentRoom = 25):
                    SerpentSpawner.EliminateCreatures()
            else:
                NI := NormalIndex(CurrentRoom)
                if (B := RoomSpawners[NI]):
                    B.EliminateCreatures()
                if (G := RoomGuardSpawners[NI]):
                    G.Despawn()
            if (Hazard := RoomHazards[CurrentRoom - 1]):
                Hazard.Disable()
        for (E : Enemies):
            if (E.Character.IsActive[]):
                E.Character.Damage(100000.0)
        set Enemies = array{}
        set Clouds = array{}
        ResetCrystals(false)

    StartAddWave():void =
        if (Phase = run_phase.InRoom, IsBossRoom[CurrentRoom]):
            BI := BossIndex(CurrentRoom)
            Base := if (B := BossAddCounts[BI]) then B else 2
            Scale := if (K := BossAddCoopScaling[BI]) then K else 1
            set AddQuota += Base + (PartySize - 1) * Scale
            if (A := BossAddSpawners[BI]):
                A.Enable()

    HandleEnemySpawned<public>(Index:int, Role:int, Agent:agent):void =
        if (Char := Agent.GetFortCharacter[]):
            var Allowed:logic = false
            if (Phase = run_phase.InRoom):
                if (Role = 0 or Role = 1):
                    if (not IsBossRoom[CurrentRoom], Index = NormalIndex(CurrentRoom)):
                        if (Role = 0, CreatureSpawned < CreatureQuota):
                            set Allowed = true
                            set CreatureSpawned += 1
                        else if (Role = 1, GuardSpawned < GuardQuota):
                            set Allowed = true
                            set GuardSpawned += 1
                else if (IsBossRoom[CurrentRoom], Index = BossIndex(CurrentRoom)):
                    if (Role = 2):
                        if (not BossSpawned?, not BossDefeated?):
                            set Allowed = true
                            set BossSpawned = true
                    else if (Role = 3):
                        if (AddsSpawned < AddQuota):
                            set Allowed = true
                            set AddsSpawned += 1
                    else if (Role = 4):
                        if (CurrentRoom = 25, SerpentRequired?, not SerpentDefeated?):
                            var LivingSerpent:logic = false
                            for (Existing : Enemies, Existing.Alive?, Existing.Role = 4):
                                set LivingSerpent = true
                            if (not LivingSerpent?):
                                set Allowed = true
            if (not Allowed?):
                Char.Damage(100000.0)
                return

            E := academy_enemy{Agent := Agent, Character := Char, Role := Role, Token := EncounterToken}
            set E.LastPosition = Pos(Char)
            set Enemies += array{E}
            set LastSpawnTime = GetSimulationElapsedTime()

            var Health:float = BaseEnemyHealth * (1.0 + AcademyFloat(CurrentRoom - 1) * 0.12)
            if (Role = 2):
                Mult := if (M := BossHealthMultipliers[BossIndex(CurrentRoom)]) then M else 6.0
                set Health = BaseEnemyHealth * Mult * (1.0 + 0.6 * AcademyFloat(PartySize - 1))
            else if (Role = 4):
                set Health = BaseEnemyHealth * 6.0 * (1.0 + 0.6 * AcademyFloat(PartySize - 1))
            Char.SetMaxHealth(Health)
            Char.SetHealth(Health)

            if (Role = 2 and BossPhase > 1):
                TotalPhases := FinalBossPhase(CurrentRoom)
                Char.SetHealth(Health * (1.0 - AcademyFloat(BossPhase - 1) / AcademyFloat(TotalPhases)))

            L := academy_enemy_listener{Owner := Self, Enemy := E}
            set E.Subscriptions = array{Char.DamagedEvent().Subscribe(L.OnDamage), Char.EliminatedEvent().Subscribe(L.OnEliminated)}

            if (Role = 2 and CurrentRoom = 25):
                ApplyFinalBossProtection(E)

            if (Role = 0 and CreatureSpawned >= CreatureQuota):
                if (Spawner := RoomSpawners[Index]):
                    Spawner.Disable()
            if (Role = 1 and GuardSpawned >= GuardQuota):
                if (Spawner := RoomGuardSpawners[Index]):
                    Spawner.Disable()
            if (Role = 2):
                if (Spawner := BossSpawners[Index]):
                    Spawner.Disable()
            if (Role = 3 and AddsSpawned >= AddQuota):
                if (Spawner := BossAddSpawners[Index]):
                    Spawner.Disable()
            if (Role = 4):
                SerpentSpawner.Disable()

    HandleSpawnerEliminated<public>(Result:device_ai_interaction_result):void =
        if (Target := Result.Target?):
            for (E : Enemies, E.Alive?, E.Agent = Target):
                HandleEnemyDeath(E, Result.Source)

    # --- Combat effects ------------------------------------------------------

    # Secondary spell damage never recursively triggers on-hit effects.
    SpellDamage(E:academy_enemy, Amount:float, Source:?player):void =
        if (Phase <> run_phase.InRoom or not E.Alive? or E.Token <> EncounterToken or Amount <= 0.0):
            return
        if (P := Source?):
            set E.LastAttacker = option{P}
        WasApplying := E.ApplyingBonus
        set E.ApplyingBonus = true
        E.Character.Damage(Amount)
        set E.ApplyingBonus = WasApplying

    AreaDamage(Center:vector3, Radius:float, Amount:float, Source:?player):void =
        for (E : Enemies, E.Alive?, E.Token = EncounterToken):
            if (Distance(Pos(E.Character), Center) <= Radius):
                SpellDamage(E, Amount, Source)

    ApplyBurn(E:academy_enemy, DamagePerSecond:float, Seconds:float):void =
        Now := GetSimulationElapsedTime()
        if (Now >= E.BurnUntil or DamagePerSecond >= E.BurnDamage):
            set E.BurnDamage = Max(1.0, DamagePerSecond)
        set E.BurnUntil = Max(E.BurnUntil, Now + Seconds)

    ApplyCurse(E:academy_enemy, Reduction:float, Seconds:float):void =
        Now := GetSimulationElapsedTime()
        if (Now >= E.CurseUntil):
            set E.CurseReduction = Reduction
        else:
            set E.CurseReduction = Max(E.CurseReduction, Reduction)
        set E.CurseUntil = Max(E.CurseUntil, Now + Seconds)

    ApplySlow(E:academy_enemy, Multiplier:float, Seconds:float):void =
        Now := GetSimulationElapsedTime()
        var M:float = Multiplier
        if (Now < E.SlowUntil):
            set M = Min(M, E.SlowMultiplier)
        set E.SlowMultiplier = Max(0.3, M)
        set E.SlowUntil = Max(E.SlowUntil, Now + Seconds)
        EnemySpeedModulator.ClearMovementSpeed(E.Agent)
        EnemySpeedModulator.ApplyMovementSpeed(E.Agent, movement_modulator_speed{SpeedMultiplier := E.SlowMultiplier, Duration := Seconds})

    StunEnemy(E:academy_enemy, Seconds:float):void =
        if (E.Alive?):
            set E.StunUntil = GetSimulationElapsedTime() + Seconds
            E.Character.PutInStasis(stasis_args{AllowTurning := false, AllowFalling := true, AllowEmotes := false})

    HandleEnemyDamaged<public>(E:academy_enemy, Result:damage_result):void =
        if (Phase <> run_phase.InRoom or not E.Alive? or E.Token <> EncounterToken):
            return
        if (not E.ApplyingBonus?, Result.Amount > 0.0):
            if (Inst := Result.Instigator?, A := Inst.GetInstigatorAgent[], P := player[A], S := States[P], S.Active?):
                set E.LastAttacker = option{P}
                if (C := P.GetFortCharacter[]):
                    Now := GetSimulationElapsedTime()
                    House := GetPlayerHouse(P)

                    # Apply status before calculating conditional damage bonuses.
                    if (House = 1, GetRandomInt(1, 100) <= 25):
                        ApplyBurn(E, Result.Amount * 0.10, 3.0)
                    if (House = 3):
                        ApplyCurse(E, 0.0, 5.0)
                    P2 := Stacks(S, "P2")
                    if (P2 > 0):
                        ApplyBurn(E, Result.Amount * (0.04 + AcademyFloat(P2 - 1) * 0.02), 3.0)
                    H1 := Stacks(S, "H1")
                    if (H1 > 0):
                        ApplyCurse(E, Min(0.30, 0.04 + AcademyFloat(H1 - 1) * 0.02), 5.0)
                    H3 := Stacks(S, "H3")
                    if (H3 > 0):
                        ApplySlow(E, 1.0 - 0.10 * AcademyFloat(H3), 2.0)
                    if (Now < S.MarkReadyUntil, SynergyController.HasActiveCombo[P, combo_id.UmbralComet]):
                        set E.MarkUntil = Now + 4.0
                        set S.MarkReadyUntil = -1.0
                        SynergyController.TriggerComboVFX(combo_id.UmbralComet)

                    Bonus := DamageBonus(S, C, E, Result.IsWeakpointDamage)
                    if (Bonus > 0.0, E.Character.IsActive[]):
                        SpellDamage(E, Result.Amount * Bonus, option{P})

                    # Reload-reduction spells periodically replenish ammunition.
                    ReloadStacks := Stacks(S, "P3") + Stacks(S, "S5")
                    if (ReloadStacks > 0, GetRandomInt(1, 100) <= ReloadStacks * 10):
                        AmmoGranter.GrantItem(P)

        if (E.Role = 2, E.Alive?, E.Character.IsActive[]):
            UpdateBossPhase(E)

    HandlePlayerDamaged<public>(S:academy_player, C:fort_character, Result:damage_result):void =
        if (not C.IsActive[]):
            return
        Now := GetSimulationElapsedTime()
        Player := S.Player

        # Environmental damage shortly after falling is treated as fall damage.
        if (not S.ScriptedDamage?, not Result.Instigator?, HasSafeLanding[S], Now - S.LastAirTime <= 1.5, C.IsOnGround[]):
            C.SetHealth(Max(1.0, Min(C.GetMaxHealth(), S.LastHealth)))
            C.SetShield(Max(C.GetShield(), Min(C.GetMaxShield(), S.LastShield)))
            set S.LastAirTime = -100.0
            return

        if (S.Active?, Phase = run_phase.InRoom, Result.Amount > 0.0):
            var Reduction:float = SF(S, "H5") * 0.10 + SF(S, "R5") * 0.12
            var Attacker:?academy_enemy = false
            if (Inst := Result.Instigator?, A := Inst.GetInstigatorAgent[]):
                for (E : Enemies, E.Alive?, E.Agent = A):
                    set Attacker = option{E}
                    if (Now < E.CurseUntil):
                        set Reduction += E.CurseReduction
            set Reduction = Min(0.30, Reduction)
            if (Reduction > 0.0, not C.IsDownButNotOut[]):
                Restore := Result.Amount * Reduction
                # Restore shield first up to the pre-hit shield, then health.
                ShieldRoom := Max(0.0, S.LastShield - C.GetShield())
                ShieldRestore := Min(ShieldRoom, Restore)
                C.SetShield(Min(C.GetMaxShield(), C.GetShield() + ShieldRestore))
                C.SetHealth(Min(C.GetMaxHealth(), C.GetHealth() + Restore - ShieldRestore))

            if (SynergyController.HasActiveCombo[Player, combo_id.MoltenElixir], Now >= S.MoltenReady):
                if (E := Attacker?):
                    if (Distance(Pos(E.Character), Pos(C)) <= 300.0):
                        set S.MoltenReady = Now + 1.0
                        SpellDamage(E, 15.0, option{Player})
                        SynergyController.TriggerComboVFX(combo_id.MoltenElixir)
        set S.LastHealth = C.GetHealth()
        set S.LastShield = C.GetShield()

    HandleEnemyDeath<public>(E:academy_enemy, KillerAgent:?agent):void =
        if (not E.Alive?):
            return
        set E.Alive = false
        for (Sub : E.Subscriptions):
            Sub.Cancel()
        set E.Subscriptions = array{}
        if (Phase <> run_phase.InRoom or E.Token <> EncounterToken):
            return

        DeathPos := E.LastPosition
        var Position:vector3 = DeathPos
        if (E.Character.IsActive[]):
            set Position = Pos(E.Character)
        Now := GetSimulationElapsedTime()

        var Killer:?player = false
        if (A := KillerAgent?, P := player[A], IsActive[P]):
            set Killer = option{P}
        else if (P := E.LastAttacker?, IsActive[P]):
            set Killer = option{P}

        set TotalKills += 1
        DropEliminationLoot(Position, E.Role)

        if (P := Killer?):
            S := StateFor(P)
            set S.Kills += 1
            AddSpellGold(P, 2)
            if (C := Standing[S]):
                H2 := Stacks(S, "H2")
                if (H2 > 0):
                    AddShield(C, 6.0 + AcademyFloat(H2 - 1) * 3.0)
                H4 := Stacks(S, "H4")
                if (H4 > 0):
                    Heal(C, 4.0 + AcademyFloat(H4 - 1) * 2.0)
            P4 := Stacks(S, "P4")
            if (P4 > 0):
                Every := Max(4, 7 - P4)
                if (Mod[S.Kills, Every] = 0):
                    AreaDamage(Position, 400.0, 60.0, option{P})
            if (Stacks(S, "S6") > 0):
                set S.TempestUntil = Now + 3.0
                ApplyMovement(S)
            if (SynergyController.HasActiveCombo[P, combo_id.FirestormSpiral], Now >= S.FirestormReady):
                set S.FirestormReady = Now + 1.5
                AreaDamage(Position, 400.0, 40.0, option{P})
                SynergyController.TriggerComboVFX(combo_id.FirestormSpiral)
            if (SynergyController.HasActiveCombo[P, combo_id.CursedFlame]):
                if (Now < E.BurnUntil or Now < E.CurseUntil):
                    for (Other : Enemies, Other.Alive?, Distance(Pos(Other.Character), Position) <= 500.0):
                        ApplyBurn(Other, Max(5.0, E.BurnDamage), 3.0)
                        set Other.LastAttacker = option{P}
                    SynergyController.TriggerComboVFX(combo_id.CursedFlame)
            if (SynergyController.HasActiveCombo[P, combo_id.WitheringBrew], Now < E.CurseUntil):
                set Clouds += array{academy_cloud{Center := Position, Until := Now + 4.0, Token := EncounterToken}}
                PulseCloud(Position)
                SynergyController.TriggerComboVFX(combo_id.WitheringBrew)

        if (E.Role = 2):
            FinalPhase := FinalBossPhase(CurrentRoom)
            if (BossPhase < FinalPhase):
                # Burst damage cannot skip the remaining boss phases.
                set BossPhase += 1
                set BossSpawned = false
                set LastSpawnTime = Now
                if (B := BossSpawners[BossIndex(CurrentRoom)]):
                    B.Enable()
                EnterBossPhase(BossPhase)
            else if (CurrentRoom = 25 and SerpentRequired? and not SerpentDefeated?):
                # The final Archmage cannot fall while Vorthrax still protects him.
                set BossSpawned = false
                set LastSpawnTime = Now
                if (B := BossSpawners[BossIndex(CurrentRoom)]):
                    B.Enable()
                Announce("Vorthrax restores the Dark Archmage! Defeat the Vault Serpent!")
            else:
                set BossDefeated = true
        else if (E.Role = 4):
            set SerpentDefeated = true
            for (B : Enemies, B.Alive?, B.Role = 2):
                ApplyFinalBossProtection(B)
            Announce("Vorthrax is defeated! The Dark Archmage is vulnerable.")

        TryClearRoom()

    FinalBossPhase(Room:int)<transacts>:int =
        case (Room):
            5 => 2
            10 => 2
            15 => 3
            20 => 3
            25 => 4
            _ => 1

    UpdateBossPhase(E:academy_enemy):void =
        MaxHP := E.Character.GetMaxHealth()
        if (MaxHP <= 0.0):
            return
        Ratio := E.Character.GetHealth() / MaxHP
        Total := FinalBossPhase(CurrentRoom)
        var Desired:int = 1
        for (N := 2..Total):
            Threshold := 1.0 - AcademyFloat(N - 1) / AcademyFloat(Total)
            if (Ratio <= Threshold):
                set Desired = N
        # Advance one phase at a time so every phase's mechanics occur.
        if (Desired > BossPhase):
            set BossPhase += 1
            # Give the boss a short protective shield for the new phase.
            E.Character.SetMaxShield(Max(E.Character.GetMaxShield(), MaxHP * 0.08))
            E.Character.SetShield(MaxHP * 0.08)
            EnterBossPhase(BossPhase)

    EnterBossPhase(NewPhase:int):void =
        Now := GetSimulationElapsedTime()
        set NextBossAttack = Now + 1.5
        StartAddWave()
        if (CurrentRoom = 25):
            if (NewPhase = 3):
                set SerpentRequired = true
                set SerpentDefeated = false
                SerpentSpawner.Enable()
                Announce("Phase 3: Vorthrax, the Vault Serpent rises! Look away or hide in cover.")
            else if (NewPhase = 2):
                Announce("Phase 2: Curse Storm! Take cover when the storm is announced.")
            else if (NewPhase = 4):
                Announce("Phase 4: Archmage Unbound! The Archmage attacks faster and harder.")
            for (B : Enemies, B.Alive?, B.Role = 2):
                ApplyFinalBossProtection(B)
        else:
            Announce("{BossNameForRoom(CurrentRoom)} enters phase {NewPhase}/{FinalBossPhase(CurrentRoom)} and summons reinforcements!")
            for (B : Enemies, B.Alive?, B.Role = 2):
                EnemySpeedModulator.ApplyMovementSpeed(B.Agent, movement_modulator_speed{SpeedMultiplier := 1.0 + 0.15 * AcademyFloat(NewPhase - 1), Duration := 3600.0})

    ApplyFinalBossProtection(B:academy_enemy):void =
        var Protected:logic = false
        if (CurrentRoom = 25):
            if (BossPhase = 1 and CrystalsBroken.Length < 3):
                set Protected = true
            if (SerpentRequired? and not SerpentDefeated?):
                set Protected = true
        if (Protected?):
            B.Character.SetVulnerability(false)
        else:
            B.Character.SetVulnerability(true)

    ResetCrystals(Show:logic):void =
        for (Crystal : WardCrystals):
            if (Show?):
                Crystal.ShowProps()
                Crystal.RestoreHealth()
                Crystal.Enable()
            else:
                Crystal.HideProps()

    HandleCrystalDestroyed<public>(Index:int):void =
        if (Phase = run_phase.InRoom, CurrentRoom = 25):
            var Known:logic = false
            for (I : CrystalsBroken, I = Index):
                set Known = true
            if (not Known?):
                set CrystalsBroken += array{Index}
                Remaining := 3 - CrystalsBroken.Length
                if (Remaining <= 0):
                    for (B : Enemies, B.Alive?, B.Role = 2):
                        ApplyFinalBossProtection(B)
                    Announce("All ward crystals destroyed! Attack the Dark Archmage!")
                else:
                    Announce("Ward crystal destroyed. {Remaining} remaining.")

    InCover(Player:player)<transacts><decides>:void =
        var Covered:logic = false
        for (Zone : BossCoverZones):
            if (Zone.IsInVolume[Player]):
                set Covered = true
        Covered?

    # Telegraph first, then resolve the attack after at least 0.8 seconds.
    BossAttack(Token:int, Room:int, AttackPhase:int)<suspends>:void =
        var Warning:string = "The boss prepares an attack! Move away or take cover."
        case (Room):
            5 => set Warning = "Thornmaw gathers a thorn burst! Get more than 8 m away!"
            10 => set Warning = "The Brewmaster Golem hurls a volatile brew! Move away from the marked ground!"
            15 => set Warning = "The Inkbound Archivist prepares an ink wave! Take cover!"
            20 => set Warning = "The Clockwork Sentinel charges! Take cover or stay back!"
            25 =>
                if (AttackPhase = 3):
                    set Warning = "Vorthrax raises its gaze! Look away or take cover!"
                else:
                    set Warning = "Curse Storm incoming! Take cover!"
            _ => {}
        Announce(Warning)

        var BossPos:vector3 = RoomCenter(Room)
        for (B : Enemies, B.Alive?, B.Role = 2):
            set BossPos = Pos(B.Character)
        var TargetPos:vector3 = BossPos
        for (Player : ActivePlayers()):
            if (C := Standing[StateFor(Player)]):
                set TargetPos = Pos(C)
        if (Room = 25, AttackPhase = 3):
            for (V : Enemies, V.Alive?, V.Role = 4):
                set BossPos = Pos(V.Character)

        Sleep(1.2)
        if (Phase <> run_phase.InRoom or Token <> EncounterToken):
            return

        Strength := 8.0 + AcademyFloat(AttackPhase) * 4.0 + AcademyFloat(BossIndex(Room)) * 2.0
        for (Player : ActivePlayers()):
            S := StateFor(Player)
            if (C := Standing[S]):
                var Hit:logic = false
                case (Room):
                    5 =>
                        if (Distance(Pos(C), BossPos) <= 800.0):
                            set Hit = true
                    10 =>
                        if (Distance(Pos(C), TargetPos) <= 500.0):
                            set Hit = true
                    15 =>
                        if (not InCover[Player]):
                            set Hit = true
                    20 =>
                        if (not InCover[Player], Distance(Pos(C), BossPos) <= 1400.0):
                            set Hit = true
                    25 =>
                        if (AttackPhase = 3):
                            ToSerpent := BossPos - Pos(C)
                            if (not InCover[Player], DotProduct(AcademyForward(C), ToSerpent) > 0.0):
                                set Hit = true
                        else if (not InCover[Player]):
                            set Hit = true
                    _ => {}
                if (Hit?):
                    set S.ScriptedDamage = true
                    C.Damage(Strength)
                    set S.ScriptedDamage = false
                    if (Room = 5 or Room = 10 or (Room = 25 and AttackPhase = 3)):
                        PlayerSpeedModulator.ClearMovementSpeed(Player)
                        PlayerSpeedModulator.ApplyMovementSpeed(Player, movement_modulator_speed{SpeedMultiplier := 0.65, Duration := 2.0})
                        set S.BurstUntil = -1.0
                        spawn{RestoreMovementLater(Player, 2.0)}
                    if (Room = 20 and AttackPhase >= 2):
                        C.PutInStasis(stasis_args{AllowTurning := true, AllowFalling := true, AllowEmotes := false})
                        spawn{ReleaseLater(C, 0.8)}

        # Thornmaw and the Brewmaster recover a little health in later phases.
        if ((Room = 5 or Room = 10) and AttackPhase >= 2):
            for (B : Enemies, B.Alive?, B.Role = 2):
                Heal(B.Character, B.Character.GetMaxHealth() * 0.02)

    RestoreMovementLater(Player:player, Seconds:float)<suspends>:void =
        Sleep(Seconds)
        if (S := States[Player]):
            ApplyMovement(S)

    ReleaseLater(C:fort_character, Seconds:float)<suspends>:void =
        Sleep(Seconds)
        if (C.IsActive[]):
            C.ReleaseFromStasis()

    TryClearRoom():void =
        if (Phase <> run_phase.InRoom):
            return
        if (IsBossRoom[CurrentRoom]):
            if (not BossDefeated?):
                return
            if (CurrentRoom = 25):
                if (not SerpentDefeated?):
                    return
            OnRoomCleared()
        else:
            Spawned := CreatureSpawned + GuardSpawned
            if (Spawned <= 0 or Spawned < NormalQuota):
                return
            for (E : Enemies, E.Alive?):
                return
            OnRoomCleared()

    # --- Active abilities ----------------------------------------------------

    CastCooldown(S:academy_player)<transacts>:float =
        Reduction := Min(0.40, SF(S, "S4") * 0.12)
        ReloadReduction := Min(0.40, (SF(S, "P3") + SF(S, "S5")) * 0.10)
        6.0 * (1.0 - Reduction) * (1.0 - ReloadReduction)

    OnCastInput(Agent:agent):void =
        if (Player := player[Agent], S := States[Player]):
            CastHouseSpell(S)

    CastHouseSpell(S:academy_player):void =
        if (Phase <> run_phase.InRoom):
            return
        Now := GetSimulationElapsedTime()
        if (Now < S.CastReady):
            return
        if (C := Standing[S]):
            set S.CastReady = Now + CastCooldown(S)
            Player := S.Player
            Save := GetOrInitSave(Player)
            var Power:float = 35.0 * (1.0 + AcademyFloat(Save.DamageTier) * 0.03 + SF(S, "P1") * 0.08 + SF(S, "P3") * 0.12 + SF(S, "P5") * 0.20)
            if (Now < S.TempestUntil):
                set Power += 35.0 * 0.15
            if (C.GetHealth() < C.GetMaxHealth() * 0.4):
                set Power += 35.0 * SF(S, "H6") * 0.30

            # Target the nearest enemy in front of the player, otherwise nearest in range.
            var BestDistance:float = 2500.0
            var Target:?academy_enemy = false
            Forward := AcademyForward(C)
            for (E : Enemies, E.Alive?, E.Token = EncounterToken):
                Delta := Pos(E.Character) - Pos(C)
                D := Distance(Pos(E.Character), Pos(C))
                var Score:float = D
                if (DotProduct(Forward, Delta) < 0.0):
                    set Score += 2500.0
                if (D <= 2500.0, Score < BestDistance or not Target?):
                    if (Score < BestDistance):
                        set BestDistance = Score
                        set Target = option{E}

            if (E := Target?):
                SpellDamage(E, Power, option{Player})
                case (GetPlayerHouse(Player)):
                    1 => ApplyBurn(E, 8.0, 3.0)
                    2 =>
                        # Star bolts arc to one additional enemy.
                        var Chained:logic = false
                        for (Other : Enemies, Other.Alive?, Other.Agent <> E.Agent, not Chained?):
                            if (Distance(Pos(Other.Character), Pos(E.Character)) <= 800.0):
                                SpellDamage(Other, Power * 0.6, option{Player})
                                set Chained = true
                    3 =>
                        ApplyCurse(E, 0.04, 5.0)
                        ApplySlow(E, 0.8, 2.0)
                    4 =>
                        AddShield(C, 8.0)
                        Heal(C, 4.0)
                    _ => {}
                H1 := Stacks(S, "H1")
                if (H1 > 0):
                    ApplyCurse(E, Min(0.30, 0.04 + AcademyFloat(H1 - 1) * 0.02), 5.0)
                if (Stacks(S, "P2") > 0):
                    ApplyBurn(E, Power * (0.04 + SF(S, "P2") * 0.02 - 0.02), 3.0)
                if (Stacks(S, "H3") > 0):
                    ApplySlow(E, 1.0 - 0.10 * SF(S, "H3"), 2.0)
                if (Now < S.MarkReadyUntil, SynergyController.HasActiveCombo[Player, combo_id.UmbralComet]):
                    set E.MarkUntil = Now + 4.0
                    set S.MarkReadyUntil = -1.0
            else:
                # No target: allow an immediate retry.
                set S.CastReady = Now

    OnDashInput(Agent:agent):void =
        if (Player := player[Agent], S := States[Player]):
            Dash(S)

    Dash(S:academy_player):void =
        if (Phase <> run_phase.InRoom):
            return
        Now := GetSimulationElapsedTime()
        if (Now >= S.DashReady):
            if (C := Standing[S]):
                set S.DashReady = Now + 4.0 * (1.0 - Min(0.40, SF(S, "S4") * 0.12))
                Forward := AcademyForward(C)
                Destination := Pos(C) + vector3{X := Forward.X * 400.0, Y := Forward.Y * 400.0, Z := 0.0}
                if (not C.TeleportTo[Destination, C.GetTransform().Rotation]):
                    set S.BurstSpeed = 20
                    set S.BurstUntil = Now + 1.0
                if (Stacks(S, "S3") > 0):
                    set S.BurstSpeed = 20
                    set S.BurstUntil = Now + 2.0
                else if (GetPlayerHouse(S.Player) = 2):
                    set S.BurstSpeed = 10
                    set S.BurstUntil = Now + 2.0
                if (SynergyController.HasActiveCombo[S.Player, combo_id.UmbralComet]):
                    set S.MarkReadyUntil = Now + 4.0
                ApplyMovement(S)

    HandlePlayerJump<public>(S:academy_player):void =
        set S.LastAirTime = GetSimulationElapsedTime()
        # FeatherlightSettings provides the higher jump and no fall damage.
        if (S.Active?, Stacks(S, "S2") > 0):
            if (C := Standing[S]):
                if (FeatherlightSettings.AddTo[S.Player]) {}

    HandlePlayerSprint<public>(S:academy_player):void =
        if (S.Active?, Phase = run_phase.InRoom):
            Now := GetSimulationElapsedTime()
            if (Stacks(S, "S3") > 0):
                set S.BurstSpeed = 20
                set S.BurstUntil = Now + 2.0
                ApplyMovement(S)
            if (SynergyController.HasActiveCombo[S.Player, combo_id.UmbralComet]):
                set S.MarkReadyUntil = Now + 4.0

    PulseCloud(Center:vector3):void =
        for (Player : ActivePlayers()):
            if (C := Standing[StateFor(Player)], Distance(Pos(C), Center) <= 300.0):
                Heal(C, 8.0)
        for (E : Enemies, E.Alive?, E.Token = EncounterToken):
            if (Distance(Pos(E.Character), Center) <= 300.0):
                ApplySlow(E, 0.80, 1.5)

    # --- Periodic simulation -------------------------------------------------

    BindPlayerCharacter(S:academy_player):void =
        if (C := S.Player.GetFortCharacter[], C.IsActive[]):
            var Same:logic = false
            if (Old := S.Character?, Old = C):
                set Same = true
            if (not Same?):
                OldCharacter := S.Character
                for (Sub : S.Subscriptions):
                    Sub.Cancel()
                L := academy_player_listener{Owner := Self, State := S, Character := C}
                set S.Character = option{C}
                set S.Subscriptions = array{
                    C.DamagedEvent().Subscribe(L.OnDamage),
                    C.EliminatedEvent().Subscribe(L.OnEliminated),
                    C.JumpedEvent().Subscribe(L.OnJump),
                    C.SprintedEvent().Subscribe(L.OnSprint)
                }
                set S.LastHealth = C.GetHealth()
                set S.LastShield = C.GetShield()
                if (S.PendingHub?):
                    set S.PendingHub = false
                    GrandHallTeleporter.Teleport(S.Player)
                    InventoryClearer.Remove(S.Player)
                    ApplyStats(S, true)
                    GrantStarterWand(S.Player)
                else if (S.Active?, S.Out?):
                    # Eliminated players wait in the hub and rejoin at the next room.
                    GrandHallTeleporter.Teleport(S.Player)
                    if (Phase = run_phase.SpellChoice and not S.Picked?):
                        ShowDraftUI(S)
                    else if (Phase = run_phase.Finished):
                        ReturnPlayerToHub(S.Player)
                else if (not OldCharacter?):
                    # The character became available after the player joined.
                    if (S.Active?):
                        if (Entrance := RoomEntrances[CurrentRoom - 1]):
                            Entrance.Teleport(S.Player)
                    InventoryClearer.Remove(S.Player)
                    ApplyStats(S, true)
                    GrantStarterWand(S.Player)

    Tick():void =
        Now := GetSimulationElapsedTime()
        for (Player : GetPlayspace().GetPlayers()):
            S := StateFor(Player)
            BindPlayerCharacter(S)
            if (C := Player.GetFortCharacter[], C.IsActive[]):
                if (C.IsFalling[] or C.IsInAir[]):
                    set S.LastAirTime = Now
                if (S.InvulnerableUntil >= 0.0, Now >= S.InvulnerableUntil):
                    set S.InvulnerableUntil = -1.0
                    C.SetVulnerability(true)

        if (Phase = run_phase.InRoom):
            for (E : Enemies, E.Alive?):
                if (E.Character.IsActive[]):
                    set E.LastPosition = Pos(E.Character)
                else:
                    # Recover if both elimination callbacks were missed.
                    HandleEnemyDeath(E, false)
                if (E.Alive?, E.StunUntil >= 0.0, Now >= E.StunUntil):
                    set E.StunUntil = -1.0
                    E.Character.ReleaseFromStasis()

        if (Now >= NextSecondTick):
            set NextSecondTick = Now + 1.0
            SecondTick(Now)

    SecondTick(Now:float):void =
        for (Player : GetPlayspace().GetPlayers()):
            S := StateFor(Player)
            # Refresh temporary movement when a burst expires.
            if (S.BurstUntil >= 0.0 and Now >= S.BurstUntil):
                set S.BurstUntil = -1.0
                set S.BurstSpeed = 0
                ApplyMovement(S)
            if (S.TempestUntil >= 0.0 and Now >= S.TempestUntil):
                set S.TempestUntil = -1.0
                ApplyMovement(S)

        if (Phase <> run_phase.InRoom):
            CheckPartyEnd()
            return

        for (E : Enemies, E.Alive?):
            if (Now < E.BurnUntil):
                SpellDamage(E, E.BurnDamage, E.LastAttacker)
            else if (E.BurnUntil >= 0.0):
                set E.BurnUntil = -1.0
                set E.BurnDamage = 0.0

        if (Phase <> run_phase.InRoom):
            return

        var LiveClouds:[]academy_cloud = array{}
        for (Cloud : Clouds, Cloud.Token = EncounterToken, Now < Cloud.Until):
            PulseCloud(Cloud.Center)
            set LiveClouds += array{Cloud}
        set Clouds = LiveClouds

        Elapsed := Now - EncounterStartTime
        for (Player : ActivePlayers()):
            S := StateFor(Player)
            if (C := Standing[S]):
                if (Now < S.WardUntil, Distance(Pos(C), S.WardCenter) <= 600.0):
                    Seconds := (Floor[Elapsed] or 0)
                    if (Mod[Seconds, 5] = 0, Seconds > 0):
                        AddShield(C, 5.0)

        if (IsBossRoom[CurrentRoom], Now >= NextBossAttack):
            var BossAlive:logic = false
            for (B : Enemies, B.Alive?, B.Role = 2 or B.Role = 4):
                set BossAlive = true
            if (BossAlive?):
                Interval := Max(4.0, 10.0 - AcademyFloat(BossPhase - 1) * 1.5)
                set NextBossAttack = Now + Interval
                spawn{BossAttack(EncounterToken, CurrentRoom, BossPhase)}

        # Retry spawners if the device has not produced the expected enemies.
        if (Now - LastSpawnTime >= SpawnStallSeconds):
            set LastSpawnTime = Now
            RetrySpawning()

        # Bring distant stragglers back toward a living player; never award a free clear.
        if (Elapsed >= StragglerSeconds):
            for (E : Enemies, E.Alive?):
                var Nearest:float = 1000000.0
                var Destination:?vector3 = false
                for (Player : ActivePlayers()):
                    if (C := Standing[StateFor(Player)]):
                        D := Distance(Pos(C), Pos(E.Character))
                        if (D < Nearest):
                            set Nearest = D
                            set Destination = option{Pos(C)}
                if (Dest := Destination?, Nearest > 4000.0):
                    if (E.Character.TeleportTo[vector3{X := Dest.X + 300.0, Y := Dest.Y, Z := Dest.Z + 50.0}, E.Character.GetTransform().Rotation]) {}

        var Remaining:int = 0
        for (E : Enemies, E.Alive?):
            set Remaining += 1
        if (Mod[(Floor[Elapsed] or 0), 5] = 0):
            for (Player : ActivePlayers()):
                if (IsBossRoom[CurrentRoom]):
                    StatusHUD.Show(Player, AcademyText.Dynamic("Room {CurrentRoom}/25 | Boss phase {BossPhase}/{FinalBossPhase(CurrentRoom)} | Enemies alive: {Remaining}"), ?DisplayTime := 2.0)
                else:
                    StatusHUD.Show(Player, AcademyText.Dynamic("Room {CurrentRoom}/25 | Enemies alive: {Remaining} | Spawned: {CreatureSpawned + GuardSpawned}/{NormalQuota}"), ?DisplayTime := 2.0)
        CheckPartyEnd()

    RetrySpawning():void =
        if (IsBossRoom[CurrentRoom]):
            BI := BossIndex(CurrentRoom)
            if (not BossSpawned?, not BossDefeated?):
                if (B := BossSpawners[BI]):
                    B.Disable()
                    B.Enable()
            if (AddsSpawned < AddQuota):
                if (A := BossAddSpawners[BI]):
                    A.Disable()
                    A.Enable()
            if (CurrentRoom = 25, SerpentRequired?, not SerpentDefeated?):
                var HasSerpent:logic = false
                for (E : Enemies, E.Alive?, E.Role = 4):
                    set HasSerpent = true
                if (not HasSerpent?):
                    SerpentSpawner.Disable()
                    SerpentSpawner.Enable()
        else:
            NI := NormalIndex(CurrentRoom)
            if (CreatureSpawned < CreatureQuota):
                if (B := RoomSpawners[NI]):
                    B.Disable()
                    B.Enable()
            if (GuardSpawned < GuardQuota):
                if (G := RoomGuardSpawners[NI]):
                    G.Disable()
                    G.Enable()
            # If a partial wave spawned and every spawned enemy is dead,
            # accept that actual wave after the stall period. Never clear an empty spawn.
            Spawned := CreatureSpawned + GuardSpawned
            if (Spawned > 0 and Spawned < NormalQuota):
                var AnyAlive:logic = false
                for (E : Enemies, E.Alive?):
                    set AnyAlive = true
                if (not AnyAlive?):
                    set NormalQuota = Spawned
                    TryClearRoom()

    # --- Loot and room rewards -----------------------------------------------


    SpawnDrop(Drops:[]item_spawner_device, Cursor:int, Position:vector3):void =
        if (Drops.Length > 0):
            if (Index := Mod[Cursor, Drops.Length], Drop := Drops[Index]):
                T := Drop.GetGlobalTransform()
                Drop.SetGlobalTransform(transform{Translation := vector3{X := Position.X, Y := Position.Y, Z := Position.Z + 80.0}, Rotation := T.Rotation, Scale := T.Scale})
                Drop.Enable()
                Drop.SetEnableRespawnTimer(false)
                Drop.SpawnItem()
                Drop.CycleToNextItem()

    DropEliminationLoot(Position:vector3, Role:int):void =
        if (Role = 2 or Role = 4 or Mod[TotalKills, 3] = 0):
            SpawnDrop(EliminationWeaponDrops, WeaponDropCursor, Position)
            set WeaponDropCursor += 1
        if (Role = 2 or Role = 4 or GetRandomInt(1, 100) <= 50):
            SpawnDrop(EliminationSupplyDrops, SupplyDropCursor, vector3{X := Position.X + 100.0, Y := Position.Y, Z := Position.Z})
            set SupplyDropCursor += 1

    OnRoomCleared():void =
        if (Phase <> run_phase.InRoom):
            return
        # Lock the phase before cleanup so no callback can clear twice.
        set Phase = run_phase.SpellChoice
        RoomNum := CurrentRoom
        CleanupEncounter()
        OpenExit(RoomNum)

        BaseGold := if (G := RoomGold[RoomNum - 1]) then G else 20
        BaseShards := if (Sh := RoomShards[RoomNum - 1]) then Sh else 2

        for (Player : ActivePlayers()):
            S := StateFor(Player)
            Save := GetOrInitSave(Player)
            GoldPct := 100 + Stacks(S, "R4") * 15 + Stacks(S, "R6") * 20
            AddSpellGold(Player, AcademyPercent(BaseGold, GoldPct))

            ShardPct := 100 + Save.ShardMagnetTier * 5 + Stacks(S, "R4") * 10
            # Round fractional bonus shards up so early upgrades still pay.
            var FinalShards:int = BaseShards
            BonusHundredths := BaseShards * (ShardPct - 100)
            if (BonusHundredths > 0):
                set FinalShards += AcademyPercent(BonusHundredths + 99, 1)
            if (Shop.IsShopActive[Player], Shop.OwnsShardBoost[Player]):
                set FinalShards *= 2
            BankRoomCheckpoint(Player, RoomNum, FinalShards)

            var TrophyPts:int = 1
            if (RoomNum = 25):
                set TrophyPts = 20
            else if (IsBossRoom[RoomNum]):
                set TrophyPts = 5
            AddStarspireTrophyPoints(Player, TrophyPts)
            RevealBossMilestoneIfApplicable(Player, RoomNum)

            if (S.Downed?):
                DBNODevice.Revive(Player)
                set S.Downed = false
                if (C := Player.GetFortCharacter[]):
                    C.SetHealth(Max(1.0, C.GetMaxHealth() * 0.30))
            CloseDownedUI(S)
            if (not S.Out?):
                RoomClearSupplyGranter.GrantItem(Player)
                AmmoGranter.GrantItem(Player)
                if (Mod[RoomNum, 2] = 0 or RoomNum = 1):
                    RoomClearWeaponGranter.GrantItem(Player)
                if (IsBossRoom[RoomNum]):
                    BossLootGranter.GrantItem(Player)
                if (Shop.IsShopActive[Player], Shop.OwnsArmoryPass[Player]):
                    Shop.GrantImprovedLoot(Player)

        RefreshStarspireTrophyBoard()

        if (RoomNum >= TotalRooms):
            CompleteCastleEscape()
            return

        set DraftToken += 1
        for (Player : ActivePlayers()):
            S := StateFor(Player)
            set S.Picked = false
            RollSpellOfferForPlayer(S, false)
            ShowDraftUI(S)
        spawn{DraftTimeout(DraftToken)}

    RevealBossMilestoneIfApplicable(Player:player, RoomNum:int):void =
        var Bit:int = 0
        var Code:string = ""
        case (RoomNum):
            5 =>
                set Bit = 1
                set Code = "2718"
            10 =>
                set Bit = 2
                set Code = "6035"
            15 =>
                set Bit = 3
                set Code = "8492"
            20 =>
                set Bit = 4
                set Code = "1573"
            25 =>
                set Bit = 5
                set Code = "9264"
            _ => {}
        if (Bit > 0):
            UnlockMilestone(Player, Bit)
            MilestoneHUD.Show(Player, AcademyText.Dynamic("{BossNameForRoom(RoomNum)} defeated! Rune Terminal code: {Code}"), ?DisplayTime := 6.0)
            CodeTerminal.RefreshPlaques(Player)

    # --- Downed, elimination, and leaving ------------------------------------

    OnPlayerDowned(Agent:agent):void =
        if (Player := player[Agent], S := States[Player]):
            if (not S.Active?):
                DBNODevice.Revive(Player)
                return
            set S.Downed = true
            set S.DownedSerial += 1
            if (Stacks(S, "P6") > 0, not S.PactUsed?):
                set S.PactUsed = true
                DBNODevice.Revive(Player)
                set S.Downed = false
                if (C := Player.GetFortCharacter[]):
                    C.SetHealth(C.GetMaxHealth() * 0.30)
                    AddShield(C, 50.0)
                    AreaDamage(Pos(C), 600.0, 150.0, option{Player})
                Notify(Player, "Phoenix Pact triggered! Revived with 30% HP, +50 shield, and a fire nova.")
                return
            CloseDraftUI(S)
            CloseMenuUI(S)
            ShowDownedUI(S)
            CheckPartyEnd()

    OnPlayerRevived(Agent:agent):void =
        if (Player := player[Agent], S := States[Player]):
            set S.Downed = false
            CloseDownedUI(S)
            ApplyMovement(S)
            if (S.Active?, Phase = run_phase.SpellChoice, not S.Picked?):
                ShowDraftUI(S)

    HandlePlayerEliminated<public>(S:academy_player, C:fort_character):void =
        if (S.Active?):
            set S.Out = true
            set S.Downed = false
            CloseDraftUI(S)
            CloseDownedUI(S)
            CloseMenuUI(S)
            CheckPartyEnd()
        else:
            set S.PendingHub = true

    CheckPartyEnd():void =
        if (Phase = run_phase.GrandHall):
            return
        if (ActivePlayers().Length = 0):
            EndRun("The run has ended.")
            return
        if (Phase = run_phase.Finished):
            return
        var Defeated:logic = true
        for (Player : ActivePlayers()):
            if (S := States[Player], not S.Downed?, not S.Out?):
                set Defeated = false
        if (Defeated?, not WipePending?):
            set WipePending = true
            spawn{WipeGrace(RunToken)}

    # Gives downed players a few seconds to use a revive before the wipe.
    WipeGrace(Token:int)<suspends>:void =
        Sleep(5.0)
        set WipePending = false
        if (Token <> RunToken or Phase = run_phase.GrandHall or Phase = run_phase.Finished):
            return
        var Defeated:logic = true
        for (Player : ActivePlayers()):
            if (S := States[Player], not S.Downed?, not S.Out?):
                set Defeated = false
        if (Defeated?):
            EndRun("Your party was defeated. Banked Arcane Shards are safe.")

    SendPlayerToHub(S:academy_player):void =
        Player := S.Player
        CloseAllUI(S)
        set S.Active = false
        set S.Spells = array{}
        set S.Offer = array{}
        set S.Feathers = 0
        set S.WardUntil = -1.0
        set S.BurstUntil = -1.0
        set S.TempestUntil = -1.0
        set S.InvulnerableUntil = -1.0
        SynergyController.ResetPlayerCombos(Player)
        if (C := Player.GetFortCharacter[], C.IsActive[]):
            C.ReleaseFromStasis()
            C.SetVulnerability(true)
            if (S.Downed? or C.IsDownButNotOut[]):
                DBNODevice.Revive(Player)
            set S.Downed = false
            set S.Out = false
            GrandHallTeleporter.Teleport(Player)
            InventoryClearer.Remove(Player)
            ApplyStats(S, true)
            GrantStarterWand(Player)
        else:
            set S.Downed = false
            set S.Out = false
            set S.PendingHub = true
        CauldronMiner.ResetVisitForPlayer(Player)
        RefreshChampionBanner()

    RefreshChampionBanner():void =
        var AnyChampion:logic = false
        for (Player : GetPlayspace().GetPlayers()):
            if (HasChampionBanner[Player]):
                set AnyChampion = true
        if (AnyChampion?):
            ChampionBannerVFX.Enable()
        else:
            ChampionBannerVFX.Disable()

    # Leave only this player's run. Remaining teammates continue.
    ReturnPlayerToHub<public>(Player:player):void =
        if (S := States[Player], S.Active?):
            FinalizeRun(Player, logic{Phase = run_phase.Finished})
            SendPlayerToHub(S)
            Notify(Player, "You returned to the Grand Hall. Your banked Arcane Shards are saved.")
            CheckPartyEnd()
            if (Phase = run_phase.SpellChoice):
                CheckAdvanceToNextRoom()

    EndRun(Message:string):void =
        if (Phase = run_phase.GrandHall):
            return
        Won := logic{Phase = run_phase.Finished}
        set Phase = run_phase.GrandHall
        CauldronMiner.SetHubPhase(true)
        set EncounterToken += 1
        set DraftToken += 1
        CleanupEncounter()
        EscapePortal.Disable()
        for (Player : ActivePlayers()):
            S := StateFor(Player)
            FinalizeRun(Player, Won)
            SendPlayerToHub(S)
            Notify(Player, Message)
        set CurrentRoom = 0
        set WipePending = false
        RefreshStarspireTrophyBoard()

    CompleteCastleEscape():void =
        set Phase = run_phase.Finished
        EscapePortal.Enable()
        for (Player : ActivePlayers()):
            S := StateFor(Player)
            CloseAllUI(S)
            MilestoneHUD.Show(Player, AcademyText.Dynamic("VICTORY! Enter the escape portal to return to the Grand Hall."), ?DisplayTime := 7.0)
            ShowVictoryUI(S)
        spawn{VictoryTimeout(RunToken)}

    VictoryTimeout(Token:int)<suspends>:void =
        Sleep(30.0)
        if (Token = RunToken, Phase = run_phase.Finished):
            EndRun("Victory! Welcome back to the Grand Hall.")

    OnEscapePortalUsed(Agent:agent):void =
        if (Player := player[Agent]):
            if (Phase = run_phase.Finished):
                ReturnPlayerToHub(Player)
            else if (IsActive[Player]):
                if (Entrance := RoomEntrances[CurrentRoom - 1]):
                    Entrance.Teleport(Player)

    UsePhoenixFeather<public>(Player:player):void =
        if (S := States[Player], IsDowned[Player]):
            if (S.Feathers > 0):
                set S.Feathers -= 1
                DBNODevice.Revive(Player)
                set S.Downed = false
                if (C := Player.GetFortCharacter[]):
                    C.SetHealth(C.GetMaxHealth() * 0.50)
                    AddShield(C, 25.0)
                CloseDownedUI(S)
                Notify(Player, "Phoenix Feather used. {S.Feathers} remaining.")
                if (Phase = run_phase.SpellChoice, not S.Picked?):
                    ShowDraftUI(S)

    # Called by the shop only after authoritative Marketplace consumption.
    OnSuperReviveConsumed<public>(Player:player):void =
        if (S := States[Player], IsDowned[Player]):
            DBNODevice.Revive(Player)
            set S.Downed = false
            if (C := Player.GetFortCharacter[]):
                C.SetHealth(C.GetMaxHealth())
                C.SetShield(C.GetMaxShield())
                C.SetVulnerability(false)
                set S.InvulnerableUntil = GetSimulationElapsedTime() + 15.0
            CloseDownedUI(S)
            Notify(Player, "Phoenix Super Revive! Invulnerable for 15 seconds.")
            if (Phase = run_phase.SpellChoice, not S.Picked?):
                ShowDraftUI(S)

    # --- Spell draft ---------------------------------------------------------

    SpellDescription(ID:string)<transacts>:string =
        case (ID):
           "P1" => "+8% damage"
           "P2" => "Hits burn the target for 3 seconds"
           "P3" => "+12% damage; faster casting and extra ammunition"
           "P4" => "Every 6th elimination (fewer with stacks) causes a 60-damage fire burst"
           "P5" => "+20% damage, plus 15% against burning enemies"
           "P6" => "Once per run: revive at 30% health with 50 shield and a fire nova"
           "S1" => "+8% movement speed"
           "S2" => "No fall damage and higher jumps"
           "S3" => "+10% movement speed; sprinting or dashing gives a 2-second speed burst"
           "S4" => "Casting and dashing cooldowns reduced by 12%"
           "S5" => "+15% movement speed; faster casting and extra ammunition"
           "S6" => "Eliminations grant +25% speed and +15% damage for 3 seconds"
           "H1" => "Curse enemies so they deal less damage"
           "H2" => "Eliminations restore shield"
           "H3" => "Hits slow enemies by 10% for 2 seconds"
           "H4" => "Eliminations restore health"
           "H5" => "Take 10% less damage; +10% damage from behind or on weak points"
           "H6" => "+30% damage while below 40% health"
           "R1" => "+20 max health"
           "R2" => "+15 max shield"
           "R3" => "+35 max health and +10 shield at the start of each room"
           "R4" => "+15% Spell Gold and +10% Arcane Shards"
           "R5" => "+50 max health; take 12% less damage"
           "R6" => "+40 shield at the start of each room; +20% Spell Gold"
            _ => ""

    RarityName(R:spell_rarity)<transacts>:string =
        case (R):
            spell_rarity.Common => "Common"
            spell_rarity.Rare => "Rare"
            spell_rarity.Epic => "Epic"
            spell_rarity.Legendary => "Legendary"

    ContainsID(IDs:[]string, ID:string)<transacts>:logic =
        for (Item : IDs, Item = ID):
            return true
        false

    PickWeightedSpell(S:academy_player, UsedIDs:[]string, IsReroll:logic, CardSlot:int):reward_card =
        Save := GetOrInitSave(S.Player)
        OwnDisc := HouseDiscipline(GetPlayerHouse(S.Player))
        IsBoss := logic{IsBossRoom[CurrentRoom]}
        var TotalWeight:int = 0
        var Candidates:[]spell_def = array{}
        var Weights:[]int = array{}
        for (Def : SpellPool):
            if (not ContainsID(UsedIDs, Def.ID)?, Stacks(S, Def.ID) < Def.MaxStacks):
                var W:int = Def.Weight
                if (IsBoss?, Def.Rarity = spell_rarity.Epic or Def.Rarity = spell_rarity.Legendary):
                    set W *= 2
                if (Def.Discipline = OwnDisc):
                    set W = AcademyPercent(W, 120)
                if (Save.LuckTier > 0, Def.Rarity <> spell_rarity.Common):
                    set W = AcademyPercent(W, 100 + Save.LuckTier * 2)
                if (IsReroll?, Save.RerollTier >= 4, Def.Rarity = spell_rarity.Epic or Def.Rarity = spell_rarity.Legendary):
                    set W = AcademyPercent(W, 100 + (Save.RerollTier - 3) * 4)
                set Candidates += array{Def}
                set Weights += array{W}
                set TotalWeight += W

        if (TotalWeight <= 0):
            return reward_card{Kind := reward_kind.PhoenixFeather, Spell := FallbackSpell, ComboHint := ""}
        Roll := GetRandomInt(1, TotalWeight)
        var Running:int = 0
        for (Idx -> W : Weights):
            set Running += W
            if (Roll <= Running):
                if (Found := Candidates[Idx]):
                    Hint := SynergyController.GetCompletingComboName(S.Player, S.Spells, Found.ID)
                    return reward_card{Kind := reward_kind.Spell, Spell := Found, ComboHint := Hint}
        reward_card{Kind := reward_kind.PhoenixFeather, Spell := FallbackSpell, ComboHint := ""}

    OfferIDs(Cards:[]reward_card)<transacts>:[]string =
        for (Card : Cards, Card.Kind = reward_kind.Spell):
            Card.Spell.ID

    SameOffer(A:[]reward_card, B:[]reward_card)<transacts>:logic =
        if (A.Length <> B.Length):
            return false
        AIDs := OfferIDs(A)
        BIDs := OfferIDs(B)
        if (AIDs.Length <> BIDs.Length):
            return false
        for (ID : AIDs):
            if (not ContainsID(BIDs, ID)?):
                return false
        true

    RollSpellOfferForPlayer(S:academy_player, IsReroll:logic):void =
        Previous := S.Offer
        DrawOffer(S, IsReroll)
        if (IsReroll?):
            for (Attempt := 1..8):
                if (SameOffer(Previous, S.Offer)?):
                    DrawOffer(S, true)

    DrawOffer(S:academy_player, IsReroll:logic):void =
        OfferFeather := logic{GetRandomInt(1, 100) <= GetRevivalDropChancePercent(S.Player)}
        var Cards:[]reward_card = array{}
        var UsedIDs:[]string = array{}
        var HasFeather:logic = false
        for (CardSlot := 0..2):
            if (CardSlot = 2 and OfferFeather? and not HasFeather?):
                set Cards += array{reward_card{Kind := reward_kind.PhoenixFeather, Spell := FallbackSpell, ComboHint := ""}}
                set HasFeather = true
            else:
                Card := PickWeightedSpell(S, UsedIDs, IsReroll, CardSlot)
                if (Card.Kind = reward_kind.Spell):
                    set UsedIDs += array{Card.Spell.ID}
                    set Cards += array{Card}
                else if (not HasFeather?):
                    set HasFeather = true
                    set Cards += array{Card}
        set S.Offer = Cards
        set S.OfferSerial += 1

    PaidRerollCost(S:academy_player)<transacts>:int =
        CostIdx := Min(S.PaidRerolls, PaidRerollCosts.Length - 1)
        BaseCost := if (C := PaidRerollCosts[CostIdx]) then C else 300
        DiscountTier := Min(3, GetOrInitSave(S.Player).RerollTier)
        AcademyPercent(BaseCost, 100 - DiscountTier * 10)

    RerollOffer(S:academy_player):void =
        if (Phase <> run_phase.SpellChoice or not S.Active? or S.Picked? or S.Downed?):
            return
        if (S.FreeRerolls > 0):
            set S.FreeRerolls -= 1
            RollSpellOfferForPlayer(S, true)
            ShowDraftUI(S)
            return
        Cost := PaidRerollCost(S)
        if (SpendSpellGold[S.Player, Cost]):
            set S.PaidRerolls += 1
            RollSpellOfferForPlayer(S, true)
            ShowDraftUI(S)
        else:
            Notify(S.Player, "Need {Cost} Spell Gold to reroll.")

    PickReward(S:academy_player, CardSlot:int):void =
        if (Phase <> run_phase.SpellChoice or not S.Active? or S.Picked?):
            return
        if (Card := S.Offer[CardSlot]):
            set S.Picked = true
            if (Card.Kind = reward_kind.PhoenixFeather):
                if (S.Feathers < 3):
                    set S.Feathers += 1
                    Notify(S.Player, "Gained a Phoenix Feather ({S.Feathers} held).")
                else:
                    AddSpellGold(S.Player, 50)
                    Notify(S.Player, "Phoenix Feathers are full. Received 50 Spell Gold.")
            else if (Stacks(S, Card.Spell.ID) < Card.Spell.MaxStacks):
                set S.Spells += array{Card.Spell.ID}
                SynergyController.CheckAndUnlockCombos(S.Player, S.Spells)
                if (not S.Downed?, not S.Out?):
                    ApplyStats(S, false)
                Notify(S.Player, "Learned {Card.Spell.Name}: {SpellDescription(Card.Spell.ID)}")
            CloseDraftUI(S)
            CheckAdvanceToNextRoom()

    CheckAdvanceToNextRoom():void =
        if (Phase <> run_phase.SpellChoice):
            return
        Players := ActivePlayers()
        if (Players.Length = 0):
            EndRun("The run has ended.")
            return
        for (Player : Players):
            if (S := States[Player], not S.Picked?):
                return
        if (CurrentRoom < TotalRooms):
            EnterRoom(CurrentRoom + 1)

    DraftTimeout(Token:int)<suspends>:void =
        Sleep(Min(20.0, Max(1.0, DraftTimeoutSeconds)))
        if (Token <> DraftToken or Phase <> run_phase.SpellChoice):
            return
        for (Player : ActivePlayers()):
            S := StateFor(Player)
            if (not S.Picked?):
                if (S.Offer.Length = 0):
                    RollSpellOfferForPlayer(S, false)
                PickReward(S, 0)
                if (not S.Picked?):
                    set S.Picked = true
                    CloseDraftUI(S)
        CheckAdvanceToNextRoom()

    # --- Hub upgrades --------------------------------------------------------

    GetCostsForTrack(Track:upgrade_track)<transacts>:[]int =
        case (Track):
            upgrade_track.Shield => ShieldCosts
            upgrade_track.ShardMagnet => ShardMagnetCosts
            upgrade_track.Damage => DamageCosts
            upgrade_track.Speed => SpeedCosts
            upgrade_track.HP => HPCosts
            upgrade_track.Luck => LuckCosts
            upgrade_track.Revival => RevivalCosts
            upgrade_track.Reroll => RuneInsightCosts

    TrackLabel(Track:upgrade_track)<transacts>:string =
        case (Track):
            upgrade_track.Shield => "Shield (+5 per tier)"
            upgrade_track.ShardMagnet => "Shard Magnet (+5% room shards per tier)"
            upgrade_track.Damage => "Damage (+3% per tier)"
            upgrade_track.Speed => "Speed (+2% per tier)"
            upgrade_track.HP => "Health (+4 per tier)"
            upgrade_track.Luck => "Luck (+2% Rare+ spell weight per tier)"
            upgrade_track.Revival => "Phoenix Revival (+3% Phoenix Feather chance per tier)"
            upgrade_track.Reroll => "Rune Insight (cheaper rerolls, better rare odds)"

    TrackIndex(Track:upgrade_track)<transacts>:int =
        for (Idx -> T : Tracks(), T = Track):
            return Idx
        0

    RefreshLecternBillboards():void =
        for (Idx -> Track : Tracks()):
            if (Board := LecternBillboards[Idx]):
                Costs := GetCostsForTrack(Track)
                FirstCost := if (C := Costs[0]) then C else 0
                Board.SetText(AcademyText.Dynamic("{TrackLabel(Track)}\nUp to {MaxUpgradeTier} tiers | First tier: {FirstCost} Arcane Shards\nBuy +1, +5, or Max"))

    HandleBooth<public>(Player:player, Track:upgrade_track, Count:int):void =
        if (not IsInHub[Player]):
            Notify(Player, "Return to the Grand Hall to buy upgrades.")
            return
        S := StateFor(Player)
        if (Count = 0):
            ShowUpgradeUI(S, Track)
            return
        Save := GetOrInitSave(Player)
        Before := GetUpgradeTier(Save, Track)
        if (Before >= MaxUpgradeTier):
            Notify(Player, "{TrackLabel(Track)} is already at maximum tier.")
            return
        Bought := BulkBuyUpgrade(Player, Track, Count, GetCostsForTrack(Track), MaxUpgradeTier)
        if (Bought > 0):
            After := GetOrInitSave(Player)
            Spent := Save.ArcaneShards - After.ArcaneShards
            ApplyStats(S, true)
            Notify(Player, "{TrackLabel(Track)}: bought {Bought}, now tier {Before + Bought}/{MaxUpgradeTier}. Spent {Spent} Arcane Shards.")
        else:
            NextCost := if (C := GetCostsForTrack(Track)[Before]) then C else 0
            Notify(Player, "Need {NextCost} Arcane Shards for the next tier.")
        if (S.MenuUI?):
            ShowUpgradeUI(S, Track)

    # --- Interactive Verse UI ------------------------------------------------

    UIText(Text:string):stack_box_slot =
        stack_box_slot{Widget := text_block{DefaultText := AcademyText.Dynamic(Text)}}

    UIButton(Text:string, Action:int, CardSlot:int, Token:int):stack_box_slot =
        Btn := button_regular{DefaultText := AcademyText.Dynamic(Text)}
        Handler := academy_ui_handler{Owner := Self, Action := Action, Slot := CardSlot, Token := Token}
        Btn.OnClick().Subscribe(Handler.OnClick)
        stack_box_slot{Widget := Btn}

    MakeOverlay(S:academy_player, Rows:[]stack_box_slot):canvas =
        Panel := stack_box{Orientation := orientation.Vertical, Slots := Rows}
        Overlay := canvas:
            Slots := array:
                canvas_slot:
                    Anchors := anchors{Minimum := vector2{X := 0.5, Y := 0.5}, Maximum := vector2{X := 0.5, Y := 0.5}}
                    Offsets := margin{Top := 0.0, Left := 0.0, Right := 620.0, Bottom := 520.0}
                    Alignment := vector2{X := 0.5, Y := 0.5}
                    Widget := Panel
        if (PlayerUI := GetPlayerUI[S.Player]):
            PlayerUI.AddWidget(Overlay, player_ui_slot{InputMode := ui_input_mode.All})
        Overlay

    RemoveOverlay(S:academy_player, Overlay:canvas):void =
        if (PlayerUI := GetPlayerUI[S.Player]):
            PlayerUI.RemoveWidget(Overlay)

    CloseDraftUI(S:academy_player):void =
        if (Existing := S.DraftUI?):
            RemoveOverlay(S, Existing)
        set S.DraftUI = false

    CloseDownedUI(S:academy_player):void =
        if (Existing := S.DownedUI?):
            RemoveOverlay(S, Existing)
        set S.DownedUI = false

    CloseMenuUI(S:academy_player):void =
        if (Existing := S.MenuUI?):
            RemoveOverlay(S, Existing)
        set S.MenuUI = false

    CloseAllUI(S:academy_player):void =
        CloseDraftUI(S)
        CloseDownedUI(S)
        CloseMenuUI(S)

    ShowDraftUI(S:academy_player):void =
        CloseDraftUI(S)
        if (Phase <> run_phase.SpellChoice or not S.Active? or S.Picked? or S.Downed?):
            return
        CloseMenuUI(S)
        Save := GetOrInitSave(S.Player)
        var Rows:[]stack_box_slot = array{
            UIText("Room {CurrentRoom}/25 cleared - choose a reward"),
            UIText("The first reward is selected automatically after 20 seconds. Spell Gold: {Save.SpellGold}")
        }
        # Encode the draft and offer revision so clicks on a replaced card are ignored.
        Token := DraftToken * 1000 + S.OfferSerial
        for (Idx -> Card : S.Offer):
            if (Card.Kind = reward_kind.PhoenixFeather):
                set Rows += array{UIButton("Phoenix Feather - revive yourself once while downed", 1, Idx, Token)}
            else:
                var Label:string = "{Card.Spell.Name} ({RarityName(Card.Spell.Rarity)}) {Stacks(S, Card.Spell.ID)}/{Card.Spell.MaxStacks} - {SpellDescription(Card.Spell.ID)}"
                if (Card.ComboHint <> ""):
                    set Label = "{Label} | Unlocks {Card.ComboHint}"
                set Rows += array{UIButton(Label, 1, Idx, Token)}
        if (S.FreeRerolls > 0):
            set Rows += array{UIButton("Free reroll ({S.FreeRerolls}/{BaseFreeRerollsPerRoom} left)", 2, 0, Token)}
        else:
            set Rows += array{UIButton("Reroll for {PaidRerollCost(S)} Spell Gold", 2, 0, Token)}
        set Rows += array{UIButton("Return to Grand Hall (leave run)", 20, 0, RunToken)}
        set S.DraftUI = option{MakeOverlay(S, Rows)}

    ShowDownedUI(S:academy_player):void =
        CloseDownedUI(S)
        if (not S.Active? or not S.Downed? or S.Out?):
            return
        var Rows:[]stack_box_slot = array{UIText("You are down. A teammate can revive you.")}
        if (S.Feathers > 0):
            set Rows += array{UIButton("Use Phoenix Feather ({S.Feathers} held)", 10, 0, S.DownedSerial)}
        if (Shop.IsShopActive[S.Player]):
            Count := Shop.GetCachedSuperReviveCount(S.Player)
            if (Count > 0):
                set Rows += array{UIButton("Use Phoenix Super Revive ({Count} owned)", 11, 0, S.DownedSerial)}
            else:
                set Rows += array{UIButton("Buy Phoenix Super Revive (50 V-Bucks, optional)", 11, 0, S.DownedSerial)}
        set Rows += array{UIButton("Return to Grand Hall (leave run)", 20, 0, RunToken)}
        set S.DownedUI = option{MakeOverlay(S, Rows)}

    ShowHouseUI(S:academy_player):void =
        CloseMenuUI(S)
        if (S.Active?):
            return
        var Rows:[]stack_box_slot = array{UIText("Choose your House - current: {HouseDisplayName(GetPlayerHouse(S.Player))}")}
        for (HouseID := 1..4):
            set Rows += array{UIButton("{HouseDisplayName(HouseID)} - {HousePassiveText(HouseID)}", 30, HouseID, 0)}
        set Rows += array{UIButton("Close", 99, 0, 0)}
        set S.MenuUI = option{MakeOverlay(S, Rows)}

    ShowUpgradeUI(S:academy_player, Track:upgrade_track):void =
        CloseMenuUI(S)
        if (S.Active?):
            return
        Save := GetOrInitSave(S.Player)
        Tier := GetUpgradeTier(Save, Track)
        Costs := GetCostsForTrack(Track)
        Idx := TrackIndex(Track)
        Affordable := GetMaxAffordableTiers(Tier, Save.ArcaneShards, Costs, MaxUpgradeTier)
        var Rows:[]stack_box_slot = array{
            UIText(TrackLabel(Track)),
            UIText("Tier {Tier}/{MaxUpgradeTier} | Arcane Shards: {Save.ArcaneShards}")
        }
        if (Tier < MaxUpgradeTier):
            One := Min(1, Affordable)
            Five := Min(5, Affordable)
            set Rows += array{UIButton("Buy +1 ({CostForTiers(Tier, 1, Costs, MaxUpgradeTier)} Arcane Shards)", 40, Idx * 100 + 1, 0)}
            set Rows += array{UIButton("Buy +5 ({Five} affordable: {CostForTiers(Tier, Five, Costs, MaxUpgradeTier)} Arcane Shards)", 40, Idx * 100 + 5, 0)}
            set Rows += array{UIButton("Buy Max ({Affordable} tiers: {CostForTiers(Tier, Affordable, Costs, MaxUpgradeTier)} Arcane Shards)", 40, Idx * 100 + 10, 0)}
            if (One = 0):
                set Rows += array{UIText("You do not have enough Arcane Shards yet.")}
        else:
            set Rows += array{UIText("Maximum tier reached.")}
        set Rows += array{UIButton("Close", 99, 0, 0)}
        set S.MenuUI = option{MakeOverlay(S, Rows)}

    ShowVictoryUI(S:academy_player):void =
        CloseMenuUI(S)
        Rows := array{
            UIText("You escaped the academy! All 25 rooms are cleared."),
            UIButton("Return to Grand Hall", 20, 0, RunToken)
        }
        set S.MenuUI = option{MakeOverlay(S, Rows)}

    OnRunMenuInput(Agent:agent):void =
        if (Player := player[Agent], S := States[Player]):
            if (S.MenuUI?):
                CloseMenuUI(S)
                if (S.Active?, Phase = run_phase.SpellChoice, not S.Picked?):
                    ShowDraftUI(S)
                else if (S.Active?, Phase = run_phase.Finished):
                    ShowVictoryUI(S)
                return
            if (S.Downed?):
                ShowDownedUI(S)
                return
            if (not S.Active?):
                ShowHouseUI(S)
                return
            CloseDraftUI(S)
            Save := GetOrInitSave(Player)
            var Rows:[]stack_box_slot = array{
                UIText("Room {CurrentRoom}/25 | {HouseDisplayName(Save.HouseID)}"),
                UIText("Spell Gold: {Save.SpellGold} | Arcane Shards: {Save.ArcaneShards} | Phoenix Feathers: {S.Feathers}"),
                UIText("Combos: {SynergyController.GetActiveComboSummary(Player)}")
            }
            if (Phase = run_phase.InRoom):
                set Rows += array{UIButton("Cast House spell", 50, 0, RunToken)}
                set Rows += array{UIButton("Dash", 51, 0, RunToken)}
            set Rows += array{UIButton("Return to Grand Hall (leave run)", 20, 0, RunToken)}
            set Rows += array{UIButton("Close", 99, 0, 0)}
            set S.MenuUI = option{MakeOverlay(S, Rows)}

    HandleUI<public>(Player:player, Action:int, CardSlot:int, Token:int):void =
        if (S := States[Player]):
            case (Action):
                1 =>
                    if (Token = DraftToken * 1000 + S.OfferSerial, not S.Downed?):
                        PickReward(S, CardSlot)
                2 =>
                    if (Token = DraftToken * 1000 + S.OfferSerial):
                        RerollOffer(S)
                10 =>
                    if (Token = S.DownedSerial, IsDowned[Player]):
                        UsePhoenixFeather(Player)
                11 =>
                    if (Token = S.DownedSerial, IsDowned[Player], Shop.IsShopActive[Player]):
                        spawn{Shop.TryUseSuperRevive(Player)}
                20 =>
                    if (Token = RunToken, S.Active?):
                        ReturnPlayerToHub(Player)
                30 =>
                    if (IsInHub[Player]):
                        AssignHouseFromAgent(Player, CardSlot)
                40 =>
                    if (IsInHub[Player], Idx := Quotient[CardSlot, 100], Count := Mod[CardSlot, 100], Track := Tracks()[Idx]):
                        HandleBooth(Player, Track, Count)
                50 =>
                    if (Token = RunToken, S.Active?):
                        CloseMenuUI(S)
                        CastHouseSpell(S)
                51 =>
                    if (Token = RunToken, S.Active?):
                        CloseMenuUI(S)
                        Dash(S)
                99 =>
                    CloseMenuUI(S)
                    if (S.Active?, Phase = run_phase.SpellChoice, not S.Picked?):
                        ShowDraftUI(S)
                    else if (S.Active?, Phase = run_phase.Finished):
                        ShowVictoryUI(S)
                _ => {}

    # --- Integration with sibling devices ------------------------------------

    GetDownedSerial<public>(Player:player)<transacts>:int =
        if (S := States[Player]):
            return S.DownedSerial
        -1

    RefreshPurchasedItems<public>(Player:player):void =
        if (S := States[Player], S.Connected?):
            ApplyMovement(S)
            if (not S.Active?):
                var NewArmory:logic = false
                if (Shop.IsShopActive[Player], Shop.OwnsArmoryPass[Player], not S.ArmoryGranted?):
                    set NewArmory = true
                if (NewArmory?):
                    set S.ArmoryGranted = true
                    if (Shop.GrantArmoryWand[Player, GetPlayerHouse(Player)]) {}
            if (S.Downed?):
                ShowDownedUI(S)

    CompensateUnusedPaidRevive<public>(Player:player):void =
        if (S := States[Player], S.Active?):
            set S.Feathers += 1
            Notify(Player, "You were already revived. Your Super Revive was converted into a Phoenix Feather.")
        else:
            AddArcaneShards(Player, 50)
            Notify(Player, "Your unused Super Revive was converted into 50 Arcane Shards.")

    RefreshCodeRewards<public>(Player:player):void =
        if (S := States[Player]):
            # Restore the full loadout without duplicating previously granted wands.
            if (C := Player.GetFortCharacter[], C.IsActive[], not S.Downed?):
                if (not S.Active?):
                    InventoryClearer.Remove(Player)
                    GrantStarterWand(Player)
            if (HasChampionBanner[Player]):
                ChampionBannerVFX.Enable()

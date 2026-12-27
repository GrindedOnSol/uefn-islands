using { /Fortnite.com/Devices }
using { /Fortnite.com/Characters }
using { /Fortnite.com/Game }
using { /Fortnite.com/UI }
using { /Verse.org/Simulation }
using { /Verse.org/Random }
using { /Verse.org/SpatialMath }
using { /UnrealEngine.com/Temporary/UI }
using { /UnrealEngine.com/Temporary/Diagnostics }

sw_spawn_handler<public> := class:
    Owner<public>:sw_hyperspace_director
    Spawner<public>:guard_spawner_device
    Role<public>:int
    Group<public>:int
    Index<public>:int
    var Active<public>:logic = false

    OnSpawned<public>(Agent:agent):void =
        Owner.HandleSpawn(Self, Role, Agent)

    OnEliminated<public>(Result:device_ai_interaction_result):void =
        if (Target := Result.Target?):
            var Killer:?player = false
            if (Source := Result.Source?, P := player[Source]):
                set Killer = option{P}
            for (E : Owner.Combat.Enemies, E.Alive?, E.Agent = Target):
                Owner.Combat.EnemyEliminated(E, Killer)

sw_hub_button_handler<public> := class:
    Owner<public>:sw_hyperspace_director
    Destination<public>:int

    OnInteract<public>(Agent:agent):void =
        if (P := player[Agent]):
            Owner.OpenHubMenu(P, Destination)

sw_vehicle_handler<public> := class:
    Owner<public>:sw_hyperspace_director
    Vehicle<public>:vehicle_spawner_device

    OnDestroyed<public>(Unused:tuple()):void =
        Owner.VehicleDestroyed(Vehicle)

sw_hyperspace_director<public> := class(creative_device):
    @editable Combat:sw_combat_engine = sw_combat_engine{}
    @editable CharacterUpgrades:sw_character_upgrade_booth = sw_character_upgrade_booth{}
    @editable ShipUpgrades:sw_ship_upgrade_booth = sw_ship_upgrade_booth{}
    @editable SupplyShop:sw_supply_shop = sw_supply_shop{}

    # Hub
    @editable NavComputerButtons:[]button_device = array{}
    @editable HubReturnPad:teleporter_device = teleporter_device{}
    @editable SmugglingStashZone:mutator_zone_device = mutator_zone_device{}
    @editable PathWeaponGranters:[]item_granter_device = array{}
    @editable StarterSupplyGranter:item_granter_device = item_granter_device{}
    @editable InventoryRemover:item_remover_device = item_remover_device{}
    @editable DownButNotOut:down_but_not_out_device = down_but_not_out_device{}

    # Space sector
    @editable SpaceArrivalPads:[]teleporter_device = array{}
    @editable TIESpawners:[]guard_spawner_device = array{}
    @editable CruiserTurretSpawners:[]guard_spawner_device = array{}
    @editable TrenchTurretSpawners:[]guard_spawner_device = array{}
    @editable ExhaustPortSpawner:guard_spawner_device = guard_spawner_device{}
    @editable StarfighterSpawners:[]vehicle_spawner_device = array{}

    # Planets: landing and troop arrays use index (Planet - 1) * 3 + (Stage - 1).
    @editable PlanetLandingPads:[]teleporter_device = array{}
    @editable PlanetTroopSpawners:[]guard_spawner_device = array{}
    @editable PlanetBossSpawners:[]guard_spawner_device = array{}

    # Inputs
    @editable AbilityInput:input_trigger_device = input_trigger_device{}
    @editable ReloadInput:input_trigger_device = input_trigger_device{}
    @editable DashInput:input_trigger_device = input_trigger_device{}
    @editable FireInput:input_trigger_device = input_trigger_device{}
    @editable CycleTargetInput:input_trigger_device = input_trigger_device{}
    @editable RepairInput:input_trigger_device = input_trigger_device{}
    @editable ShieldInput:input_trigger_device = input_trigger_device{}
    @editable MenuInput:input_trigger_device = input_trigger_device{}

    # Presentation
    @editable HyperspaceVFX:vfx_spawner_device = vfx_spawner_device{}
    @editable HyperspaceAudio:audio_player_device = audio_player_device{}
    @editable ClearAudio:audio_player_device = audio_player_device{}
    @editable RouteThroughSpace:logic = true

    # 0 hub, 1 jumping, 2 combat, 3 draft, 4 extraction decision.
    var Phase<public>:int = 0
    var Destination<public>:int = 1
    var CurrentPlanet<public>:int = 1
    var Route<public>:[]int = array{}
    var RouteIndex<public>:int = 0
    var CurrentCode<public>:int = 10
    var RoomsCleared<public>:int = 0
    var EndlessJump<public>:int = 0
    var EndlessCursor<public>:int = 0
    var RunSerial<public>:int = 0
    var PhaseDeadline<public>:float = 0.0
    var CooldownUntil<public>:float = 0.0
    var WipeSince<public>:float = -1.0
    var RequiredAdds<public>:int = 0
    var RequiredBosses<public>:int = 0
    var ActiveAdds<public>:[]guard_spawner_device = array{}
    var ActiveBosses<public>:[]guard_spawner_device = array{}
    var SpawnHandlers<public>:[]sw_spawn_handler = array{}
    var SpawnDeadline<public>:float = 0.0
    var SpawnRetries<public>:int = 0
    var BossRoom<public>:logic = false

    var MaxHull<public>:float = 500.0
    var Hull<public>:float = 500.0
    var MaxShipShield<public>:float = 150.0
    var ShipShield<public>:float = 150.0
    var LastHullHit<public>:float = -100.0
    var ShipAttackClock<public>:float = 0.0
    var ShipSecondClock<public>:float = 0.0
    var RepairReady<public>:float = 0.0
    var ShieldBoostReady<public>:float = 0.0
    var HullArmor<public>:int = 0
    var QuadLasers<public>:int = 0
    var Astromech<public>:int = 0
    var VehiclesActive<public>:logic = false

    OnBegin<override>()<suspends>:void =
        for (I -> B : NavComputerButtons):
            H := sw_hub_button_handler{Owner := Self, Destination := I + 1}
            B.InteractedWithEvent.Subscribe(H.OnInteract)
        for (I -> S : TIESpawners):
            BindSpawner(S, 0, 0, I)
        for (I -> S : CruiserTurretSpawners):
            BindSpawner(S, 0, 1, I)
        for (I -> S : TrenchTurretSpawners):
            BindSpawner(S, 0, 2, I)
        for (I -> S : PlanetTroopSpawners):
            BindSpawner(S, 0, 3, I)
        for (I -> S : PlanetBossSpawners):
            BindSpawner(S, 1, 4, I)
        BindSpawner(ExhaustPortSpawner, 1, 5, 0)
        for (V : StarfighterSpawners):
            H := sw_vehicle_handler{Owner := Self, Vehicle := V}
            V.DestroyedEvent.Subscribe(H.OnDestroyed)
            V.Disable()
        DownButNotOut.AgentDownedEvent.Subscribe(OnDowned)
        DownButNotOut.AgentRevivedEvent.Subscribe(OnNativeRevived)
        SmugglingStashZone.AgentEntersEvent.Subscribe(OnSmugglingStash)
        AbilityInput.PressedEvent.Subscribe(OnAbility)
        ReloadInput.PressedEvent.Subscribe(OnReload)
        DashInput.PressedEvent.Subscribe(OnDash)
        FireInput.PressedEvent.Subscribe(OnFire)
        CycleTargetInput.PressedEvent.Subscribe(OnCycle)
        RepairInput.PressedEvent.Subscribe(OnRepair)
        ShieldInput.PressedEvent.Subscribe(OnShield)
        MenuInput.PressedEvent.Subscribe(OnMenu)
        GetPlayspace().PlayerAddedEvent().Subscribe(OnJoined)
        GetPlayspace().PlayerRemovedEvent().Subscribe(OnLeft)
        for (P : GetPlayspace().GetPlayers()):
            OnJoined(P)
        loop:
            Sleep(0.25)
            Tick(0.25)

    BindSpawner<public>(S:guard_spawner_device, Role:int, Group:int, Index:int):void =
        H := sw_spawn_handler{Owner := Self, Spawner := S, Role := Role, Group := Group, Index := Index}
        set SpawnHandlers += array{H}
        S.SpawnedEvent.Subscribe(H.OnSpawned)
        S.EliminatedEvent.Subscribe(H.OnEliminated)
        S.Disable()
        S.Despawn()

    Inputs<public>()<transacts>:[]input_trigger_device =
        array{AbilityInput, ReloadInput, DashInput, FireInput, CycleTargetInput, RepairInput, ShieldInput, MenuInput}

    InHub<public>(Player:player)<transacts>:logic =
        if (R := Combat.FindRunner[Player]):
            if (R.Active?):
                return false
            return true
        true

    OnJoined<public>(Player:player):void =
        R := Combat.EnsureRunner(Player)
        Save := SWLoad(Player)
        Updated := sw_player_save{
            RunCredits := 0
            PathID := SWClamp(Save.PathID, 1, 4)
            MakeSWPlayerSave<constructor>(Save)
        }
        if (SWSave(Player, Updated)) {}
        if (SWSaveShip(Player, SWLoadShip(Player))) {}
        for (I : Inputs()):
            I.Register(Player)
        Combat.BindCharacter(R)
        HubReturnPad.Teleport(Player)
        Combat.Notify(Player, "Welcome aboard. Use the Nav-Computer to choose a path and destination.")

    OnLeft<public>(Player:player):void =
        if (R := Combat.FindRunner[Player]):
            if (R.Active?):
                Combat.EndRunner(R)
                if (SWAddCurrency(Player, 0, -SWLoad(Player).RunCredits, 0)) {}
        for (I : Inputs()):
            I.Unregister(Player)
        Combat.RemoveRunner(Player)
        if (Phase <> 0, Combat.Crew().Length = 0):
            EndRun("The crew left the run.", false)

    # --- Hub menu -------------------------------------------------------------
    OpenHubMenu<public>(Player:player, Selected:int):void =
        R := Combat.EnsureRunner(Player)
        if (R.Active?):
            Combat.Notify(Player, "Finish your current run before changing destination.")
            return
        if (Phase <> 0):
            Combat.Notify(Player, "A run is already in progress. Wait for the crew to return.")
            return
        if (Selected >= 1, Selected <= 6):
            set Destination = Selected
        ShowHubMenu(R)

    ShowHubMenu<public>(R:sw_runner):void =
        Save := SWLoad(R.Player)
        Combat.BeginModal(R)
        var RouteText:string = "Space sector, then planet"
        if (not RouteThroughSpace?):
            set RouteText = "Direct planet landing (Death Star still includes its trench)"
        if (R.DirectLanding?):
            set RouteText = "Direct planet landing (Death Star still includes its trench)"
        var ReadyText:string = "Not ready"
        if (R.Ready?):
            set ReadyText = "Ready"
        var Rows:[]stack_box_slot = array{
            SWLabel("Destination: {SWPlanetName(Destination)} | Path: {SWPathName(Save.PathID)} | {ReadyText}")
            SWLabel("Route: {RouteText} | Beskar: {Save.BeskarCredits} | Holocrons: {Save.Holocrons}")
        }
        NextDestination := 1 + SWMod(Destination, 6)
        NextPath := 1 + SWMod(SWClamp(Save.PathID, 1, 4), 4)
        set Rows += array{Combat.Button(R, "Change destination to {SWPlanetName(NextDestination)}", 131, NextDestination)}
        set Rows += array{Combat.Button(R, "Change path to {SWPathName(NextPath)}", 130, NextPath)}
        set Rows += array{Combat.Button(R, "Toggle direct landing", 135, 0)}
        set Rows += array{Combat.Button(R, "Toggle ready", 132, 0)}
        set Rows += array{Combat.Button(R, "Launch ready crew", 133, 0)}
        set Rows += array{Combat.Button(R, "Close", 134, 0)}
        Combat.PresentModal(R, 3, Rows)

    SelectPath<public>(R:sw_runner, PathID:int):void =
        if (R.Active? or PathID < 1 or PathID > 4):
            return
        Save := SWLoad(R.Player)
        Updated := sw_player_save{
            PathID := PathID
            MakeSWPlayerSave<constructor>(Save)
        }
        if (SWSave(R.Player, Updated)) {}
        ShowHubMenu(R)

    Configured<public>()<transacts>:logic =
        if (PlanetLandingPads.Length <> 15 or PlanetTroopSpawners.Length <> 15 or PlanetBossSpawners.Length <> 5):
            return false
        if (PathWeaponGranters.Length <> 4 or SpaceArrivalPads.Length < 1):
            return false
        if (TIESpawners.Length = 0 or CruiserTurretSpawners.Length = 0 or TrenchTurretSpawners.Length = 0):
            return false
        if (Combat.EliminationWeaponDrops.Length = 0 or Combat.EliminationSupplyDrops.Length = 0 or Combat.RoomClearWeaponDrops.Length = 0 or Combat.BossWeaponDrops.Length = 0):
            return false
        true

    Launch<public>(R:sw_runner):void =
        if (Phase <> 0 or R.Active?):
            return
        if (not Configured()?):
            Combat.Notify(R.Player, "Hyperspace setup is incomplete. Check UEFN_WIRING_GUIDE_V2.md.")
            Print("Hyperspace V2: required device arrays are not configured.")
            return
        if (SWNow() < CooldownUntil):
            Combat.Notify(R.Player, "Hyperdrive cooling down: {SWCeil(CooldownUntil - SWNow())}s.")
            return
        if (Destination = 6):
            Ship := SWLoadShip(R.Player)
            if (not Ship.DeathStarCleared?):
                Combat.Notify(R.Player, "Clear the Death Star to unlock Endless Outer Rim.")
                return

        var LaunchCrew:[]sw_runner = array{R}
        for (Other : Combat.Runners, Other.Player <> R.Player, Other.Ready?, not Other.Active?):
            if (LaunchCrew.Length < 4):
                set LaunchCrew += array{Other}

        set RunSerial += 1
        set RoomsCleared = 0
        set EndlessJump = 0
        set WipeSince = -1.0
        set HullArmor = 0
        set QuadLasers = 0
        set Astromech = 0
        var ShipMastery:int = 0
        for (Member : LaunchCrew):
            Ship := SWLoadShip(Member.Player)
            set HullArmor = Max(HullArmor, Ship.HullArmorTier)
            set QuadLasers = Max(QuadLasers, Ship.QuadLaserTier)
            set Astromech = Max(Astromech, Ship.AstromechTier)
            set ShipMastery = Max(ShipMastery, Ship.ShipHolocronTier)
        set MaxHull = 500.0 + 100.0 * SWF(HullArmor) + 50.0 * SWF(ShipMastery)
        set Hull = MaxHull
        set MaxShipShield = 150.0 + 25.0 * SWF(ShipMastery)
        set ShipShield = MaxShipShield
        set LastHullHit = -100.0
        set RepairReady = 0.0
        set ShieldBoostReady = 0.0
        set ShipAttackClock = 0.0
        set ShipSecondClock = 0.0

        # Resolve the actual planet before constructing any route or teleport.
        if (Destination = 6):
            ChooseEndlessPlanet()
        else:
            set CurrentPlanet = Destination

        var Direct:logic = false
        if (not RouteThroughSpace? or R.DirectLanding?):
            set Direct = true
        BuildRoute(Direct)

        for (Member : LaunchCrew):
            set Member.ReturnOnRespawn = false
            PreparePlayer(Member)
        StartJump()

    PreparePlayer<public>(R:sw_runner):void =
        P := R.Player
        Save := SWLoad(P)
        Ship := SWLoadShip(P)
        Updated := sw_player_save{
            RunCredits := 50 + Save.NextRunCredits + 10 * Ship.CargoHoldTier
            NextRunCredits := 0
            NextRunShield := 0
            RunsStarted := Save.RunsStarted + 1
            LastCheckpointRoom := 0
            MakeSWPlayerSave<constructor>(Save)
        }
        if (SWSave(P, Updated)) {}
        InventoryRemover.Remove(P)
        Combat.StartRunner(R)
        if (Save.NextRunShield > 0):
            set R.Overshield = SWF(Save.NextRunShield)
        GrantLoadout(R)

    GrantLoadout<public>(R:sw_runner):void =
        if (G := PathWeaponGranters[R.PathID - 1]):
            G.GrantItem(R.Player)
        StarterSupplyGranter.GrantItem(R.Player)

    ChooseEndlessPlanet<public>():void =
        # Cycle through all five planets, never reusing the immediately previous one.
        var Next:int = 1 + SWMod(EndlessCursor, 5)
        if (Next = CurrentPlanet):
            set EndlessCursor += 1
            set Next = 1 + SWMod(EndlessCursor, 5)
        set CurrentPlanet = Next
        set EndlessCursor += 1

    BuildRoute<public>(Direct:logic):void =
        var NewRoute:[]int = array{}
        if (CurrentPlanet = 5):
            if (not Direct?):
                set NewRoute += array{0, 1, 2, 3}
            set NewRoute += array{4, 5}
        else if (not Direct?):
            set NewRoute += array{0, 1, 2, 3}
        set NewRoute += array{10, 11, 12}
        set Route = NewRoute
        set RouteIndex = 0

    IsSpace<public>()<transacts>:logic =
        if (CurrentCode < 10):
            return true
        false

    StartJump<public>():void =
        StopEncounter()
        if (First := Route[RouteIndex]):
            set CurrentCode = First
        set Phase = 1
        set PhaseDeadline = SWNow() + 4.0
        HyperspaceVFX.Restart()
        HyperspaceAudio.Play()
        for (R : Combat.Crew()):
            Ship := SWLoadShip(R.Player)
            Updated := sw_ship_save{
                HyperspaceJumps := Ship.HyperspaceJumps + 1
                MakeSWShipSave<constructor>(Ship)
            }
            if (SWSaveShip(R.Player, Updated)) {}
            Combat.CloseModal(R)
            Combat.Notify(R.Player, "Jumping to {SWPlanetName(CurrentPlanet)}...")

    TeleportCrew<public>():void =
        for (I -> R : Combat.Crew()):
            TeleportRunner(R, I)

    TeleportRunner<public>(R:sw_runner, Index:int):void =
        if (IsSpace()?):
            if (Pad := SpaceArrivalPads[Index]):
                Pad.Teleport(R.Player)
            else if (First := SpaceArrivalPads[0]):
                First.Teleport(R.Player)
        else:
            Stage := SWClamp(CurrentCode - 10, 0, 2)
            if (Pad := PlanetLandingPads[(CurrentPlanet - 1) * 3 + Stage]):
                Pad.Teleport(R.Player)

    CurrentPosition<public>()<transacts>:vector3 =
        if (IsSpace()?):
            if (Pad := SpaceArrivalPads[0]):
                return Pad.GetGlobalTransform().Translation
        else:
            Stage := SWClamp(CurrentCode - 10, 0, 2)
            if (Pad := PlanetLandingPads[(CurrentPlanet - 1) * 3 + Stage]):
                return Pad.GetGlobalTransform().Translation
        HubReturnPad.GetGlobalTransform().Translation

    # --- Encounters -----------------------------------------------------------
    StopEncounter<public>():void =
        for (H : SpawnHandlers):
            set H.Active = false
        Combat.ClearEnemies()
        for (S : ActiveAdds):
            S.Disable()
            S.Despawn()
        for (S : ActiveBosses):
            S.Disable()
            S.Despawn()
        set ActiveAdds = array{}
        set ActiveBosses = array{}

    BeginCurrentEncounter<public>():void =
        if (Code := Route[RouteIndex]):
            StopEncounter()
            set CurrentCode = Code
            set Phase = 2
            set SpawnRetries = 0
            set SpawnDeadline = SWNow() + 15.0
            set BossRoom = false
            set RequiredBosses = 0
            CrewCount := Max(1, Combat.Crew().Length)
            set RequiredAdds = 3 + CrewCount + Min(4, EndlessJump)

            if (Code <= 2):
                set ActiveAdds = TIESpawners
            else if (Code = 3):
                set ActiveAdds = CruiserTurretSpawners
                set RequiredAdds = 4
            else if (Code = 4):
                set ActiveAdds = TrenchTurretSpawners
                set RequiredAdds = 3
            else if (Code = 5):
                set ActiveAdds = array{}
                set ActiveBosses = array{ExhaustPortSpawner}
                set RequiredAdds = 0
                set RequiredBosses = 1
                set BossRoom = true
            else:
                Stage := Code - 10
                if (S := PlanetTroopSpawners[(CurrentPlanet - 1) * 3 + Stage]):
                    set ActiveAdds = array{S}
                if (Code = 12):
                    set BossRoom = true
                    set RequiredBosses = 1
                    set RequiredAdds = 2 + CrewCount
                    if (B := PlanetBossSpawners[CurrentPlanet - 1]):
                        set ActiveBosses = array{B}

            for (H : SpawnHandlers):
                var Use:logic = false
                if (Code <= 2, H.Group = 0):
                    set Use = true
                else if (Code = 3, H.Group = 1):
                    set Use = true
                else if (Code = 4, H.Group = 2):
                    set Use = true
                else if (Code = 5, H.Group = 5):
                    set Use = true
                else if (Code >= 10, H.Group = 3, H.Index = (CurrentPlanet - 1) * 3 + Code - 10):
                    set Use = true
                else if (Code = 12, H.Group = 4, H.Index = CurrentPlanet - 1):
                    set Use = true
                set H.Active = Use

            if (IsSpace()?):
                if (not VehiclesActive?):
                    set VehiclesActive = true
                    for (V : StarfighterSpawners):
                        V.Enable()
                        V.RespawnVehicle()
            else:
                DisableVehicles()

            # Recover players who bled out during the previous encounter.
            for (R : Combat.Crew()):
                if (R.Life <> 0):
                    RestoreBetweenRooms(R)
                Combat.StartRoom(R)
            TeleportCrew()
            Combat.BeginEncounter()
            for (S : ActiveAdds):
                S.Enable()
            for (S : ActiveBosses):
                S.Enable()
            Broadcast(EncounterName())
        else:
            EndRun("Mission route completed.", true)

    EncounterName<public>()<transacts>:string =
        case (CurrentCode):
            0 => "Space sector: TIE wave 1"
            1 => "Space sector: TIE wave 2"
            2 => "Space sector: TIE wave 3"
            3 => "Space sector: cruiser turrets"
            4 => "Death Star trench: turrets"
            5 => "Death Star trench: destroy the exhaust port"
            10 => "{SWPlanetName(CurrentPlanet)}: stage 1"
            11 => "{SWPlanetName(CurrentPlanet)}: stage 2"
            _ => "{SWPlanetName(CurrentPlanet)}: boss stage"

    HandleSpawn<public>(H:sw_spawn_handler, Role:int, Agent:agent):void =
        S := H.Spawner
        Relevant := H.Active
        if (Phase <> 2 or not Combat.EncounterActive? or not Relevant?):
            S.Disable()
            # Do not despawn a spawner that still owns tracked enemies in this encounter.
            if (not Relevant?):
                S.Despawn()
            return

        Scale := (1.0 + 0.35 * SWF(Max(0, Combat.Crew().Length - 1))) * (1.0 + 0.20 * SWF(EndlessJump))
        var Health:float = 100.0 * Scale
        if (IsSpace()?):
            set Health = 160.0 * Scale
        if (Role = 1):
            set Health = 1200.0 * Scale
            if (CurrentPlanet = 5):
                set Health = 1600.0 * Scale
        Combat.RegisterEnemy(Agent, Role, Health)

        if (Role = 0, Combat.TotalSpawned(0) >= RequiredAdds):
            for (Spawner : ActiveAdds):
                Spawner.Disable()
        if (Role = 1, Combat.TotalSpawned(1) >= RequiredBosses):
            for (Spawner : ActiveBosses):
                Spawner.Disable()

    ClearCurrentEncounter<public>():void =
        if (Phase <> 2):
            return
        if (not Combat.EncounterCleared(RequiredAdds, RequiredBosses)?):
            return
        set Phase = 3
        set RoomsCleared += 1
        WasBoss := BossRoom
        StopEncounter()
        ClearAudio.Play()
        Combat.DropClearLoot(CurrentPosition(), WasBoss)

        for (R : Combat.Crew()):
            # Clearing a room brings downed teammates back for the reward draft.
            if (R.Life = 1):
                RestoreBetweenRooms(R)
            Combat.ClearRoom(R)
            Save := SWLoad(R.Player)
            Ship := SWLoadShip(R.Player)
            RunReward := SWPct(40, 100 + 15 * Combat.Count(R, 15) + 20 * Combat.Count(R, 17) + 5 * Ship.CargoHoldTier)
            BeskarReward := SWPct(20, 100 + 10 * Combat.Count(R, 15) + 5 * Save.SalvageTier + 5 * Ship.CargoHoldTier)
            var Holo:int = 0
            if (WasBoss?):
                set Holo = 2
            var Light:int = Save.LightForceXP
            var Dark:int = Save.DarkForceXP
            if (R.PathID = 1 or R.PathID = 4):
                set Light += 10
            else:
                set Dark += 10
            Updated := sw_player_save{
                BeskarCredits := Save.BeskarCredits + BeskarReward
                RunCredits := Save.RunCredits + RunReward
                Holocrons := Save.Holocrons + Holo
                LightForceXP := Light
                DarkForceXP := Dark
                BestRoomCleared := Max(Save.BestRoomCleared, RoomsCleared)
                LastCheckpointRoom := RoomsCleared
                MakeSWPlayerSave<constructor>(Save)
            }
            if (SWSave(R.Player, Updated)) {}

        Broadcast("Cleared. Rewards banked and supplies dropped.")
        if (RouteIndex + 1 >= Route.Length):
            CompletePlanet()
        else:
            set PhaseDeadline = SWNow() + 20.0
            for (R : Combat.Crew()):
                Combat.OpenDraft(R, WasBoss)

    CompletePlanet<public>():void =
        for (R : Combat.Crew()):
            Ship := SWLoadShip(R.Player)
            var Bit:int = 1
            for (I := 1..CurrentPlanet):
                set Bit *= 2
            var Mask:int = Ship.PlanetsClearedMask
            if (SWMod(SWInt(SWDiv(SWF(Mask), SWF(Bit))), 2) = 0):
                set Mask += Bit
            var DeathCleared:logic = Ship.DeathStarCleared
            if (CurrentPlanet = 5):
                set DeathCleared = true
            UpdatedShip := sw_ship_save{
                PlanetsClearedMask := Mask
                DeathStarCleared := DeathCleared
                BestEndlessJump := Max(Ship.BestEndlessJump, EndlessJump)
                MakeSWShipSave<constructor>(Ship)
            }
            if (SWSaveShip(R.Player, UpdatedShip)) {}
            Save := SWLoad(R.Player)
            Updated := sw_player_save{
                GauntletClears := Save.GauntletClears + 1
                BeskarCredits := Save.BeskarCredits + 50
                Holocrons := Save.Holocrons + 1
                MakeSWPlayerSave<constructor>(Save)
            }
            if (SWSave(R.Player, Updated)) {}

        if (Destination = 6):
            set Phase = 3
            set PhaseDeadline = SWNow() + 20.0
            for (R : Combat.Crew()):
                Combat.OpenDraft(R, true)
            Broadcast("Endless planet cleared. The next jump begins after the draft.")
        else:
            set Phase = 4
            set PhaseDeadline = SWNow() + 20.0
            for (R : Combat.Crew()):
                ShowExtraction(R)

    ShowExtraction<public>(R:sw_runner):void =
        Combat.BeginModal(R)
        var Rows:[]stack_box_slot = array{SWLabel("{SWPlanetName(CurrentPlanet)} completed. Extract with your saved rewards or continue into Endless Outer Rim.")}
        Ship := SWLoadShip(R.Player)
        if (Ship.DeathStarCleared?):
            set Rows += array{Combat.Button(R, "Continue into Endless Outer Rim", 140, 0)}
        set Rows += array{Combat.Button(R, "Extract to the freighter", 141, 0)}
        Combat.PresentModal(R, 4, Rows)

    ContinueEndless<public>():void =
        set Destination = 6
        NextEndlessJump()

    NextEndlessJump<public>():void =
        set EndlessJump += 1
        ChooseEndlessPlanet()
        var Direct:logic = false
        if (SWMod(EndlessJump, 2) = 0):
            set Direct = true
        BuildRoute(Direct)
        StartJump()

    AdvanceAfterDraft<public>():void =
        for (R : Combat.Crew()):
            Combat.FinishDraft(R)
        if (RouteIndex + 1 >= Route.Length):
            if (Destination = 6):
                NextEndlessJump()
            else:
                EndRun("Mission completed.", true)
        else:
            set RouteIndex += 1
            BeginCurrentEncounter()

    EndRun<public>(Reason:string, Victory:logic):void =
        if (Phase = 0):
            return
        set Phase = 0
        StopEncounter()
        DisableVehicles()
        var BestHyperdrive:int = 0
        for (R : Combat.Crew()):
            Ship := SWLoadShip(R.Player)
            set BestHyperdrive = Max(BestHyperdrive, Ship.HyperdriveTier)
            ReturnPlayerToHub(R)
            Combat.Notify(R.Player, Reason)
        set CooldownUntil = SWNow() + Max(5.0, 20.0 - 3.0 * SWF(BestHyperdrive))
        set WipeSince = -1.0
        set Route = array{}
        set RouteIndex = 0
        set Combat.Actions = array{}

    ReturnPlayerToHub<public>(R:sw_runner):void =
        if (C := R.Player.GetFortCharacter[], C.IsActive[]):
            if (C.IsDownButNotOut[]):
                DownButNotOut.Revive(R.Player)
            C.ReleaseFromStasis()
        Save := SWLoad(R.Player)
        Updated := sw_player_save{
            RunCredits := 0
            LastCheckpointRoom := 0
            MakeSWPlayerSave<constructor>(Save)
        }
        if (SWSave(R.Player, Updated)) {}
        InventoryRemover.Remove(R.Player)
        Combat.EndRunner(R)
        HubReturnPad.Teleport(R.Player)
        if (R.PendingHubReset?):
            set R.ReturnOnRespawn = true

    DisableVehicles<public>():void =
        if (VehiclesActive?):
            set VehiclesActive = false
            for (V : StarfighterSpawners):
                V.DestroyVehicle()
                V.Disable()

    Broadcast<public>(Text:string):void =
        for (R : Combat.Crew()):
            Combat.Notify(R.Player, Text)

    # --- Downed, revive, and wipe ---------------------------------------------
    OnDowned<public>(Agent:agent):void =
        if (P := player[Agent], R := Combat.FindRunner[P], R.Active?, Phase <> 0):
            Combat.MarkDowned(R)

    OnNativeRevived<public>(Agent:agent):void =
        if (P := player[Agent], R := Combat.FindRunner[P], R.Active?, R.Life = 1):
            CompleteRevive(R, 0.5)

    Revive<public>(R:sw_runner, Method:int):void =
        if (Phase = 0 or not R.Active? or R.Life <> 1):
            return
        if (R.AwaitingRespawn?):
            Combat.Notify(R.Player, "Wait for your character to respawn before reviving.")
            return
        var Paid:logic = false
        if (Method = 0):
            if (R.FreeRevives > 0):
                set R.FreeRevives -= 1
                set Paid = true
        else if (Method = 1):
            if (R.SoloRevives > 0):
                set R.SoloRevives -= 1
                set Paid = true
        else if (Method = 2):
            Save := SWLoad(R.Player)
            if (Save.ReviveTokens > 0):
                Updated := sw_player_save{
                    ReviveTokens := Save.ReviveTokens - 1
                    MakeSWPlayerSave<constructor>(Save)
                }
                set Paid = SWSave(R.Player, Updated)
        else if (Method = 3):
            set Paid = SWSpend(R.Player, 2, 2)
        if (Paid?):
            CompleteRevive(R, 1.0)

    CompleteRevive<public>(R:sw_runner, HealthFraction:float):void =
        if (not R.Active? or R.Life <> 1):
            return
        if (R.AwaitingRespawn?):
            return
        set R.Life = 0
        set R.ReviveProgress = 0.0
        if (C := R.Player.GetFortCharacter[], C.IsActive[]):
            if (C.IsDownButNotOut[]):
                DownButNotOut.Revive(R.Player)
            C.ReleaseFromStasis()
            C.Show()
            Combat.ApplyStats(R, false)
            C.SetHealth(Max(1.0, C.GetMaxHealth() * HealthFraction))
            if (HealthFraction >= 1.0):
                C.SetShield(C.GetMaxShield())
            set R.ProtectedUntil = SWNow() + 3.0
            Combat.Snapshot(R)
        Combat.CloseModal(R)
        if (R.DraftOpen?):
            Combat.ShowDraft(R)
        else if (Phase = 4):
            ShowExtraction(R)
        Combat.Notify(R.Player, "Revived.")

    RestoreBetweenRooms<public>(R:sw_runner):void =
        if (R.Life = 1):
            CompleteRevive(R, 0.5)
        else if (R.Life = 2):
            # Out players rejoin at the next encounter without consuming a revive.
            set R.Life = 1
            CompleteRevive(R, 0.5)

    TickPlayers<public>(Delta:float):void =
        Now := SWNow()
        for (R : Combat.Crew()):
            if (R.AwaitingRespawn?):
                if (C := R.Player.GetFortCharacter[], C.IsActive[]):
                    set R.AwaitingRespawn = false
                    Combat.BindCharacter(R)
                    TeleportRunner(R, 0)
                    GrantLoadout(R)
                    Combat.ApplyStats(R, true)
                    if (R.Life <> 0):
                        C.PutInStasis(stasis_args{AllowTurning := true, AllowFalling := true, AllowEmotes := false})
                    if (R.Life = 1):
                        Combat.ShowDowned(R)

            if (R.Life = 1):
                # Defy Death and the solo Squad Bond revive trigger automatically.
                if (not R.AwaitingRespawn?, Combat.Count(R, 11) > 0, not R.DefyUsed?):
                    set R.DefyUsed = true
                    CompleteRevive(R, 0.30)
                    Combat.AddOvershield(R, 50.0, 100.0)
                else if (not R.AwaitingRespawn?, Combat.Crew().Length = 1, R.SoloRevives > 0):
                    Revive(R, 1)
                else:
                    var Helper:logic = false
                    var ReviveSeconds:float = 3.0
                    if (Target := R.Player.GetFortCharacter[]):
                        for (Ally : Combat.Crew(), Ally.Player <> R.Player, Combat.Standing(Ally)?):
                            if (AC := Ally.Player.GetFortCharacter[], Distance(SWPos(AC), SWPos(Target)) <= 300.0):
                                set Helper = true
                                if (Combat.Count(Ally, 23) > 0 or Combat.Count(R, 23) > 0):
                                    set ReviveSeconds = 1.5
                    if (Helper?):
                        set R.ReviveProgress += Delta
                    else:
                        set R.ReviveProgress = 0.0
                    if (R.ReviveProgress >= ReviveSeconds, not R.AwaitingRespawn?):
                        CompleteRevive(R, 0.5)
                    else if (Now - R.DownedAt >= 30.0):
                        set R.Life = 2
                        Combat.CloseModal(R)
                        if (C := R.Player.GetFortCharacter[], C.IsActive[]):
                            if (C.IsDownButNotOut[]):
                                DownButNotOut.Revive(R.Player)
                            C.PutInStasis(stasis_args{AllowTurning := true, AllowFalling := true, AllowEmotes := false})
                        Combat.Notify(R.Player, "You are out of this encounter. You will rejoin at the next one.")

        var StandingCount:int = 0
        for (R : Combat.Crew(), Combat.Standing(R)?):
            set StandingCount += 1
        if (Combat.Crew().Length = 0):
            EndRun("The crew left the run.", false)
        else if (StandingCount = 0):
            if (WipeSince < 0.0):
                set WipeSince = Now
                Broadcast("The whole crew is down. Five seconds to use a revive.")
            else if (Now - WipeSince >= 5.0):
                EndRun("The crew was defeated. Saved Beskar Credits and Holocrons are retained.", false)
        else:
            set WipeSince = -1.0

    # --- Space gunnery and ship state -----------------------------------------
    DamageShip<public>(Amount:float):void =
        if (Phase <> 2 or not IsSpace()? or Amount <= 0.0):
            return
        Reduced := Amount * (1.0 - 0.05 * SWF(HullArmor))
        Absorbed := Min(ShipShield, Reduced)
        set ShipShield -= Absorbed
        set Hull = Max(0.0, Hull - (Reduced - Absorbed))
        set LastHullHit = SWNow()
        if (Hull <= 0.0):
            EndRun("The freighter's hull was destroyed. Saved rewards are retained.", false)

    RepairShip<public>(Amount:float):void =
        if (Phase <> 0):
            set Hull = Min(MaxHull, Hull + Max(0.0, Amount))

    VehicleDestroyed<public>(V:vehicle_spawner_device):void =
        if (VehiclesActive?, Phase = 2, IsSpace()?):
            DamageShip(100.0)
            if (Phase = 2, VehiclesActive?):
                V.RespawnVehicle()
                Broadcast("A starfighter was destroyed. The freighter took hull damage.")

    TickSpace<public>(Delta:float):void =
        if (Phase <> 2 or not IsSpace()?):
            return
        set ShipAttackClock += Delta
        set ShipSecondClock += Delta
        if (ShipAttackClock >= 2.0):
            set ShipAttackClock -= 2.0
            var Attack:float = 0.0
            for (E : Combat.Enemies, E.Alive?):
                if (not E.Stunned?):
                    if (E.Role = 1):
                        set Attack += 18.0
                    else:
                        set Attack += 6.0
            DamageShip(Attack * (1.0 + 0.15 * SWF(EndlessJump)))
        if (Phase <> 2):
            return
        if (ShipSecondClock >= 1.0):
            set ShipSecondClock -= 1.0
            if (Astromech > 0):
                RepairShip(2.0 * SWF(Astromech))
            if (SWNow() - LastHullHit >= 4.0):
                set ShipShield = Min(MaxShipShield, ShipShield + 20.0)

    OnAbility<public>(Agent:agent):void =
        if (P := player[Agent], R := Combat.FindRunner[P], Phase = 2):
            Combat.UseAbility(R)

    OnReload<public>(Agent:agent):void =
        if (P := player[Agent], R := Combat.FindRunner[P], Phase = 2):
            Combat.TacticalReload(R)

    OnDash<public>(Agent:agent):void =
        if (P := player[Agent], R := Combat.FindRunner[P], Phase = 2):
            Combat.Dash(R)

    AimedTarget<public>(R:sw_runner)<transacts><decides>:sw_enemy =
        C := R.Player.GetFortCharacter[]
        Origin := C.GetViewLocation()
        Forward := C.GetViewRotation().GetForwardAxis()
        var Best:?sw_enemy = false
        var BestScore:float = -1.0
        for (E : Combat.Enemies, E.Alive?):
            ToTarget := SWSub(SWAdd(SWPos(E.Character), SWV(0.0, 0.0, 80.0)), Origin)
            D := ToTarget.Length()
            if (D <= 15000.0):
                Alignment := DotProduct(SWUnit(ToTarget), Forward)
                if (R.LockedTarget = E.ID):
                    set Best = option{E}
                    set BestScore = 2.0
                else if (Alignment >= 0.90, Alignment > BestScore):
                    set Best = option{E}
                    set BestScore = Alignment
        Best?

    OnFire<public>(Agent:agent):void =
        if (P := player[Agent], R := Combat.FindRunner[P], Phase = 2, IsSpace()?, Combat.Standing(R)?):
            Now := SWNow()
            if (R.Overheated?):
                Combat.Notify(P, "Quad lasers overheated. Wait for cooling or use tactical reload.")
                return
            if (Now < R.FireReady):
                return
            set R.FireReady = Now + 0.35
            set R.Heat += 10.0
            if (R.Heat >= 100.0):
                set R.Overheated = true
            if (E := AimedTarget[R]):
                Base := 70.0 * (1.0 + 0.20 * SWF(QuadLasers))
                # Apply the same damage perks and on-hit effects as personal weapons.
                Combat.Deal(E, Base, option{P})
                if (E.Alive?):
                    Combat.OnPlayerHit(R, E, Base)
            else:
                Combat.Notify(P, "No target in your sights. Aim at an enemy or cycle to lock a target.")

    OnCycle<public>(Agent:agent):void =
        if (P := player[Agent], R := Combat.FindRunner[P], Phase = 2, IsSpace()?, Combat.Standing(R)?):
            var FirstID:int = 0
            var NextID:int = 0
            for (E : Combat.Enemies, E.Alive?):
                if (FirstID = 0):
                    set FirstID = E.ID
                if (NextID = 0, E.ID > R.LockedTarget):
                    set NextID = E.ID
            if (NextID = 0):
                set NextID = FirstID
            set R.LockedTarget = NextID
            if (NextID > 0):
                Combat.Notify(P, "Target lock: enemy {NextID}.")

    OnRepair<public>(Agent:agent):void =
        if (P := player[Agent], R := Combat.FindRunner[P], Phase = 2, IsSpace()?, Combat.Standing(R)?):
            if (Hull >= MaxHull):
                Combat.Notify(P, "Hull is already at full strength.")
            else if (SWNow() < RepairReady):
                Combat.Notify(P, "Repair systems cooling down.")
            else if (SWSpend(P, 1, 30)?):
                RepairShip(MaxHull * 0.30)
                set RepairReady = SWNow() + 5.0
                Broadcast("Hull repaired: {SWInt(Hull)}/{SWInt(MaxHull)}.")
            else:
                Combat.Notify(P, "Hull repair costs 30 Run Credits.")

    OnShield<public>(Agent:agent):void =
        if (P := player[Agent], R := Combat.FindRunner[P], Phase = 2, IsSpace()?, Combat.Standing(R)?):
            if (SWNow() >= ShieldBoostReady):
                set ShipShield = MaxShipShield
                set ShieldBoostReady = SWNow() + 20.0 * Combat.CooldownScale(R)
                Broadcast("Ship shields restored.")
            else:
                Combat.Notify(P, "Shield boost ready in {SWCeil(ShieldBoostReady - SWNow())}s.")

    OnMenu<public>(Agent:agent):void =
        if (P := player[Agent], R := Combat.FindRunner[P]):
            if (not R.Active?):
                if (R.ModalKind = 3):
                    Combat.CloseModal(R)
                else:
                    OpenHubMenu(P, Destination)
            else if (R.Life = 1):
                Combat.ShowDowned(R)
            else if (R.DraftOpen?):
                Combat.ShowDraft(R)
            else if (Phase = 4):
                ShowExtraction(R)
            else if (R.ModalKind = 5):
                Combat.CloseModal(R)
            else:
                Combat.BeginModal(R)
                var Rows:[]stack_box_slot = array{SWLabel("Run controls")}
                set Rows += array{Combat.Button(R, "Use path ability", 150, 0)}
                set Rows += array{Combat.Button(R, "Tactical reload", 150, 1)}
                if (IsSpace()?):
                    set Rows += array{Combat.Button(R, "Cycle target lock", 150, 2)}
                    set Rows += array{Combat.Button(R, "Fire quad lasers", 150, 3)}
                    set Rows += array{Combat.Button(R, "Repair hull - 30 Run Credits", 150, 4)}
                    set Rows += array{Combat.Button(R, "Restore ship shields", 150, 5)}
                set Rows += array{Combat.Button(R, "Holocron: restore health and shield (1)", 102, 0)}
                set Rows += array{Combat.Button(R, "Holocron: repair 35% ship hull (1)", 102, 1)}
                set Rows += array{Combat.Button(R, "Abandon run", 121, 0)}
                set Rows += array{Combat.Button(R, "Close", 134, 0)}
                Combat.PresentModal(R, 5, Rows)

    OnSmugglingStash<public>(Agent:agent):void =
        if (P := player[Agent], InHub(P)?):
            Ship := SWLoadShip(P)
            if (not Ship.SmugglingStashClaimed?):
                Updated := sw_ship_save{
                    SmugglingStashClaimed := true
                    MakeSWShipSave<constructor>(Ship)
                }
                if (SWSaveShip(P, Updated)?):
                    if (SWAddCurrency(P, 25, 0, 1)) {}
                    Combat.Notify(P, "Smuggling stash: +25 Beskar Credits and +1 Holocron.")

    # --- UI dispatch ----------------------------------------------------------
    UseHolocron<public>(R:sw_runner, Kind:int):void =
        if (not R.Active? or not Combat.Standing(R)? or Phase = 0):
            return
        if (Kind = 0):
            if (C := R.Player.GetFortCharacter[], C.IsActive[]):
                if (C.GetHealth() >= C.GetMaxHealth(), C.GetShield() >= C.GetMaxShield()):
                    Combat.Notify(R.Player, "Health and shield are already full.")
                    return
                if (SWSpend(R.Player, 2, 1)?):
                    Combat.Heal(R, C.GetMaxHealth())
                    Combat.AddShield(R, C.GetMaxShield())
                    Combat.Notify(R.Player, "Holocron used: health and shield restored.")
                else:
                    Combat.Notify(R.Player, "You need 1 Holocron.")
        else if (Kind = 1):
            if (Hull >= MaxHull):
                Combat.Notify(R.Player, "Hull is already at full strength.")
            else if (SWSpend(R.Player, 2, 1)?):
                RepairShip(MaxHull * 0.35)
                Combat.Notify(R.Player, "Holocron used: ship hull repaired.")
            else:
                Combat.Notify(R.Player, "You need 1 Holocron.")
        if (R.DraftOpen?):
            Combat.ShowDraft(R)

    Dispatch<public>(A:sw_ui_action):void =
        if (R := Combat.FindRunner[A.Player], R.Serial = A.Serial):
            if (A.Action = 100):
                Combat.Choose(R, A.Value, BossRoom)
            else if (A.Action = 101):
                Combat.Reroll(R, BossRoom)
            else if (A.Action = 102):
                UseHolocron(R, A.Value)
            else if (A.Action = 103):
                if (R.DraftOpen?, R.Life = 0):
                    if (SWAddCurrency(R.Player, 0, 40, 0)) {}
                    Combat.FinishDraft(R)
            else if (A.Action = 120):
                Revive(R, A.Value)
            else if (A.Action = 121):
                if (R.Active?):
                    ReturnPlayerToHub(R)
                    if (Combat.Crew().Length = 0):
                        EndRun("Run abandoned.", false)
            else if (A.Action = 130):
                SelectPath(R, A.Value)
            else if (A.Action = 131):
                OpenHubMenu(R.Player, A.Value)
            else if (A.Action = 132):
                if (not R.Active?, Phase = 0):
                    if (R.Ready?):
                        set R.Ready = false
                    else:
                        set R.Ready = true
                    ShowHubMenu(R)
            else if (A.Action = 133):
                Launch(R)
            else if (A.Action = 134):
                Combat.CloseModal(R)
            else if (A.Action = 135):
                if (not R.Active?, Phase = 0):
                    if (R.DirectLanding?):
                        set R.DirectLanding = false
                    else:
                        set R.DirectLanding = true
                    ShowHubMenu(R)
            else if (A.Action = 140):
                if (Phase = 4, R.Active?, SWLoadShip(R.Player).DeathStarCleared?):
                    ContinueEndless()
            else if (A.Action = 141):
                if (Phase = 4, R.Active?):
                    EndRun("Extraction complete.", true)
            else if (A.Action = 150):
                Combat.CloseModal(R)
                if (A.Value = 0):
                    OnAbility(R.Player)
                else if (A.Value = 1):
                    OnReload(R.Player)
                else if (A.Value = 2):
                    OnCycle(R.Player)
                else if (A.Value = 3):
                    OnFire(R.Player)
                else if (A.Value = 4):
                    OnRepair(R.Player)
                else if (A.Value = 5):
                    OnShield(R.Player)
            else if (A.Action >= 200 and A.Action < 300):
                CharacterUpgrades.HandleAction(R, A.Action, A.Value)
            else if (A.Action >= 300 and A.Action < 400):
                ShipUpgrades.HandleAction(R, A.Action, A.Value)
            else if (A.Action >= 400 and A.Action < 500):
                SupplyShop.HandleAction(R, A.Action, A.Value)

    # --- Main loop ------------------------------------------------------------
    Tick<public>(Delta:float):void =
        Combat.Tick(Delta)
        for (R : Combat.Runners, not R.Active?, R.ReturnOnRespawn?, not R.PendingHubReset?):
            set R.ReturnOnRespawn = false
            InventoryRemover.Remove(R.Player)
            HubReturnPad.Teleport(R.Player)
        Pending := Combat.Actions
        set Combat.Actions = array{}
        for (A : Pending):
            Dispatch(A)

        if (Phase = 0):
            return
        TickPlayers(Delta)
        if (Phase = 0):
            return

        Now := SWNow()
        if (Phase = 1):
            if (Now >= PhaseDeadline):
                BeginCurrentEncounter()
        else if (Phase = 2):
            TickSpace(Delta)
            if (Phase <> 2):
                return
            if (Combat.EncounterCleared(RequiredAdds, RequiredBosses)?):
                ClearCurrentEncounter()
            else if (Now >= SpawnDeadline):
                if (Combat.TotalSpawned(0) < RequiredAdds or Combat.TotalSpawned(1) < RequiredBosses):
                    if (SpawnRetries >= 3):
                        EndRun("Enemies failed to spawn. The crew returned to the freighter; check spawner settings.", false)
                    else:
                        set SpawnRetries += 1
                        set SpawnDeadline = Now + 15.0
                        if (Combat.TotalSpawned(0) < RequiredAdds):
                            for (S : ActiveAdds):
                                S.Disable()
                                S.Enable()
                        if (Combat.TotalSpawned(1) < RequiredBosses):
                            for (S : ActiveBosses):
                                S.Disable()
                                S.Enable()
                        Broadcast("Retrying enemy deployment.")
                else:
                    set SpawnDeadline = Now + 15.0
        else if (Phase = 3):
            var Open:int = 0
            for (R : Combat.Crew(), R.DraftOpen?):
                if (Now >= R.DraftDeadline):
                    Combat.TimeoutDraft(R, BossRoom)
                else:
                    set Open += 1
            if (Open = 0):
                AdvanceAfterDraft()
        else if (Phase = 4):
            if (Now >= PhaseDeadline):
                EndRun("Extraction complete.", true)

        if (Phase <> 0):
            for (R : Combat.Crew()):
                Save := SWLoad(R.Player)
                var Text:string = "{SWPlanetName(CurrentPlanet)} | Adds: {Combat.Living(0)} | Bosses: {Combat.Living(1)} | Run Credits: {Save.RunCredits} | Overshield: {SWInt(R.Overshield)}"
                if (IsSpace()?):
                    set Text = "Hull: {SWInt(Hull)}/{SWInt(MaxHull)} | Ship Shield: {SWInt(ShipShield)}/{SWInt(MaxShipShield)} | " + Text
                if (R.AbilityReady > Now):
                    set Text += " | Ability: {SWCeil(R.AbilityReady - Now)}s"
                else:
                    set Text += " | Ability ready"
                Combat.ShowStatus(R, Text)

using { /Fortnite.com/Devices }
using { /Fortnite.com/Characters }
using { /Fortnite.com/Game }
using { /Fortnite.com/UI }
using { /Verse.org/Simulation }
using { /Verse.org/Random }
using { /Verse.org/SpatialMath }
using { /UnrealEngine.com/Temporary/UI }
using { /UnrealEngine.com/Temporary/Diagnostics }

sw_perk<public> := struct:
    ID<public>:string
    Name<public>:string
    PathID<public>:int
    MaxStacks<public>:int
    Weight<public>:int
    Summary<public>:string

SWPerks<public>()<transacts>:[]sw_perk =
    array{
        sw_perk{ID := "J1", Name := "Lightfoot", PathID := 1, MaxStacks := 3, Weight := 100, Summary := "+8% movement speed"},
        sw_perk{ID := "J2", Name := "Safe Landing", PathID := 1, MaxStacks := 1, Weight := 100, Summary := "No fall damage, +10% jump height"},
        sw_perk{ID := "J3", Name := "Quickdraw", PathID := 1, MaxStacks := 2, Weight := 60, Summary := "+10% speed, +20% speed for 2s after reload"},
        sw_perk{ID := "J4", Name := "Clear Sight", PathID := 1, MaxStacks := 3, Weight := 60, Summary := "-12% cooldown"},
        sw_perk{ID := "J5", Name := "Shadowstep", PathID := 1, MaxStacks := 2, Weight := 30, Summary := "+15% speed, -15% reload"},
        sw_perk{ID := "J6", Name := "Vanishing Act", PathID := 1, MaxStacks := 1, Weight := 12, Summary := "Short escape burst when shield breaks"},
        sw_perk{ID := "M1", Name := "Sith Fury", PathID := 2, MaxStacks := 3, Weight := 100, Summary := "+8% damage"},
        sw_perk{ID := "M2", Name := "Burning Blade", PathID := 2, MaxStacks := 3, Weight := 100, Summary := "Hits burn for 4% of hit damage per second for 3s"},
        sw_perk{ID := "M3", Name := "Relentless Assault", PathID := 2, MaxStacks := 2, Weight := 60, Summary := "+12% damage, -10% reload"},
        sw_perk{ID := "M4", Name := "Overcharge", PathID := 2, MaxStacks := 3, Weight := 60, Summary := "Every 6th elimination detonates a 4m blast"},
        sw_perk{ID := "M5", Name := "Dark Focus", PathID := 2, MaxStacks := 2, Weight := 30, Summary := "+20% damage, +15% vs burning targets"},
        sw_perk{ID := "M6", Name := "Defy Death", PathID := 2, MaxStacks := 1, Weight := 12, Summary := "Once per run, lethal damage leaves you at 30% HP with 50 overshield"},
        sw_perk{ID := "H1", Name := "Stalwart Guard", PathID := 3, MaxStacks := 3, Weight := 100, Summary := "+20 max HP"},
        sw_perk{ID := "H2", Name := "Beskar Resolve", PathID := 3, MaxStacks := 3, Weight := 100, Summary := "-6% damage taken"},
        sw_perk{ID := "H3", Name := "Hold the Line", PathID := 3, MaxStacks := 2, Weight := 60, Summary := "+35 max HP, +10 shield at room start"},
        sw_perk{ID := "H4", Name := "Beskar Cache", PathID := 3, MaxStacks := 3, Weight := 60, Summary := "+15% run Credits, +10% Beskar Credits"},
        sw_perk{ID := "H5", Name := "Fortress Mind", PathID := 3, MaxStacks := 2, Weight := 30, Summary := "+50 max HP, -12% damage taken"},
        sw_perk{ID := "H6", Name := "Unbroken Aegis", PathID := 3, MaxStacks := 1, Weight := 12, Summary := "40 overshield at room start, +20% run Credits"},
        sw_perk{ID := "R1", Name := "Soothing Current", PathID := 4, MaxStacks := 3, Weight := 100, Summary := "+6 shield per elimination"},
        sw_perk{ID := "R2", Name := "Power Reservoir", PathID := 4, MaxStacks := 3, Weight := 100, Summary := "+15 max shield"},
        sw_perk{ID := "R3", Name := "Repair Trance", PathID := 4, MaxStacks := 2, Weight := 60, Summary := "Shield regenerates after 4s without taking damage"},
        sw_perk{ID := "R4", Name := "Focused Mind", PathID := 4, MaxStacks := 2, Weight := 60, Summary := "+15% damage at full shield"},
        sw_perk{ID := "R5", Name := "Sanctuary", PathID := 4, MaxStacks := 2, Weight := 30, Summary := "+40 shield on room clear, +20 max shield"},
        sw_perk{ID := "R6", Name := "Squad Bond", PathID := 4, MaxStacks := 1, Weight := 12, Summary := "Faster teammate revives; +1 solo self-revive per run"}
    }

sw_runner<public> := class:
    Player<public>:player
    var Active<public>:logic = false
    var Ready<public>:logic = false
    var PathID<public>:int = 1
    var Owned<public>:[]int = array{}
    # 0 standing, 1 downed, 2 out for the remainder of this encounter.
    var Life<public>:int = 0
    var DownedAt<public>:float = 0.0
    var ReviveProgress<public>:float = 0.0
    var AwaitingRespawn<public>:logic = false
    var PendingHubReset<public>:logic = false
    var FreeRevives<public>:int = 0
    var SoloRevives<public>:int = 0
    var DefyUsed<public>:logic = false
    var Kills<public>:int = 0
    var Hits<public>:int = 0
    var Overshield<public>:float = 0.0
    var LastHealth<public>:float = 100.0
    var LastShield<public>:float = 0.0
    var LastDamaged<public>:float = -100.0
    var ProtectedUntil<public>:float = 0.0
    var SpeedUntil<public>:float = 0.0
    var SpeedBurst<public>:float = 0.0
    var EvasiveUntil<public>:float = 0.0
    var SmokeUntil<public>:float = 0.0
    var SmokeReady<public>:float = 0.0
    var ShatterReady<public>:float = 0.0
    var AbilityReady<public>:float = 0.0
    var ReloadReady<public>:float = 0.0
    var DashReady<public>:float = 0.0
    var LoadedRounds<public>:int = 0
    var FireReady<public>:float = 0.0
    var Heat<public>:float = 0.0
    var Overheated<public>:logic = false
    var LockedTarget<public>:int = 0
    var AppliedSpeed<public>:float = -1.0
    var LastFall<public>:float = -100.0
    var Character<public>:?fort_character = false
    var Subscriptions<public>:[]cancelable = array{}
    var Modal<public>:?canvas = false
    var ModalKind<public>:int = 0
    var Serial<public>:int = 0
    var StatusPanel<public>:?canvas = false
    var StatusText<public>:string = ""
    var Offer<public>:[]int = array{}
    var DraftOpen<public>:logic = false
    var DraftDeadline<public>:float = 0.0
    var FreeRerolls<public>:int = 5
    var PaidRerolls<public>:int = 0
    var SelectedTrack<public>:int = 0
    var SelectedCurrency<public>:int = 0
    var DirectLanding<public>:logic = false
    var ReturnOnRespawn<public>:logic = false

sw_enemy<public> := class:
    ID<public>:int
    Agent<public>:agent
    Character<public>:fort_character
    # 0 = add, 1 = boss / primary objective.
    Role<public>:int
    Generation<public>:int
    var Alive<public>:logic = true
    var BurnDPS<public>:float = 0.0
    var BurnUntil<public>:float = 0.0
    var BurnOwner<public>:?player = false
    var LastAttacker<public>:?player = false
    var SlowUntil<public>:float = 0.0
    var StunUntil<public>:float = 0.0
    var Stunned<public>:logic = false
    var LastPosition<public>:vector3 = SWV(0.0, 0.0, 0.0)
    var Subscriptions<public>:[]cancelable = array{}

sw_ui_action<public> := struct:
    Player<public>:player
    Action<public>:int
    Value<public>:int
    Serial<public>:int

sw_ui_handler<public> := class:
    Owner<public>:sw_combat_engine
    Player<public>:player
    Action<public>:int
    Value<public>:int
    Serial<public>:int

    OnClick<public>(Msg:widget_message):void =
        if (Msg.Player = Player):
            Owner.QueueAction(Player, Action, Value, Serial)

sw_enemy_listener<public> := class:
    Owner<public>:sw_combat_engine
    Enemy<public>:sw_enemy

    OnDamage<public>(Result:damage_result):void =
        Owner.EnemyDamaged(Enemy, Result)

    OnEliminated<public>(Result:elimination_result):void =
        var Killer:?player = false
        if (K := Result.EliminatingCharacter?, A := K.GetAgent[], P := player[A]):
            set Killer = option{P}
        Owner.EnemyEliminated(Enemy, Killer)

sw_player_listener<public> := class:
    Owner<public>:sw_combat_engine
    Runner<public>:sw_runner
    Character<public>:fort_character

    OnDamage<public>(Result:damage_result):void =
        if (C := Runner.Character?, C = Character):
            Owner.PlayerDamaged(Runner, Result)

    OnEliminated<public>(Result:elimination_result):void =
        if (C := Runner.Character?, C = Character):
            set Runner.AwaitingRespawn = true
            Owner.MarkDowned(Runner)

    OnJump<public>(C:fort_character):void =
        if (Current := Runner.Character?, Current = Character):
            Owner.PlayerJumped(Runner)

sw_combat_engine<public> := class(creative_device):
    @editable PlayerSpeedModulator:movement_modulator_device = movement_modulator_device{}
    @editable EnemySpeedModulator:movement_modulator_device = movement_modulator_device{}
    @editable StatusHUD:hud_message_device = hud_message_device{}
    # One Ammo Granter used by the tactical reload action.
    @editable AmmoGranter:item_granter_device = item_granter_device{}
    @editable EliminationWeaponDrops:[]item_spawner_device = array{}
    @editable EliminationSupplyDrops:[]item_spawner_device = array{}
    @editable RoomClearWeaponDrops:[]item_spawner_device = array{}
    @editable BossWeaponDrops:[]item_spawner_device = array{}
    @editable ForceVFX:vfx_spawner_device = vfx_spawner_device{}
    @editable ForceAudio:audio_player_device = audio_player_device{}

    var Runners<public>:[]sw_runner = array{}
    var Enemies<public>:[]sw_enemy = array{}
    var Actions<public>:[]sw_ui_action = array{}
    var Generation<public>:int = 0
    var NextEnemyID<public>:int = 1
    var EncounterActive<public>:logic = false
    var ScriptDamage<public>:logic = false
    var DropCursor<public>:int = 0
    var BurnClock<public>:float = 0.0

    Notify<public>(Player:player, Text:string):void =
        StatusHUD.Show(Player, SWText.Dynamic(Text), ?DisplayTime := 4.0)

    FindRunner<public>(Player:player)<transacts><decides>:sw_runner =
        var Found:?sw_runner = false
        for (R : Runners, R.Player = Player):
            set Found = option{R}
        Found?

    EnsureRunner<public>(Player:player):sw_runner =
        if (Existing := FindRunner[Player]):
            return Existing
        New := sw_runner{Player := Player}
        set Runners += array{New}
        New

    RemoveRunner<public>(Player:player):void =
        if (R := FindRunner[Player]):
            CloseModal(R)
            CloseStatus(R)
            for (Sub : R.Subscriptions):
                Sub.Cancel()
        set Runners = for (R : Runners, R.Player <> Player):
            R
        set Actions = for (A : Actions, A.Player <> Player):
            A

    Count<public>(R:sw_runner, Perk:int)<transacts>:int =
        var N:int = 0
        for (P : R.Owned, P = Perk):
            set N += 1
        N

    CF<public>(R:sw_runner, Perk:int)<transacts>:float = SWF(Count(R, Perk))

    HasPathPerk<public>(R:sw_runner, PathID:int)<transacts>:logic =
        for (P : R.Owned):
            if (Def := SWPerks()[P], Def.PathID = PathID):
                return true
        false

    Synergy<public>(R:sw_runner, ID:int)<transacts>:logic =
        case (ID):
            1 => Both(R, 1, 2)
            2 => Both(R, 4, 3)
            3 => Both(R, 2, 4)
            4 => Both(R, 3, 1)
            5 => Both(R, 2, 3)
            6 => Both(R, 4, 1)
            _ => false

    Both<public>(R:sw_runner, A:int, B:int)<transacts>:logic =
        if (HasPathPerk(R, A)?, HasPathPerk(R, B)?):
            return true
        false

    Standing<public>(R:sw_runner)<transacts>:logic =
        if (R.Active?, R.Life = 0, not R.AwaitingRespawn?):
            return true
        false

    Crew<public>()<transacts>:[]sw_runner =
        for (R : Runners, R.Active?):
            R

    # --- UI -------------------------------------------------------------------
    CloseModal<public>(R:sw_runner):void =
        if (Existing := R.Modal?):
            SWRemovePanel(R.Player, Existing)
        set R.Modal = false
        set R.ModalKind = 0
        set R.Serial += 1

    CloseStatus<public>(R:sw_runner):void =
        if (Existing := R.StatusPanel?):
            SWRemovePanel(R.Player, Existing)
        set R.StatusPanel = false
        set R.StatusText = ""

    BeginModal<public>(R:sw_runner):int =
        CloseModal(R)
        R.Serial

    Button<public>(R:sw_runner, Text:string, Action:int, Value:int):stack_box_slot =
        Btn := button_regular{DefaultText := SWText.Dynamic(Text)}
        Handler := sw_ui_handler{Owner := Self, Player := R.Player, Action := Action, Value := Value, Serial := R.Serial}
        Btn.OnClick().Subscribe(Handler.OnClick)
        stack_box_slot{Widget := Btn}

    PresentModal<public>(R:sw_runner, Kind:int, Rows:[]stack_box_slot):void =
        Height := 70.0 + 52.0 * SWF(Rows.Length)
        if (Overlay := SWShowPanel[R.Player, Rows, Height, 0.5, true]):
            set R.Modal = option{Overlay}
            set R.ModalKind = Kind

    ShowStatus<public>(R:sw_runner, Text:string):void =
        if (R.StatusText = Text):
            return
        CloseStatus(R)
        if (Overlay := SWShowPanel[R.Player, array{SWLabel(Text)}, 80.0, 0.10, false]):
            set R.StatusPanel = option{Overlay}
            set R.StatusText = Text

    QueueAction<public>(Player:player, Action:int, Value:int, Serial:int):void =
        if (R := FindRunner[Player], R.Serial = Serial, R.Modal?):
            set Actions += array{sw_ui_action{Player := Player, Action := Action, Value := Value, Serial := Serial}}

    # --- Run and character state ----------------------------------------------
    MaxHealthFor<public>(R:sw_runner)<transacts>:float =
        Save := SWLoad(R.Player)
        var HP:float = 100.0 + 10.0 * SWF(Save.HPTier)
        set HP += 20.0 * CF(R, 12) + 35.0 * CF(R, 14) + 50.0 * CF(R, 16)
        if (R.PathID = 3):
            set HP += 10.0
        HP + 5.0 * SWF(Save.HolocronMastery)

    MaxShieldFor<public>(R:sw_runner)<transacts>:float =
        Save := SWLoad(R.Player)
        var Shield:float = 50.0 + 10.0 * SWF(Save.ShieldTier)
        set Shield += 15.0 * CF(R, 19) + 20.0 * CF(R, 22)
        if (R.PathID = 4):
            set Shield += 10.0
        Shield

    Snapshot<public>(R:sw_runner):void =
        if (C := R.Character?):
            set R.LastHealth = C.GetHealth()
            set R.LastShield = C.GetShield()

    BindCharacter<public>(R:sw_runner):void =
        if (C := R.Player.GetFortCharacter[], C.IsActive[]):
            var Changed:logic = true
            if (Old := R.Character?, Old = C):
                set Changed = false
            if (Changed?):
                for (Sub : R.Subscriptions):
                    Sub.Cancel()
                set R.Character = option{C}
                L := sw_player_listener{Owner := Self, Runner := R, Character := C}
                set R.Subscriptions = array{C.DamagedEvent().Subscribe(L.OnDamage), C.EliminatedEvent().Subscribe(L.OnEliminated), C.JumpedEvent().Subscribe(L.OnJump)}
                set R.AppliedSpeed = -1.0
                Snapshot(R)

    StartRunner<public>(R:sw_runner):void =
        Save := SWLoad(R.Player)
        set R.Active = true
        set R.Ready = false
        set R.PathID = SWClamp(Save.PathID, 1, 4)
        set R.Owned = array{}
        set R.Life = 0
        set R.DownedAt = 0.0
        set R.ReviveProgress = 0.0
        set R.AwaitingRespawn = false
        set R.PendingHubReset = false
        set R.FreeRevives = 1
        if (Save.RevivalTier >= 5):
            set R.FreeRevives = 2
        set R.SoloRevives = 0
        set R.DefyUsed = false
        set R.Kills = 0
        set R.Hits = 0
        set R.Overshield = SWF(Save.NextRunShield)
        set R.LastDamaged = -100.0
        set R.ProtectedUntil = SWNow() + 5.0
        set R.SpeedUntil = 0.0
        set R.SpeedBurst = 0.0
        set R.EvasiveUntil = 0.0
        set R.SmokeUntil = 0.0
        set R.SmokeReady = 0.0
        set R.ShatterReady = 0.0
        set R.AbilityReady = 0.0
        set R.ReloadReady = 0.0
        set R.DashReady = 0.0
        set R.LoadedRounds = 0
        set R.FireReady = 0.0
        set R.Heat = 0.0
        set R.Overheated = false
        set R.LockedTarget = 0
        set R.LastFall = -100.0
        set R.Offer = array{}
        set R.DraftOpen = false
        set R.FreeRerolls = 5
        set R.PaidRerolls = 0
        CloseModal(R)
        BindCharacter(R)
        ApplyStats(R, true)

    ApplyStats<public>(R:sw_runner, FullRestore:logic):void =
        if (C := R.Player.GetFortCharacter[], C.IsActive[]):
            OldHP := C.GetMaxHealth()
            NewHP := MaxHealthFor(R)
            NewShield := MaxShieldFor(R)
            C.SetMaxHealth(NewHP)
            C.SetMaxShield(NewShield)
            if (FullRestore?):
                C.SetHealth(NewHP)
                Save := SWLoad(R.Player)
                C.SetShield(Min(NewShield, 25.0 + 10.0 * SWF(Save.ShieldTier)))
            else if (NewHP > OldHP):
                C.SetHealth(Min(NewHP, C.GetHealth() + NewHP - OldHP))
            if (C.GetShield() > NewShield):
                C.SetShield(NewShield)
            Snapshot(R)
        RefreshSpeed(R)

    EndRunner<public>(R:sw_runner):void =
        set R.Active = false
        set R.Ready = false
        set R.Owned = array{}
        set R.Life = 0
        set R.DraftOpen = false
        set R.Offer = array{}
        set R.Overshield = 0.0
        set R.FreeRevives = 0
        set R.SoloRevives = 0
        set R.SpeedUntil = 0.0
        set R.SpeedBurst = 0.0
        set R.EvasiveUntil = 0.0
        set R.SmokeUntil = 0.0
        set R.ProtectedUntil = 0.0
        set R.LoadedRounds = 0
        set R.ReviveProgress = 0.0
        CloseModal(R)
        CloseStatus(R)
        set R.PendingHubReset = true
        RestoreHubCharacter(R)

    RestoreHubCharacter<public>(R:sw_runner):void =
        if (R.PendingHubReset?, C := R.Player.GetFortCharacter[], C.IsActive[]):
            C.Show()
            C.SetVulnerability(true)
            C.SetMaxHealth(100.0)
            C.SetHealth(100.0)
            C.SetMaxShield(100.0)
            C.SetShield(0.0)
            PlayerSpeedModulator.ClearMovementSpeed(R.Player)
            set R.AppliedSpeed = -1.0
            set R.PendingHubReset = false
            set R.AwaitingRespawn = false
            Snapshot(R)

    RefreshSpeed<public>(R:sw_runner):void =
        if (not R.Active?):
            return
        Save := SWLoad(R.Player)
        var Bonus:float = 0.02 * SWF(Save.ThrusterTier)
        if (R.PathID = 1):
            set Bonus += 0.06
        set Bonus += 0.08 * CF(R, 0) + 0.10 * CF(R, 2) + 0.15 * CF(R, 4)
        if (SWNow() < R.SpeedUntil):
            set Bonus += R.SpeedBurst
        if (SWNow() < R.EvasiveUntil):
            set Bonus += 0.20
        Speed := Min(1.80, 1.0 + Bonus)
        if (Speed <> R.AppliedSpeed):
            PlayerSpeedModulator.ClearMovementSpeed(R.Player)
            PlayerSpeedModulator.ApplyMovementSpeed(R.Player, movement_modulator_speed{SpeedMultiplier := Speed, Duration := 3600.0})
            set R.AppliedSpeed = Speed

    BurstSpeed<public>(R:sw_runner, Amount:float, Seconds:float):void =
        if (SWNow() >= R.SpeedUntil or Amount >= R.SpeedBurst):
            set R.SpeedBurst = Amount
        set R.SpeedUntil = Max(R.SpeedUntil, SWNow() + Seconds)
        RefreshSpeed(R)

    AddShield<public>(R:sw_runner, Amount:float):void =
        if (Standing(R)?, C := R.Player.GetFortCharacter[], C.IsActive[]):
            C.SetShield(Min(C.GetMaxShield(), C.GetShield() + Amount))
            Snapshot(R)

    AddOvershield<public>(R:sw_runner, Amount:float, Cap:float):void =
        if (R.Active?):
            set R.Overshield = Max(R.Overshield, Min(Cap, R.Overshield + Amount))

    Heal<public>(R:sw_runner, Amount:float):void =
        if (Standing(R)?, C := R.Player.GetFortCharacter[], C.IsActive[]):
            C.SetHealth(Min(C.GetMaxHealth(), C.GetHealth() + Amount))
            Snapshot(R)

    StartRoom<public>(R:sw_runner):void =
        set R.FreeRerolls = 5
        set R.PaidRerolls = 0
        set R.DraftOpen = false
        set R.Offer = array{}
        if (Standing(R)?):
            AddShield(R, 10.0 * CF(R, 14))
            if (Count(R, 17) > 0):
                AddOvershield(R, 40.0, 100.0)
            RefreshSpeed(R)

    ClearRoom<public>(R:sw_runner):void =
        AddShield(R, 40.0 * CF(R, 22))
        if (R.PathID = 4):
            for (Ally : Crew()):
                AddShield(Ally, 10.0)

    # --- Enemies --------------------------------------------------------------
    BeginEncounter<public>():void =
        ClearEnemies()
        set Generation += 1
        set EncounterActive = true

    RegisterEnemy<public>(Agent:agent, Role:int, Health:float):void =
        if (C := Agent.GetFortCharacter[]):
            if (not EncounterActive?):
                return
            for (Existing : Enemies, Existing.Alive?, Existing.Character = C):
                return
            C.SetMaxHealth(Health)
            C.SetHealth(Health)
            C.SetVulnerability(true)
            E := sw_enemy{ID := NextEnemyID, Agent := Agent, Character := C, Role := Role, Generation := Generation}
            set NextEnemyID += 1
            set E.LastPosition = SWPos(C)
            set Enemies += array{E}
            L := sw_enemy_listener{Owner := Self, Enemy := E}
            set E.Subscriptions = array{C.DamagedEvent().Subscribe(L.OnDamage), C.EliminatedEvent().Subscribe(L.OnEliminated)}

    ReleaseEnemy<public>(E:sw_enemy):void =
        if (E.Stunned?, E.Character.IsActive[]):
            E.Character.ReleaseFromStasis()
        set E.Stunned = false
        for (Sub : E.Subscriptions):
            Sub.Cancel()
        set E.Subscriptions = array{}

    ClearEnemies<public>():void =
        set EncounterActive = false
        for (E : Enemies):
            ReleaseEnemy(E)
            EnemySpeedModulator.ClearMovementSpeed(E.Agent)
            set E.Alive = false
        set Enemies = array{}

    Living<public>(Role:int)<transacts>:int =
        var N:int = 0
        for (E : Enemies, E.Alive?, E.Generation = Generation, E.Role = Role):
            set N += 1
        N

    TotalSpawned<public>(Role:int)<transacts>:int =
        var N:int = 0
        for (E : Enemies, E.Generation = Generation, E.Role = Role):
            set N += 1
        N

    Killed<public>(Role:int)<transacts>:int =
        var N:int = 0
        for (E : Enemies, not E.Alive?, E.Generation = Generation, E.Role = Role):
            set N += 1
        N

    EncounterCleared<public>(RequiredAdds:int, RequiredBosses:int)<transacts>:logic =
        if (not EncounterActive?):
            return false
        if (TotalSpawned(0) < RequiredAdds or TotalSpawned(1) < RequiredBosses):
            return false
        if (RequiredBosses > 0):
            if (Killed(1) < RequiredBosses or Living(1) > 0):
                return false
        if (Living(0) > 0 or Living(1) > 0):
            return false
        true

    FindAttackerEnemy<public>(Result:damage_result)<transacts><decides>:sw_enemy =
        I := Result.Instigator?
        A := I.GetInstigatorAgent[]
        var Found:?sw_enemy = false
        for (E : Enemies, E.Alive?, E.Agent = A):
            set Found = option{E}
        Found?

    # Scripted damage never recursively triggers on-hit perks.
    Deal<public>(E:sw_enemy, Amount:float, Attacker:?player):void =
        if (EncounterActive?, E.Alive?, E.Generation = Generation, Amount > 0.0, E.Character.IsActive[]):
            Previous := ScriptDamage
            set ScriptDamage = true
            if (P := Attacker?):
                set E.LastAttacker = option{P}
                E.Character.Damage(damage_args{Amount := Amount, Instigator := option{P}})
            else:
                E.Character.Damage(damage_args{Amount := Amount})
            set ScriptDamage = Previous

    DamageMultiplier<public>(R:sw_runner, E:sw_enemy)<transacts>:float =
        Save := SWLoad(R.Player)
        var Bonus:float = 0.05 * SWF(Save.DamageTier) + 0.03 * SWF(Save.HolocronMastery)
        set Bonus += 0.08 * CF(R, 6) + 0.12 * CF(R, 8) + 0.20 * CF(R, 10)
        if (R.PathID = 2, E.Character.GetHealth() > 0.80 * E.Character.GetMaxHealth()):
            set Bonus += 0.08
        if (SWNow() < E.BurnUntil):
            set Bonus += 0.15 * CF(R, 10)
        if (Count(R, 21) > 0, C := R.Player.GetFortCharacter[], C.GetShield() >= C.GetMaxShield()):
            set Bonus += 0.15 * CF(R, 21)
        if (Synergy(R, 2)?, SWNow() < E.SlowUntil):
            set Bonus += 0.10
        1.0 + Bonus

    EnemyDamaged<public>(E:sw_enemy, Result:damage_result):void =
        if (ScriptDamage? or not EncounterActive? or not E.Alive?):
            return
        if (Result.Amount <= 0.0):
            return
        if (I := Result.Instigator?, A := I.GetInstigatorAgent[], P := player[A], R := FindRunner[P], Standing(R)?):
            OnPlayerHit(R, E, Result.Amount)

    OnPlayerHit<public>(R:sw_runner, E:sw_enemy, Amount:float):void =
        set E.LastAttacker = option{R.Player}
        set R.Hits += 1
        var Multiplier:float = DamageMultiplier(R, E)
        if (R.LoadedRounds > 0):
            set Multiplier += 0.10
            set R.LoadedRounds -= 1
        Bonus := Amount * (Multiplier - 1.0)
        if (Bonus > 0.0):
            Deal(E, Bonus, option{R.Player})
        if (R.PathID = 1, SWMod(R.Hits, 4) = 0):
            Heal(R, 5.0)
        if (Count(R, 7) > 0, E.Alive?):
            ApplyBurn(R, E, Amount * Multiplier * 0.04 * CF(R, 7))

    ApplyBurn<public>(R:sw_runner, E:sw_enemy, DPS:float):void =
        set E.BurnDPS = Max(E.BurnDPS * BurnActiveFactor(E), DPS)
        set E.BurnUntil = SWNow() + 3.0
        set E.BurnOwner = option{R.Player}
        if (Synergy(R, 5)?):
            AddOvershield(R, 8.0, 50.0)

    BurnActiveFactor<public>(E:sw_enemy)<transacts>:float =
        if (SWNow() < E.BurnUntil):
            return 1.0
        0.0

    Slow<public>(E:sw_enemy, Seconds:float):void =
        if (E.Alive?):
            set E.SlowUntil = Max(E.SlowUntil, SWNow() + Seconds)
            EnemySpeedModulator.ApplyMovementSpeed(E.Agent, movement_modulator_speed{SpeedMultiplier := 0.75, Duration := Seconds})

    Stun<public>(E:sw_enemy, Seconds:float):void =
        if (E.Alive?, E.Character.IsActive[]):
            var Duration:float = Seconds
            if (E.Role = 1):
                set Duration = Seconds * 0.5
            set E.StunUntil = Max(E.StunUntil, SWNow() + Duration)
            if (not E.Stunned?):
                E.Character.PutInStasis(stasis_args{AllowTurning := false, AllowFalling := true, AllowEmotes := false})
                set E.Stunned = true

    AreaDamage<public>(Center:vector3, Radius:float, Amount:float, Attacker:?player, StunSeconds:float):void =
        for (E : Enemies, E.Alive?, Distance(SWPos(E.Character), Center) <= Radius):
            Deal(E, Amount, Attacker)
            if (StunSeconds > 0.0, E.Alive?):
                Stun(E, StunSeconds)

    AbilityScale<public>(R:sw_runner)<transacts>:float =
        Save := SWLoad(R.Player)
        1.0 + 0.05 * SWF(Save.DamageTier) + 0.03 * SWF(Save.HolocronMastery) + 0.08 * CF(R, 6) + 0.12 * CF(R, 8) + 0.20 * CF(R, 10)

    EnemyEliminated<public>(E:sw_enemy, Killer:?player):void =
        if (not EncounterActive? or not E.Alive? or E.Generation <> Generation):
            return
        set E.Alive = false
        if (E.Character.IsActive[]):
            set E.LastPosition = SWPos(E.Character)
        Position := E.LastPosition
        ReleaseEnemy(E)
        EnemySpeedModulator.ClearMovementSpeed(E.Agent)
        var Credited:?player = Killer
        if (P := Killer?, FindRunner[P]):
            set Credited = option{P}
        else:
            set Credited = E.LastAttacker
        if (P := Credited?, R := FindRunner[P], R.Active?):
            set R.Kills += 1
            Save := SWLoad(R.Player)
            Ship := SWLoadShip(R.Player)
            RunReward := SWPct(15, 100 + 15 * Count(R, 15) + 20 * Count(R, 17) + 5 * Ship.CargoHoldTier)
            BeskarReward := SWPct(5, 100 + 10 * Count(R, 15) + 5 * Save.SalvageTier + 5 * Ship.CargoHoldTier)
            if (SWAddCurrency(P, BeskarReward, RunReward, 0)) {}
            AddShield(R, 6.0 * CF(R, 18))
            if (R.PathID = 2):
                Heal(R, 5.0)
            if (Count(R, 9) > 0, SWMod(R.Kills, 6) = 0):
                AreaDamage(Position, 400.0, 50.0 * CF(R, 9) * AbilityScale(R), option{P}, 0.0)
                Effect()
            if (Synergy(R, 1)?, SWMod(R.Kills, 5) = 0):
                ForceStorm(R, Position)
            DropChance := Min(80, 30 + 5 * Save.LuckTier)
            if (E.Role = 1):
                DropFrom(BossWeaponDrops, Position)
                DropFrom(EliminationSupplyDrops, SWAdd(Position, SWV(100.0, 0.0, 0.0)))
            else if (GetRandomInt(1, 100) <= DropChance):
                set DropCursor += 1
                if (SWMod(DropCursor, 2) = 0):
                    DropFrom(EliminationWeaponDrops, Position)
                else:
                    DropFrom(EliminationSupplyDrops, Position)
        else:
            # Environmental eliminations still provide a supply drop occasionally.
            if (GetRandomInt(1, 100) <= 30):
                DropFrom(EliminationSupplyDrops, Position)

    ForceStorm<public>(R:sw_runner, Center:vector3):void =
        for (E : Enemies, E.Alive?, Distance(SWPos(E.Character), Center) <= 900.0):
            C := E.Character
            T := C.GetGlobalTransform()
            Pulled := SWAdd(Center, SWMul(SWSub(T.Translation, Center), 0.35))
            if (E.Role = 0):
                if (C.TeleportTo[Pulled, T.Rotation]) {}
            Deal(E, 60.0 * AbilityScale(R), option{R.Player})
            if (E.Alive?):
                Stun(E, 1.0)
        Effect()

    Effect<public>():void =
        ForceVFX.Restart()
        ForceAudio.Play()

    DropFrom<public>(Drops:[]item_spawner_device, Position:vector3):void =
        if (Drops.Length > 0):
            Index := SWMod(GetRandomInt(0, Drops.Length - 1), Drops.Length)
            if (Item := Drops[Index]):
                T := Item.GetGlobalTransform()
                Item.SetGlobalTransform(transform{Translation := SWAdd(Position, SWV(0.0, 0.0, 80.0)), Rotation := T.Rotation, Scale := T.Scale})
                Item.Enable()
                Item.SetEnableRespawnTimer(false)
                Item.SpawnItem()
                Item.CycleToNextItem()

    DropClearLoot<public>(Position:vector3, Boss:logic):void =
        DropFrom(RoomClearWeaponDrops, Position)
        DropFrom(EliminationSupplyDrops, SWAdd(Position, SWV(150.0, 0.0, 0.0)))
        if (Boss?):
            DropFrom(BossWeaponDrops, SWAdd(Position, SWV(-150.0, 0.0, 0.0)))

    # --- Incoming damage and downed state -------------------------------------
    PlayerDamaged<public>(R:sw_runner, Result:damage_result):void =
        if (not R.Active?):
            Snapshot(R)
            return
        if (C := R.Character?, Result.Amount > 0.0):
            Now := SWNow()
            if (R.Life <> 0):
                Snapshot(R)
                return
            var Reduction:float = 0.06 * CF(R, 13) + 0.12 * CF(R, 16)
            if (R.PathID = 3):
                set Reduction += 0.06
            if (Now < R.EvasiveUntil):
                set Reduction += 0.30
            if (Now < R.SmokeUntil):
                set Reduction += 0.50
            set Reduction = Min(0.75, Reduction)
            var Prevented:float = Result.Amount * Reduction
            var FallDamage:logic = false
            if (Count(R, 1) > 0, Now - R.LastFall <= 1.5):
                if (Result.Instigator?):
                    set FallDamage = false
                else:
                    set FallDamage = true
            if (FallDamage? or Now < R.ProtectedUntil):
                set Prevented = Result.Amount
            Remaining := Max(0.0, Result.Amount - Prevented)
            Absorbed := Min(R.Overshield, Remaining)
            set R.Overshield -= Absorbed
            set Prevented += Absorbed

            HealthLost := Max(0.0, R.LastHealth - C.GetHealth())
            ShieldLost := Max(0.0, R.LastShield - C.GetShield())
            RestoreHealth := Min(HealthLost, Prevented)
            RestoreShield := Min(ShieldLost, Max(0.0, Prevented - RestoreHealth))
            if (C.IsActive[], not C.IsDownButNotOut[]):
                if (RestoreHealth > 0.0):
                    C.SetHealth(Min(C.GetMaxHealth(), C.GetHealth() + RestoreHealth))
                if (RestoreShield > 0.0):
                    C.SetShield(Min(C.GetMaxShield(), C.GetShield() + RestoreShield))
            set R.LastDamaged = Now

            if (E := FindAttackerEnemy[Result]):
                if (Synergy(R, 2)?):
                    Slow(E, 2.0)

            if (R.LastShield > 0.0, C.GetShield() <= 0.0):
                if (Count(R, 5) > 0):
                    BurstSpeed(R, 0.40, 3.0)
                    C.Hide()
                    set R.SmokeUntil = Max(R.SmokeUntil, Now + 1.5)
                if (Synergy(R, 6)?):
                    set R.EvasiveUntil = Now + 1.5
                    RefreshSpeed(R)

            if (Synergy(R, 3)?, Now >= R.SmokeReady):
                set R.SmokeReady = Now + 8.0
                set R.SmokeUntil = Now + 1.5
                C.Hide()
                for (E : Enemies, E.Alive?, Distance(SWPos(E.Character), SWPos(C)) <= 800.0):
                    Stun(E, 1.5)
            Snapshot(R)

    MarkDowned<public>(R:sw_runner):void =
        if (not R.Active?):
            return
        if (R.Life <> 0):
            return
        set R.Life = 1
        set R.DownedAt = SWNow()
        set R.ReviveProgress = 0.0
        set R.Overshield = 0.0
        if (C := R.Character?, C.IsActive[]):
            C.Show()
        ShowDowned(R)

    ShowDowned<public>(R:sw_runner):void =
        if (not R.Active? or R.Life <> 1):
            return
        BeginModal(R)
        Save := SWLoad(R.Player)
        var Rows:[]stack_box_slot = array{SWLabel("You are down. A nearby teammate can revive you.")}
        if (R.FreeRevives > 0):
            set Rows += array{Button(R, "Use Free Revive ({R.FreeRevives} left)", 120, 0)}
        if (R.SoloRevives > 0):
            set Rows += array{Button(R, "Use Squad Bond Revive ({R.SoloRevives} left)", 120, 1)}
        if (Save.ReviveTokens > 0):
            set Rows += array{Button(R, "Use stored Revive Token ({Save.ReviveTokens} left)", 120, 2)}
        if (Save.Holocrons >= 2):
            set Rows += array{Button(R, "Revive for 2 Holocrons", 120, 3)}
        set Rows += array{Button(R, "Abandon run and return to the freighter", 121, 0)}
        PresentModal(R, 2, Rows)

    PlayerJumped<public>(R:sw_runner):void =
        if (Standing(R)?, Count(R, 1) > 0, C := R.Player.GetFortCharacter[]):
            V := C.GetLinearVelocity()
            # Jump height is proportional to vertical velocity squared.
            C.SetLinearVelocity(SWV(V.Forward, V.Left, Max(V.Up, 4.2) * 1.0488))

    CooldownScale<public>(R:sw_runner)<transacts>:float =
        var Scale:float = 1.0 - 0.12 * CF(R, 3)
        if (R.PathID = 4):
            set Scale -= 0.08
        Max(0.30, Scale)

    ReloadScale<public>(R:sw_runner)<transacts>:float =
        Max(0.40, 1.0 - 0.15 * CF(R, 4) - 0.10 * CF(R, 8))

    NearestEnemy<public>(Position:vector3, Radius:float)<transacts><decides>:sw_enemy =
        var Best:?sw_enemy = false
        var BestDistance:float = Radius + 1.0
        for (E : Enemies, E.Alive?):
            D := Distance(Position, SWPos(E.Character))
            if (D <= Radius, D < BestDistance):
                set Best = option{E}
                set BestDistance = D
        Best?

    UseAbility<public>(R:sw_runner):void =
        if (not Standing(R)? or not EncounterActive?):
            return
        Now := SWNow()
        if (Now < R.AbilityReady):
            Notify(R.Player, "Ability ready in {SWCeil(R.AbilityReady - Now)}s.")
            return
        if (C := R.Player.GetFortCharacter[], C.IsActive[]):
            Center := SWPos(C)
            Scale := AbilityScale(R)
            var BaseCooldown:float = 12.0
            if (R.PathID = 1):
                AreaDamage(Center, 700.0, 45.0 * Scale, option{R.Player}, 1.0)
                AddShield(R, 20.0)
            else if (R.PathID = 2):
                AreaDamage(Center, 600.0, 55.0 * Scale, option{R.Player}, 0.0)
                for (E : Enemies, E.Alive?, Distance(SWPos(E.Character), Center) <= 600.0):
                    ApplyBurn(R, E, 8.0 * Scale)
                Heal(R, 20.0)
            else if (R.PathID = 3):
                set BaseCooldown = 10.0
                if (E := NearestEnemy[Center, 3000.0]):
                    AreaDamage(SWPos(E.Character), 450.0, 80.0 * Scale, option{R.Player}, 0.5)
                else:
                    AreaDamage(Center, 600.0, 40.0 * Scale, option{R.Player}, 0.0)
            else:
                for (Ally : Crew()):
                    Heal(Ally, 25.0)
                    AddShield(Ally, 20.0)
                AreaDamage(Center, 600.0, 25.0 * Scale, option{R.Player}, 0.0)
            set R.AbilityReady = Now + BaseCooldown * CooldownScale(R)
            Effect()

    TacticalReload<public>(R:sw_runner):void =
        if (not Standing(R)? or not EncounterActive?):
            return
        Now := SWNow()
        if (Now < R.ReloadReady):
            Notify(R.Player, "Tactical reload ready in {SWCeil(R.ReloadReady - Now)}s.")
            return
        AmmoGranter.GrantItem(R.Player)
        set R.LoadedRounds = 5
        set R.Heat = 0.0
        set R.Overheated = false
        set R.ReloadReady = Now + 12.0 * ReloadScale(R)
        if (Count(R, 2) > 0):
            BurstSpeed(R, 0.20 * CF(R, 2), 2.0)
        Shatter(R)
        Notify(R.Player, "Tactical reload: ammunition supplied; next 5 hits deal +10% damage.")

    Dash<public>(R:sw_runner):void =
        if (not Standing(R)? or not EncounterActive?):
            return
        Now := SWNow()
        if (Now < R.DashReady):
            return
        if (C := R.Player.GetFortCharacter[], C.IsActive[]):
            F := C.GetViewRotation().GetForwardAxis()
            Flat := SWUnit(SWV(F.Forward, F.Left, 0.0))
            V := C.GetLinearVelocity()
            C.SetLinearVelocity(SWV(Flat.Forward * 12.0, Flat.Left * 12.0, V.Up))
            set R.DashReady = Now + 4.0 * CooldownScale(R)
            Shatter(R)

    Shatter<public>(R:sw_runner):void =
        Now := SWNow()
        if (Synergy(R, 4)?, Now >= R.ShatterReady, C := R.Player.GetFortCharacter[]):
            set R.ShatterReady = Now + 3.0
            AreaDamage(SWPos(C), 500.0, 25.0 * AbilityScale(R), option{R.Player}, 1.5)
            Effect()

    Tick<public>(Delta:float):void =
        Now := SWNow()
        set BurnClock += Delta
        var DoBurn:logic = false
        if (BurnClock >= 1.0):
            set BurnClock -= 1.0
            set DoBurn = true
        for (E : Enemies, E.Alive?):
            if (E.Character.IsActive[]):
                set E.LastPosition = SWPos(E.Character)
            if (E.Stunned?, Now >= E.StunUntil):
                E.Character.ReleaseFromStasis()
                set E.Stunned = false
            if (DoBurn?, E.BurnUntil > 0.0):
                if (Now <= E.BurnUntil + 0.01):
                    Deal(E, E.BurnDPS, E.BurnOwner)
                if (Now >= E.BurnUntil):
                    set E.BurnUntil = 0.0
                    set E.BurnDPS = 0.0

        for (R : Runners):
            BindCharacter(R)
            if (R.Active?):
                if (C := R.Player.GetFortCharacter[], C.IsActive[]):
                    if (C.IsFalling[]):
                        set R.LastFall = Now
                    if (Now >= R.SmokeUntil):
                        C.Show()
                    if (C.IsDownButNotOut[], R.Life = 0):
                        MarkDowned(R)
                    if (Standing(R)?):
                        if (Count(R, 20) > 0, Now - R.LastDamaged >= 4.0, DoBurn?):
                            AddShield(R, 5.0 * CF(R, 20))
                    if (C.IsActive[]):
                        # Preserve damage snapshots only after processing; external healing is allowed.
                        Snapshot(R)
                set R.Heat = Max(0.0, R.Heat - 12.0 * Delta)
                if (R.Overheated?, R.Heat <= 30.0):
                    set R.Overheated = false
                RefreshSpeed(R)
            else:
                RestoreHubCharacter(R)

    # --- Draft ----------------------------------------------------------------
    OpenDraft<public>(R:sw_runner, Boss:logic):void =
        if (not R.Active?):
            return
        set R.DraftOpen = true
        set R.DraftDeadline = SWNow() + 20.0
        set R.Offer = RollOffer(R, Boss, array{})
        if (R.Life = 0):
            ShowDraft(R)

    Contains<public>(Values:[]int, Value:int)<transacts>:logic =
        for (V : Values, V = Value):
            return true
        false

    SameOffer<public>(A:[]int, B:[]int)<transacts>:logic =
        if (A.Length <> B.Length):
            return false
        for (V : A):
            if (not Contains(B, V)?):
                return false
        true

    RollOffer<public>(R:sw_runner, Boss:logic, Previous:[]int):[]int =
        Save := SWLoad(R.Player)
        var Result:[]int = RollOnce(R, Boss)
        # Retry a bounded number of times to avoid an identical reroll.
        for (Attempt := 1..8):
            if (SameOffer(Result, Previous)?):
                set Result = RollOnce(R, Boss)
        ReviveChance := Min(38, 8 + 3 * Save.RevivalTier)
        if (Result.Length > 0, GetRandomInt(1, 100) <= ReviveChance):
            # -1 is a Free Revive card.
            var Changed:[]int = array{-1}
            for (I := 1..Result.Length - 1):
                if (V := Result[I]):
                    set Changed += array{V}
            set Result = Changed
        Result

    RollOnce<public>(R:sw_runner, Boss:logic):[]int =
        Save := SWLoad(R.Player)
        Pool := SWPerks()
        var Result:[]int = array{}
        for (Slot := 1..3):
            var Total:int = 0
            var Weights:[]int = array{}
            for (I -> Def : Pool):
                var W:int = 0
                if (Count(R, I) < Def.MaxStacks, not Contains(Result, I)?):
                    set W = Def.Weight
                    if (Def.PathID = R.PathID):
                        set W = SWPct(W, 120)
                    if (Def.Weight <= 60):
                        set W += SWPct(W, 5 * Save.LuckTier)
                        if (Boss?):
                            set W *= 2
                    set W = Max(1, W)
                set Weights += array{W}
                set Total += W
            if (Total > 0):
                var Roll:int = GetRandomInt(1, Total)
                var Picked:logic = false
                for (I -> W : Weights, not Picked?):
                    if (W > 0):
                        set Roll -= W
                        if (Roll <= 0):
                            set Result += array{I}
                            set Picked = true
        Result

    RerollCost<public>(R:sw_runner)<transacts>:int =
        if (R.FreeRerolls > 0):
            return 0
        var Base:int = 300
        if (R.PaidRerolls = 0):
            set Base = 75
        else if (R.PaidRerolls = 1):
            set Base = 150
        Save := SWLoad(R.Player)
        Discount := Min(30, 3 * Save.NavInsightTier)
        SWPct(Base, 100 - Discount)

    ShowDraft<public>(R:sw_runner):void =
        if (not R.Active? or not R.DraftOpen? or R.Life <> 0):
            return
        BeginModal(R)
        Save := SWLoad(R.Player)
        Remaining := Max(0, SWCeil(R.DraftDeadline - SWNow()))
        var Rows:[]stack_box_slot = array{SWLabel("Choose a reward - {Remaining}s | Run Credits: {Save.RunCredits} | Holocrons: {Save.Holocrons}")}
        Pool := SWPerks()
        for (Slot -> Choice : R.Offer):
            if (Choice = -1):
                set Rows += array{Button(R, "Free Revive - gain one revive for this run", 100, Slot)}
            else if (Def := Pool[Choice]):
                set Rows += array{Button(R, "{Def.ID} {Def.Name} ({Count(R, Choice)}/{Def.MaxStacks}): {Def.Summary}", 100, Slot)}
        if (R.FreeRerolls > 0):
            set Rows += array{Button(R, "Free Reroll ({R.FreeRerolls} left)", 101, 0)}
        else:
            set Rows += array{Button(R, "Reroll for {RerollCost(R)} Run Credits", 101, 0)}
        set Rows += array{Button(R, "Holocron: restore full health and shield (1)", 102, 0)}
        set Rows += array{Button(R, "Holocron: repair 35% ship hull (1)", 102, 1)}
        set Rows += array{Button(R, "Skip reward - take 40 Run Credits", 103, 0)}
        PresentModal(R, 1, Rows)

    Choose<public>(R:sw_runner, Slot:int, Boss:logic):void =
        if (not R.Active? or not R.DraftOpen? or R.Life <> 0):
            return
        if (Choice := R.Offer[Slot]):
            if (Choice = -1):
                set R.FreeRevives += 1
            else if (Def := SWPerks()[Choice], Count(R, Choice) < Def.MaxStacks):
                set R.Owned += array{Choice}
                if (Choice = 23):
                    set R.SoloRevives += 1
                ApplyStats(R, false)
                Notify(R.Player, "Acquired {Def.Name}: {Def.Summary}")
            FinishDraft(R)

    FinishDraft<public>(R:sw_runner):void =
        set R.DraftOpen = false
        set R.Offer = array{}
        if (R.ModalKind = 1):
            CloseModal(R)

    Reroll<public>(R:sw_runner, Boss:logic):void =
        if (not R.Active? or not R.DraftOpen? or R.Life <> 0):
            return
        if (SWNow() >= R.DraftDeadline):
            return
        var Allowed:logic = false
        if (R.FreeRerolls > 0):
            set R.FreeRerolls -= 1
            set Allowed = true
        else:
            Cost := RerollCost(R)
            if (SWSpend(R.Player, 1, Cost)?):
                set R.PaidRerolls += 1
                set Allowed = true
        if (Allowed?):
            set R.Offer = RollOffer(R, Boss, R.Offer)
            ShowDraft(R)
        else:
            Notify(R.Player, "Not enough Run Credits to reroll.")

    TimeoutDraft<public>(R:sw_runner, Boss:logic):void =
        if (R.DraftOpen?):
            if (R.Life = 0, R.Offer.Length > 0):
                Choose(R, 0, Boss)
            else if (Choice := R.Offer[0]):
                # Downed players still receive a deterministic reward at timeout.
                if (Choice = -1):
                    set R.FreeRevives += 1
                else if (Def := SWPerks()[Choice], Count(R, Choice) < Def.MaxStacks):
                    set R.Owned += array{Choice}
                    if (Choice = 23):
                        set R.SoloRevives += 1
                FinishDraft(R)
            FinishDraft(R)

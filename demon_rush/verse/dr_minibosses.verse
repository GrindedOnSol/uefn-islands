using { /Fortnite.com/Devices }
using { /Fortnite.com/Characters }
using { /Fortnite.com/Game }
using { /Verse.org/Simulation }
using { /Verse.org/SpatialMath }
using { /UnrealEngine.com/Temporary/Diagnostics }

# =============================================================================
# dr_minibosses.verse - Demon Rush minibosses, target UEFN 44.10
# Round 2: Demon Kado Thorne. Round 3: The Caretaker.
# Endless waves bring both back with escalating health, damage and attacks.
# Numeric tuning and Endless scheduling are adaptations; see BLUEPRINT_AND_WIRING.md.
# All rewards are in-game loot, score and Monster Parts. No purchases.
# =============================================================================

dr_mini_kind<public> := enum{Kado, Caretaker}

dr_mini_text<public> := module:
    dr_mini_Line<public><localizes>(Text:string):message = "{Text}"

dr_mini_Div(A:float, B:float)<transacts>:float =
    if (B > 0.000001 or B < -0.000001):
        return (A / B) or 0.0
    0.0

dr_mini_V(F:float, L:float, U:float)<transacts>:vector3 =
    vector3{Forward := F, Left := L, Up := U}

dr_mini_Add(A:vector3, B:vector3)<transacts>:vector3 =
    dr_mini_V(A.Forward + B.Forward, A.Left + B.Left, A.Up + B.Up)

dr_mini_Sub(A:vector3, B:vector3)<transacts>:vector3 =
    dr_mini_V(A.Forward - B.Forward, A.Left - B.Left, A.Up - B.Up)

dr_mini_Mul(A:vector3, S:float)<transacts>:vector3 =
    dr_mini_V(A.Forward * S, A.Left * S, A.Up * S)

dr_mini_Unit(A:vector3, Fallback:vector3)<transacts>:vector3 =
    Len := A.Length()
    if (Len > 0.001):
        return dr_mini_Mul(A, dr_mini_Div(1.0, Len))
    Fallback

dr_mini_Flat(A:vector3)<transacts>:vector3 =
    dr_mini_V(A.Forward, A.Left, 0.0)

dr_mini_Ring(Index:int)<transacts>:vector3 =
    case (Mod[Max(0, Index), 8] or 0):
        0 => dr_mini_V(1.0, 0.0, 0.0)
        1 => dr_mini_V(0.7071, 0.7071, 0.0)
        2 => dr_mini_V(0.0, 1.0, 0.0)
        3 => dr_mini_V(-0.7071, 0.7071, 0.0)
        4 => dr_mini_V(-1.0, 0.0, 0.0)
        5 => dr_mini_V(-0.7071, -0.7071, 0.0)
        6 => dr_mini_V(0.0, -1.0, 0.0)
        _ => dr_mini_V(0.7071, -0.7071, 0.0)

dr_mini_Facing(Dir:vector3)<transacts>:rotation =
    MakeShortestRotationBetween(dr_mini_V(1.0, 0.0, 0.0), dr_mini_Unit(Dir, dr_mini_V(1.0, 0.0, 0.0)))

# Distance from Point to the segment Start -> End.
dr_mini_SegmentDistance(Point:vector3, Start:vector3, End:vector3)<transacts>:float =
    D := dr_mini_Sub(End, Start)
    L2 := DotProduct(D, D)
    if (L2 < 0.001):
        return Distance(Point, Start)
    T := Max(0.0, Min(1.0, dr_mini_Div(DotProduct(dr_mini_Sub(Point, Start), D), L2)))
    Distance(Point, dr_mini_Add(Start, dr_mini_Mul(D, T)))

# State: 0 idle, 1 waiting, 2 spawning, 3 alive, 4 defeated, 5 failed.
dr_mini_slot := class:
    Index:int
    Kind:dr_mini_kind
    var State:int = 0
    var Agent:?agent = false
    var Character:?fort_character = false
    var Subscriptions:[]cancelable = array{}
    var Enraged:logic = false
    var ApplyingBonus:logic = false
    var Telegraphing:logic = false
    var TelegraphChestHits:int = 0
    var StaggerUntil:float = 0.0
    var AttackCount:int = 0
    var TargetCursor:int = 0
    var Frozen:logic = false

dr_mini_listener := class:
    Owner:dr_mini_controller
    Index:int

    OnTrigger(MaybeAgent:?agent):void =
        Owner.dr_mini_HandleTrigger(Index)

    OnSpawned(Agent:agent):void =
        Owner.dr_mini_HandleSpawned(Index, Agent)

    OnEliminated(Result:device_ai_interaction_result):void =
        Owner.dr_mini_HandleEliminated(Index, Result)

dr_mini_character_listener := class:
    Owner:dr_mini_controller
    Slot:dr_mini_slot
    Character:fort_character
    Token:int

    OnDamage(Result:damage_result):void =
        Owner.dr_mini_HandleDamage(Slot, Character, Token, Result)

    OnEliminated(Result:elimination_result):void =
        var Killer:?agent = false
        if (K := Result.EliminatingCharacter?, A := K.GetAgent[]):
            set Killer = option{A}
        Owner.dr_mini_HandleCharacterEliminated(Slot, Character, Token, Killer)

dr_mini_controller<public> := class(creative_device):

    # --- Input triggers -------------------------------------------------------
    @editable dr_mini_Round2StartTrigger:trigger_device = trigger_device{}
    @editable dr_mini_Round3StartTrigger:trigger_device = trigger_device{}
    @editable dr_mini_KadoSpawnTrigger:trigger_device = trigger_device{}
    @editable dr_mini_CaretakerSpawnTrigger:trigger_device = trigger_device{}
    @editable dr_mini_EndlessWaveTrigger:trigger_device = trigger_device{}
    @editable dr_mini_EndEncounterTrigger:trigger_device = trigger_device{}
    @editable dr_mini_ResetRunTrigger:trigger_device = trigger_device{}

    # --- Output triggers ------------------------------------------------------
    @editable dr_mini_KadoDefeatedOutputs:[]trigger_device = array{}
    @editable dr_mini_CaretakerDefeatedOutputs:[]trigger_device = array{}
    @editable dr_mini_EncounterClearedOutputs:[]trigger_device = array{}
    @editable dr_mini_SpawnFailedOutputs:[]trigger_device = array{}

    # --- Dedicated boss spawners ---------------------------------------------
    @editable dr_mini_KadoSpawner:guard_spawner_device = guard_spawner_device{}
    @editable dr_mini_CaretakerSpawner:npc_spawner_device = npc_spawner_device{}
    @editable dr_mini_EndlessKadoSpawner:guard_spawner_device = guard_spawner_device{}
    @editable dr_mini_EndlessCaretakerSpawner:npc_spawner_device = npc_spawner_device{}

    # --- Loot and rewards -----------------------------------------------------
    @editable dr_mini_KadoLoot:[]item_spawner_device = array{}
    @editable dr_mini_CaretakerLoot:[]item_spawner_device = array{}
    @editable dr_mini_ScoreManager:score_manager_device = score_manager_device{}
    @editable dr_mini_GrantMonsterParts:logic = true

    # --- Presentation ---------------------------------------------------------
    @editable dr_mini_AnnounceHUD:hud_message_device = hud_message_device{}
    @editable dr_mini_WarningHUD:hud_message_device = hud_message_device{}
    @editable dr_mini_MinigunAudio:audio_player_device = audio_player_device{}
    @editable dr_mini_WarningAudio:audio_player_device = audio_player_device{}
    @editable dr_mini_LaserAudio:audio_player_device = audio_player_device{}
    @editable dr_mini_SlamAudio:audio_player_device = audio_player_device{}
    @editable dr_mini_LootAudio:audio_player_device = audio_player_device{}
    @editable dr_mini_MinigunVFX:[]vfx_spawner_device = array{}
    @editable dr_mini_SlamVFX:[]vfx_spawner_device = array{}
    @editable dr_mini_LootVFX:[]vfx_spawner_device = array{}
    @editable dr_mini_ChestMarker:[]creative_prop = array{}
    @editable dr_mini_LaserWarningProps:[]creative_prop = array{}
    @editable dr_mini_LaserFireProps:[]creative_prop = array{}
    @editable dr_mini_Laser2WarningProps:[]creative_prop = array{}
    @editable dr_mini_Laser2FireProps:[]creative_prop = array{}
    @editable dr_mini_SlamWarningProps:[]creative_prop = array{}
    @editable dr_mini_CoverProps:[]creative_prop = array{}

    # --- Storm and knockback --------------------------------------------------
    # Each movement modulator points along its own forward axis toward the storm.
    @editable dr_mini_KnockbackDevices:[]movement_modulator_device = array{}
    @editable dr_mini_EndlessKnockbackDevices:[]movement_modulator_device = array{}
    @editable dr_mini_CaretakerSafeCenter:trigger_device = trigger_device{}
    @editable dr_mini_EndlessSafeCenter:trigger_device = trigger_device{}
    @editable dr_mini_CaretakerSafeRadius:float = 3200.0
    @editable dr_mini_EndlessSafeRadius:float = 3500.0

    # --- General tuning -------------------------------------------------------
    @editable dr_mini_CampaignSpawnDelay:float = 15.0
    @editable dr_mini_EndlessSpawnDelay:float = 8.0
    @editable dr_mini_SpawnTimeout:float = 10.0
    @editable dr_mini_KadoHealth:float = 2500.0
    @editable dr_mini_CaretakerHealth:float = 4500.0
    @editable dr_mini_HealthPerExtraPlayer:float = 0.5
    @editable dr_mini_EnrageHealthRatio:float = 0.5

    # --- Kado tuning ----------------------------------------------------------
    @editable dr_mini_MinigunDamage:float = 4.0
    @editable dr_mini_MinigunRange:float = 4500.0
    @editable dr_mini_MinigunWidth:float = 110.0
    @editable dr_mini_MinigunTicks:int = 8
    @editable dr_mini_MinigunTickSeconds:float = 0.25
    @editable dr_mini_MinigunSpinUp:float = 1.0
    @editable dr_mini_MinigunCooldown:float = 2.5

    # --- Caretaker tuning -----------------------------------------------------
    @editable dr_mini_ChestHeight:float = 100.0
    @editable dr_mini_ChestForwardOffset:float = 80.0
    @editable dr_mini_ChestRadius:float = 110.0
    @editable dr_mini_ChestMultiplier:float = 2.0
    @editable dr_mini_ChestTelegraphMultiplier:float = 2.5
    @editable dr_mini_ChestStaggerMultiplier:float = 3.0
    @editable dr_mini_ChestInterruptHits:int = 4
    @editable dr_mini_StaggerSeconds:float = 2.0
    @editable dr_mini_LaserDamage:float = 40.0
    @editable dr_mini_LaserRange:float = 5000.0
    @editable dr_mini_LaserWidth:float = 140.0
    @editable dr_mini_LaserTelegraph:float = 1.8
    @editable dr_mini_SlamDamage:float = 25.0
    @editable dr_mini_SlamRadius:float = 1000.0
    @editable dr_mini_SlamTelegraph:float = 1.4
    @editable dr_mini_CaretakerCooldown:float = 2.2
    @editable dr_mini_CoverRadius:float = 180.0
    @editable dr_mini_CoverHeight:float = 600.0
    @editable dr_mini_StormExposureDamage:float = 5.0
    @editable dr_mini_FallbackKnockbackSpeed:float = 18.0

    var Slots:[]dr_mini_slot = array{}
    var Initialized:logic = false
    var Token:int = 0
    var EncounterActive:logic = false
    var IsEndless:logic = false
    var EndlessCounter:int = 0
    var EndlessTier:int = 0
    var Difficulty:int = 1
    var KadoUsed:logic = false
    var CaretakerUsed:logic = false
    var ClearSignaled:logic = false
    var SafeRadiusOverride:float = -1.0
    var Exposed:[player]int = map{}
    var ExposureSerial:int = 0

    OnBegin<override>()<suspends>:void =
        Initialize()

    Initialize():void =
        if (Initialized?):
            return
        set Initialized = true
        set Slots = array{
            dr_mini_slot{Index := 0, Kind := dr_mini_kind.Kado},
            dr_mini_slot{Index := 1, Kind := dr_mini_kind.Caretaker},
            dr_mini_slot{Index := 2, Kind := dr_mini_kind.Kado},
            dr_mini_slot{Index := 3, Kind := dr_mini_kind.Caretaker}
        }
        Inputs := array{dr_mini_Round2StartTrigger, dr_mini_Round3StartTrigger, dr_mini_KadoSpawnTrigger, dr_mini_CaretakerSpawnTrigger, dr_mini_EndlessWaveTrigger, dr_mini_EndEncounterTrigger, dr_mini_ResetRunTrigger}
        for (I := 0..Inputs.Length - 1):
            if (Input := Inputs[I]):
                L := dr_mini_listener{Owner := Self, Index := I}
                Input.TriggeredEvent.Subscribe(L.OnTrigger)
        K := dr_mini_listener{Owner := Self, Index := 0}
        C := dr_mini_listener{Owner := Self, Index := 1}
        EK := dr_mini_listener{Owner := Self, Index := 2}
        EC := dr_mini_listener{Owner := Self, Index := 3}
        dr_mini_KadoSpawner.SpawnedEvent.Subscribe(K.OnSpawned)
        dr_mini_KadoSpawner.EliminatedEvent.Subscribe(K.OnEliminated)
        dr_mini_CaretakerSpawner.SpawnedEvent.Subscribe(C.OnSpawned)
        dr_mini_CaretakerSpawner.EliminatedEvent.Subscribe(C.OnEliminated)
        dr_mini_EndlessKadoSpawner.SpawnedEvent.Subscribe(EK.OnSpawned)
        dr_mini_EndlessKadoSpawner.EliminatedEvent.Subscribe(EK.OnEliminated)
        dr_mini_EndlessCaretakerSpawner.SpawnedEvent.Subscribe(EC.OnSpawned)
        dr_mini_EndlessCaretakerSpawner.EliminatedEvent.Subscribe(EC.OnEliminated)
        for (S : Slots):
            ClearSpawner(S.Index)
        for (Loot : dr_mini_KadoLoot):
            Loot.SetEnableRespawnTimer(false)
        for (Loot : dr_mini_CaretakerLoot):
            Loot.SetEnableRespawnTimer(false)
        for (M : dr_mini_KnockbackDevices):
            M.Enable()
        for (M : dr_mini_EndlessKnockbackDevices):
            M.Enable()
        HideAllVisuals()

    # --- Public integration API ----------------------------------------------

    dr_mini_HandleTrigger<public>(Index:int):void =
        case (Index):
            0 => dr_mini_BeginRound(2)
            1 => dr_mini_BeginRound(3)
            2 => dr_mini_SpawnCampaignNow(dr_mini_kind.Kado)
            3 => dr_mini_SpawnCampaignNow(dr_mini_kind.Caretaker)
            4 => dr_mini_BeginEndlessWave(EndlessCounter + 1)
            5 => dr_mini_EndEncounter()
            6 => dr_mini_ResetRun()
            _ => block{}

    # Call once at the beginning of every campaign round. Round 1 starts a new run.
    dr_mini_BeginRound<public>(Round:int):void =
        Initialize()
        if (Round = 1):
            dr_mini_ResetRun()
            return
        # Ignore duplicate notifications without interrupting the current fight.
        if (Round = 2 and KadoUsed?):
            return
        if (Round = 3 and CaretakerUsed?):
            return
        dr_mini_EndEncounter()
        if (Round = 2 and not KadoUsed?):
            StartEncounter(false, 0)
            set KadoUsed = true
            Schedule(0, Max(0.0, dr_mini_CampaignSpawnDelay))
        else if (Round = 3 and not CaretakerUsed?):
            StartEncounter(false, 0)
            set CaretakerUsed = true
            Schedule(1, Max(0.0, dr_mini_CampaignSpawnDelay))

    # Immediate spawn trigger. The round controller must only fire this during
    # the corresponding round. Each campaign miniboss appears once per run.
    dr_mini_SpawnCampaignNow<public>(Kind:dr_mini_kind):void =
        Initialize()
        case (Kind):
            dr_mini_kind.Kado =>
                if (not KadoUsed?):
                    dr_mini_EndEncounter()
                    StartEncounter(false, 0)
                    set KadoUsed = true
                    Schedule(0, 0.0)
                else if (S := Slots[0], S.State = 1):
                    SpawnSlot(S)
            dr_mini_kind.Caretaker =>
                if (not CaretakerUsed?):
                    dr_mini_EndEncounter()
                    StartEncounter(false, 0)
                    set CaretakerUsed = true
                    Schedule(1, 0.0)
                else if (S := Slots[1], S.State = 1):
                    SpawnSlot(S)

    # Six-wave cycle: 2 = Kado, 3 = Caretaker, 6 = both.
    dr_mini_BeginEndlessWave<public>(Wave:int):void =
        Initialize()
        if (Wave < 1 or Wave <= EndlessCounter):
            return
        dr_mini_EndEncounter()
        set EndlessCounter = Wave
        Phase := Mod[Wave - 1, 6] or 0
        Cycle := Quotient[Wave - 1, 6] or 0
        Tier := Min(10, Cycle + 1)
        if (Phase = 1 or Phase = 2 or Phase = 5):
            StartEncounter(true, Tier)
            Delay := Max(0.0, dr_mini_EndlessSpawnDelay)
            if (Phase = 1 or Phase = 5):
                Schedule(2, Delay)
            if (Phase = 2 or Phase = 5):
                Schedule(3, Delay)

    dr_mini_SetDifficulty<public>(Tier:int):void =
        set Difficulty = Max(1, Min(5, Tier))

    # Optional: keep the safe-zone approximation synchronized with a moving storm.
    dr_mini_SetSafeRadius<public>(Radius:float):void =
        set SafeRadiusOverride = Radius

    dr_mini_IsBoss<public>(Agent:agent)<transacts>:logic =
        for (S : Slots):
            if (S.State = 3, A := S.Agent?, A = Agent):
                return true
        false

    dr_mini_HasActiveEncounter<public>()<transacts>:logic =
        EncounterActive

    dr_mini_EndEncounter<public>():void =
        Initialize()
        set Token += 1
        set EncounterActive = false
        for (S : Slots):
            var WasPresent:logic = false
            if (S.State = 2 or S.State = 3):
                set WasPresent = true
            Release(S)
            set S.State = 0
            CancelSubscriptions(S)
            set S.Agent = false
            set S.Character = false
            if (WasPresent?):
                ClearSpawner(S.Index)
        set Exposed = map{}
        set SafeRadiusOverride = -1.0
        HideAllVisuals()

    dr_mini_ResetRun<public>():void =
        Initialize()
        dr_mini_EndEncounter()
        set KadoUsed = false
        set CaretakerUsed = false
        set EndlessCounter = 0
        set EndlessTier = 0
        set IsEndless = false
        set Difficulty = 1

    # --- Lifecycle ------------------------------------------------------------

    StartEncounter(Endless:logic, Tier:int):void =
        set EncounterActive = true
        set IsEndless = Endless
        set EndlessTier = Tier
        set ClearSignaled = false

    Schedule(Index:int, Delay:float):void =
        if (S := Slots[Index]):
            set S.State = 1
            set S.Enraged = false
            set S.ApplyingBonus = false
            set S.Telegraphing = false
            set S.TelegraphChestHits = 0
            set S.StaggerUntil = 0.0
            set S.AttackCount = 0
            set S.TargetCursor = 0
            set S.Frozen = false
            spawn{SpawnSequence(S, Token, Delay)}

    SpawnSequence(S:dr_mini_slot, T:int, Delay:float)<suspends>:void =
        if (Delay > 0.0):
            Seconds := Floor[Delay] or 0
            Announce("{BossName(S)} arrives in {Seconds} seconds!")
            Sleep(Delay)
        if (T <> Token or not EncounterActive?):
            return
        if (S.State = 1):
            SpawnSlot(S)
        Sleep(Max(1.0, dr_mini_SpawnTimeout))
        if (T <> Token or not EncounterActive?):
            return
        if (S.State = 2):
            Print("dr_mini: {BossName(S)} spawn timed out; retrying once.")
            ClearSpawner(S.Index)
            SpawnSlot(S)
            Sleep(Max(1.0, dr_mini_SpawnTimeout))
        if (T <> Token or not EncounterActive?):
            return
        if (S.State = 2):
            set S.State = 5
            ClearSpawner(S.Index)
            Print("dr_mini: {BossName(S)} failed to spawn. Check spawner wiring and navigation.")
            FireOutputs(dr_mini_SpawnFailedOutputs, false)
            CheckCleared()

    SpawnSlot(S:dr_mini_slot):void =
        if (not EncounterActive?):
            return
        if (S.State <> 1 and S.State <> 2):
            return
        set S.State = 2
        case (S.Index):
            0 =>
                dr_mini_KadoSpawner.Enable()
                dr_mini_KadoSpawner.SetGuardsNotHireable()
                dr_mini_KadoSpawner.Reset()
                dr_mini_KadoSpawner.Spawn()
            1 =>
                dr_mini_CaretakerSpawner.Enable()
                dr_mini_CaretakerSpawner.Reset()
                dr_mini_CaretakerSpawner.Spawn()
            2 =>
                dr_mini_EndlessKadoSpawner.Enable()
                dr_mini_EndlessKadoSpawner.SetGuardsNotHireable()
                dr_mini_EndlessKadoSpawner.Reset()
                dr_mini_EndlessKadoSpawner.Spawn()
            3 =>
                dr_mini_EndlessCaretakerSpawner.Enable()
                dr_mini_EndlessCaretakerSpawner.Reset()
                dr_mini_EndlessCaretakerSpawner.Spawn()
            _ => block{}

    ClearSpawner(Index:int):void =
        case (Index):
            0 =>
                dr_mini_KadoSpawner.Despawn()
                dr_mini_KadoSpawner.Disable()
            1 =>
                dr_mini_CaretakerSpawner.DespawnAll(false)
                dr_mini_CaretakerSpawner.Disable()
            2 =>
                dr_mini_EndlessKadoSpawner.Despawn()
                dr_mini_EndlessKadoSpawner.Disable()
            3 =>
                dr_mini_EndlessCaretakerSpawner.DespawnAll(false)
                dr_mini_EndlessCaretakerSpawner.Disable()
            _ => block{}

    dr_mini_HandleSpawned<public>(Index:int, Agent:agent):void =
        if (S := Slots[Index]):
            if (not EncounterActive? or S.State <> 2):
                if (S.State <> 3):
                    ClearSpawner(Index)
                else:
                    Print("dr_mini: unexpected extra spawn on slot {Index}; check spawner limits.")
                return
            if (C := Agent.GetFortCharacter[]):
                set S.Agent = option{Agent}
                set S.Character = option{C}
                set S.State = 3
                var BaseHealth:float = dr_mini_KadoHealth
                if (S.Kind = dr_mini_kind.Caretaker):
                    set BaseHealth = dr_mini_CaretakerHealth
                ExtraPlayers := Max(0, Min(3, LivingPlayers().Length - 1))
                SquadScale := 1.0 + Max(0.0, dr_mini_HealthPerExtraPlayer) * (1.0 * ExtraPlayers)
                Health := Min(100000.0, Max(1.0, BaseHealth * SquadScale * HealthScale()))
                C.SetMaxHealth(Health)
                C.SetHealth(Health)
                C.SetVulnerability(true)
                L := dr_mini_character_listener{Owner := Self, Slot := S, Character := C, Token := Token}
                set S.Subscriptions += array{C.DamagedEvent().Subscribe(L.OnDamage), C.EliminatedEvent().Subscribe(L.OnEliminated)}
                if (S.Kind = dr_mini_kind.Kado):
                    Announce("{BossName(S)} has a minigun! Break line of sight behind cover.")
                else:
                    Announce("{BossName(S)} approaches! Shoot the glowing chest weakpoint.")
                spawn{Monitor(S, Token)}
                spawn{AttackLoop(S, Token)}
            else:
                set S.State = 5
                ClearSpawner(Index)
                FireOutputs(dr_mini_SpawnFailedOutputs, false)
                CheckCleared()

    dr_mini_HandleEliminated<public>(Index:int, Result:device_ai_interaction_result):void =
        if (S := Slots[Index], S.State = 3):
            if (Target := Result.Target?, A := S.Agent?, Target <> A):
                return
            Defeat(S, Result.Source)

    dr_mini_HandleCharacterEliminated<public>(S:dr_mini_slot, C:fort_character, T:int, Killer:?agent):void =
        if (T = Token, S.State = 3, Current := S.Character?, Current = C):
            Defeat(S, Killer)

    Defeat(S:dr_mini_slot, Killer:?agent):void =
        if (not EncounterActive? or S.State <> 3):
            return
        set S.State = 4
        var Position:vector3 = dr_mini_V(0.0, 0.0, 0.0)
        if (C := S.Character?):
            set Position = C.GetGlobalTransform().Translation
        Release(S)
        CancelSubscriptions(S)
        HideBossVisuals(S)
        # Prevent the dedicated spawner from producing another boss.
        DisableSpawner(S.Index)
        DropLoot(S, Position)
        var Parts:int = 15 + 5 * EndlessTier
        var Score:int = 1500 + 500 * EndlessTier
        if (S.Kind = dr_mini_kind.Caretaker):
            set Parts = 25 + 5 * EndlessTier
            set Score = 2500 + 500 * EndlessTier
        for (P : LivingPlayers()):
            if (dr_mini_GrantMonsterParts?):
                AddRunMonsterParts(P, Parts)
            dr_mini_ScoreManager.SetScoreAward(Score)
            dr_mini_ScoreManager.Activate(P)
        Announce("{BossName(S)} defeated! Grab the high-rarity loot.")
        if (S.Kind = dr_mini_kind.Kado):
            FireOutputs(dr_mini_KadoDefeatedOutputs, Killer)
        else:
            FireOutputs(dr_mini_CaretakerDefeatedOutputs, Killer)
        CheckCleared()

    DisableSpawner(Index:int):void =
        case (Index):
            0 => dr_mini_KadoSpawner.Disable()
            1 => dr_mini_CaretakerSpawner.Disable()
            2 => dr_mini_EndlessKadoSpawner.Disable()
            3 => dr_mini_EndlessCaretakerSpawner.Disable()
            _ => block{}

    CheckCleared():void =
        if (not EncounterActive? or ClearSignaled?):
            return
        for (S : Slots):
            if (S.State >= 1 and S.State <= 3):
                return
        set ClearSignaled = true
        # V2: a cleared miniboss encounter no longer blocks the round-clear check.
        set EncounterActive = false
        FireOutputs(dr_mini_EncounterClearedOutputs, false)

    FireOutputs(Outputs:[]trigger_device, Agent:?agent):void =
        for (Output : Outputs):
            if (A := Agent?):
                Output.Trigger(A)
            else:
                Output.Trigger()

    CancelSubscriptions(S:dr_mini_slot):void =
        for (Sub : S.Subscriptions):
            Sub.Cancel()
        set S.Subscriptions = array{}

    Freeze(S:dr_mini_slot):void =
        if (C := S.Character?, C.IsActive[]):
            C.PutInStasis(stasis_args{AllowTurning := false, AllowFalling := true, AllowEmotes := false})
            set S.Frozen = true

    Release(S:dr_mini_slot):void =
        if (S.Frozen?):
            if (C := S.Character?, C.IsActive[]):
                C.ReleaseFromStasis()
        set S.Frozen = false

    Active(S:dr_mini_slot, T:int)<transacts>:logic =
        if (T = Token, EncounterActive?, S.State = 3):
            return true
        false

    BossName(S:dr_mini_slot)<transacts>:string =
        if (S.Kind = dr_mini_kind.Kado):
            return "Demon Kado Thorne"
        "The Caretaker"

    HealthScale()<transacts>:float =
        1.0 + 0.35 * (1.0 * EndlessTier) + 0.20 * (1.0 * (Difficulty - 1))

    DamageScale()<transacts>:float =
        1.0 + 0.12 * (1.0 * EndlessTier) + 0.10 * (1.0 * (Difficulty - 1))

    TimeScale(S:dr_mini_slot)<transacts>:float =
        var Scale:float = Max(0.65, 1.0 - 0.05 * (1.0 * EndlessTier))
        if (S.Enraged?):
            set Scale *= 0.85
        Scale

    TelegraphTime(S:dr_mini_slot, Seconds:float)<transacts>:float =
        Max(0.8, Seconds * TimeScale(S))

    LivingPlayers()<transacts>:[]player =
        for (P : GetPlayspace().GetPlayers(), C := P.GetFortCharacter[], C.IsActive[], not C.IsDownButNotOut[]):
            P

    Pos(C:fort_character)<transacts>:vector3 =
        C.GetGlobalTransform().Translation

    Chest(C:fort_character)<transacts>:vector3 =
        Tr := C.GetGlobalTransform()
        Forward := dr_mini_Unit(dr_mini_Flat(Tr.Rotation.GetForwardAxis()), dr_mini_V(1.0, 0.0, 0.0))
        dr_mini_Add(Tr.Translation, dr_mini_Add(dr_mini_V(0.0, 0.0, dr_mini_ChestHeight), dr_mini_Mul(Forward, dr_mini_ChestForwardOffset)))

    PickTarget(S:dr_mini_slot, Offset:int)<transacts>:?player =
        Players := LivingPlayers()
        if (Players.Length > 0):
            I := Mod[Max(0, S.TargetCursor + Offset), Players.Length] or 0
            if (P := Players[I]):
                return option{P}
        false

    Announce(Text:string):void =
        dr_mini_AnnounceHUD.Show(dr_mini_text.dr_mini_Line(Text), ?Players := GetPlayspace().GetPlayers(), ?Duration := 3.5)

    Warn(Text:string):void =
        dr_mini_WarningHUD.Show(dr_mini_text.dr_mini_Line(Text), ?Players := GetPlayspace().GetPlayers(), ?Duration := 1.8)

    # --- Visual helpers -------------------------------------------------------

    PlaceProp(Prop:creative_prop, Position:vector3, Dir:vector3):void =
        if (Prop.IsValid[]):
            Scale := Prop.GetGlobalTransform().Scale
            Prop.SetGlobalTransform(transform{Translation := Position, Rotation := dr_mini_Facing(Dir), Scale := Scale})
            Prop.Show()

    HideProps(Props:[]creative_prop):void =
        for (P : Props):
            if (P.IsValid[]):
                P.Hide()

    DrawBeam(Props:[]creative_prop, Origin:vector3, Dir:vector3, Range:float):void =
        N := Props.Length
        for (I := 0..N - 1):
            if (P := Props[I]):
                Along := Range * dr_mini_Div(1.0 * I + 0.5, 1.0 * Max(1, N))
                PlaceProp(P, dr_mini_Add(Origin, dr_mini_Mul(Dir, Along)), Dir)

    DrawRing(Center:vector3, Radius:float):void =
        N := dr_mini_SlamWarningProps.Length
        # Eight markers are expected; additional markers repeat the same ring.
        for (I := 0..N - 1):
            if (P := dr_mini_SlamWarningProps[I]):
                Dir := dr_mini_Ring(I)
                PlaceProp(P, dr_mini_Add(Center, dr_mini_Mul(Dir, Radius)), Dir)

    Burst(Effects:[]vfx_spawner_device, Position:vector3, Dir:vector3):void =
        for (E : Effects):
            E.SetGlobalTransform(transform{Translation := Position, Rotation := dr_mini_Facing(Dir), Scale := E.GetGlobalTransform().Scale})
            E.Enable()
            E.Restart()

    HideLaser():void =
        HideProps(dr_mini_LaserWarningProps)
        HideProps(dr_mini_LaserFireProps)
        HideProps(dr_mini_Laser2WarningProps)
        HideProps(dr_mini_Laser2FireProps)

    HideBossVisuals(S:dr_mini_slot):void =
        if (S.Kind = dr_mini_kind.Caretaker):
            HideLaser()
            HideProps(dr_mini_SlamWarningProps)
            HideProps(dr_mini_ChestMarker)
        else:
            for (E : dr_mini_MinigunVFX):
                E.Disable()

    HideAllVisuals():void =
        HideLaser()
        HideProps(dr_mini_SlamWarningProps)
        HideProps(dr_mini_ChestMarker)
        for (E : dr_mini_MinigunVFX):
            E.Disable()
        for (E : dr_mini_SlamVFX):
            E.Disable()

    # --- Loot -----------------------------------------------------------------

    DropLoot(S:dr_mini_slot, Position:vector3):void =
        var Loot:[]item_spawner_device = dr_mini_KadoLoot
        if (S.Kind = dr_mini_kind.Caretaker):
            set Loot = dr_mini_CaretakerLoot
        Count := Min(Loot.Length, 4 + Min(4, EndlessTier))
        for (I := 0..Count - 1):
            if (Item := Loot[I]):
                Dir := dr_mini_Ring(I)
                Drop := dr_mini_Add(Position, dr_mini_Add(dr_mini_Mul(Dir, 180.0), dr_mini_V(0.0, 0.0, 80.0)))
                Item.SetGlobalTransform(transform{Translation := Drop, Rotation := dr_mini_Facing(Dir), Scale := Item.GetGlobalTransform().Scale})
                Item.Enable()
                Item.SetEnableRespawnTimer(false)
                Item.SpawnItem()
                Item.CycleToNextItem()
        Burst(dr_mini_LootVFX, dr_mini_Add(Position, dr_mini_V(0.0, 0.0, 80.0)), dr_mini_V(1.0, 0.0, 0.0))
        dr_mini_LootAudio.Play()

    # --- Monitoring and chest weakpoint --------------------------------------

    Monitor(S:dr_mini_slot, T:int)<suspends>:void =
        loop:
            if (not Active(S, T)):
                break
            if (C := S.Character?):
                if (not C.IsActive[]):
                    # Character and spawner elimination events normally handle this.
                    # If neither arrived, do not leave the encounter permanently active.
                    Sleep(0.1)
                    if (Active(S, T)):
                        Defeat(S, false)
                    break
                MaxHealth := C.GetMaxHealth()
                if (not S.Enraged?, MaxHealth > 0.0, C.GetHealth() <= MaxHealth * dr_mini_EnrageHealthRatio):
                    set S.Enraged = true
                    Announce("{BossName(S)} is enraged! Attacks are faster.")
                if (S.Kind = dr_mini_kind.Caretaker):
                    Forward := C.GetGlobalTransform().Rotation.GetForwardAxis()
                    for (Marker : dr_mini_ChestMarker):
                        PlaceProp(Marker, Chest(C), Forward)
            Sleep(0.1)

    dr_mini_GetChestMultiplier<public>()<transacts>:float =
        for (S : Slots):
            if (S.Kind = dr_mini_kind.Caretaker, S.State = 3):
                if (GetSimulationElapsedTime() < S.StaggerUntil):
                    return Max(1.0, dr_mini_ChestStaggerMultiplier)
                if (S.Telegraphing?):
                    return Max(1.0, dr_mini_ChestTelegraphMultiplier)
        Max(1.0, dr_mini_ChestMultiplier)

    IsChestHit(C:fort_character, Shooter:fort_character)<transacts>:logic =
        View := Shooter.GetGlobalViewTransform()
        Eye := View.Translation
        Aim := dr_mini_Unit(View.Rotation.GetForwardAxis(), dr_mini_V(1.0, 0.0, 0.0))
        Target := Chest(C)
        ToChest := dr_mini_Sub(Target, Eye)
        Along := DotProduct(ToChest, Aim)
        if (Along <= 0.0):
            return false
        BossForward := dr_mini_Unit(dr_mini_Flat(C.GetGlobalTransform().Rotation.GetForwardAxis()), dr_mini_V(1.0, 0.0, 0.0))
        TowardShooter := dr_mini_Unit(dr_mini_Flat(dr_mini_Sub(Pos(Shooter), Pos(C))), BossForward)
        if (DotProduct(BossForward, TowardShooter) < 0.0):
            return false
        Closest := dr_mini_Add(Eye, dr_mini_Mul(Aim, Along))
        if (Distance(Closest, Target) <= Max(1.0, dr_mini_ChestRadius)):
            return true
        false

    dr_mini_HandleDamage<public>(S:dr_mini_slot, C:fort_character, T:int, Result:damage_result):void =
        if (not Active(S, T) or S.ApplyingBonus? or S.Kind <> dr_mini_kind.Caretaker):
            return
        if (Result.Amount <= 0.0 or C.GetHealth() <= 0.0):
            return
        if (Instigator := Result.Instigator?, A := Instigator.GetInstigatorAgent[], P := player[A], Shooter := P.GetFortCharacter[]):
            if (IsChestHit(C, Shooter)?):
                Bonus := Result.Amount * (dr_mini_GetChestMultiplier() - 1.0)
                if (S.Telegraphing?):
                    set S.TelegraphChestHits += 1
                    if (S.TelegraphChestHits >= Max(1, dr_mini_ChestInterruptHits)):
                        set S.Telegraphing = false
                        set S.StaggerUntil = GetSimulationElapsedTime() + Max(0.1, dr_mini_StaggerSeconds)
                        HideLaser()
                        HideProps(dr_mini_SlamWarningProps)
                        Announce("Caretaker staggered! Chest weakpoint is fully exposed.")
                if (Bonus > 0.0):
                    set S.ApplyingBonus = true
                    C.Damage(damage_args{Amount := Bonus, Instigator := option{Instigator}, Source := Result.Source})
                    set S.ApplyingBonus = false

    # --- Attacks --------------------------------------------------------------

    AttackLoop(S:dr_mini_slot, T:int)<suspends>:void =
        Sleep(1.0)
        loop:
            if (not Active(S, T)):
                break
            if (LivingPlayers().Length = 0):
                Sleep(0.25)
            else if (GetSimulationElapsedTime() < S.StaggerUntil):
                Sleep(0.1)
            else:
                if (S.Kind = dr_mini_kind.Kado):
                    KadoAttack(S, T)
                else:
                    CaretakerAttack(S, T)
                if (Active(S, T)):
                    set S.AttackCount += 1
                    set S.TargetCursor += 1
                    var Cooldown:float = dr_mini_CaretakerCooldown
                    if (S.Kind = dr_mini_kind.Kado):
                        set Cooldown = dr_mini_MinigunCooldown
                    Sleep(Max(0.4, Cooldown * TimeScale(S)))

    Blocked(Start:vector3, End:vector3)<transacts>:logic =
        for (Cover : dr_mini_CoverProps):
            if (Cover.IsValid[]):
                Center := Cover.GetGlobalTransform().Translation
                FlatStart := dr_mini_Flat(Start)
                FlatEnd := dr_mini_Flat(End)
                FlatCenter := dr_mini_Flat(Center)
                D := dr_mini_Sub(FlatEnd, FlatStart)
                L2 := DotProduct(D, D)
                if (L2 > 0.001):
                    Projection := Max(0.0, Min(1.0, dr_mini_Div(DotProduct(dr_mini_Sub(FlatCenter, FlatStart), D), L2)))
                    Point := dr_mini_Add(Start, dr_mini_Mul(dr_mini_Sub(End, Start), Projection))
                    if (Projection > 0.0, Projection < 1.0, Distance(dr_mini_Flat(Point), FlatCenter) <= Max(0.0, dr_mini_CoverRadius)):
                        if (Point.Up >= Center.Up - 100.0, Point.Up <= Center.Up + Max(0.0, dr_mini_CoverHeight)):
                            return true
        false

    DamageLine(Origin:vector3, Dir:vector3, Range:float, Width:float, Amount:float):void =
        End := dr_mini_Add(Origin, dr_mini_Mul(Dir, Range))
        for (P : LivingPlayers()):
            if (C := P.GetFortCharacter[]):
                Target := Pos(C)
                Along := DotProduct(dr_mini_Sub(Target, Origin), Dir)
                if (Along >= 0.0, Along <= Range):
                    if (dr_mini_SegmentDistance(Target, Origin, End) <= Width or dr_mini_SegmentDistance(C.GetGlobalViewTransform().Translation, Origin, End) <= Width):
                        if (not Blocked(Origin, Target)?):
                            C.Damage(Max(0.0, Amount * DamageScale()))

    KadoAttack(S:dr_mini_slot, T:int)<suspends>:void =
        if (P := PickTarget(S, 0)?):
            Warn("Kado Thorne is spinning up his minigun! Get behind cover.")
            dr_mini_WarningAudio.Play()
            Sleep(Max(0.5, dr_mini_MinigunSpinUp * TimeScale(S)))
            if (not Active(S, T)):
                return
            var Ticks:int = Max(1, Min(20, dr_mini_MinigunTicks + EndlessTier))
            if (S.Enraged?):
                set Ticks = Min(20, Ticks + 2)
            var Second:?player = false
            if (EndlessTier >= 2 or S.Enraged?):
                if (Other := PickTarget(S, 1)?, Other <> P):
                    set Second = option{Other}
            var Dir:vector3 = dr_mini_V(1.0, 0.0, 0.0)
            if (KC := S.Character?):
                set Dir = dr_mini_Unit(KC.GetGlobalTransform().Rotation.GetForwardAxis(), Dir)
            var Dir2:vector3 = Dir
            for (I := 0..Ticks - 1):
                if (not Active(S, T)):
                    break
                if (C := S.Character?):
                    Origin := dr_mini_Add(Pos(C), dr_mini_V(0.0, 0.0, 50.0))
                    # Track during the opening ticks, then commit to the firing line.
                    if (I < 2):
                        if (PC := P.GetFortCharacter[], PC.IsActive[]):
                            set Dir = dr_mini_Unit(dr_mini_Sub(Pos(PC), Origin), Dir)
                        if (P2 := Second?, PC2 := P2.GetFortCharacter[], PC2.IsActive[]):
                            set Dir2 = dr_mini_Unit(dr_mini_Sub(Pos(PC2), Origin), Dir2)
                    DamageLine(Origin, Dir, Max(1.0, dr_mini_MinigunRange), Max(1.0, dr_mini_MinigunWidth), dr_mini_MinigunDamage)
                    if (Second?):
                        DamageLine(Origin, Dir2, Max(1.0, dr_mini_MinigunRange), Max(1.0, dr_mini_MinigunWidth), dr_mini_MinigunDamage)
                    if (Mod[I, 2] = 0):
                        Burst(dr_mini_MinigunVFX, Origin, Dir)
                        dr_mini_MinigunAudio.Play()
                Sleep(Max(0.1, dr_mini_MinigunTickSeconds))

    CaretakerAttack(S:dr_mini_slot, T:int)<suspends>:void =
        if (P := PickTarget(S, 0)?):
            if (Mod[S.AttackCount, 2] = 1):
                CaretakerSlam(S, T)
                if (Active(S, T), EndlessTier >= 3, GetSimulationElapsedTime() >= S.StaggerUntil):
                    Sleep(0.4)
                    if (Active(S, T)):
                        CaretakerSlam(S, T)
            else:
                CaretakerLaser(S, T, P)

    SlamRadius()<transacts>:float =
        Max(100.0, dr_mini_SlamRadius) + 60.0 * (1.0 * EndlessTier)

    CaretakerLaser(S:dr_mini_slot, T:int, P:player)<suspends>:void =
        if (C := S.Character?):
            set S.Telegraphing = true
            set S.TelegraphChestHits = 0
            Freeze(S)
            Duration := TelegraphTime(S, dr_mini_LaserTelegraph)
            var Origin:vector3 = Chest(C)
            var Dir:vector3 = dr_mini_Unit(C.GetGlobalTransform().Rotation.GetForwardAxis(), dr_mini_V(1.0, 0.0, 0.0))
            var Dir2:vector3 = dr_mini_Mul(Dir, -1.0)
            var Dual:logic = false
            var Second:?player = false
            if (EndlessTier >= 2):
                set Dual = true
                if (Other := PickTarget(S, 1)?, Other <> P):
                    set Second = option{Other}
            Warn("CARETAKER LASER - move out of the marked beam!")
            dr_mini_WarningAudio.Play()
            Range := Max(100.0, dr_mini_LaserRange)
            Started := GetSimulationElapsedTime()
            var Locked:logic = false
            loop:
                if (not Active(S, T) or not S.Telegraphing?):
                    break
                Elapsed := GetSimulationElapsedTime() - Started
                if (Elapsed >= Duration):
                    break
                if (not Locked?):
                    set Origin = Chest(C)
                    if (PC := P.GetFortCharacter[], PC.IsActive[]):
                        set Dir = dr_mini_Unit(dr_mini_Sub(Pos(PC), Origin), Dir)
                    if (Dual?):
                        set Dir2 = dr_mini_V(-Dir.Left, Dir.Forward, 0.0)
                        set Dir2 = dr_mini_Unit(Dir2, dr_mini_V(0.0, 1.0, 0.0))
                        if (P2 := Second?, PC2 := P2.GetFortCharacter[], PC2.IsActive[]):
                            set Dir2 = dr_mini_Unit(dr_mini_Sub(Pos(PC2), Origin), Dir2)
                    if (Elapsed >= Duration * 0.65):
                        set Locked = true
                        Warn("LASER LOCKED!")
                DrawBeam(dr_mini_LaserWarningProps, Origin, Dir, Range)
                if (Dual?):
                    DrawBeam(dr_mini_Laser2WarningProps, Origin, Dir2, Range)
                Sleep(0.1)
            if (T = Token):
                HideProps(dr_mini_LaserWarningProps)
                HideProps(dr_mini_Laser2WarningProps)
            if (Active(S, T) and S.Telegraphing?):
                set S.Telegraphing = false
                DrawBeam(dr_mini_LaserFireProps, Origin, Dir, Range)
                dr_mini_LaserAudio.Play()
                # Apply one hit per player even when the two beams overlap.
                End1 := dr_mini_Add(Origin, dr_mini_Mul(Dir, Range))
                End2 := dr_mini_Add(Origin, dr_mini_Mul(Dir2, Range))
                Width := Max(1.0, dr_mini_LaserWidth)
                if (Dual?):
                    DrawBeam(dr_mini_Laser2FireProps, Origin, Dir2, Range)
                for (Victim : LivingPlayers()):
                    if (VC := Victim.GetFortCharacter[]):
                        Target := Pos(VC)
                        Eye := VC.GetGlobalViewTransform().Translation
                        var Hit:logic = false
                        A1 := DotProduct(dr_mini_Sub(Target, Origin), Dir)
                        if (A1 >= 0.0, A1 <= Range):
                            if (dr_mini_SegmentDistance(Target, Origin, End1) <= Width or dr_mini_SegmentDistance(Eye, Origin, End1) <= Width):
                                set Hit = true
                        if (Dual?):
                            A2 := DotProduct(dr_mini_Sub(Target, Origin), Dir2)
                            if (A2 >= 0.0, A2 <= Range):
                                if (dr_mini_SegmentDistance(Target, Origin, End2) <= Width or dr_mini_SegmentDistance(Eye, Origin, End2) <= Width):
                                    set Hit = true
                        if (Hit?, not Blocked(Origin, Target)?):
                            VC.Damage(Max(0.0, dr_mini_LaserDamage * DamageScale()))
                Sleep(0.45)
            if (T = Token):
                set S.Telegraphing = false
                HideLaser()
                Release(S)

    CaretakerSlam(S:dr_mini_slot, T:int)<suspends>:void =
        if (C := S.Character?):
            set S.Telegraphing = true
            set S.TelegraphChestHits = 0
            Freeze(S)
            Center := Pos(C)
            Radius := SlamRadius()
            Duration := TelegraphTime(S, dr_mini_SlamTelegraph)
            Warn("CARETAKER SLAM - leave the marked circle or be thrown toward the storm!")
            dr_mini_WarningAudio.Play()
            DrawRing(dr_mini_Add(Center, dr_mini_V(0.0, 0.0, -80.0)), Radius)
            Started := GetSimulationElapsedTime()
            loop:
                if (not Active(S, T) or not S.Telegraphing?):
                    break
                if (GetSimulationElapsedTime() - Started >= Duration):
                    break
                Sleep(0.1)
            if (T = Token):
                HideProps(dr_mini_SlamWarningProps)
            if (Active(S, T) and S.Telegraphing?):
                set S.Telegraphing = false
                Burst(dr_mini_SlamVFX, Center, dr_mini_V(1.0, 0.0, 0.0))
                dr_mini_SlamAudio.Play()
                for (P : LivingPlayers()):
                    if (PC := P.GetFortCharacter[]):
                        Position := Pos(PC)
                        HeightDiff := Position.Up - Center.Up
                        if (DistanceForwardLeft(Position, Center) <= Radius, HeightDiff <= 350.0, HeightDiff >= -350.0):
                            PC.Damage(Max(0.0, dr_mini_SlamDamage * DamageScale()))
                            if (PC.IsActive[], not PC.IsDownButNotOut[]):
                                KnockTowardStorm(P, PC, Center)
            if (T = Token):
                set S.Telegraphing = false
                Release(S)

    SafeCenter()<transacts>:vector3 =
        if (IsEndless?):
            return dr_mini_EndlessSafeCenter.GetGlobalTransform().Translation
        dr_mini_CaretakerSafeCenter.GetGlobalTransform().Translation

    SafeRadius()<transacts>:float =
        if (SafeRadiusOverride >= 0.0):
            return SafeRadiusOverride
        if (IsEndless?):
            return Max(0.0, dr_mini_EndlessSafeRadius)
        Max(0.0, dr_mini_CaretakerSafeRadius)

    KnockTowardStorm(P:player, PC:fort_character, Center:vector3):void =
        Position := Pos(PC)
        Away := dr_mini_Unit(dr_mini_Flat(dr_mini_Sub(Position, Center)), dr_mini_V(1.0, 0.0, 0.0))
        Outward := dr_mini_Unit(dr_mini_Flat(dr_mini_Sub(Position, SafeCenter())), Away)
        Dir := dr_mini_Unit(dr_mini_Add(dr_mini_Mul(Outward, 0.65), dr_mini_Mul(Away, 0.35)), Outward)
        var Devices:[]movement_modulator_device = dr_mini_KnockbackDevices
        if (EndlessTier >= 2, dr_mini_EndlessKnockbackDevices.Length > 0):
            set Devices = dr_mini_EndlessKnockbackDevices
        var Best:int = -1
        var BestDot:float = -2.0
        for (I := 0..Devices.Length - 1):
            if (M := Devices[I]):
                Forward := dr_mini_Unit(dr_mini_Flat(M.GetGlobalTransform().Rotation.GetForwardAxis()), dr_mini_V(1.0, 0.0, 0.0))
                Dot := DotProduct(Forward, Dir)
                if (Dot > BestDot):
                    set BestDot = Dot
                    set Best = I
        if (M := Devices[Best]):
            M.Activate(P)
        else:
            Speed := Max(0.0, dr_mini_FallbackKnockbackSpeed) * (1.0 + 0.05 * (1.0 * EndlessTier))
            PC.SetLinearVelocity(dr_mini_V(Dir.Forward * Speed, Dir.Left * Speed, 8.0))
        set ExposureSerial += 1
        Serial := ExposureSerial
        if (set Exposed[P] = Serial):
            spawn{StormExposure(P, PC, Token, Serial)}

    StormExposure(P:player, PC:fort_character, T:int, Serial:int)<suspends>:void =
        for (I := 1..6):
            Sleep(0.5)
            if (T <> Token or not EncounterActive?):
                break
            if (Current := Exposed[P], Current = Serial, PC.IsActive[]):
                if (DistanceForwardLeft(Pos(PC), SafeCenter()) > SafeRadius()):
                    PC.Damage(Max(0.0, dr_mini_StormExposureDamage * DamageScale()))
                    if (I = 1 or I = 3):
                        dr_mini_WarningHUD.Show(dr_mini_text.dr_mini_Line("You were knocked into the storm! Return to the safe zone."), ?Players := array{P}, ?Duration := 1.5)
            else:
                break


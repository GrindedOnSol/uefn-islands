using { /Fortnite.com/Devices }
using { /Verse.org/Simulation }
using { /Verse.org/Random }
using { /UnrealEngine.com/Temporary/Diagnostics }

# =============================================================================
# honmoon_storm_director.verse
# Demon Rush Endless - dynamic Honmoon Storm Circle director.
#
# Storm phase behaviours (the Demon Rush signature):
#   Hold      - circle stays still: defend the safe zone against the horde.
#   SlowMove  - circle drifts slowly across the map while you fight.
#   Shrink    - circle tightens: close-quarters survival.
#   Expand    - circle expands / shifts open into a new arena.
#
# Implementation (verified Verse API):
#   - One advanced_storm_controller_device per behaviour per arena anchor, each
#     with Storm Visuals = Honmoon Storm and Generate Storm On Game Start = No.
#   - Each controller owns up to 50 pre-authored phases shaped by
#     advanced_storm_beacon_device placement (see DEVICE_WIRING_MAP.md).
#   - Switching behaviour = DestroyStorm() on the active controller, then
#     GenerateStorm() on the controller for the new behaviour. Because a newly
#     generated storm starts at its controller/beacon layout, the circle
#     re-forms as the requested behaviour.
#   - PhaseEndedEvent advances to the next phase inside the active behaviour.
#
# Encounter mapping (structured run):
#   Encounter 1 -> Hold
#   Encounter 2 -> SlowMove
#   Encounter 3 -> Shrink
#   Encounter 4 -> Expand
#   Encounter 5 -> random Hold / SlowMove
#   Final Boss  -> Hold (boss arena)
#   Endless     -> random behaviour every wave, no immediate repeats,
#                  phase timers shorten as the wave number rises.
# =============================================================================

honmoon_storm_phase<public> := enum:
    Idle
    Hold
    SlowMove
    Shrink
    Expand

HonmoonStormText<public> := module:
    PhaseAnnounce<public><localizes>(PhaseName:string, Detail:string):message = "HONMOON STORM: {PhaseName} - {Detail}"
    IdleAnnounce<public><localizes>:message = "HONMOON STORM: calm - intermission"

honmoon_storm_director<public> := class(creative_device):

    # Behaviour controllers. Index 0 = main arena. Extra indices = alternate
    # arena anchors used by Expand (shift to a new arena) and Endless variety.
    @editable HoldStorms:[]advanced_storm_controller_device = array{}
    @editable SlowMoveStorms:[]advanced_storm_controller_device = array{}
    @editable ShrinkStorms:[]advanced_storm_controller_device = array{}
    @editable ExpandStorms:[]advanced_storm_controller_device = array{}

    # Optional Basic Storm Controller (Honmoon visual) used for the calm
    # intermission ring between encounters. Leave unwired if not used.
    @editable IntermissionStorm:basic_storm_controller_device = basic_storm_controller_device{}
    @editable UseIntermissionStorm:logic = false

    @editable StormHUD:hud_message_device = hud_message_device{}
    @editable StormAudio:audio_player_device = audio_player_device{}
    # Optional Honmoon barrier VFX pulsed when the behaviour changes.
    @editable StormShiftVFX:vfx_spawner_device = vfx_spawner_device{}

    # Endless: every N waves the phase pacing tightens by one step.
    @editable EndlessEscalationInterval:int = 3

    var CurrentPhase:honmoon_storm_phase = honmoon_storm_phase.Idle
    var PreviousPhase:honmoon_storm_phase = honmoon_storm_phase.Idle
    var ActiveAnchor:int = 0
    var PhaseChanges:int = 0
    var EndlessWaveCounter:int = 0

    OnBegin<override>()<suspends>:void =
        DestroyAllStorms()
        set CurrentPhase = honmoon_storm_phase.Idle

    # --- Helpers -------------------------------------------------------------

    PhaseName(Phase:honmoon_storm_phase)<transacts>:string =
        case (Phase):
            honmoon_storm_phase.Idle => "Calm"
            honmoon_storm_phase.Hold => "HOLD"
            honmoon_storm_phase.SlowMove => "SLOW MOVE"
            honmoon_storm_phase.Shrink => "SHRINK"
            honmoon_storm_phase.Expand => "EXPAND"

    PhaseDetail(Phase:honmoon_storm_phase)<transacts>:string =
        case (Phase):
            honmoon_storm_phase.Idle => "intermission"
            honmoon_storm_phase.Hold => "the circle holds still - defend it"
            honmoon_storm_phase.SlowMove => "the circle drifts - keep moving with it"
            honmoon_storm_phase.Shrink => "the circle tightens - fight close"
            honmoon_storm_phase.Expand => "the circle expands into a new arena"

    DestroyAllStorms():void =
        for (Hold : HoldStorms):
            Hold.DestroyStorm()
        for (Move : SlowMoveStorms):
            Move.DestroyStorm()
        for (Shrink : ShrinkStorms):
            Shrink.DestroyStorm()
        for (Expand : ExpandStorms):
            Expand.DestroyStorm()
        if (UseIntermissionStorm?):
            IntermissionStorm.DestroyStorm()

    GenerateForPhase(Phase:honmoon_storm_phase, Anchor:int):void =
        case (Phase):
            honmoon_storm_phase.Hold =>
                if (Storm := HoldStorms[Anchor]):
                    Storm.GenerateStorm()
                else if (Fallback := HoldStorms[0]):
                    Fallback.GenerateStorm()
            honmoon_storm_phase.SlowMove =>
                if (Storm := SlowMoveStorms[Anchor]):
                    Storm.GenerateStorm()
                else if (Fallback := SlowMoveStorms[0]):
                    Fallback.GenerateStorm()
            honmoon_storm_phase.Shrink =>
                if (Storm := ShrinkStorms[Anchor]):
                    Storm.GenerateStorm()
                else if (Fallback := ShrinkStorms[0]):
                    Fallback.GenerateStorm()
            honmoon_storm_phase.Expand =>
                if (Storm := ExpandStorms[Anchor]):
                    Storm.GenerateStorm()
                else if (Fallback := ExpandStorms[0]):
                    Fallback.GenerateStorm()
            honmoon_storm_phase.Idle =>
                if (UseIntermissionStorm?):
                    IntermissionStorm.GenerateStorm()

    AnnouncePhase():void =
        Name := PhaseName(CurrentPhase)
        Detail := PhaseDetail(CurrentPhase)
        if (CurrentPhase = honmoon_storm_phase.Idle):
            StormHUD.Show(HonmoonStormText.IdleAnnounce)
        else:
            StormHUD.Show(HonmoonStormText.PhaseAnnounce(Name, Detail))
        StormAudio.Play()
        StormShiftVFX.Enable()

    # --- Public API used by demon_rush_wave_manager ---------------------------

    GetCurrentPhase<public>()<transacts>:honmoon_storm_phase =
        CurrentPhase

    GetPhaseChangeCount<public>()<transacts>:int =
        PhaseChanges

    # Starts a storm behaviour at an arena anchor.
    StartPhase<public>(Phase:honmoon_storm_phase, Anchor:int):void =
        DestroyAllStorms()
        set PreviousPhase = CurrentPhase
        set CurrentPhase = Phase
        set ActiveAnchor = Anchor
        set PhaseChanges += 1
        GenerateForPhase(Phase, Anchor)
        AnnouncePhase()
        Print("Honmoon storm phase started: {PhaseName(Phase)} (anchor {Anchor})")

    # Structured encounters 1..5.
    StartEncounterStorm<public>(Encounter:int):void =
        case (Encounter):
            1 => StartPhase(honmoon_storm_phase.Hold, 0)
            2 => StartPhase(honmoon_storm_phase.SlowMove, 0)
            3 => StartPhase(honmoon_storm_phase.Shrink, 0)
            4 => StartPhase(honmoon_storm_phase.Expand, 1)
            5 =>
                if (GetRandomInt(0, 1) = 0):
                    StartPhase(honmoon_storm_phase.Hold, 0)
                else:
                    StartPhase(honmoon_storm_phase.SlowMove, 1)
            _ => StartPhase(honmoon_storm_phase.Hold, 0)

    StartBossStorm<public>():void =
        StartPhase(honmoon_storm_phase.Hold, 0)

    # Picks a random Endless behaviour, never repeating the previous one.
    PhaseFromRoll(Roll:int)<transacts>:honmoon_storm_phase =
        case (Roll):
            0 => honmoon_storm_phase.Hold
            1 => honmoon_storm_phase.SlowMove
            2 => honmoon_storm_phase.Shrink
            _ => honmoon_storm_phase.Expand

    # Picks a random Endless behaviour, never repeating the previous one.
    RollEndlessPhase<public>():honmoon_storm_phase =
        Roll := GetRandomInt(0, 3)
        var Picked:honmoon_storm_phase = PhaseFromRoll(Roll)
        if (Picked = PreviousPhase):
            set Picked = PhaseFromRoll(Mod[Roll + 1 + GetRandomInt(0, 2), 4] or 0)
        Picked

    StartEndlessWaveStorm<public>(EndlessWave:int):void =
        set EndlessWaveCounter = EndlessWave
        Picked := RollEndlessPhase()
        var Anchor:int = 0
        if (Picked = honmoon_storm_phase.Expand or Picked = honmoon_storm_phase.SlowMove):
            AnchorCount := Max(1, ExpandStorms.Length)
            set Anchor = Mod[EndlessWave, AnchorCount] or 0
        StartPhase(Picked, Anchor)

    # Endless pacing step: 0 at wave 1, +1 every EndlessEscalationInterval waves.
    GetEndlessPacingStep<public>(EndlessWave:int)<transacts>:int =
        var Interval:int = EndlessEscalationInterval
        if (Interval < 1):
            set Interval = 1
        var Step:int = 0
        if (EndlessWave > 1):
            set Step = Quotient[EndlessWave - 1, Interval] or 0
        if (Step > 6):
            set Step = 6
        Step

    # Calm intermission between encounters (perk draft + vending window).
    StartIntermission<public>():void =
        DestroyAllStorms()
        set PreviousPhase = CurrentPhase
        set CurrentPhase = honmoon_storm_phase.Idle
        if (UseIntermissionStorm?):
            IntermissionStorm.GenerateStorm()
        StormHUD.Show(HonmoonStormText.IdleAnnounce)

    StopAllStorms<public>():void =
        DestroyAllStorms()
        set PreviousPhase = CurrentPhase
        set CurrentPhase = honmoon_storm_phase.Idle

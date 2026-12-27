using { /Fortnite.com/Devices }
using { /Fortnite.com/Characters }
using { /Verse.org/Simulation }
using { /UnrealEngine.com/Temporary/Diagnostics }

# =============================================================================
# dr_cursed_tiger.verse - UEFN 44.10
# Cursed Tiger Statue: lobby difficulty selection for one cooperative squad.
# Every current player must be persistent Rank 5 or higher.
# Tier 0 is the normal run before the squad uses the statue; tiers 1..5 are
# cursed difficulties. Multipliers are UEFN balance values, not published
# original-mode values. All interactions are free; no V-Bucks.
# Requires the core verse/demon_rush_persistence.verse in the same project.
# =============================================================================

dr_tiger_text := module:
    Dynamic<localizes>(Text:string):message = "{Text}"

# All multipliers are stored as integer percentages.
dr_tiger_tier<public> := struct:
    dr_tiger_hp<public>:int = 100
    dr_tiger_damage<public>:int = 100
    dr_tiger_spawn<public>:int = 100
    dr_tiger_xp<public>:int = 100
    dr_tiger_parts<public>:int = 100

dr_tiger_get_tier<public>(Tier:int)<transacts>:dr_tiger_tier =
    case (Tier):
        1 => dr_tiger_tier{dr_tiger_hp := 125, dr_tiger_damage := 115, dr_tiger_spawn := 110, dr_tiger_xp := 125, dr_tiger_parts := 120}
        2 => dr_tiger_tier{dr_tiger_hp := 150, dr_tiger_damage := 130, dr_tiger_spawn := 120, dr_tiger_xp := 150, dr_tiger_parts := 140}
        3 => dr_tiger_tier{dr_tiger_hp := 200, dr_tiger_damage := 150, dr_tiger_spawn := 135, dr_tiger_xp := 200, dr_tiger_parts := 175}
        4 => dr_tiger_tier{dr_tiger_hp := 250, dr_tiger_damage := 175, dr_tiger_spawn := 150, dr_tiger_xp := 250, dr_tiger_parts := 200}
        5 => dr_tiger_tier{dr_tiger_hp := 325, dr_tiger_damage := 200, dr_tiger_spawn := 175, dr_tiger_xp := 300, dr_tiger_parts := 250}
        _ => dr_tiger_tier{}

dr_tiger_tier_name<public>(Tier:int)<transacts>:string =
    case (Tier):
        1 => "Difficulty 1 - Awakened"
        2 => "Difficulty 2 - Ember"
        3 => "Difficulty 3 - Cursed"
        4 => "Difficulty 4 - Inferno"
        5 => "Difficulty 5 - Demon King"
        _ => "Normal"

dr_tiger_handler := class:
    Owner:dr_tiger_controller
    Tier:int

    OnPropose(Agent:agent):void =
        Owner.dr_tiger_propose(Agent, Tier)

dr_tiger_controller<public> := class(creative_device):
    # --- Lobby Conditional Buttons (configure with no key items) -------------
    @editable dr_tiger_statue:conditional_button_device = conditional_button_device{}
    # Exactly five buttons: index 0 proposes Difficulty 1 ... index 4 Difficulty 5.
    @editable dr_tiger_tier_buttons:[]conditional_button_device = array{}
    @editable dr_tiger_confirm:conditional_button_device = conditional_button_device{}
    @editable dr_tiger_cancel:conditional_button_device = conditional_button_device{}
    @editable dr_tiger_reset:conditional_button_device = conditional_button_device{}

    # --- Display and VFX ------------------------------------------------------
    @editable dr_tiger_hud:[]hud_message_device = array{}
    @editable dr_tiger_billboard:[]billboard_device = array{}
    @editable dr_tiger_locked_vfx:[]vfx_spawner_device = array{}
    @editable dr_tiger_ready_vfx:[]vfx_spawner_device = array{}
    # Exactly five looping VFX Spawners, ordered Difficulty 1 through 5.
    @editable dr_tiger_tier_vfx:[]vfx_spawner_device = array{}
    @editable dr_tiger_vote_vfx:[]vfx_spawner_device = array{}
    @editable dr_tiger_confirm_vfx:[]vfx_spawner_device = array{}
    # Optional one-shot audio, ordered Difficulty 1 through 5.
    @editable dr_tiger_tier_audio:[]audio_player_device = array{}

    # --- Enemy scaling --------------------------------------------------------
    # Bind each enemy spawner once. Do not bind ally spawners.
    @editable dr_tiger_enemy_spawners:[]creature_spawner_device = array{}
    @editable dr_tiger_scale_spawned_health:logic = true
    # Preconfigured manager profiles. Index 0 = Normal, indices 1..5 = tiers.
    @editable dr_tiger_profiles:[]dr_tiger_profile = array{}

    # --- Lifecycle wiring -----------------------------------------------------
    @editable dr_tiger_begin_inputs:[]trigger_device = array{}
    @editable dr_tiger_end_inputs:[]trigger_device = array{}
    @editable dr_tiger_started_outputs:[]trigger_device = array{}
    @editable dr_tiger_rejected_outputs:[]trigger_device = array{}
    # Fires once per confirmed increase; use for the statue interaction quest.
    @editable dr_tiger_increased_outputs:[]trigger_device = array{}

    @editable dr_tiger_vote_seconds:float = 20.0

    var Initialized:logic = false
    var InRun:logic = false
    var Tier:int = 0
    var Pending:logic = false
    var Proposed:int = 0
    var Votes:[]player = array{}
    var VoteDeadline:float = 0.0
    var KnownSquad:[]player = array{}
    var VisualKey:int = -1
    var DisplayText:string = ""
    var BurstActive:logic = false
    var BurstDeadline:float = 0.0
    var XPRemainders:[player]int = map{}
    var PartRemainders:[player]int = map{}
    var SpawnRemainder:int = 0

    OnBegin<override>()<suspends>:void =
        EnsureInit()
        if (dr_tiger_tier_buttons.Length <> 5):
            Print("Cursed Tiger: bind exactly five dr_tiger_tier_buttons.")
        if (dr_tiger_tier_vfx.Length <> 5):
            Print("Cursed Tiger: bind exactly five dr_tiger_tier_vfx.")
        loop:
            Sleep(0.5)
            Tick()

    EnsureInit():void =
        if (Initialized?):
            return
        set Initialized = true
        dr_tiger_statue.ActivatedEvent.Subscribe(OnStatue)
        dr_tiger_statue.NotEnoughItemsEvent.Subscribe(OnMisconfigured)
        dr_tiger_confirm.ActivatedEvent.Subscribe(dr_tiger_confirm_vote)
        dr_tiger_confirm.NotEnoughItemsEvent.Subscribe(OnMisconfigured)
        dr_tiger_cancel.ActivatedEvent.Subscribe(dr_tiger_cancel_vote)
        dr_tiger_cancel.NotEnoughItemsEvent.Subscribe(OnMisconfigured)
        dr_tiger_reset.ActivatedEvent.Subscribe(OnReset)
        dr_tiger_reset.NotEnoughItemsEvent.Subscribe(OnMisconfigured)
        for (I := 0..dr_tiger_tier_buttons.Length - 1):
            if (I < 5, B := dr_tiger_tier_buttons[I]):
                H := dr_tiger_handler{Owner := Self, Tier := I + 1}
                B.ActivatedEvent.Subscribe(H.OnPropose)
                B.NotEnoughItemsEvent.Subscribe(OnMisconfigured)
                B.SetInteractionTime(0.0)
                B.SetInteractionText(dr_tiger_text.Dynamic("Propose {dr_tiger_tier_name(I + 1)}"))
        for (S : dr_tiger_enemy_spawners):
            S.SpawnedEvent.Subscribe(dr_tiger_apply_enemy_health)
        for (T : dr_tiger_begin_inputs):
            T.TriggeredEvent.Subscribe(OnBeginInput)
        for (T : dr_tiger_end_inputs):
            T.TriggeredEvent.Subscribe(OnEndInput)
        GetPlayspace().PlayerAddedEvent().Subscribe(OnPlayerAdded)
        GetPlayspace().PlayerRemovedEvent().Subscribe(OnPlayerRemoved)
        dr_tiger_statue.SetInteractionTime(0.5)
        dr_tiger_confirm.SetInteractionTime(0.0)
        dr_tiger_cancel.SetInteractionTime(0.0)
        dr_tiger_reset.SetInteractionTime(0.0)
        dr_tiger_confirm.SetInteractionText(dr_tiger_text.Dynamic("Confirm squad difficulty"))
        dr_tiger_cancel.SetInteractionText(dr_tiger_text.Dynamic("Cancel difficulty vote"))
        dr_tiger_reset.SetInteractionText(dr_tiger_text.Dynamic("Propose return to Normal"))
        for (V : dr_tiger_confirm_vfx):
            V.Disable()
        set KnownSquad = GetPlayspace().GetPlayers()
        ApplyProfiles()
        Refresh()

    # --- Squad eligibility ----------------------------------------------------
    HasPlayer(Players:[]player, Player:player)<transacts>:logic =
        for (P : Players):
            if (P = Player):
                return true
        false

    SameSquad(A:[]player, B:[]player)<transacts>:logic =
        if (A.Length <> B.Length):
            return false
        for (P : A):
            if (not HasPlayer(B, P)?):
                return false
        true

    Eligible(Squad:[]player)<transacts>:logic =
        if (Squad.Length = 0):
            return false
        for (P : Squad):
            if (GetLifetimeLevel(P) < 5):
                return false
        true

    dr_tiger_is_unlocked<public>()<transacts>:logic =
        Eligible(GetPlayspace().GetPlayers())

    # Reconcile roster and ranks before every decision, not only on timer ticks.
    Sync(Squad:[]player):void =
        var Changed:logic = false
        if (not SameSquad(Squad, KnownSquad)?):
            set Changed = true
        set KnownSquad = Squad
        if (not InRun?):
            if (Changed?, Pending?):
                ClearVote()
                Announce("Cursed Tiger vote cancelled: the squad changed.")
            if (not Eligible(Squad)?):
                if (Pending?):
                    ClearVote()
                    Announce("Cursed Tiger vote cancelled: every squad member needs Rank 5.")
                if (Tier <> 0):
                    set Tier = 0
                    ApplyProfiles()
                    Announce("Cursed Tiger locked: every squad member needs Rank 5. Difficulty is Normal.")
            if (Pending?, GetSimulationElapsedTime() >= VoteDeadline):
                ClearVote()
                Announce("Cursed Tiger vote expired. The previous difficulty remains.")

    OnPlayerAdded(Player:player):void =
        if (not InRun?, Pending?):
            ClearVote()
            Announce("Cursed Tiger vote cancelled: a player joined the squad.")
        Sync(GetPlayspace().GetPlayers())
        Refresh()

    OnPlayerRemoved(Player:player):void =
        if (not InRun?, Pending?):
            ClearVote()
            Announce("Cursed Tiger vote cancelled: a player left the squad.")
        Remaining := for (P : GetPlayspace().GetPlayers(), P <> Player):
            P
        Sync(Remaining)
        Refresh()

    Tick():void =
        Sync(GetPlayspace().GetPlayers())
        if (BurstActive?, GetSimulationElapsedTime() >= BurstDeadline):
            StopBurst()
        Refresh()

    # --- Proposals and unanimous confirmation --------------------------------
    OnStatue(Agent:agent):void =
        EnsureInit()
        Sync(GetPlayspace().GetPlayers())
        if (Tier >= 5, not Pending?, not InRun?):
            Notify(Agent, "Cursed Tiger is already at Difficulty 5. Use the reset button to return to Normal.")
            Refresh()
            return
        dr_tiger_propose(Agent, Tier + 1)

    OnReset(Agent:agent):void =
        dr_tiger_propose(Agent, 0)

    OnMisconfigured(Agent:agent):void =
        Notify(Agent, "Cursed Tiger is free. This button must be configured without required items.")
        Print("Cursed Tiger: remove key-item requirements from all statue Conditional Buttons.")

    dr_tiger_propose<public>(Agent:agent, Requested:int):void =
        EnsureInit()
        Squad := GetPlayspace().GetPlayers()
        Sync(Squad)
        if (Player := player[Agent], HasPlayer(Squad, Player)?):
            if (InRun?):
                Notify(Agent, "Difficulty can only be changed in the lobby.")
            else if (not Eligible(Squad)?):
                Notify(Agent, "Cursed Tiger locked: every squad member must be Rank 5 or higher.")
            else if (Pending?):
                Notify(Agent, "A difficulty vote is already open. Confirm or cancel that vote first.")
            else if (Requested < 0 or Requested > 5):
                Notify(Agent, "Choose a difficulty from 1 to 5.")
            else if (Requested = Tier):
                Notify(Agent, "{dr_tiger_tier_name(Tier)} is already selected.")
            else:
                set Pending = true
                set Proposed = Requested
                set Votes = array{Player}
                var Duration:float = dr_tiger_vote_seconds
                if (Duration < 5.0):
                    set Duration = 5.0
                if (Duration > 60.0):
                    set Duration = 60.0
                set VoteDeadline = GetSimulationElapsedTime() + Duration
                Seconds := Floor[Duration] or 20
                Announce("CURSED TIGER: {dr_tiger_tier_name(Requested)} proposed. Votes 1/{Squad.Length}. Confirm within {Seconds}s.")
        Refresh()

    dr_tiger_confirm_vote<public>(Agent:agent):void =
        EnsureInit()
        Squad := GetPlayspace().GetPlayers()
        Sync(Squad)
        if (Player := player[Agent], HasPlayer(Squad, Player)?, Pending?, not InRun?):
            if (not Eligible(Squad)?):
                ClearVote()
                Announce("Cursed Tiger vote cancelled: every squad member needs Rank 5.")
            else:
                if (not HasPlayer(Votes, Player)?):
                    set Votes += array{Player}
                var Count:int = 0
                for (P : Squad):
                    if (HasPlayer(Votes, P)?):
                        set Count += 1
                if (Count = Squad.Length):
                    Commit(Agent)
                else:
                    Announce("CURSED TIGER: {dr_tiger_tier_name(Proposed)} - confirmed {Count}/{Squad.Length}.")
        Refresh()

    dr_tiger_cancel_vote<public>(Agent:agent):void =
        EnsureInit()
        Squad := GetPlayspace().GetPlayers()
        Sync(Squad)
        if (Player := player[Agent], HasPlayer(Squad, Player)?, Pending?, not InRun?):
            ClearVote()
            Announce("Cursed Tiger vote cancelled. {dr_tiger_tier_name(Tier)} remains selected.")
        Refresh()

    ClearVote():void =
        set Pending = false
        set Proposed = 0
        set Votes = array{}
        set VoteDeadline = 0.0

    Commit(Agent:agent):void =
        Previous := Tier
        set Tier = Proposed
        ClearVote()
        ApplyProfiles()
        Announce("CURSED TIGER CONFIRMED: {dr_tiger_tier_name(Tier)}.")
        for (V : dr_tiger_confirm_vfx):
            V.Disable()
            V.Enable()
        set BurstActive = true
        set BurstDeadline = GetSimulationElapsedTime() + 2.0
        if (Tier > 0):
            if (A := dr_tiger_tier_audio[Tier - 1]):
                A.Play()
        if (Tier > Previous):
            for (T : dr_tiger_increased_outputs):
                T.Trigger(Agent)

    # --- Run lifecycle --------------------------------------------------------
    # Call before resetting players or enabling enemy spawners.
    dr_tiger_begin_run<public>():logic =
        EnsureInit()
        if (InRun?):
            return false
        Sync(GetPlayspace().GetPlayers())
        if (Pending?):
            Announce("Finish or cancel the Cursed Tiger vote before starting the run.")
            Refresh()
            Fire(dr_tiger_rejected_outputs)
            return false
        if (GetPlayspace().GetPlayers().Length = 0):
            Fire(dr_tiger_rejected_outputs)
            return false
        set InRun = true
        set XPRemainders = map{}
        set PartRemainders = map{}
        set SpawnRemainder = 0
        ApplyProfiles()
        Refresh()
        Fire(dr_tiger_started_outputs)
        true

    # Call after all final rewards have been paid.
    dr_tiger_end_run<public>():void =
        EnsureInit()
        if (not InRun?):
            return
        set InRun = false
        set Tier = 0
        ClearVote()
        StopBurst()
        set KnownSquad = GetPlayspace().GetPlayers()
        ApplyProfiles()
        Refresh()

    OnBeginInput(MaybeAgent:?agent):void =
        dr_tiger_begin_run()

    OnEndInput(MaybeAgent:?agent):void =
        dr_tiger_end_run()

    Fire(Triggers:[]trigger_device):void =
        for (T : Triggers):
            T.Trigger()

    # --- Scaling API ----------------------------------------------------------
    dr_tiger_current<public>()<transacts>:int =
        Tier

    dr_tiger_settings<public>()<transacts>:dr_tiger_tier =
        dr_tiger_get_tier(Tier)

    dr_tiger_scale_health<public>(Base:float)<transacts>:float =
        if (Base <= 0.0):
            return 0.0
        Base * (1.0 * dr_tiger_settings().dr_tiger_hp) / 100.0

    dr_tiger_scale_damage<public>(Base:float)<transacts>:float =
        if (Base <= 0.0):
            return 0.0
        Min(500.0, Base * (1.0 * dr_tiger_settings().dr_tiger_damage) / 100.0)

    dr_tiger_spawn_interval<public>(BaseSeconds:float)<transacts>:float =
        if (BaseSeconds <= 0.0):
            return 0.25
        Rate := (1.0 * dr_tiger_settings().dr_tiger_spawn) / 100.0
        Interval := BaseSeconds / Rate
        Max(0.25, Interval)

    # Carries fractional spawns between pulses. Use either this count helper
    # or the interval helper for a given spawner, never both.
    dr_tiger_spawn_count<public>(BaseCount:int):int =
        if (BaseCount <= 0):
            return 0
        if (not InRun?):
            return BaseCount
        Total := BaseCount * dr_tiger_settings().dr_tiger_spawn + SpawnRemainder
        set SpawnRemainder = Mod[Total, 100] or 0
        Quotient[Total, 100] or BaseCount

    # Call once for a newly spawned enemy. Bound spawners call this automatically.
    dr_tiger_apply_enemy_health<public>(Enemy:agent):void =
        if (InRun?, dr_tiger_scale_spawned_health?):
            if (not player[Enemy]):
                if (C := Enemy.GetFortCharacter[], C.IsActive[]):
                    Health := dr_tiger_scale_health(C.GetMaxHealth())
                    if (Health > 0.0):
                        C.SetMaxHealth(Health)
                        C.SetHealth(Health)

    # Pure nearest-integer previews. Use award functions for actual payouts.
    dr_tiger_preview_xp<public>(Base:int)<transacts>:int =
        if (Base <= 0):
            return 0
        Quotient[Base * dr_tiger_settings().dr_tiger_xp + 50, 100] or Base

    dr_tiger_preview_parts<public>(Base:int)<transacts>:int =
        if (Base <= 0):
            return 0
        Quotient[Base * dr_tiger_settings().dr_tiger_parts + 50, 100] or Base

    # Actual payouts retain fractional rewards per player across the run.
    dr_tiger_award_xp<public>(Player:player, Base:int):int =
        if (Base <= 0):
            return 0
        var Amount:int = Base
        if (InRun?):
            var Rem:int = 0
            if (R := XPRemainders[Player]):
                set Rem = R
            Total := Base * dr_tiger_settings().dr_tiger_xp + Rem
            set Amount = Quotient[Total, 100] or Base
            if (set XPRemainders[Player] = Mod[Total, 100] or 0) {}
        if (Amount > 0):
            AddLifetimeXP(Player, Amount)
        Amount

    dr_tiger_award_parts<public>(Player:player, Base:int):int =
        if (Base <= 0):
            return 0
        var Amount:int = Base
        if (InRun?):
            var Rem:int = 0
            if (R := PartRemainders[Player]):
                set Rem = R
            Total := Base * dr_tiger_settings().dr_tiger_parts + Rem
            set Amount = Quotient[Total, 100] or Base
            if (set PartRemainders[Player] = Mod[Total, 100] or 0) {}
        if (Amount > 0):
            AddRunMonsterParts(Player, Amount)
        Amount

    ApplyProfiles():void =
        # Disable every profile before enabling the selected one.
        for (P : dr_tiger_profiles):
            for (M : P.dr_tiger_managers):
                M.Disable()
        if (Selected := dr_tiger_profiles[Tier]):
            for (M : Selected.dr_tiger_managers):
                M.Enable()

    # --- Presentation ---------------------------------------------------------
    Announce(Text:string):void =
        for (H : dr_tiger_hud):
            H.Show(dr_tiger_text.Dynamic(Text))

    Notify(Agent:agent, Text:string):void =
        if (Player := player[Agent]):
            for (H : dr_tiger_hud):
                H.Show(dr_tiger_text.Dynamic(Text), ?Players := array{Player}, ?Duration := 4.0)

    SetButton(Button:conditional_button_device, On:logic):void =
        if (On?):
            Button.Enable()
        else:
            Button.Disable()

    SetEffects(Effects:[]vfx_spawner_device, On:logic):void =
        for (V : Effects):
            if (On?):
                V.Enable()
            else:
                V.Disable()

    StopBurst():void =
        SetEffects(dr_tiger_confirm_vfx, false)
        set BurstActive = false

    Refresh():void =
        Unlocked := Eligible(KnownSquad)
        var StatueOpen:logic = false
        var CanChoose:logic = false
        var CanReset:logic = false
        var VotingOpen:logic = false
        if (not InRun?):
            if (Pending?):
                set VotingOpen = true
            else:
                set StatueOpen = true
                if (Unlocked?):
                    set CanChoose = true
                    if (Tier > 0):
                        set CanReset = true
        # Keep the main statue interactive in a locked lobby to explain the lock.
        SetButton(dr_tiger_statue, StatueOpen)
        for (B : dr_tiger_tier_buttons):
            SetButton(B, CanChoose)
        SetButton(dr_tiger_reset, CanReset)
        SetButton(dr_tiger_confirm, VotingOpen)
        SetButton(dr_tiger_cancel, VotingOpen)

        if (not Unlocked?):
            dr_tiger_statue.SetInteractionText(dr_tiger_text.Dynamic("Cursed Tiger - requires every squad member at Rank 5+"))
        else if (Tier >= 5):
            dr_tiger_statue.SetInteractionText(dr_tiger_text.Dynamic("Cursed Tiger - maximum difficulty"))
        else:
            dr_tiger_statue.SetInteractionText(dr_tiger_text.Dynamic("Cursed Tiger - propose {dr_tiger_tier_name(Tier + 1)}"))

        var State:int = 0
        if (Tier > 0):
            set State = Tier + 1
        else if (Unlocked?):
            set State = 1
        var Key:int = State * 2
        if (Pending?):
            set Key += 1
        if (Key <> VisualKey):
            set VisualKey = Key
            SetEffects(dr_tiger_locked_vfx, false)
            SetEffects(dr_tiger_ready_vfx, false)
            SetEffects(dr_tiger_tier_vfx, false)
            SetEffects(dr_tiger_vote_vfx, false)
            if (State = 0):
                SetEffects(dr_tiger_locked_vfx, true)
            else if (State = 1):
                SetEffects(dr_tiger_ready_vfx, true)
            else if (V := dr_tiger_tier_vfx[State - 2]):
                V.Enable()
            if (Pending?):
                SetEffects(dr_tiger_vote_vfx, true)

        Settings := dr_tiger_settings()
        var Text:string = "CURSED TIGER | {dr_tiger_tier_name(Tier)} | HP {Settings.dr_tiger_hp}% | Damage {Settings.dr_tiger_damage}% | Spawns {Settings.dr_tiger_spawn}% | XP {Settings.dr_tiger_xp}% | Parts {Settings.dr_tiger_parts}%"
        if (Pending?):
            Next := dr_tiger_get_tier(Proposed)
            set Text = "VOTE: {dr_tiger_tier_name(Proposed)} | {Votes.Length}/{KnownSquad.Length} confirmed | HP {Next.dr_tiger_hp}% | Damage {Next.dr_tiger_damage}% | Spawns {Next.dr_tiger_spawn}% | XP {Next.dr_tiger_xp}% | Parts {Next.dr_tiger_parts}%"
        else if (not InRun?, not Unlocked?):
            var Ready:int = 0
            for (P : KnownSquad):
                if (GetLifetimeLevel(P) >= 5):
                    set Ready += 1
            set Text = "CURSED TIGER LOCKED | Rank 5+ required for everyone | {Ready}/{KnownSquad.Length} eligible | Normal"
        else if (InRun?):
            set Text = "CURSED TIGER | {dr_tiger_tier_name(Tier)} | Difficulty fixed for this run"
        if (Text <> DisplayText):
            set DisplayText = Text
            for (B : dr_tiger_billboard):
                B.SetText(dr_tiger_text.Dynamic(Text))

# One editor-configured set of Creature Managers per difficulty profile.
dr_tiger_profile<public> := class<concrete>:
    @editable dr_tiger_managers:[]creature_manager_device = array{}

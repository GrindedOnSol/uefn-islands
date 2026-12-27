using { /Fortnite.com/Devices }
using { /Verse.org/Simulation }
using { /UnrealEngine.com/Temporary/Diagnostics }

# =============================================================================
# hub_lounge_cinema.verse  (NEW - Agent 3, Dec 26, 2026)
# Hub Lounge Sitting Area + Emote Pedestal + in-engine Sanctum Cinema for
# Elemental Sanctum: Roguelike (original IP).
#
# Lounge (blueprint/LEVEL_AND_DEVICE_BLUEPRINT.md section 2.3):
#   - 8-10 Chair devices around the firepit / oasis, facing the cinema screen.
#   - Tracks who is seated (SeatedEvent / ExitedEvent) for ambient cues only.
#   - NO REWARDS FOR SITTING OR EMOTING. The master design says "No idle income:
#     sitting earns nothing" (players disliked Havoc Hotel 2 rest income), and
#     Rule 4.4 bars XP as a reward. An AFK threshold only changes the ambient
#     label (a seated player idle past AfkSeconds is shown as resting); it never
#     grants Spirit Shards, Run Gold, or XP.
#   - Emote Pedestal: a Mutator Zone around the pedestal. Emotes inside it play
#     a small burst and chime. The pedestal Billboard shows the party's combined
#     escape count (saved Escapes in player_persistence.verse).
#
# Sanctum Cinema (section 2.6):
#   - 3 Cinematic Sequence devices, one per in-engine clip:
#       index 0 = Boss Previews, 1 = Sanctum Highlights, 2 = Codes & Tips
#   - 3 selector Buttons + optional Next / Previous cycle Buttons.
#   - Tip Billboards (Codes & Tips text).
#   - 100% in-engine Level Sequences. No Video Player streams, URLs, QR codes,
#     social handles, or real-person footage (Rules 1.12 and 1.2).
#
# Standalone: this device does not need a reference from the run manager.
# Place it once in the hub and wire its own @editable fields.
#
# NOT COMPILED YET. Device event handlers use (Agent:agent), matching the other
# Verse files in this project. If the first compile says an event sends a
# device_event_payload, change that handler to take the payload and read
# Payload.Instigator? (see AIRGPU_IMPORT_RUNBOOK.md, compile fixes).
# =============================================================================

hub_lounge_cinema<public> := class(creative_device):

    # --- Lounge ---------------------------------------------------------------
    # 8-10 Chair devices. Order does not matter.
    @editable LoungeChairs:[]chair_device = array{}
    # Mutator Zone covering the Emote Pedestal and its standing area.
    @editable EmotePedestalZone:mutator_zone_device = mutator_zone_device{}
    # Optional Trigger on the pedestal (interact). Leave unwired if not placed.
    # Optional. Leave empty if no pedestal trigger is placed.
    @editable EmotePedestalTriggers:[]trigger_device = array{}
    # Billboard on the pedestal: party escape count + who is hanging out.
    @editable PedestalBillboard:billboard_device = billboard_device{}
    # Short lounge ambience loop (Heard by All, looping).
    @editable LoungeAudio:audio_player_device = audio_player_device{}
    # Burst played when a player emotes at the pedestal.
    @editable EmoteBurstVFX:vfx_spawner_device = vfx_spawner_device{}
    # Soft chime played with the emote burst.
    @editable EmoteChimeAudio:audio_player_device = audio_player_device{}
    # Lounge seat glow unlocked by milestone code 5319 (Gale Chakram). Cosmetic only.
    @editable SeatGlowVFX:vfx_spawner_device = vfx_spawner_device{}

    # --- Sanctum Cinema -------------------------------------------------------
    # Exactly 3 Cinematic Sequence devices, in order:
    # [0] Boss Previews, [1] Sanctum Highlights, [2] Codes & Tips.
    @editable CinemaClips:[]cinematic_sequence_device = array{}
    @editable BossPreviewsButton:button_device = button_device{}
    @editable HighlightsButton:button_device = button_device{}
    @editable TipsButton:button_device = button_device{}
    # Optional cycle controls. Leave unwired if not placed.
    # Optional cycle controls. Leave empty if not placed.
    @editable NextClipButtons:[]button_device = array{}
    @editable PreviousClipButtons:[]button_device = array{}
    # "Now showing" label above the screen.
    @editable NowShowingBillboard:billboard_device = billboard_device{}
    # 2-3 tip panels beside the screen.
    @editable TipBillboards:[]billboard_device = array{}

    # --- Tuning ---------------------------------------------------------------
    # A seated player with no new seat/emote activity for this long is shown as
    # resting. Display only; nothing is granted or removed.
    AfkSeconds:float = 300.0
    LoungeRefreshSeconds:float = 5.0
    ClipCount:int = 3

    # --- State ----------------------------------------------------------------
    var SeatedPlayers:[player]logic = map{}
    var LastActiveTime:[player]float = map{}
    var SeatGlowUnlocked:[player]logic = map{}
    var CurrentClip:int = 0
    var PedestalEmotes:int = 0

    OnBegin<override>()<suspends>:void =
        for (Chair : LoungeChairs):
            Chair.SeatedEvent.Subscribe(OnSeated)
            Chair.ExitedEvent.Subscribe(OnUnseated)
        EmotePedestalZone.AgentBeginsEmotingEvent.Subscribe(OnPedestalEmote)
        for (PedestalTrigger : EmotePedestalTriggers):
            PedestalTrigger.TriggeredEvent.Subscribe(OnPedestalTrigger)
        BossPreviewsButton.InteractedWithEvent.Subscribe(OnBossPreviews)
        HighlightsButton.InteractedWithEvent.Subscribe(OnHighlights)
        TipsButton.InteractedWithEvent.Subscribe(OnTips)
        for (NextBtn : NextClipButtons):
            NextBtn.InteractedWithEvent.Subscribe(OnNextClip)
        for (PrevBtn : PreviousClipButtons):
            PrevBtn.InteractedWithEvent.Subscribe(OnPreviousClip)
        GetPlayspace().PlayerAddedEvent().Subscribe(OnPlayerJoined)
        GetPlayspace().PlayerRemovedEvent().Subscribe(OnPlayerLeft)
        for (Player : GetPlayspace().GetPlayers()):
            OnPlayerJoined(Player)

        LoungeAudio.Play()
        RefreshTipBillboards()
        PlayClip(0)
        RefreshPedestal()
        spawn{LoungeRefreshLoop()}
        Print("Hub lounge and Sanctum Cinema ready.")

    # =========================================================================
    # Lounge seating (tracking and ambience only, never rewards)
    # =========================================================================

    OnSeated(Agent:agent):void =
        if (Player := player[Agent]):
            if (set SeatedPlayers[Player] = true) {}
            MarkActive(Player)
            RefreshPedestal()

    OnUnseated(Agent:agent):void =
        if (Player := player[Agent]):
            if (set SeatedPlayers[Player] = false) {}
            RefreshPedestal()

    OnPlayerJoined(Player:player):void =
        if (HasLoungeSeatGlowFromCodes(Player)? or HasLoungePerkFromCodes(Player)?):
            UnlockSeatGlow(Player)
        RefreshPedestal()

    OnPlayerLeft(Player:player):void =
        if (set SeatedPlayers[Player] = false) {}
        RefreshPedestal()

    MarkActive(Player:player):void =
        if (set LastActiveTime[Player] = GetSimulationElapsedTime()) {}

    # Seated players who sat or emoted within AfkSeconds.
    CountActiveSeated():int =
        Now := GetSimulationElapsedTime()
        var Count:int = 0
        for (Player : GetPlayspace().GetPlayers()):
            if (SeatedPlayers[Player]?):
                var LastActive:float = Now
                if (ExistingLast := LastActiveTime[Player]):
                    set LastActive = ExistingLast
                if (Now - LastActive < AfkSeconds):
                    set Count += 1
        Count

    CountSeated():int =
        var Count:int = 0
        for (Player : GetPlayspace().GetPlayers()):
            if (SeatedPlayers[Player]?):
                set Count += 1
        Count

    PartyEscapes():int =
        var Total:int = 0
        for (Player : GetPlayspace().GetPlayers()):
            set Total += GetSave(Player).Escapes
        Total

    LoungeRefreshLoop()<suspends>:void =
        loop:
            Sleep(LoungeRefreshSeconds)
            RefreshPedestal()

    RefreshPedestal():void =
        PedestalBillboard.SetText(LoungeText.Pedestal(PartyEscapes(), CountSeated(), CountActiveSeated()))

    # =========================================================================
    # Emote Pedestal (cosmetic burst + chime only)
    # =========================================================================

    OnPedestalEmote(Agent:agent):void =
        CelebrateEmote(Agent)

    OnPedestalTrigger(MaybeAgent:?agent):void =
        if (Agent := MaybeAgent?):
            CelebrateEmote(Agent)

    CelebrateEmote(Agent:agent):void =
        if (Player := player[Agent]):
            MarkActive(Player)
        set PedestalEmotes += 1
        EmoteBurstVFX.Enable()
        EmoteChimeAudio.Play()
        RefreshPedestal()

    # Called by code_terminal_keypad when milestone 5319 (or lounge code 9753) is
    # redeemed, and automatically on player join if already redeemed in save data.
    # Cosmetic seat glow only; grants no currency.
    UnlockSeatGlow<public>(Player:player):void =
        if (set SeatGlowUnlocked[Player] = true) {}
        SeatGlowVFX.Enable()

    # =========================================================================
    # Sanctum Cinema (in-engine clips only)
    # =========================================================================

    OnBossPreviews(Agent:agent):void =
        PlayClip(0)

    OnHighlights(Agent:agent):void =
        PlayClip(1)

    OnTips(Agent:agent):void =
        PlayClip(2)

    OnNextClip(Agent:agent):void =
        PlayClip(WrapClip(CurrentClip + 1))

    OnPreviousClip(Agent:agent):void =
        PlayClip(WrapClip(CurrentClip - 1))

    # Wraps a clip index into 0..ClipCount-1 without failable Mod.
    WrapClip(Index:int):int =
        if (Index >= ClipCount):
            return Index - ClipCount
        if (Index < 0):
            return Index + ClipCount
        Index

    PlayClip(Index:int):void =
        if (Index < 0 or Index >= ClipCount):
            return
        for (Clip : CinemaClips):
            Clip.Stop()
        if (Clip := CinemaClips[Index]):
            Clip.Play()
            set CurrentClip = Index
            NowShowingBillboard.SetText(ClipTitle(Index))

    ClipTitle(Index:int)<transacts>:message =
        if (Index = 1):
            return LoungeText.Highlights
        if (Index = 2):
            return LoungeText.Tips
        LoungeText.BossPreviews

    RefreshTipBillboards():void =
        for (Index -> Board : TipBillboards):
            if (Index = 0):
                Board.SetText(LoungeText.TipCodes)
            else if (Index = 1):
                Board.SetText(LoungeText.TipRerolls)
            else:
                Board.SetText(LoungeText.TipShards)

LoungeText<public> := module:
    Pedestal<public><localizes>(Escapes:int, Seated:int, Active:int):message = "Party Escapes: {Escapes} | Lounging: {Seated} | Active: {Active}"
    BossPreviews<public><localizes>:message = "Now Showing: Boss Previews"
    Highlights<public><localizes>:message = "Now Showing: Sanctum Highlights"
    Tips<public><localizes>:message = "Now Showing: Codes & Tips"
    TipCodes<public><localizes>:message = "Milestone codes unlock when you defeat each wing boss. Enter them at the Code Terminal."
    TipRerolls<public><localizes>:message = "Each room gives 5 Free Rerolls when you pick a reward."
    TipShards<public><localizes>:message = "Spirit Shards (saved) are banked after every cleared room."

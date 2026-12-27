using { /Fortnite.com/Devices }
using { /Verse.org/Simulation }
using { /UnrealEngine.com/Temporary/Diagnostics }

# =============================================================================
# grand_hall_cinema.verse
# Grand Hall Lounge Sitting Area + Emote Pedestal + Portrait Gallery Cinema
# for Wizarding Academy: Roguelike (original IP).
#
#   - 8-10 Chair devices facing the Portrait Gallery screen.
#   - NO idle income for sitting or emoting (Rule 4.4 / design policy).
#   - Emote Pedestal Mutator Zone plays an ambient burst & chime and shows
#     combined party escapes on PedestalBillboard.
#   - 3 in-engine Level Sequence clips:
#       [0] Boss Previews, [1] Academy Highlights, [2] Codes & Tips.
#   - Uses clean map-lookup bindings without variable shadowing (UEFN 44.10).
# =============================================================================

GalleryText<public> := module:
    PedestalLabel<public><localizes>(Escapes:int, SeatedCount:int, RestingCount:int):message = "Academy Escapes: {Escapes} | Lounge: {SeatedCount} seated ({RestingCount} resting)"
    NowShowing<public><localizes>(ClipTitle:string):message = "Portrait Gallery: {ClipTitle}"
    TipBody<public><localizes>(Text:string):message = "{Text}"

grand_hall_cinema<public> := class(creative_device):

    # --- Grand Hall Lounge ---------------------------------------------------
    # Enable only when NextClipButton, PrevClipButton and EmotePedestalTrigger are placed.
    @editable EnableExtraControls:logic = false
    @editable LoungeChairs:[]chair_device = array{}
    @editable EmotePedestalZone:mutator_zone_device = mutator_zone_device{}
    @editable EmotePedestalTrigger:trigger_device = trigger_device{}
    @editable PedestalBillboard:billboard_device = billboard_device{}
    @editable LoungeAudio:audio_player_device = audio_player_device{}
    @editable EmoteBurstVFX:vfx_spawner_device = vfx_spawner_device{}
    @editable EmoteChimeAudio:audio_player_device = audio_player_device{}
    @editable SeatGlowVFX:vfx_spawner_device = vfx_spawner_device{}

    # --- Portrait Gallery Cinema (100% in-engine Level Sequences) ------------
    # [0] Boss Previews, [1] Academy Highlights, [2] Codes & Tips.
    @editable CinemaClips:[]cinematic_sequence_device = array{}
    @editable BossPreviewsButton:button_device = button_device{}
    @editable HighlightsButton:button_device = button_device{}
    @editable TipsButton:button_device = button_device{}
    @editable NextClipButton:button_device = button_device{}
    @editable PrevClipButton:button_device = button_device{}
    @editable NowShowingBillboard:billboard_device = billboard_device{}
    @editable TipBillboard:billboard_device = billboard_device{}

    @editable AfkSeconds:float = 120.0

    # The gallery remains usable before any Level Sequences are authored.
    GalleryExhibits:[]string = array{
        "Thornmaw (5), Brewmaster Golem (10), Inkbound Archivist (15), Clockwork Sentinel (20), Dark Archmage (25)."
        "Choose a House, clear 25 rooms, and combine spells from different Houses to unlock combos."
        "Try community codes 3419, 7052, 2864, 9137 and 56208 at the Rune Terminal."
    }

    var SeatedPlayers:[player]logic = map{}
    var LastActiveTime:[player]float = map{}
    var CurrentClipIndex:int = 0
    var CurrentTipIndex:int = 0

    ClipTitles:[]string = array{
        "Castle Boss Previews"
        "Academy Highlights"
        "Rune Codes & Spell Tips"
    }

    AcademyTips:[]string = array{
        "Mix spells from two Houses to unlock 6 Cross-Discipline Combos!"
        "Arcane Shards bank automatically after every cleared castle room."
        "You get 5 free spell rerolls in every room. Use them to chase combos!"
        "Defeat Bosses at Rooms 5, 10, 15, 20, and 25 to reveal Rune Terminal codes."
        "Upgrade Phoenix Revival at the Vitality Lectern for up to 38% Free Revive card odds."
    }

    OnBegin<override>()<suspends>:void =
        for (Chair : LoungeChairs):
            Chair.SeatedEvent.Subscribe(OnPlayerSeated)
            Chair.ExitedEvent.Subscribe(OnPlayerExited)
        EmotePedestalZone.AgentBeginsEmotingEvent.Subscribe(OnPedestalEmote)
        if (EnableExtraControls?):
            EmotePedestalTrigger.TriggeredEvent.Subscribe(OnPedestalTrigger)

        BossPreviewsButton.InteractedWithEvent.Subscribe(OnSelectBossPreviews)
        HighlightsButton.InteractedWithEvent.Subscribe(OnSelectHighlights)
        TipsButton.InteractedWithEvent.Subscribe(OnSelectTips)
        if (EnableExtraControls?):
            NextClipButton.InteractedWithEvent.Subscribe(OnNextClip)
            PrevClipButton.InteractedWithEvent.Subscribe(OnPrevClip)

        GetPlayspace().PlayerAddedEvent().Subscribe(OnPlayerJoined)
        GetPlayspace().PlayerRemovedEvent().Subscribe(OnPlayerLeft)

        LoungeAudio.Play()
        for (Player : GetPlayspace().GetPlayers()):
            TouchActivity(Player)
        RefreshSeatGlow()
        RefreshPedestalBillboard()
        PlayClip(0)
        spawn{TipRotationLoop()}

    OnPlayerJoined(Player:player):void =
        TouchActivity(Player)
        RefreshSeatGlow()
        RefreshPedestalBillboard()

    OnPlayerLeft(Player:player):void =
        if (set SeatedPlayers[Player] = false) {}
        RefreshPedestalBillboard()

    TouchActivity(Player:player):void =
        Now := GetSimulationElapsedTime()
        if (set LastActiveTime[Player] = Now) {}

    OnPlayerSeated(Agent:agent):void =
        if (Player := player[Agent]):
            if (set SeatedPlayers[Player] = true) {}
            TouchActivity(Player)
            RefreshSeatGlow()
            RefreshPedestalBillboard()

    OnPlayerExited(Agent:agent):void =
        if (Player := player[Agent]):
            if (set SeatedPlayers[Player] = false) {}
            TouchActivity(Player)
            RefreshPedestalBillboard()

    OnPedestalEmote(Agent:agent):void =
        if (Player := player[Agent]):
            TouchActivity(Player)
            EmoteBurstVFX.Enable()
            EmoteChimeAudio.Play()
            RefreshPedestalBillboard()

    OnPedestalTrigger(MaybeAgent:?agent):void =
        if (Agent := MaybeAgent?, Player := player[Agent]):
            TouchActivity(Player)
            EmoteBurstVFX.Enable()
            EmoteChimeAudio.Play()
            RefreshPedestalBillboard()

    RefreshSeatGlow<public>():void =
        var AnyGlow:logic = false
        for (Player : GetPlayspace().GetPlayers()):
            if (HasLoungeSeatGlow[Player]):
                set AnyGlow = true
        if (AnyGlow?):
            SeatGlowVFX.Enable()
        else:
            SeatGlowVFX.Disable()

    RefreshPedestalBillboard<public>():void =
        Now := GetSimulationElapsedTime()
        var TotalEscapes:int = 0
        var SeatedCount:int = 0
        var RestingCount:int = 0
        for (Player : GetPlayspace().GetPlayers()):
            Save := GetOrInitSave(Player)
            set TotalEscapes += Save.Escapes
            var IsSeated:logic = false
            if (SeatFlag := SeatedPlayers[Player]):
                set IsSeated = SeatFlag
            if (IsSeated?):
                set SeatedCount += 1
                var LastSeen:float = Now
                if (Seen := LastActiveTime[Player]):
                    set LastSeen = Seen
                if (Now - LastSeen >= AfkSeconds):
                    set RestingCount += 1
        PedestalBillboard.SetText(GalleryText.PedestalLabel(TotalEscapes, SeatedCount, RestingCount))

    # --- Portrait Gallery Clip Controls --------------------------------------

    OnSelectBossPreviews(Agent:agent):void =
        if (Player := player[Agent]):
            TouchActivity(Player)
        PlayClip(0)

    OnSelectHighlights(Agent:agent):void =
        if (Player := player[Agent]):
            TouchActivity(Player)
        PlayClip(1)

    OnSelectTips(Agent:agent):void =
        if (Player := player[Agent]):
            TouchActivity(Player)
        PlayClip(2)

    OnNextClip(Agent:agent):void =
        if (Player := player[Agent]):
            TouchActivity(Player)
        var NextIdx:int = CurrentClipIndex + 1
        if (NextIdx >= ClipTitles.Length):
            set NextIdx = 0
        PlayClip(NextIdx)

    OnPrevClip(Agent:agent):void =
        if (Player := player[Agent]):
            TouchActivity(Player)
        var PrevIdx:int = CurrentClipIndex - 1
        if (PrevIdx < 0):
            set PrevIdx = ClipTitles.Length - 1
        PlayClip(PrevIdx)

    PlayClip(Index:int):void =
        set CurrentClipIndex = Index
        for (ClipIdx -> Clip : CinemaClips):
            if (ClipIdx = Index):
                Clip.Play()
            else:
                Clip.Stop()
        if (Title := ClipTitles[Index]):
            NowShowingBillboard.SetText(GalleryText.NowShowing(Title))
        if (not CinemaClips[Index]):
            if (Exhibit := GalleryExhibits[Index]):
                NowShowingBillboard.SetText(GalleryText.TipBody("{ClipTitlesText(Index)}: {Exhibit}"))

    ClipTitlesText(Index:int)<transacts>:string =
        if (Title := ClipTitles[Index]):
            return Title
        "Portrait Gallery"

    TipRotationLoop()<suspends>:void =
        loop:
            if (Tip := AcademyTips[CurrentTipIndex]):
                TipBillboard.SetText(GalleryText.TipBody(Tip))
            set CurrentTipIndex += 1
            if (CurrentTipIndex >= AcademyTips.Length):
                set CurrentTipIndex = 0
            RefreshPedestalBillboard()
            Sleep(12.0)

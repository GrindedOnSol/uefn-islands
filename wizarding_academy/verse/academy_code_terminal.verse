using { /Fortnite.com/Devices }
using { /Fortnite.com/UI }
using { /UnrealEngine.com/Temporary/UI }
using { /UnrealEngine.com/Temporary/Diagnostics }
using { /Verse.org/Simulation }

# =============================================================================
# academy_code_terminal.verse
# Rune Terminal 0-9 Numeric Keypad for Wizarding Academy: Roguelike.
#
#   - 5 Boss Milestone codes (require player's boss defeat unlock):
#       ID 1: 2718  (Room 5  Thornmaw)           -> +40 starting Spell Gold every run
#       ID 2: 6035  (Room 10 Brewmaster Golem)   -> +25 Arcane Shards
#       ID 3: 8492  (Room 15 Inkbound Archivist) -> Stormglass Wand unlocked
#       ID 4: 1573  (Room 20 Clockwork Sentinel) -> Nightbriar Wand + lounge seat glow
#       ID 5: 9264  (Room 25 Dark Archmage)      -> +75 Arcane Shards + Champion Banner
#   - 5 Community codes (redeemable once per player):
#       ID 10: 3419  -> +20 Arcane Shards
#       ID 11: 7052  -> +30 starting Spell Gold on next run
#       ID 12: 2864  -> Gildedroot Wand unlocked
#       ID 13: 9137  -> Lounge seat glow unlocked
#       ID 14: 56208 -> +15 Arcane Shards
#   - 5 wrong entries lock out that player's keypad for 30 seconds.
#   - Unlocked milestone codes also appear as one-press Claim buttons.
# =============================================================================

code_entry<public> := struct:
    CodeID:int
    Digits:string
    IsMilestone:logic
    MilestoneBit:int
    RewardSummary:string
    ShardReward:int
    NextRunGoldBonus:int

KeypadText<public> := module:
    Digit0<public><localizes>:message = "0"
    Digit1<public><localizes>:message = "1"
    Digit2<public><localizes>:message = "2"
    Digit3<public><localizes>:message = "3"
    Digit4<public><localizes>:message = "4"
    Digit5<public><localizes>:message = "5"
    Digit6<public><localizes>:message = "6"
    Digit7<public><localizes>:message = "7"
    Digit8<public><localizes>:message = "8"
    Digit9<public><localizes>:message = "9"
    ClearLabel<public><localizes>:message = "Clear"
    SubmitLabel<public><localizes>:message = "Submit"
    CloseLabel<public><localizes>:message = "Close"
    EmptyDisplay<public><localizes>:message = "----"
    Prompt<public><localizes>:message = "Enter 4-6 digit Rune Code"
    DynamicText<public><localizes>(Text:string):message = "{Text}"
    ClaimMilestoneLabel<public><localizes>(Digits:string):message = "Claim {Digits}"
    PlaqueLocked<public><localizes>(RoomNum:int):message = "Room {RoomNum} Boss Plaque: Defeat boss to reveal Rune Code"
    PlaqueUnlocked<public><localizes>(RoomNum:int, Digits:string):message = "Room {RoomNum} Boss Plaque: Code {Digits}"
    PlaqueClaimed<public><localizes>(RoomNum:int, Digits:string):message = "Room {RoomNum} Boss Plaque: {Digits} (Claimed)"

digit_button_handler := class:
    Owner:academy_code_terminal
    Digit:int

    OnClick(Msg:widget_message):void =
        Owner.HandleDigitPressed(Msg.Player, Digit)

milestone_claim_handler := class:
    Owner:academy_code_terminal
    Digits:string

    OnClick(Msg:widget_message):void =
        Owner.HandleDirectClaim(Msg.Player, Digits)

academy_code_terminal<public> := class(creative_device):

    @editable TerminalButton:button_device = button_device{}
    # 5 Milestone Plaques behind the Rune Terminal (0=Room 5, 1=Room 10, 2=Room 15, 3=Room 20, 4=Room 25).
    @editable MilestonePlaques:[]billboard_device = array{}
    @editable SuccessAudio:audio_player_device = audio_player_device{}
    @editable ErrorAudio:audio_player_device = audio_player_device{}
    @editable RewardHUD:hud_message_device = hud_message_device{}
    @editable LockoutHUD:hud_message_device = hud_message_device{}
    @editable LoungeCinema:grand_hall_cinema = grand_hall_cinema{}
    var RefreshCallback:?type{_(:player):void} = false

    RegisterRefreshCallback<public>(Fn:type{_(:player):void}):void =
        set RefreshCallback = option{Fn}

    MaxDigits:int = 6
    MaxFailedAttempts:int = 5
    LockoutDurationSeconds:float = 30.0

    CodeCatalog:[]code_entry = array{
        code_entry{CodeID := 1, Digits := "2718", IsMilestone := true, MilestoneBit := 1, RewardSummary := "+40 starting Spell Gold on every future run", ShardReward := 0, NextRunGoldBonus := 0}
        code_entry{CodeID := 2, Digits := "6035", IsMilestone := true, MilestoneBit := 2, RewardSummary := "+25 Arcane Shards", ShardReward := 25, NextRunGoldBonus := 0}
        code_entry{CodeID := 3, Digits := "8492", IsMilestone := true, MilestoneBit := 3, RewardSummary := "Unlocked starter wand: Stormglass Wand", ShardReward := 0, NextRunGoldBonus := 0}
        code_entry{CodeID := 4, Digits := "1573", IsMilestone := true, MilestoneBit := 4, RewardSummary := "Unlocked Nightbriar Wand + Grand Hall lounge seat glow", ShardReward := 0, NextRunGoldBonus := 0}
        code_entry{CodeID := 5, Digits := "9264", IsMilestone := true, MilestoneBit := 5, RewardSummary := "+75 Arcane Shards + Academy Champion Banner", ShardReward := 75, NextRunGoldBonus := 0}
        code_entry{CodeID := 10, Digits := "3419", IsMilestone := false, MilestoneBit := 0, RewardSummary := "+20 Arcane Shards", ShardReward := 20, NextRunGoldBonus := 0}
        code_entry{CodeID := 11, Digits := "7052", IsMilestone := false, MilestoneBit := 0, RewardSummary := "+30 starting Spell Gold on your next run", ShardReward := 0, NextRunGoldBonus := 30}
        code_entry{CodeID := 12, Digits := "2864", IsMilestone := false, MilestoneBit := 0, RewardSummary := "Unlocked starter wand: Gildedroot Wand", ShardReward := 0, NextRunGoldBonus := 0}
        code_entry{CodeID := 13, Digits := "9137", IsMilestone := false, MilestoneBit := 0, RewardSummary := "Grand Hall lounge seat glow unlocked", ShardReward := 0, NextRunGoldBonus := 0}
        code_entry{CodeID := 14, Digits := "56208", IsMilestone := false, MilestoneBit := 0, RewardSummary := "+15 Arcane Shards", ShardReward := 15, NextRunGoldBonus := 0}
    }

    var ActiveCanvas:[player]?canvas = map{}
    var EntryDigits:[player]string = map{}
    var DisplayText:[player]?text_block = map{}
    var StatusText:[player]?text_block = map{}
    var FailedAttempts:[player]int = map{}
    var LockoutUntil:[player]float = map{}

    OnBegin<override>()<suspends>:void =
        TerminalButton.InteractedWithEvent.Subscribe(OnTerminalInteract)
        GetPlayspace().PlayerAddedEvent().Subscribe(OnPlayerJoined)
        GetPlayspace().PlayerRemovedEvent().Subscribe(OnPlayerLeft)
        for (Player : GetPlayspace().GetPlayers()):
            GetOrInitSave(Player)
            RefreshPlaques(Player)

    OnPlayerJoined(Player:player):void =
        GetOrInitSave(Player)
        RefreshPlaques(Player)

    OnPlayerLeft(Player:player):void =
        CloseKeypad(Player)

    OnTerminalInteract(Agent:agent):void =
        if (Player := player[Agent]):
            if (IsLockedOut(Player)?):
                LockoutHUD.Show(Player, KeypadText.DynamicText("Rune Terminal locked for 30s after 5 wrong codes."), ?DisplayTime := 4.0)
                return
            OpenKeypad(Player)

    ConsumePendingNextRunGold<public>(Player:player):int =
        TakePendingNextRunGold(Player)

    IsLockedOut(Player:player)<transacts>:logic =
        Now := GetSimulationElapsedTime()
        if (Until := LockoutUntil[Player]):
            if (Now < Until):
                return true
        false

    GetEntryDigits(Player:player)<transacts>:string =
        if (Val := EntryDigits[Player]):
            return Val
        ""

    GetFailedAttempts(Player:player)<transacts>:int =
        if (Val := FailedAttempts[Player]):
            return Val
        0

    DigitMessages:[]message = array{
        KeypadText.Digit0, KeypadText.Digit1, KeypadText.Digit2, KeypadText.Digit3, KeypadText.Digit4,
        KeypadText.Digit5, KeypadText.Digit6, KeypadText.Digit7, KeypadText.Digit8, KeypadText.Digit9
    }

    MakeDigitMessage(D:int)<transacts>:message =
        if (Msg := DigitMessages[D]):
            return Msg
        KeypadText.Digit0

    # --- Keypad UI -----------------------------------------------------------

    OpenKeypad(Player:player):void =
        CloseKeypad(Player)
        if (set EntryDigits[Player] = "") {}
        Display := text_block{DefaultText := KeypadText.EmptyDisplay}
        Status := text_block{DefaultText := KeypadText.Prompt}
        if (set DisplayText[Player] = option{Display}) {}
        if (set StatusText[Player] = option{Status}) {}

        var Rows:[]stack_box_slot = array{}
        set Rows += array{stack_box_slot{Widget := Display}}

        for (RowIndex := 0..2):
            Row := stack_box{Orientation := orientation.Horizontal}
            for (Col := 0..2):
                DigitVal := (RowIndex * 3) + Col + 1
                Btn := button_regular{DefaultText := MakeDigitMessage(DigitVal)}
                Handler := digit_button_handler{Owner := Self, Digit := DigitVal}
                Btn.OnClick().Subscribe(Handler.OnClick)
                Row.AddWidget(stack_box_slot{Widget := Btn})
            set Rows += array{stack_box_slot{Widget := Row}}

        BottomRow := stack_box{Orientation := orientation.Horizontal}
        ClearBtn := button_regular{DefaultText := KeypadText.ClearLabel}
        ClearBtn.OnClick().Subscribe(OnClearClicked)
        ZeroBtn := button_regular{DefaultText := KeypadText.Digit0}
        ZeroHandler := digit_button_handler{Owner := Self, Digit := 0}
        ZeroBtn.OnClick().Subscribe(ZeroHandler.OnClick)
        SubmitBtn := button_loud{DefaultText := KeypadText.SubmitLabel}
        SubmitBtn.OnClick().Subscribe(OnSubmitClicked)
        BottomRow.AddWidget(stack_box_slot{Widget := ClearBtn})
        BottomRow.AddWidget(stack_box_slot{Widget := ZeroBtn})
        BottomRow.AddWidget(stack_box_slot{Widget := SubmitBtn})
        set Rows += array{stack_box_slot{Widget := BottomRow}}

        # One-press Claim row for unlocked & unredeemed boss milestone codes.
        ClaimRow := stack_box{Orientation := orientation.Horizontal}
        var HasAnyClaim:logic = false
        for (Entry : CodeCatalog, Entry.IsMilestone?):
            if (HasUnlockedMilestone[Player, Entry.MilestoneBit]):
                if (not HasRedeemedCode[Player, Entry.CodeID]):
                    ClaimBtn := button_loud{DefaultText := KeypadText.ClaimMilestoneLabel(Entry.Digits)}
                    ClaimHandler := milestone_claim_handler{Owner := Self, Digits := Entry.Digits}
                    ClaimBtn.OnClick().Subscribe(ClaimHandler.OnClick)
                    ClaimRow.AddWidget(stack_box_slot{Widget := ClaimBtn})
                    set HasAnyClaim = true
        if (HasAnyClaim?):
            set Rows += array{stack_box_slot{Widget := ClaimRow}}

        CloseBtn := button_regular{DefaultText := KeypadText.CloseLabel}
        CloseBtn.OnClick().Subscribe(OnCloseClicked)
        set Rows += array{stack_box_slot{Widget := Status}}
        set Rows += array{stack_box_slot{Widget := CloseBtn}}

        MainBox := stack_box{Orientation := orientation.Vertical, Slots := Rows}
        Root := canvas{Slots := array{canvas_slot{Widget := MainBox}}}
        if (PlayerUI := GetPlayerUI[Player]):
            PlayerUI.AddWidget(Root, player_ui_slot{InputMode := ui_input_mode.All})
            if (set ActiveCanvas[Player] = option{Root}) {}

    CloseKeypad(Player:player):void =
        if (PlayerUI := GetPlayerUI[Player]):
            if (MaybeRoot := ActiveCanvas[Player], Root := MaybeRoot?):
                PlayerUI.RemoveWidget(Root)
        if (set ActiveCanvas[Player] = false) {}

    HandleDigitPressed<public>(Player:player, Digit:int):void =
        Cur := GetEntryDigits(Player)
        if (Cur.Length >= MaxDigits):
            return
        Updated := "{Cur}{Digit}"
        if (set EntryDigits[Player] = Updated) {}
        if (MaybeDisp := DisplayText[Player], Disp := MaybeDisp?):
            Disp.SetText(KeypadText.DynamicText(Updated))

    OnClearClicked(Msg:widget_message):void =
        if (set EntryDigits[Msg.Player] = "") {}
        if (MaybeDisp := DisplayText[Msg.Player], Disp := MaybeDisp?):
            Disp.SetText(KeypadText.EmptyDisplay)

    OnCloseClicked(Msg:widget_message):void =
        CloseKeypad(Msg.Player)

    OnSubmitClicked(Msg:widget_message):void =
        Submitted := GetEntryDigits(Msg.Player)
        TryRedeemCode(Msg.Player, Submitted)

    HandleDirectClaim<public>(Player:player, Digits:string):void =
        TryRedeemCode(Player, Digits)

    # --- Redemption & lockout logic ------------------------------------------

    TryRedeemCode(Player:player, Submitted:string):void =
        if (IsLockedOut(Player)?):
            SetStatus(Player, "Locked out. Please wait 30 seconds.")
            ErrorAudio.Play()
            return

        var Matched:logic = false
        for (Entry : CodeCatalog):
            if (Entry.Digits = Submitted):
                set Matched = true
                if (Entry.IsMilestone?):
                    if (not HasUnlockedMilestone[Player, Entry.MilestoneBit]):
                        SetStatus(Player, "Defeat that Castle Boss first to unlock this Rune Code.")
                        ErrorAudio.Play()
                        return
                if (HasRedeemedCode[Player, Entry.CodeID]):
                    SetStatus(Player, "You already redeemed code {Submitted}.")
                    ErrorAudio.Play()
                    return

                MarkCodeRedeemed(Player, Entry.CodeID)
                if (Entry.ShardReward > 0):
                    AddArcaneShards(Player, Entry.ShardReward)
                if (Entry.NextRunGoldBonus > 0):
                    AddPendingNextRunGold(Player, Entry.NextRunGoldBonus)
                if (set FailedAttempts[Player] = 0) {}
                if (set EntryDigits[Player] = "") {}
                SuccessAudio.Play()
                RewardHUD.Show(Player, KeypadText.DynamicText("Rune Code {Submitted}: {Entry.RewardSummary}"), ?DisplayTime := 5.0)
                SetStatus(Player, "Redeemed! {Entry.RewardSummary}")
                RefreshPlaques(Player)
                LoungeCinema.RefreshSeatGlow()
                if (Fn := RefreshCallback?):
                    Fn(Player)
                CloseKeypad(Player)
                return

        if (not Matched?):
            Fails := GetFailedAttempts(Player) + 1
            if (set FailedAttempts[Player] = Fails) {}
            if (set EntryDigits[Player] = "") {}
            if (MaybeDisp := DisplayText[Player], Disp := MaybeDisp?):
                Disp.SetText(KeypadText.EmptyDisplay)
            ErrorAudio.Play()
            if (Fails >= MaxFailedAttempts):
                Now := GetSimulationElapsedTime()
                if (set LockoutUntil[Player] = Now + LockoutDurationSeconds) {}
                if (set FailedAttempts[Player] = 0) {}
                LockoutHUD.Show(Player, KeypadText.DynamicText("5 wrong codes. Rune Terminal locked for 30s."), ?DisplayTime := 4.0)
                CloseKeypad(Player)
            else:
                Remaining := MaxFailedAttempts - Fails
                SetStatus(Player, "Invalid Rune Code. {Remaining} tries left.")

    SetStatus(Player:player, Text:string):void =
        if (MaybeStat := StatusText[Player], Stat := MaybeStat?):
            Stat.SetText(KeypadText.DynamicText(Text))

    # Shared plaques show only public information. Personal codes are sent to the player.
    RefreshPlaques<public>(Player:player):void =
        BossRooms:[]int = array{5, 10, 15, 20, 25}
        for (Idx -> RoomNum : BossRooms):
            if (Plaque := MilestonePlaques[Idx]):
                Plaque.SetText(KeypadText.PlaqueLocked(RoomNum))

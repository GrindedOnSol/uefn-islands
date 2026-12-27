using { /Fortnite.com/Devices }
using { /Fortnite.com/UI }
using { /Verse.org/Simulation }
using { /UnrealEngine.com/Temporary/UI }
using { /UnrealEngine.com/Temporary/SpatialMath }
using { /UnrealEngine.com/Temporary/Diagnostics }

# =============================================================================
# code_terminal_keypad.verse
# Physical glowing Code Terminal with a PS5 controller-friendly 0-9 Numeric
# Keypad UI for Elemental Sanctum: Roguelike.
#
# Digits-only PIN pad (4- to 6-digit codes such as 4092, 7150) built with
# Verse UI (canvas + stack_box + button widgets), with Clear, Submit, Close,
# and one-press claim buttons for unlocked boss milestones.
# Complies with Epic Rule 1.2 (digits only; no free-text chat keyboard).
#
# Persistence: player_persistence.verse RedeemedCodesMask / UnlockedMilestonesMask.
# Anti-spam: 5 wrong entries -> 30 s lockout for that player.
# =============================================================================

# One code in the catalog.
code_entry<public> := struct:
    ID:int                 # bit index in RedeemedCodesMask (0..30)
    Digits:string          # 4-6 numeric digits
    MilestoneID:int        # 0 = community code; 1..5 = must be unlocked by that boss
    RewardKind:int         # 1 permanent start gold, 2 shards, 3 starter weapon, 4 one-run start gold, 5 lounge perk
    Amount:int
    Active:logic
    RewardText:string

# Handler object for digit buttons (avoids invalid curried closures in Verse).
keypad_digit_handler := class:
    Owner:code_terminal_keypad
    Digit:int

    HandleClick(Msg:widget_message):void =
        Owner.OnDigitPressed(Msg.Player, Digit)

# Handler object for one-press milestone claim buttons.
keypad_claim_handler := class:
    Owner:code_terminal_keypad
    MilestoneID:int

    HandleClick(Msg:widget_message):void =
        Owner.OnClaimPressed(Msg.Player, MilestoneID)

code_terminal_keypad<public> := class(creative_device):

    # --- Devices (wire in UEFN) ----------------------------------------------
    # Button device on the glowing terminal plinth, prompt "Enter a Code".
    @editable TerminalButton:button_device = button_device{}
    # Five milestone plaques behind the terminal (Billboards), order Room 5, 10, 15, 20, 25.
    @editable MilestonePlaques:[]billboard_device = array{}
    # Success chime and burst.
    @editable SuccessAudio:audio_player_device = audio_player_device{}
    @editable SuccessVFX:vfx_spawner_device = vfx_spawner_device{}
    # Optional HUD device for showing lockout messages when keypad cannot open.
    @editable LockoutHUD:hud_message_device = hud_message_device{}
    # Hub lounge device (for milestone code 5319 seat glow & community code 9753 lounge perk).
    @editable LoungeCinema:hub_lounge_cinema = hub_lounge_cinema{}

    var RewardCallback:?type{_(:player, :int, :int):void} = false

    RegisterRewardCallback<public>(Fn:type{_(:player, :int, :int):void}):void =
        set RewardCallback = option{Fn}

    # --- Catalog -------------------------------------------------------------
    # 5 Milestone codes (revealed in-game when that player clears Rooms 5/10/15/20/25).
    # 5 Community codes (shared only outside Fortnite; no external links in-island).
    Codes:[]code_entry = array{
        code_entry{ID := 1, Digits := "4092", MilestoneID := 1, RewardKind := 1, Amount := 40, Active := true, RewardText := "+40 starting Run Gold on every future run"}
        code_entry{ID := 2, Digits := "7150", MilestoneID := 2, RewardKind := 2, Amount := 25, Active := true, RewardText := "+25 Spirit Shards"}
        code_entry{ID := 3, Digits := "2684", MilestoneID := 3, RewardKind := 3, Amount := 1, Active := true, RewardText := "Unlocked starter weapon: Ember Pike"}
        code_entry{ID := 4, Digits := "5319", MilestoneID := 4, RewardKind := 3, Amount := 2, Active := true, RewardText := "Unlocked starter weapon: Gale Chakram + lounge seat glow"}
        code_entry{ID := 5, Digits := "8046", MilestoneID := 5, RewardKind := 2, Amount := 75, Active := true, RewardText := "+75 Spirit Shards + Convergence hub banner"}
        code_entry{ID := 10, Digits := "1207", MilestoneID := 0, RewardKind := 2, Amount := 20, Active := true, RewardText := "+20 Spirit Shards (Launch Week)"}
        code_entry{ID := 11, Digits := "3348", MilestoneID := 0, RewardKind := 4, Amount := 30, Active := true, RewardText := "+30 starting Run Gold on your next run"}
        code_entry{ID := 12, Digits := "6621", MilestoneID := 0, RewardKind := 3, Amount := 3, Active := true, RewardText := "Unlocked starter weapon: Tide Staff"}
        code_entry{ID := 13, Digits := "9753", MilestoneID := 0, RewardKind := 5, Amount := 1, Active := true, RewardText := "Lounge perk unlocked"}
        code_entry{ID := 14, Digits := "48160", MilestoneID := 0, RewardKind := 2, Amount := 15, Active := true, RewardText := "+15 Spirit Shards (Weekend Surge)"}
    }

    MilestoneRooms:[]int = array{5, 10, 15, 20, 25}
    MilestoneNames:[]string = array{"Stone Seal", "Tide Seal", "Ember Seal", "Gale Seal", "Convergence Seal"}

    MaxDigits:int = 6
    MinDigits:int = 4
    MaxFailedAttempts:int = 5
    LockoutSeconds:float = 30.0

    # --- Per-player session state -------------------------------------------
    var EntryDigits:[player]string = map{}
    var FailedAttempts:[player]int = map{}
    var LockoutUntil:[player]float = map{}
    var OpenCanvas:[player]?canvas = map{}
    var DisplayText:[player]text_block = map{}
    var StatusText:[player]text_block = map{}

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
                LockoutHUD.Show(Player, KeypadText.DynamicText("Too many wrong codes. Try again in a few seconds."), ?DisplayTime := 4.0)
                return
            OpenKeypad(Player)

    # --- Helpers -------------------------------------------------------------

    GetEntryDigits(Player:player):string =
        if (Val := EntryDigits[Player]):
            return Val
        ""

    GetFailedAttempts(Player:player):int =
        if (Val := FailedAttempts[Player]):
            return Val
        0

    MakeDigitMessage(D:int)<transacts>:message =
        if (Msg := DigitMessages[D]):
            return Msg
        KeypadText.Digit0

    DigitMessages:[]message = array{
        KeypadText.Digit0, KeypadText.Digit1, KeypadText.Digit2, KeypadText.Digit3, KeypadText.Digit4,
        KeypadText.Digit5, KeypadText.Digit6, KeypadText.Digit7, KeypadText.Digit8, KeypadText.Digit9
    }

    # --- Keypad UI -----------------------------------------------------------

    OpenKeypad(Player:player):void =
        CloseKeypad(Player)
        if (set EntryDigits[Player] = "") {}
        Display := text_block{DefaultText := KeypadText.EmptyDisplay}
        Status := text_block{DefaultText := KeypadText.Prompt}
        if (set DisplayText[Player] = Display) {}
        if (set StatusText[Player] = Status) {}

        var Rows:[]stack_box_slot = array{}
        set Rows += array{stack_box_slot{Widget := Display}}

        # Digit rows: 1 2 3 / 4 5 6 / 7 8 9
        for (RowIndex := 0..2):
            Row := stack_box{Orientation := orientation.Horizontal}
            for (Col := 0..2):
                D := RowIndex * 3 + Col + 1
                B := button_regular{DefaultText := MakeDigitMessage(D)}
                Handler := keypad_digit_handler{Owner := Self, Digit := D}
                B.OnClick().Subscribe(Handler.HandleClick)
                Row.AddWidget(stack_box_slot{Widget := B})
            set Rows += array{stack_box_slot{Widget := Row}}

        # Bottom row: Clear, 0, Submit
        Bottom := stack_box{Orientation := orientation.Horizontal}
        ClearBtn := button_regular{DefaultText := KeypadText.Clear}
        ClearBtn.OnClick().Subscribe(OnClearClicked)

        ZeroBtn := button_regular{DefaultText := MakeDigitMessage(0)}
        ZeroHandler := keypad_digit_handler{Owner := Self, Digit := 0}
        ZeroBtn.OnClick().Subscribe(ZeroHandler.HandleClick)

        SubmitBtn := button_loud{DefaultText := KeypadText.Submit}
        SubmitBtn.OnClick().Subscribe(OnSubmitClicked)

        Bottom.AddWidget(stack_box_slot{Widget := ClearBtn})
        Bottom.AddWidget(stack_box_slot{Widget := ZeroBtn})
        Bottom.AddWidget(stack_box_slot{Widget := SubmitBtn})
        set Rows += array{stack_box_slot{Widget := Bottom}}

        CloseBtn := button_quiet{DefaultText := KeypadText.Close}
        CloseBtn.OnClick().Subscribe(OnCloseClicked)
        set Rows += array{stack_box_slot{Widget := CloseBtn}}
        set Rows += array{stack_box_slot{Widget := Status}}

        # One-press claim list: milestone codes this player unlocked but has not redeemed.
        ClaimList := stack_box{Orientation := orientation.Vertical}
        for (M := 1..5):
            if (HasUnlockedMilestone(Player, M)?, not HasRedeemedCode(Player, M)?):
                var LabelName:string = "Milestone"
                var LabelCode:string = ""
                if (N := MilestoneNames[M - 1]):
                    set LabelName = N
                if (C := FindCodeByID(M)?):
                    set LabelCode = C.Digits
                Claim := button_regular{DefaultText := KeypadText.ClaimButtonText(LabelName, LabelCode)}
                ClaimHandler := keypad_claim_handler{Owner := Self, MilestoneID := M}
                Claim.OnClick().Subscribe(ClaimHandler.HandleClick)
                ClaimList.AddWidget(stack_box_slot{Widget := Claim})
        set Rows += array{stack_box_slot{Widget := ClaimList}}

        Panel := stack_box{Orientation := orientation.Vertical, Slots := Rows}
        KeypadCanvas := canvas:
            Slots := array:
                canvas_slot:
                    Anchors := anchors{Minimum := vector2{X := 0.5, Y := 0.5}, Maximum := vector2{X := 0.5, Y := 0.5}}
                    Offsets := margin{Top := 0.0, Left := 0.0, Right := 440.0, Bottom := 580.0}
                    Alignment := vector2{X := 0.5, Y := 0.5}
                    Widget := Panel

        if (PlayerUI := GetPlayerUI[Player]):
            PlayerUI.AddWidget(KeypadCanvas, player_ui_slot{InputMode := ui_input_mode.All})
            if (set OpenCanvas[Player] = option{KeypadCanvas}) {}

    CloseKeypad<public>(Player:player):void =
        if (Existing := OpenCanvas[Player]?, PlayerUI := GetPlayerUI[Player]):
            PlayerUI.RemoveWidget(Existing)
        if (set OpenCanvas[Player] = false) {}

    OnDigitPressed(Player:player, D:int):void =
        Current := GetEntryDigits(Player)
        if (Current.Length < MaxDigits):
            if (set EntryDigits[Player] = Current + DigitChar(D)) {}
        RefreshDisplay(Player)

    OnClearClicked(Msg:widget_message):void =
        Player := Msg.Player
        if (set EntryDigits[Player] = "") {}
        RefreshDisplay(Player)
        SetStatus(Player, "Cleared.")

    OnCloseClicked(Msg:widget_message):void =
        CloseKeypad(Msg.Player)

    OnSubmitClicked(Msg:widget_message):void =
        SubmitEntry(Msg.Player)

    OnClaimPressed(Player:player, MilestoneID:int):void =
        # One-press claim of an unlocked milestone code (same checks as typing it).
        if (C := FindCodeByID(MilestoneID)?):
            TryRedeem(Player, C)

    DigitChar(D:int)<transacts>:string =
        if (D = 0):
            return "0"
        if (D = 1):
            return "1"
        if (D = 2):
            return "2"
        if (D = 3):
            return "3"
        if (D = 4):
            return "4"
        if (D = 5):
            return "5"
        if (D = 6):
            return "6"
        if (D = 7):
            return "7"
        if (D = 8):
            return "8"
        "9"

    RefreshDisplay(Player:player):void =
        Current := GetEntryDigits(Player)
        if (Display := DisplayText[Player]):
            if (Current.Length = 0):
                Display.SetText(KeypadText.EmptyDisplay)
            else:
                Display.SetText(KeypadText.DynamicText(Current))

    SetStatus(Player:player, Text:string):void =
        if (Status := StatusText[Player]):
            Status.SetText(KeypadText.DynamicText(Text))
        Print("Code Terminal: {Text}")

    # --- Submission and redemption ------------------------------------------

    SubmitEntry(Player:player):void =
        if (IsLockedOut(Player)?):
            SetStatus(Player, "Too many wrong codes. Try again in a few seconds.")
            return
        Entered := GetEntryDigits(Player)
        if (Entered.Length < MinDigits):
            SetStatus(Player, "Codes are 4 to 6 digits.")
            return
        if (C := FindCodeByDigits(Entered)?):
            TryRedeem(Player, C)
        else:
            RegisterFailure(Player, "That code isn't active.")

    FindCodeByDigits(Digits:string)<transacts>:?code_entry =
        for (C : Codes, C.Digits = Digits, C.Active?):
            return option{C}
        false

    FindCodeByID(ID:int)<transacts>:?code_entry =
        for (C : Codes, C.ID = ID):
            return option{C}
        false

    # Check and save happen in one synchronous block, so double-pressing Submit
    # cannot grant a reward twice.
    TryRedeem(Player:player, C:code_entry):void =
        if (HasRedeemedCode(Player, C.ID)?):
            SetStatus(Player, "Already redeemed.")
            return
        if (C.MilestoneID > 0, not HasUnlockedMilestone(Player, C.MilestoneID)?):
            Room := MilestoneRoom(C.MilestoneID)
            RegisterFailure(Player, "Reach Room {Room} to unlock this code.")
            return
        MarkCodeRedeemed(Player, C.ID)
        if (Fn := RewardCallback?):
            Fn(Player, C.RewardKind, C.Amount)
        else:
            if (C.RewardKind = 2):
                AddSpiritShards(Player, C.Amount)
        if (C.ID = 4 or C.ID = 13):
            LoungeCinema.UnlockSeatGlow(Player)
        if (set FailedAttempts[Player] = 0) {}
        SuccessAudio.Play()
        SuccessVFX.Enable()
        SetStatus(Player, "Code accepted! {C.RewardText}")
        if (set EntryDigits[Player] = "") {}
        RefreshDisplay(Player)
        RefreshPlaques(Player)

    MilestoneRoom(MilestoneID:int):int =
        if (R := MilestoneRooms[MilestoneID - 1]):
            return R
        0

    RegisterFailure(Player:player, Reason:string):void =
        var Fails:int = GetFailedAttempts(Player)
        set Fails += 1
        if (Fails >= MaxFailedAttempts):
            if (set LockoutUntil[Player] = GetSimulationElapsedTime() + LockoutSeconds) {}
            set Fails = 0
            SetStatus(Player, "Too many wrong codes. Terminal locked for 30 seconds.")
            LockoutHUD.Show(Player, KeypadText.DynamicText("Too many wrong codes. Terminal locked for 30 seconds."), ?DisplayTime := 4.0)
            CloseKeypad(Player)
        else:
            Remaining := MaxFailedAttempts - Fails
            SetStatus(Player, "{Reason} Attempts left: {Remaining}")
        if (set FailedAttempts[Player] = Fails) {}
        if (set EntryDigits[Player] = "") {}
        RefreshDisplay(Player)

    IsLockedOut(Player:player)<transacts>:logic =
        if (Until := LockoutUntil[Player], GetSimulationElapsedTime() < Until):
            return true
        false

    # --- Milestone plaques ---------------------------------------------------

    RefreshPlaques<public>(Player:player):void =
        for (M := 1..5):
            if (Plaque := MilestonePlaques[M - 1], Room := MilestoneRooms[M - 1], Name := MilestoneNames[M - 1]):
                if (HasUnlockedMilestone(Player, M)?):
                    var Code:string = ""
                    if (C := FindCodeByID(M)?):
                        set Code = C.Digits
                    Plaque.SetText(KeypadText.UnlockedPlaqueText(Name, Code))
                else:
                    Plaque.SetText(KeypadText.LockedPlaqueText(Name, Room))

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
    Clear<public><localizes>:message = "Clear"
    Submit<public><localizes>:message = "Submit"
    Close<public><localizes>:message = "Close"
    Prompt<public><localizes>:message = "Enter a 4 to 6 digit code"
    EmptyDisplay<public><localizes>:message = "_ _ _ _"
    DynamicText<public><localizes>(Text:string):message = "{Text}"
    ClaimButtonText<public><localizes>(Name:string, Code:string):message = "Claim {Name} ({Code})"
    UnlockedPlaqueText<public><localizes>(Name:string, Code:string):message = "{Name} - Code: {Code}"
    LockedPlaqueText<public><localizes>(Name:string, Room:int):message = "{Name} - Clear Room {Room} to unlock"

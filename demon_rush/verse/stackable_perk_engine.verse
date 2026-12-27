using { /Fortnite.com/Devices }
using { /Fortnite.com/Characters }
using { /Fortnite.com/Game }
using { /UnrealEngine.com/Temporary/SpatialMath }
using { /Verse.org/Simulation }
using { /Verse.org/Random }
using { /UnrealEngine.com/Temporary/Diagnostics }

# =============================================================================
# stackable_perk_engine.verse
# Demon Rush Endless - 38 stackable perks: all 28 official October 2025 Demon Rush
# perks plus 10 custom aerial / mobility perks. Draft / reroll / drop /
# share flow, aerial stacking math and synergy bonuses.
#
# Perk IDs 0..37 (index into every per-player stack array):
#   AERIAL / MOBILITY TREE (Anthony's favorite - "stay airborne"):
#     0 Featherfall Gravity   -8% gravity per stack (max 5)
#     1 Skybound Leap         +12% jump height per stack (max 5)
#     2 Triple Air Dash       +1 mid-air dash per stack (max 3)
#     3 Lunge Reset           aerial sword elim resets lunge, -15% CD/stack (max 3)
#     4 Maskstep              Tiger's Teleporting Mask CD -12% per stack (max 4)
#     5 Grapple Reel          mobility item CD -10% per stack (max 4)
#     6 Sky Slam              Falling Slam radius +1.5m, +20% slam dmg/stack (max 4)
#     7 Breath Control        stamina regen +15%, stamina cost -8% per stack (max 4)
#     8 Updraft Hang          fall speed -10% per stack, hang time (max 3)
#     9 Aerial Tempo          +6% damage while airborne per stack (max 5)
#    10 Springleg             mid-air leap + landing shockwave (max 2)
#    11 Inspiration           -stamina cost, +sprint, +jump (max 3)
#   OFFENSE:
#    12 Enhanced Explosions   13 Fragmented Impacts   14 Close Quarters
#    15 Take Them Down        16 Head Hunter          17 Make It Hurt
#    18 Sprint Crit           19 Marked Escalation    20 Getting It Done
#    21 Cursed: Rage
#   SUSTAIN:
#    22 Extra Health          23 Siphon               24 Elimination Strength
#    25 Couch Couch Couch     26 Monster Part Consumption
#    27 Revitalize            28 Explosion Immunity
#   UTILITY:
#    29 Resourceful Respite   30 Speed Boost          31 Headshot Refund
#   OFFICIAL OCTOBER 2025 PERKS ADDED TO THE CORE CATALOG (IDs 32..37):
#    32 Resource Collector        random materials every 10 s (max 5)
#    33 Dance Vibes               emoting releases explosions; longer emotes shorten the interval (max 5)
#    34 Sprinting Ammunition      random ammo every 5 s while sprinting (max 5)
#    35 Dance Break               shield break makes nearby enemies dance (max 3)
#    36 Icy Slide                 Icy Feet while sliding (max 3)
#    37 Cursed: Explosive Builds  structures destroyed on spawn, damaging nearby enemies (max 3)
#
# Draft rules (between rounds):
#   - 3 cards (4 with Lifetime Level 10 unlock), weighted by rarity.
#   - 1 free reroll per draft (+1 at Lifetime Level 4), then paid rerolls
#     cost 15 Monster Parts, +10 per paid reroll in the same draft
#     (-25% with Lifetime Level 13 unlock).
#   - Drop / share: drop your most recent perk into the shared pool; any
#     other player can claim it.
# =============================================================================

perk_category<public> := enum{Aerial, Offense, Sustain, Utility}

perk_rarity<public> := enum{Common, Rare, Epic, Legendary}

demon_rush_perk_def<public> := struct:
    ID:int
    Name:string
    Category:perk_category
    Rarity:perk_rarity
    MaxStacks:int
    Weight:int

dropped_perk<public> := struct:
    PerkID:int
    DroppedBySlot:int

perk_pick_handler := class:
    Owner:stackable_perk_engine
    Slot:int

    OnInteract(Agent:agent):void =
        Owner.HandlePerkPick(Agent, Slot)

PerkText<public> := module:
    Dynamic<public><localizes>(Text:string):message = "{Text}"
    DraftHeader<public><localizes>(Draft:int, FreeRerolls:int, Parts:int):message = "PERK DRAFT {Draft}: pick a perk | Free rerolls: {FreeRerolls} | Monster Parts: {Parts}"
    Picked<public><localizes>(Name:string, Stacks:int, MaxStacks:int):message = "PERK: {Name} x{Stacks}/{MaxStacks}"
    Synergy<public><localizes>(Name:string, Summary:string):message = "SYNERGY: {Name} - {Summary}"
    Airborne<public><localizes>(Uptime:int, Tier:int):message = "AIRBORNE UPTIME {Uptime}% | Movement tier {Tier}"

perk_popup_handler := class:
    Owner:stackable_perk_engine
    Index:int

    OnResponse(Payload:tuple(agent, int)):void =
        Owner.HandlePopupResponse(Payload(0), Index, Payload(1))

    OnDismissed(Agent:agent):void =
        Owner.HandlePopupClosed(Agent, Index)

perk_shrine_handler := class:
    Owner:stackable_perk_engine

    OnInteract(Agent:agent):void =
        Owner.HandleShrine(Agent)

    OnTriggered(MaybeAgent:?agent):void =
        if (MaybeAgent?, Agent := MaybeAgent?):
            Owner.HandleShrine(Agent)

perk_player_listener := class:
    Owner:stackable_perk_engine
    Player:player

    OnSprint(Data:tuple(fort_character, logic)):void =
        Owner.SetSprinting(Player, Data(1))

    OnDamage(Result:damage_result):void =
        Owner.HandlePlayerDamaged(Player, Result.Amount)

stackable_perk_engine<public> := class(creative_device):

    # Draft UI: physical buttons in the intermission plaza (one set per player
    # station is fine; the engine tracks each player's own offered cards).
    @editable PerkChoiceButtons:[]button_device = array{}
    @editable RerollButton:button_device = button_device{}
    @editable DropPerkButton:button_device = button_device{}
    @editable ClaimDroppedPerkButton:button_device = button_device{}
    @editable ShowBuildButton:button_device = button_device{}

    @editable DraftHUD:hud_message_device = hud_message_device{}
    @editable PerkHUD:hud_message_device = hud_message_device{}
    @editable SynergyHUD:hud_message_device = hud_message_device{}
    @editable PerkAudio:audio_player_device = audio_player_device{}
    @editable SynergyVFX:vfx_spawner_device = vfx_spawner_device{}

    # Movement tier devices (Player Movement Settings), index = tier 0..5.
    # Tier 0 = default. Higher tiers = lower gravity + higher jump, pre-set
    # in each device's Details panel (see DEVICE_WIRING_MAP.md).
    @editable MovementTierSettings:[]player_movement_settings_device = array{}
    # Priority of MovementTierSettings so the highest tier wins.
    @editable SpeedModulator:movement_modulator_device = movement_modulator_device{}
    # Optional damage amplifier applied for damage perks (Pickup on change).
    @editable DamageAmplifier:damage_amplifier_powerup_device = damage_amplifier_powerup_device{}
    @editable UseDamageAmplifier:logic = false

    @editable BaseMaxHealth:float = 100.0
    @editable PaidRerollBaseCost:int = 15
    @editable PaidRerollCostStep:int = 10

    # --- Perk pop-up dialog (V2) ---------------------------------------------
    # One Pop-up Dialog device per player slot (place 4). Each popup is
    # configured with 5 buttons: 0..3 = perk cards, 4 = Reroll.
    # The popup opens automatically for every player when a round is cleared
    # and whenever a player uses a perk shrine.
    @editable PerkDraftPopups:[]popup_dialog_device = array{}
    # Perk shrines placed in every district; interacting opens a perk choice.
    @editable PerkShrineButtons:[]button_device = array{}
    @editable PerkShrineTriggers:[]trigger_device = array{}
    # Allow shrines to open a perk choice during combat as well as intermissions.
    @editable ShrineDuringCombat:logic = true

    var PerkStacks:[player][]int = map{}
    var OfferedCards:[player][]int = map{}
    var FreeRerollsLeft:[player]int = map{}
    var PaidRerollsUsed:[player]int = map{}
    var DraftOpen:[player]logic = map{}
    var DraftCounter:[player]int = map{}
    var LastGainedPerk:[player]int = map{}
    var AppliedMovementTier:[player]int = map{}
    var AppliedHealthBonus:[player]float = map{}
    var UnlockedSynergyMask:[player]int = map{}
    var DroppedPool:[]dropped_perk = array{}

    Perks:[]demon_rush_perk_def = array{
        demon_rush_perk_def{ID := 0, Name := "Featherfall Gravity", Category := perk_category.Aerial, Rarity := perk_rarity.Rare, MaxStacks := 5, Weight := 12}
        demon_rush_perk_def{ID := 1, Name := "Skybound Leap", Category := perk_category.Aerial, Rarity := perk_rarity.Rare, MaxStacks := 5, Weight := 12}
        demon_rush_perk_def{ID := 2, Name := "Triple Air Dash", Category := perk_category.Aerial, Rarity := perk_rarity.Epic, MaxStacks := 3, Weight := 9}
        demon_rush_perk_def{ID := 3, Name := "Lunge Reset", Category := perk_category.Aerial, Rarity := perk_rarity.Epic, MaxStacks := 3, Weight := 9}
        demon_rush_perk_def{ID := 4, Name := "Maskstep", Category := perk_category.Aerial, Rarity := perk_rarity.Rare, MaxStacks := 4, Weight := 11}
        demon_rush_perk_def{ID := 5, Name := "Grapple Reel", Category := perk_category.Aerial, Rarity := perk_rarity.Common, MaxStacks := 4, Weight := 12}
        demon_rush_perk_def{ID := 6, Name := "Sky Slam", Category := perk_category.Aerial, Rarity := perk_rarity.Rare, MaxStacks := 4, Weight := 11}
        demon_rush_perk_def{ID := 7, Name := "Breath Control", Category := perk_category.Aerial, Rarity := perk_rarity.Common, MaxStacks := 4, Weight := 12}
        demon_rush_perk_def{ID := 8, Name := "Updraft Hang", Category := perk_category.Aerial, Rarity := perk_rarity.Epic, MaxStacks := 3, Weight := 9}
        demon_rush_perk_def{ID := 9, Name := "Aerial Tempo", Category := perk_category.Aerial, Rarity := perk_rarity.Rare, MaxStacks := 5, Weight := 11}
        demon_rush_perk_def{ID := 10, Name := "Springleg", Category := perk_category.Aerial, Rarity := perk_rarity.Epic, MaxStacks := 2, Weight := 8}
        demon_rush_perk_def{ID := 11, Name := "Inspiration", Category := perk_category.Aerial, Rarity := perk_rarity.Common, MaxStacks := 3, Weight := 12}
        demon_rush_perk_def{ID := 12, Name := "Enhanced Explosions", Category := perk_category.Offense, Rarity := perk_rarity.Common, MaxStacks := 3, Weight := 10}
        demon_rush_perk_def{ID := 13, Name := "Fragmented Impacts", Category := perk_category.Offense, Rarity := perk_rarity.Rare, MaxStacks := 3, Weight := 10}
        demon_rush_perk_def{ID := 14, Name := "Close Quarters", Category := perk_category.Offense, Rarity := perk_rarity.Common, MaxStacks := 4, Weight := 10}
        demon_rush_perk_def{ID := 15, Name := "Take Them Down", Category := perk_category.Offense, Rarity := perk_rarity.Common, MaxStacks := 4, Weight := 10}
        demon_rush_perk_def{ID := 16, Name := "Head Hunter", Category := perk_category.Offense, Rarity := perk_rarity.Common, MaxStacks := 4, Weight := 10}
        demon_rush_perk_def{ID := 17, Name := "Make It Hurt", Category := perk_category.Offense, Rarity := perk_rarity.Rare, MaxStacks := 3, Weight := 10}
        demon_rush_perk_def{ID := 18, Name := "Sprint Crit", Category := perk_category.Offense, Rarity := perk_rarity.Rare, MaxStacks := 2, Weight := 10}
        demon_rush_perk_def{ID := 19, Name := "Marked Escalation", Category := perk_category.Offense, Rarity := perk_rarity.Rare, MaxStacks := 3, Weight := 10}
        demon_rush_perk_def{ID := 20, Name := "Getting It Done", Category := perk_category.Offense, Rarity := perk_rarity.Legendary, MaxStacks := 3, Weight := 5}
        demon_rush_perk_def{ID := 21, Name := "Cursed: Rage", Category := perk_category.Offense, Rarity := perk_rarity.Legendary, MaxStacks := 2, Weight := 5}
        demon_rush_perk_def{ID := 22, Name := "Extra Health", Category := perk_category.Sustain, Rarity := perk_rarity.Common, MaxStacks := 5, Weight := 10}
        demon_rush_perk_def{ID := 23, Name := "Siphon", Category := perk_category.Sustain, Rarity := perk_rarity.Common, MaxStacks := 4, Weight := 10}
        demon_rush_perk_def{ID := 24, Name := "Elimination Strength", Category := perk_category.Sustain, Rarity := perk_rarity.Rare, MaxStacks := 3, Weight := 10}
        demon_rush_perk_def{ID := 25, Name := "Couch Couch Couch", Category := perk_category.Sustain, Rarity := perk_rarity.Common, MaxStacks := 3, Weight := 10}
        demon_rush_perk_def{ID := 26, Name := "Monster Part Consumption", Category := perk_category.Sustain, Rarity := perk_rarity.Rare, MaxStacks := 3, Weight := 10}
        demon_rush_perk_def{ID := 27, Name := "Revitalize", Category := perk_category.Sustain, Rarity := perk_rarity.Epic, MaxStacks := 1, Weight := 7}
        demon_rush_perk_def{ID := 28, Name := "Explosion Immunity", Category := perk_category.Sustain, Rarity := perk_rarity.Epic, MaxStacks := 1, Weight := 7}
        demon_rush_perk_def{ID := 29, Name := "Resourceful Respite", Category := perk_category.Utility, Rarity := perk_rarity.Common, MaxStacks := 3, Weight := 10}
        demon_rush_perk_def{ID := 30, Name := "Speed Boost", Category := perk_category.Utility, Rarity := perk_rarity.Common, MaxStacks := 3, Weight := 10}
        demon_rush_perk_def{ID := 31, Name := "Headshot Refund", Category := perk_category.Utility, Rarity := perk_rarity.Rare, MaxStacks := 2, Weight := 10}
        demon_rush_perk_def{ID := 32, Name := "Resource Collector", Category := perk_category.Utility, Rarity := perk_rarity.Common, MaxStacks := 5, Weight := 10}
        demon_rush_perk_def{ID := 33, Name := "Dance Vibes", Category := perk_category.Offense, Rarity := perk_rarity.Rare, MaxStacks := 5, Weight := 9}
        demon_rush_perk_def{ID := 34, Name := "Sprinting Ammunition", Category := perk_category.Utility, Rarity := perk_rarity.Common, MaxStacks := 5, Weight := 10}
        demon_rush_perk_def{ID := 35, Name := "Dance Break", Category := perk_category.Utility, Rarity := perk_rarity.Rare, MaxStacks := 3, Weight := 9}
        demon_rush_perk_def{ID := 36, Name := "Icy Slide", Category := perk_category.Aerial, Rarity := perk_rarity.Rare, MaxStacks := 3, Weight := 9}
        demon_rush_perk_def{ID := 37, Name := "Cursed: Explosive Builds", Category := perk_category.Offense, Rarity := perk_rarity.Legendary, MaxStacks := 3, Weight := 5}
    }

    # --- Official perk support (IDs 32..37) ------------------------------------
    # Optional wiring. Each effect is skipped safely when its devices are unwired.
    # Resource Collector: item granters holding building materials.
    @editable ResourceMaterialGranters:[]item_granter_device = array{}
    # Sprinting Ammunition: item granters holding ammo.
    @editable SprintAmmoGranters:[]item_granter_device = array{}
    # Dance Vibes / Dance Break: trigger outputs wired to damage volumes or dance effects.
    @editable DanceVibesBlastOutputs:[]trigger_device = array{}
    @editable DanceBreakOutputs:[]trigger_device = array{}
    # Icy Slide: powerups that grant Icy Feet.
    @editable IcyFeetPowerups:[]grind_powerup_device = array{}
    # Cursed: Explosive Builds: outputs that destroy the spawned structure / damage nearby enemies.
    @editable ExplosiveBuildOutputs:[]trigger_device = array{}
    # Optional signal inputs forwarded by the level (sprint, emote, slide, shield break, build).
    @editable SprintStartedInputs:[]input_trigger_device = array{}
    @editable SprintStoppedInputs:[]input_trigger_device = array{}
    @editable EmoteStartedInputs:[]input_trigger_device = array{}
    @editable EmoteStoppedInputs:[]input_trigger_device = array{}
    @editable SlideStartedInputs:[]input_trigger_device = array{}
    @editable SlideStoppedInputs:[]input_trigger_device = array{}
    @editable ShieldBrokenInputs:[]button_device = array{}
    @editable StructureSpawnedInputs:[]button_device = array{}

    var SprintingPlayers:[player]logic = map{}
    var EmotingPlayers:[player]logic = map{}
    var SlidingPlayers:[player]logic = map{}
    var MaterialTimers:[player]float = map{}
    var SprintAmmoTimers:[player]float = map{}
    var EmoteTimes:[player]float = map{}
    var DanceVibesTimers:[player]float = map{}

    # V2 pop-up / shrine / effect state
    var PopupOwner:[]?player = array{}
    var ShrinePhaseOpen:logic = false
    var BoundCharacters:[player]fort_character = map{}
    var PlayerListeners:[player]perk_player_listener = map{}
    var StillSeconds:[player]float = map{}
    var LastPositions:[player]vector3 = map{}
    var CouchClock:[player]float = map{}
    var LastHealth:[player]float = map{}
    var LastShield:[player]float = map{}

    OnBegin<override>()<suspends>:void =
        for (Idx := 0..PerkChoiceButtons.Length - 1):
            if (Btn := PerkChoiceButtons[Idx]):
                Handler := perk_pick_handler{Owner := Self, Slot := Idx}
                Btn.InteractedWithEvent.Subscribe(Handler.OnInteract)
        RerollButton.InteractedWithEvent.Subscribe(OnRerollClicked)
        DropPerkButton.InteractedWithEvent.Subscribe(OnDropClicked)
        ClaimDroppedPerkButton.InteractedWithEvent.Subscribe(OnClaimClicked)
        ShowBuildButton.InteractedWithEvent.Subscribe(OnShowBuildClicked)
        GetPlayspace().PlayerAddedEvent().Subscribe(OnPlayerJoined)
        GetPlayspace().PlayerRemovedEvent().Subscribe(OnPlayerLeft)
        for (Player : GetPlayspace().GetPlayers()):
            OnPlayerJoined(Player)
        WireOfficialPerkSignals()
        for (Idx := 0..PerkDraftPopups.Length - 1):
            if (Popup := PerkDraftPopups[Idx]):
                H := perk_popup_handler{Owner := Self, Index := Idx}
                Popup.RespondingButtonEvent.Subscribe(H.OnResponse)
                Popup.DismissedEvent.Subscribe(H.OnDismissed)
                Popup.TimeOutEvent.Subscribe(H.OnDismissed)
        set PopupOwner = array{}
        for (Idx := 0..PerkDraftPopups.Length - 1):
            set PopupOwner += array{option{}}
        SH := perk_shrine_handler{Owner := Self}
        for (B : PerkShrineButtons):
            B.InteractedWithEvent.Subscribe(SH.OnInteract)
        for (T : PerkShrineTriggers):
            T.TriggeredEvent.Subscribe(SH.OnTriggered)
        spawn{OfficialPerkLoop()}
        spawn{PlayerBindingLoop()}

    OnPlayerJoined(Player:player):void =
        ResetRunPerks(Player)

    OnPlayerLeft(Player:player):void =
        if (set DraftOpen[Player] = false) {}

    # --- Stack access ---------------------------------------------------------

    EmptyStacks()<transacts>:[]int =
        for (I := 0..37):
            0

    GetStacks(Player:player)<transacts>:[]int =
        if (Stacks := PerkStacks[Player]):
            return Stacks
        EmptyStacks()

    GetPerkStacks<public>(Player:player, PerkID:int)<transacts>:int =
        Stacks := GetStacks(Player)
        if (Value := Stacks[PerkID]):
            return Value
        0

    GetPerkDef(PerkID:int)<transacts>:demon_rush_perk_def =
        if (Def := Perks[PerkID]):
            return Def
        demon_rush_perk_def{ID := 0, Name := "Featherfall Gravity", Category := perk_category.Aerial, Rarity := perk_rarity.Rare, MaxStacks := 5, Weight := 12}

    IsAerialPerk(PerkID:int)<transacts>:logic =
        if (PerkID >= 0 and PerkID <= 11):
            return true
        false

    ReplaceStack(Stacks:[]int, PerkID:int, NewValue:int)<transacts>:[]int =
        for (I := 0..Stacks.Length - 1):
            if (I = PerkID):
                NewValue
            else if (V := Stacks[I]):
                V
            else:
                0

    # Adds stacks (clamped to MaxStacks). Returns the new stack count.
    AddPerkStacks<public>(Player:player, PerkID:int, Count:int):int =
        Def := GetPerkDef(PerkID)
        Current := GetPerkStacks(Player, PerkID)
        var NewValue:int = Current + Count
        if (NewValue > Def.MaxStacks):
            set NewValue = Def.MaxStacks
        if (NewValue < 0):
            set NewValue = 0
        Stacks := GetStacks(Player)
        if (set PerkStacks[Player] = ReplaceStack(Stacks, PerkID, NewValue)) {}
        if (NewValue > Current):
            if (set LastGainedPerk[Player] = PerkID) {}
        ApplyPerkEffects(Player)
        CheckSynergies(Player)
        NewValue

    RemovePerkStack<public>(Player:player, PerkID:int):logic =
        Current := GetPerkStacks(Player, PerkID)
        if (Current <= 0):
            return false
        Stacks := GetStacks(Player)
        if (set PerkStacks[Player] = ReplaceStack(Stacks, PerkID, Current - 1)) {}
        ApplyPerkEffects(Player)
        true

    # --- Run start / reset ----------------------------------------------------

    # Permanent account-level starting perks (see demon_rush_persistence unlocks).
    ResetRunPerks<public>(Player:player):void =
        if (set PerkStacks[Player] = EmptyStacks()) {}
        if (set OfferedCards[Player] = array{}) {}
        if (set DraftOpen[Player] = false) {}
        if (set DraftCounter[Player] = 0) {}
        if (set LastGainedPerk[Player] = -1) {}
        if (set AppliedHealthBonus[Player] = 0.0) {}
        if (set UnlockedSynergyMask[Player] = 0) {}
        if (HasPermanentUnlock[Player, 3]):
            AddPerkStacks(Player, 10, 1)
        if (HasPermanentUnlock[Player, 5]):
            AddPerkStacks(Player, 0, 1)
        if (HasPermanentUnlock[Player, 7]):
            AddPerkStacks(Player, 7, 1)
        if (HasPermanentUnlock[Player, 10]):
            AddPerkStacks(Player, 2, 1)
        if (HasPermanentUnlock[Player, 12]):
            AddPerkStacks(Player, 4, 1)
        if (HasPermanentUnlock[Player, 14]):
            AddPerkStacks(Player, 1, 1)
        if (HasPermanentUnlock[Player, 15]):
            AddPerkStacks(Player, 0, 1)
            AddPerkStacks(Player, 1, 1)
            AddPerkStacks(Player, 2, 1)
        ApplyPerkEffects(Player)

    # --- Aerial / airborne stacking math -------------------------------------
    # Gravity multiplier: 1.00 - 0.08*Featherfall - 0.05*UpdraftHang, floor 0.35.
    GetGravityMultiplier<public>(Player:player)<transacts>:float =
        Feather := GetPerkStacks(Player, 0)
        Hang := GetPerkStacks(Player, 8)
        var G:float = 1.0 - 0.08 * Feather - 0.05 * Hang
        if (G < 0.35):
            set G = 0.35
        G

    # Jump multiplier: 1.00 + 0.12*SkyboundLeap + 0.08*Inspiration + 0.15*Springleg.
    GetJumpMultiplier<public>(Player:player)<transacts>:float =
        Leap := GetPerkStacks(Player, 1)
        Insp := GetPerkStacks(Player, 11)
        Spring := GetPerkStacks(Player, 10)
        1.0 + 0.12 * Leap + 0.08 * Insp + 0.15 * Spring

    GetAirDashCount<public>(Player:player)<transacts>:int =
        GetPerkStacks(Player, 2)

    # Lunge cooldown multiplier: 1.00 - 0.15 per Lunge Reset stack (floor 0.40).
    GetLungeCooldownMultiplier<public>(Player:player)<transacts>:float =
        var M:float = 1.0 - 0.15 * GetPerkStacks(Player, 3)
        if (M < 0.40):
            set M = 0.40
        M

    # Tiger's Teleporting Mask cooldown multiplier: -12% per Maskstep (floor 0.40).
    GetMaskCooldownMultiplier<public>(Player:player)<transacts>:float =
        var M:float = 1.0 - 0.12 * GetPerkStacks(Player, 4)
        if (M < 0.40):
            set M = 0.40
        M

    # Mobility item cooldown multiplier: -10% per Grapple Reel (floor 0.50).
    GetMobilityCooldownMultiplier<public>(Player:player)<transacts>:float =
        var M:float = 1.0 - 0.10 * GetPerkStacks(Player, 5)
        if (M < 0.50):
            set M = 0.50
        M

    GetStaminaRegenMultiplier<public>(Player:player)<transacts>:float =
        1.0 + 0.15 * GetPerkStacks(Player, 7)

    # Airborne damage bonus percent: 6 per Aerial Tempo stack (+15 Sky Choir).
    GetAirborneDamageBonusPercent<public>(Player:player)<transacts>:int =
        var Pct:int = 6 * GetPerkStacks(Player, 9)
        if (HasSynergy[Player, 0]):
            set Pct += 15
        Pct

    # Estimated airborne uptime percent (design model, shown on HUD):
    #   airtime  = 0.9s * JumpMult / GravityMult + 0.45*AirDash + 0.35*LungeReset
    #              + 0.30*Maskstep + 0.25*Springleg + 0.20*SkySlam
    #   recovery = 0.60s * MobilityCooldownMult (time to relaunch from ground)
    #   uptime   = airtime / (airtime + recovery), capped at 97%.
    GetAirborneUptimePercent<public>(Player:player)<transacts>:int =
        Gravity := GetGravityMultiplier(Player)
        Jump := GetJumpMultiplier(Player)
        var Air:float = 0.9 * Jump / Gravity
        set Air += 0.45 * GetPerkStacks(Player, 2)
        set Air += 0.35 * GetPerkStacks(Player, 3)
        set Air += 0.30 * GetPerkStacks(Player, 4)
        set Air += 0.25 * GetPerkStacks(Player, 10)
        set Air += 0.20 * GetPerkStacks(Player, 6)
        if (HasSynergy[Player, 1]):
            set Air += 0.8
        Recovery := 0.60 * GetMobilityCooldownMultiplier(Player)
        var Pct:int = Floor[100.0 * Air / (Air + Recovery)] or 0
        if (Pct > 97):
            set Pct = 97
        Pct

    # Movement tier 0..5 from gravity + jump multipliers.
    GetMovementTier<public>(Player:player)<transacts>:int =
        Gravity := GetGravityMultiplier(Player)
        Jump := GetJumpMultiplier(Player)
        Score := (1.0 - Gravity) * 10.0 + (Jump - 1.0) * 5.0
        var Tier:int = 0
        if (Score >= 0.6):
            set Tier = 1
        if (Score >= 1.5):
            set Tier = 2
        if (Score >= 2.6):
            set Tier = 3
        if (Score >= 3.8):
            set Tier = 4
        if (Score >= 5.0):
            set Tier = 5
        if (HasSynergy[Player, 1] and Tier < 5):
            set Tier += 1
        Tier

    # Ground damage bonus percent from offense perks (non-conditional part).
    GetBaseDamageBonusPercent<public>(Player:player)<transacts>:int =
        var Pct:int = 0
        set Pct += 8 * GetPerkStacks(Player, 12)
        set Pct += 5 * GetPerkStacks(Player, 14)
        set Pct += 4 * GetPerkStacks(Player, 15)
        set Pct += 5 * GetPerkStacks(Player, 16)
        set Pct += 15 * GetPerkStacks(Player, 17)
        set Pct += 6 * GetPerkStacks(Player, 19)
        set Pct += 20 * GetPerkStacks(Player, 21)
        if (HasSynergy[Player, 2]):
            set Pct += 10
        Pct

    GetMaxHealthBonus<public>(Player:player)<transacts>:float =
        15.0 * GetPerkStacks(Player, 22) + 5.0 * GetPerkStacks(Player, 24)

    GetSpeedMultiplier<public>(Player:player)<transacts>:float =
        1.0 + 0.08 * GetPerkStacks(Player, 30) + 0.05 * GetPerkStacks(Player, 11)

    # --- Synergies ------------------------------------------------------------
    # bit 0 Sky Choir      Featherfall>=2 + Skybound Leap>=2 + Triple Air Dash>=1 : +15% airborne dmg
    # bit 1 Honmoon Flight 4+ distinct aerial perks and 8+ aerial stacks          : +0.8s air, +1 tier
    # bit 2 Blade Ballet   Lunge Reset>=1 + Sky Slam>=1 + Aerial Tempo>=2         : +10% dmg
    # bit 3 Mask Dancer    Maskstep>=2 + Grapple Reel>=2                          : mobility CD floor 0.35
    # bit 4 Iron Chorus    Extra Health>=2 + Siphon>=2                            : +25 max health

    CountDistinctAerial(Player:player)<transacts>:int =
        var Count:int = 0
        for (ID := 0..11):
            if (GetPerkStacks(Player, ID) > 0):
                set Count += 1
        Count

    CountAerialStacks(Player:player)<transacts>:int =
        var Count:int = 0
        for (ID := 0..11):
            set Count += GetPerkStacks(Player, ID)
        Count

    ComputeSynergyMask(Player:player)<transacts>:int =
        var Mask:int = 0
        if (GetPerkStacks(Player, 0) >= 2, GetPerkStacks(Player, 1) >= 2, GetPerkStacks(Player, 2) >= 1):
            set Mask = DemonRushSetBit(Mask, 0)
        if (CountDistinctAerial(Player) >= 4, CountAerialStacks(Player) >= 8):
            set Mask = DemonRushSetBit(Mask, 1)
        if (GetPerkStacks(Player, 3) >= 1, GetPerkStacks(Player, 6) >= 1, GetPerkStacks(Player, 9) >= 2):
            set Mask = DemonRushSetBit(Mask, 2)
        if (GetPerkStacks(Player, 4) >= 2, GetPerkStacks(Player, 5) >= 2):
            set Mask = DemonRushSetBit(Mask, 3)
        if (GetPerkStacks(Player, 22) >= 2, GetPerkStacks(Player, 23) >= 2):
            set Mask = DemonRushSetBit(Mask, 4)
        Mask

    HasSynergy<public>(Player:player, Bit:int)<transacts><decides>:void =
        Mask := ComputeSynergyMask(Player)
        DemonRushHasBit[Mask, Bit]

    SynergyName(Bit:int)<transacts>:string =
        case (Bit):
            0 => "Sky Choir"
            1 => "Honmoon Flight"
            2 => "Blade Ballet"
            3 => "Mask Dancer"
            _ => "Iron Chorus"

    SynergySummary(Bit:int)<transacts>:string =
        case (Bit):
            0 => "+15% airborne damage"
            1 => "+0.8s airtime and +1 movement tier"
            2 => "+10% damage"
            3 => "mobility cooldowns slashed"
            _ => "+25 max health"

    CheckSynergies(Player:player):void =
        NewMask := ComputeSynergyMask(Player)
        var OldMask:int = 0
        if (Seen := UnlockedSynergyMask[Player]):
            set OldMask = Seen
        for (Bit := 0..4):
            if (DemonRushHasBit[NewMask, Bit], not DemonRushHasBit[OldMask, Bit]):
                SynergyHUD.Show(PerkText.Synergy(SynergyName(Bit), SynergySummary(Bit)), ?Players := array{Player}, ?Duration := 4.0)
                SynergyVFX.Enable()
        if (set UnlockedSynergyMask[Player] = NewMask) {}

    # --- Apply effects to the player -----------------------------------------

    ApplyPerkEffects<public>(Player:player):void =
        # Movement tier: remove all tier settings, then add the target tier.
        TargetTier := GetMovementTier(Player)
        for (Idx := 0..MovementTierSettings.Length - 1):
            if (Settings := MovementTierSettings[Idx]):
                if (Idx = TargetTier):
                    if (Settings.AddTo[Player]) {}
                else:
                    if (Settings.RemoveFrom[Player]) {}
        if (set AppliedMovementTier[Player] = TargetTier) {}

        # Speed.
        SpeedModulator.ClearMovementSpeed(Player)
        SpeedMult := GetSpeedMultiplier(Player)
        if (SpeedMult > 1.0):
            SpeedModulator.ApplyMovementSpeed(Player, movement_modulator_speed{SpeedMultiplier := SpeedMult, Duration := 3600.0})

        # Max health (apply delta so current health scales sensibly).
        var HealthBonus:float = GetMaxHealthBonus(Player)
        if (HasSynergy[Player, 4]):
            set HealthBonus += 25.0
        var PrevBonus:float = 0.0
        if (SeenBonus := AppliedHealthBonus[Player]):
            set PrevBonus = SeenBonus
        if (FortChar := Player.GetFortCharacter[]):
            NewMax := BaseMaxHealth + HealthBonus
            FortChar.SetMaxHealth(NewMax)
            if (HealthBonus > PrevBonus):
                FortChar.SetHealth(Min(NewMax, FortChar.GetHealth() + (HealthBonus - PrevBonus)))
        if (set AppliedHealthBonus[Player] = HealthBonus) {}

        # Damage amplifier (optional).
        if (UseDamageAmplifier?):
            DmgPct := GetBaseDamageBonusPercent(Player)
            if (DmgPct > 0):
                DamageAmplifier.SetMagnitude(1.0 + DmgPct * 0.01)
                DamageAmplifier.Pickup(Player)

    # Called by the wave manager when an encounter / survive phase ends.
    OnSurvivePhaseEnded<public>(Player:player):void =
        if (GetPerkStacks(Player, 27) > 0):
            if (FortChar := Player.GetFortCharacter[]):
                FortChar.SetHealth(FortChar.GetMaxHealth())
                FortChar.SetShield(FortChar.GetMaxShield())
        Respite := GetPerkStacks(Player, 29)
        if (Respite > 0):
            AddRunMonsterParts(Player, 20 * Respite)

    # Called by the wave manager for each elimination credited to the player.
    OnPerkElimination<public>(Player:player):void =
        SiphonStacks := GetPerkStacks(Player, 23)
        if (SiphonStacks > 0):
            if (FortChar := Player.GetFortCharacter[]):
                Heal := 3.0 * SiphonStacks
                FortChar.SetHealth(Min(FortChar.GetMaxHealth(), FortChar.GetHealth() + Heal))
                FortChar.SetShield(Min(FortChar.GetMaxShield(), FortChar.GetShield() + Heal))
        Strength := GetPerkStacks(Player, 24)
        if (Strength > 0):
            if (GetRandomInt(1, 100) <= 5 * Strength):
                AddPerkStacks(Player, 22, 1)

    # --- Draft ----------------------------------------------------------------

    GetCardCount(Player:player)<transacts>:int =
        var Count:int = 3
        if (HasPermanentUnlock[Player, 8]):
            set Count = 4
        if (PerkChoiceButtons.Length = 0, PerkDraftPopups.Length > 0):
            return Count
        if (Count > PerkChoiceButtons.Length):
            set Count = PerkChoiceButtons.Length
        if (Count < 1):
            set Count = 1
        Count

    PerkDraftWeight(Player:player, Def:demon_rush_perk_def)<transacts>:int =
        if (GetPerkStacks(Player, Def.ID) >= Def.MaxStacks):
            return 0
        var W:int = Def.Weight
        if (Def.Category = perk_category.Aerial):
            if (HasPermanentUnlock[Player, 0]):
                set W = W + Quotient[W, 2] or 0
            # Soft pity: players with few aerial stacks see aerial cards more often.
            if (CountAerialStacks(Player) < 3):
                set W += 2
        W

    RollOneCard(Player:player, Excluded:[]int)<transacts>:int =
        var Total:int = 0
        for (Def : Perks):
            if (not IsExcluded[Def.ID, Excluded]):
                set Total += PerkDraftWeight(Player, Def)
        if (Total <= 0):
            return 0
        Roll := GetRandomInt(1, Total)
        var Acc:int = 0
        var Chosen:int = -1
        for (Def : Perks):
            if (not IsExcluded[Def.ID, Excluded]):
                W := PerkDraftWeight(Player, Def)
                if (W > 0, Chosen < 0, Roll > Acc, Roll <= Acc + W):
                    set Chosen = Def.ID
                set Acc += W
        if (Chosen < 0):
            return 0
        Chosen

    IsExcluded(PerkID:int, Excluded:[]int)<transacts><decides>:void =
        var Found:logic = false
        for (E : Excluded):
            if (E = PerkID):
                set Found = true
        Found?

    RollDraft(Player:player):void =
        Count := GetCardCount(Player)
        var Cards:[]int = array{}
        for (I := 1..Count):
            Card := RollOneCard(Player, Cards)
            set Cards += array{Card}
        if (set OfferedCards[Player] = Cards) {}
        ShowDraft(Player)

    ShowDraft(Player:player):void =
        var DraftNum:int = 0
        if (Seen := DraftCounter[Player]):
            set DraftNum = Seen
        var Free:int = 0
        if (SeenFree := FreeRerollsLeft[Player]):
            set Free = SeenFree
        DraftHUD.Show(PerkText.DraftHeader(DraftNum, Free, GetRunMonsterParts(Player)), ?Players := array{Player}, ?Duration := 0.0)
        var Cards:[]int = array{}
        if (SeenCards := OfferedCards[Player]):
            set Cards = SeenCards
        for (Idx := 0..PerkChoiceButtons.Length - 1):
            if (Btn := PerkChoiceButtons[Idx]):
                if (CardID := Cards[Idx]):
                    Def := GetPerkDef(CardID)
                    Btn.SetInteractionText(PerkText.Dynamic("{Def.Name} ({GetPerkStacks(Player, Def.ID)}/{Def.MaxStacks})"))
                    Btn.Enable()
                else:
                    Btn.Disable()
        ShowDraftPopup(Player)

    # --- Pop-up dialog ---------------------------------------------------------

    PopupIndexFor(Player:player)<transacts><decides>:int =
        var Found:int = -1
        for (Idx := 0..PopupOwner.Length - 1):
            if (Found < 0, Owner := PopupOwner[Idx]?, Owner = Player):
                set Found = Idx
        if (Found < 0):
            for (Idx := 0..PopupOwner.Length - 1):
                if (Found < 0, not PopupOwner[Idx]?):
                    set Found = Idx
        Found >= 0
        Found

    ShowDraftPopup(Player:player):void =
        if (not IsDraftOpen(Player)?):
            return
        if (Idx := PopupIndexFor[Player], Popup := PerkDraftPopups[Idx]):
            if (set PopupOwner[Idx] = option{Player}) {}
            var Cards:[]int = array{}
            if (SeenCards := OfferedCards[Player]):
                set Cards = SeenCards
            var Free:int = 0
            if (SeenFree := FreeRerollsLeft[Player]):
                set Free = SeenFree
            var Desc:string = "Pick a perk. Free rerolls: {Free} | Monster Parts: {GetRunMonsterParts(Player)}\n"
            for (Slot := 0..Cards.Length - 1):
                if (CardID := Cards[Slot]):
                    Def := GetPerkDef(CardID)
                    set Desc += "{Slot + 1}. {Def.Name} ({GetPerkStacks(Player, Def.ID)}/{Def.MaxStacks})  "
            Popup.Hide(Player)
            Popup.SetTitleText(PerkText.Dynamic("DEMON RUSH PERK"))
            Popup.SetDescriptionText(PerkText.Dynamic(Desc))
            Popup.SetButtonCount(5)
            for (Slot := 0..3):
                if (CardID := Cards[Slot]):
                    Def := GetPerkDef(CardID)
                    Popup.SetButtonText(PerkText.Dynamic("{Def.Name}"), Slot)
                else:
                    Popup.SetButtonText(PerkText.Dynamic("-"), Slot)
            if (Free > 0):
                Popup.SetButtonText(PerkText.Dynamic("Reroll (free: {Free})"), 4)
            else:
                Popup.SetButtonText(PerkText.Dynamic("Reroll ({GetPaidRerollCost(Player)} parts)"), 4)
            Popup.Show(Player)

    HandlePopupResponse<public>(Agent:agent, Index:int, Button:int):void =
        if (Player := player[Agent]):
            if (Owner := PopupOwner[Index]?, Owner <> Player):
                return
            if (Button >= 4):
                if (IsDraftOpen(Player)?):
                    OnRerollClicked(Agent)
                    ShowDraftPopup(Player)
            else:
                WasOpen := IsDraftOpen(Player)
                HandlePerkPick(Agent, Button)
                if (WasOpen?, not IsDraftOpen(Player)?, Popup := PerkDraftPopups[Index]):
                    Popup.Hide(Player)

    HandlePopupClosed<public>(Agent:agent, Index:int):void =
        if (Player := player[Agent]):
            if (Owner := PopupOwner[Index]?, Owner = Player):
                if (set PopupOwner[Index] = option{}) {}

    HideDraftPopup(Player:player):void =
        for (Idx := 0..PopupOwner.Length - 1):
            if (Owner := PopupOwner[Idx]?, Owner = Player):
                if (Popup := PerkDraftPopups[Idx]):
                    Popup.Hide(Player)
                if (set PopupOwner[Idx] = option{}) {}

    # Called by the wave manager when an intermission starts / ends.
    SetShrinePhase<public>(Open:logic):void =
        set ShrinePhaseOpen = Open
        if (not Open?):
            ClosePerkDraftForAll()

    ClosePerkDraftForAll<public>():void =
        for (Player : GetPlayspace().GetPlayers()):
            CloseDraft(Player)
            HideDraftPopup(Player)

    HandleShrine<public>(Agent:agent):void =
        if (Player := player[Agent]):
            if (ShrinePhaseOpen? or ShrineDuringCombat?):
                if (IsDraftOpen(Player)?):
                    ShowDraftPopup(Player)
                else:
                    OpenPerkDraft(Player)
            else:
                PerkHUD.Show(PerkText.Dynamic("Perk shrines open between rounds"), ?Players := array{Player}, ?Duration := 2.0)

    # Opens the between-round perk draft for one player.
    OpenPerkDraft<public>(Player:player):void =
        var DraftNum:int = 0
        if (Seen := DraftCounter[Player]):
            set DraftNum = Seen
        if (set DraftCounter[Player] = DraftNum + 1) {}
        var Free:int = 1
        if (HasPermanentUnlock[Player, 2]):
            set Free += 1
        if (set FreeRerollsLeft[Player] = Free) {}
        if (set PaidRerollsUsed[Player] = 0) {}
        if (set DraftOpen[Player] = true) {}
        RollDraft(Player)

    OpenPerkDraftForAll<public>():void =
        for (Player : GetPlayspace().GetPlayers()):
            OpenPerkDraft(Player)

    CloseDraft(Player:player):void =
        if (set DraftOpen[Player] = false) {}
        DraftHUD.Hide(Player)
        HideDraftPopup(Player)

    IsDraftOpen(Player:player)<transacts>:logic =
        if (Open := DraftOpen[Player]):
            return Open
        false

    HandlePerkPick<public>(Agent:agent, Slot:int):void =
        if (Player := player[Agent], IsDraftOpen(Player)?):
            var Cards:[]int = array{}
            if (SeenCards := OfferedCards[Player]):
                set Cards = SeenCards
            if (CardID := Cards[Slot]):
                Def := GetPerkDef(CardID)
                NewStacks := AddPerkStacks(Player, CardID, 1)
                PerkHUD.Show(PerkText.Picked(Def.Name, NewStacks, Def.MaxStacks), ?Players := array{Player}, ?Duration := 3.0)
                PerkAudio.Play()
                CloseDraft(Player)
                ShowBuild(Player)

    GetPaidRerollCost(Player:player)<transacts>:int =
        var Paid:int = 0
        if (Seen := PaidRerollsUsed[Player]):
            set Paid = Seen
        var Cost:int = PaidRerollBaseCost + PaidRerollCostStep * Paid
        if (HasPermanentUnlock[Player, 11]):
            set Cost = Cost - (Quotient[Cost, 4] or 0)
        Cost

    OnRerollClicked(Agent:agent):void =
        if (Player := player[Agent], IsDraftOpen(Player)?):
            var Free:int = 0
            if (SeenFree := FreeRerollsLeft[Player]):
                set Free = SeenFree
            if (Free > 0):
                if (set FreeRerollsLeft[Player] = Free - 1) {}
                RollDraft(Player)
            else:
                Cost := GetPaidRerollCost(Player)
                if (SpendRunMonsterParts[Player, Cost]):
                    var Paid:int = 0
                    if (SeenPaid := PaidRerollsUsed[Player]):
                        set Paid = SeenPaid
                    if (set PaidRerollsUsed[Player] = Paid + 1) {}
                    RollDraft(Player)
                else:
                    PerkHUD.Show(PerkText.Dynamic("Need {Cost} Monster Parts to reroll"), ?Players := array{Player}, ?Duration := 3.0)

    # --- Drop / share ---------------------------------------------------------

    OnDropClicked(Agent:agent):void =
        if (Player := player[Agent]):
            var PerkID:int = -1
            if (Seen := LastGainedPerk[Player]):
                set PerkID = Seen
            if (PerkID >= 0):
                Removed := RemovePerkStack(Player, PerkID)
                if (Removed?):
                    set DroppedPool += array{dropped_perk{PerkID := PerkID, DroppedBySlot := 0}}
                    Def := GetPerkDef(PerkID)
                    PerkHUD.Show(PerkText.Dynamic("Dropped {Def.Name} for your squad"), ?Players := array{Player}, ?Duration := 3.0)
                    if (set LastGainedPerk[Player] = -1) {}

    OnClaimClicked(Agent:agent):void =
        if (Player := player[Agent]):
            if (First := DroppedPool[0]):
                var Rest:[]dropped_perk = array{}
                for (Idx := 1..DroppedPool.Length - 1):
                    if (D := DroppedPool[Idx]):
                        set Rest += array{D}
                set DroppedPool = Rest
                Def := GetPerkDef(First.PerkID)
                NewStacks := AddPerkStacks(Player, First.PerkID, 1)
                PerkHUD.Show(PerkText.Picked(Def.Name, NewStacks, Def.MaxStacks), ?Players := array{Player}, ?Duration := 3.0)

    ShowBuild(Player:player):void =
        Uptime := GetAirborneUptimePercent(Player)
        Tier := GetMovementTier(Player)
        SynergyHUD.Show(PerkText.Airborne(Uptime, Tier), ?Players := array{Player}, ?Duration := 4.0)

    OnShowBuildClicked(Agent:agent):void =
        if (Player := player[Agent]):
            ShowBuild(Player)
            var Line:string = ""
            for (Def : Perks):
                S := GetPerkStacks(Player, Def.ID)
                if (S > 0):
                    set Line += "{Def.Name} x{S}  "
            PerkHUD.Show(PerkText.Dynamic(Line), ?Players := array{Player}, ?Duration := 6.0)

    # --- Official October 2025 perk behavior (IDs 32..37) -----------------------

    ReadTimer(Timers:[player]float, Player:player)<transacts>:float =
        if (T := Timers[Player]):
            return T
        0.0

    IsFlagged(Flags:[player]logic, Player:player)<transacts>:logic =
        if (F := Flags[Player], F?):
            return true
        false

    TriggerAll(Outputs:[]trigger_device, Player:player):void =
        for (T : Outputs):
            T.Trigger(Player)

    GrantRandomItem(Granters:[]item_granter_device, Player:player, Count:int):void =
        if (Granters.Length > 0, Count > 0):
            var Grants:int = Count
            if (Grants > 5):
                set Grants = 5
            for (I := 1..Grants):
                Index := GetRandomInt(0, Granters.Length - 1)
                if (G := Granters[Index]):
                    G.GrantItem(Player)

    WireOfficialPerkSignals():void =
        for (D : SprintStartedInputs):
            D.PressedEvent.Subscribe(OnSprintStarted)
        for (D : SprintStoppedInputs):
            D.ReleasedEvent.Subscribe(OnSprintStopped)
        for (D : EmoteStartedInputs):
            D.PressedEvent.Subscribe(OnEmoteStarted)
        for (D : EmoteStoppedInputs):
            D.ReleasedEvent.Subscribe(OnEmoteStopped)
        for (D : SlideStartedInputs):
            D.PressedEvent.Subscribe(OnSlideStarted)
        for (D : SlideStoppedInputs):
            D.ReleasedEvent.Subscribe(OnSlideStopped)
        for (B : ShieldBrokenInputs):
            B.InteractedWithEvent.Subscribe(OnShieldBrokenSignal)
        for (B : StructureSpawnedInputs):
            B.InteractedWithEvent.Subscribe(OnStructureSpawnedSignal)

    # Public state setters so other modules (or Verse device events) can drive the effects.
    SetSprinting<public>(Player:player, Active:logic):void =
        if (set SprintingPlayers[Player] = Active) {}
        if (not Active?):
            if (set SprintAmmoTimers[Player] = 0.0) {}

    SetEmoting<public>(Player:player, Active:logic):void =
        if (set EmotingPlayers[Player] = Active) {}
        if (not Active?):
            if (set EmoteTimes[Player] = 0.0) {}
            if (set DanceVibesTimers[Player] = 0.0) {}

    OnSprintStarted(Agent:agent):void =
        if (P := player[Agent]):
            SetSprinting(P, true)

    OnSprintStopped(Agent:agent):void =
        if (P := player[Agent]):
            SetSprinting(P, false)

    OnEmoteStarted(Agent:agent):void =
        if (P := player[Agent]):
            SetEmoting(P, true)

    OnEmoteStopped(Agent:agent):void =
        if (P := player[Agent]):
            SetEmoting(P, false)

    # Icy Slide: Icy Feet while sliding.
    OnSlideStarted(Agent:agent):void =
        if (P := player[Agent]):
            if (set SlidingPlayers[P] = true) {}
            if (GetPerkStacks(P, 36) > 0):
                for (Ice : IcyFeetPowerups):
                    Ice.Pickup(P)

    OnSlideStopped(Agent:agent):void =
        if (P := player[Agent]):
            if (set SlidingPlayers[P] = false) {}

    # Dance Break: when the shield breaks, nearby enemies begin to dance.
    OnShieldBrokenSignal(Agent:agent):void =
        if (Player := player[Agent]):
            OnShieldBroken(Player)

    OnShieldBroken<public>(Player:player):void =
        if (GetPerkStacks(Player, 35) > 0):
            TriggerAll(DanceBreakOutputs, Player)
            PerkHUD.Show(PerkText.Dynamic("DANCE BREAK!"), ?Players := array{Player}, ?Duration := 1.5)

    # Cursed: Explosive Builds: structures are destroyed on spawn and damage nearby enemies.
    OnStructureSpawnedSignal(Agent:agent):void =
        if (Player := player[Agent]):
            OnStructureSpawned(Player)

    OnStructureSpawned<public>(Player:player):void =
        if (GetPerkStacks(Player, 37) > 0):
            TriggerAll(ExplosiveBuildOutputs, Player)

    OfficialPerkLoop()<suspends>:void =
        Step:float = 0.5
        loop:
            Sleep(Step)
            for (Player : GetPlayspace().GetPlayers()):
                TickOfficialPerks(Player, Step)

    TickOfficialPerks(Player:player, Step:float):void =
        # Resource Collector: random material every 10 seconds.
        Collector := GetPerkStacks(Player, 32)
        if (Collector > 0):
            T := ReadTimer(MaterialTimers, Player) + Step
            if (T >= 10.0):
                if (set MaterialTimers[Player] = T - 10.0) {}
                GrantRandomItem(ResourceMaterialGranters, Player, Collector)
            else:
                if (set MaterialTimers[Player] = T) {}

        # Sprinting Ammunition: random ammo every 5 seconds while sprinting.
        SprintAmmo := GetPerkStacks(Player, 34)
        if (SprintAmmo > 0, IsFlagged(SprintingPlayers, Player)?):
            T := ReadTimer(SprintAmmoTimers, Player) + Step
            if (T >= 5.0):
                if (set SprintAmmoTimers[Player] = T - 5.0) {}
                GrantRandomItem(SprintAmmoGranters, Player, SprintAmmo)
            else:
                if (set SprintAmmoTimers[Player] = T) {}

        # Dance Vibes: first blast after 1.5 s of emoting; interval shortens as the emote continues.
        Vibes := GetPerkStacks(Player, 33)
        if (Vibes > 0, IsFlagged(EmotingPlayers, Player)?):
            E := ReadTimer(EmoteTimes, Player) + Step
            D := ReadTimer(DanceVibesTimers, Player) + Step
            if (set EmoteTimes[Player] = E) {}
            var Interval:float = 1.5
            if (E > 1.5):
                Base := 4.0 - 0.25 * E - 0.20 * (Vibes - 1)
                set Interval = 1.0
                if (Base > 1.0):
                    set Interval = Base
            if (D >= Interval):
                if (set DanceVibesTimers[Player] = 0.0) {}
                TriggerAll(DanceVibesBlastOutputs, Player)
            else:
                if (set DanceVibesTimers[Player] = D) {}

    # --- V2: automatic player event binding + remaining perk effects -----------

    PlayerBindingLoop()<suspends>:void =
        loop:
            Sleep(1.0)
            for (Player : GetPlayspace().GetPlayers()):
                BindPlayerEvents(Player)
                TickStillness(Player, 1.0)

    BindPlayerEvents(Player:player):void =
        if (C := Player.GetFortCharacter[], C.IsActive[]):
            var Needs:logic = true
            if (Old := BoundCharacters[Player], Old.IsActive[]):
                set Needs = false
            if (Needs?):
                L := perk_player_listener{Owner := Self, Player := Player}
                C.SprintedEvent().Subscribe(L.OnSprint)
                C.DamagedEvent().Subscribe(L.OnDamage)
                if (set BoundCharacters[Player] = C) {}
                if (set PlayerListeners[Player] = L) {}
                if (set LastHealth[Player] = C.GetHealth()) {}
                if (set LastShield[Player] = C.GetShield()) {}

    TickStillness(Player:player, Step:float):void =
        Couch := GetPerkStacks(Player, 25)
        if (C := Player.GetFortCharacter[]):
            Pos := C.GetTransform().Translation
            var Moved:logic = true
            if (Prev := LastPositions[Player]):
                DX := Pos.X - Prev.X
                DY := Pos.Y - Prev.Y
                DZ := Pos.Z - Prev.Z
                if (DX * DX + DY * DY + DZ * DZ < 2500.0):
                    set Moved = false
            if (set LastPositions[Player] = Pos) {}
            var Still:float = 0.0
            if (Seen := StillSeconds[Player]):
                set Still = Seen
            if (Moved?):
                set Still = 0.0
            else:
                set Still += Step
            if (set StillSeconds[Player] = Still) {}
            if (Couch > 0, Still >= 2.0):
                Heal := 4.0 * Couch * Step
                C.SetHealth(Min(C.GetMaxHealth(), C.GetHealth() + Heal))

    # Monster Part Consumption, shield-break detection for Dance Break.
    HandlePlayerDamaged<public>(Player:player, Amount:float):void =
        if (C := Player.GetFortCharacter[]):
            var PrevShield:float = 0.0
            if (Seen := LastShield[Player]):
                set PrevShield = Seen
            if (PrevShield > 0.0, C.GetShield() <= 0.0):
                OnShieldBroken(Player)
            if (set LastShield[Player] = C.GetShield()) {}
            Consumption := GetPerkStacks(Player, 26)
            var PrevHealth:float = C.GetHealth()
            if (SeenH := LastHealth[Player]):
                set PrevHealth = SeenH
            Lost := PrevHealth - C.GetHealth()
            if (Consumption > 0, Lost > 0.0):
                Parts := GetRunMonsterParts(Player)
                var Spend:int = Consumption
                if (Spend > Parts):
                    set Spend = Parts
                if (Spend > 0, SpendRunMonsterParts[Player, Spend]):
                    C.SetHealth(Min(C.GetMaxHealth(), C.GetHealth() + 6.0 * Spend))
            if (set LastHealth[Player] = C.GetHealth()) {}

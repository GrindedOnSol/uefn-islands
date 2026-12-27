using { /Fortnite.com/Devices }
using { /Fortnite.com/Characters }
using { /Verse.org/Simulation }
using { /Verse.org/Random }
using { /UnrealEngine.com/Temporary/Diagnostics }

# =============================================================================
# demon_rush_wave_manager.verse
# Demon Rush Endless - core loop.
#
#   Lobby -> Encounter 1..5 (intermission: perk draft + vending between each)
#         -> Final Boss (Mega Ogre + adds)
#         -> VICTORY (boss clear recorded, XP milestone)
#         -> ENDLESS DEMON RUSH (escalating waves until every hunter falls)
#         -> Results: score, endless wave, survival time, personal bests.
#
# Demon Spawners are the official KPop Demon Hunters Demon Spawner devices
# (Creature Spawner based, so typed creature_spawner_device in Verse).
# Demon type is chosen per spawner in its Details panel; the arrays below are
# grouped by role so the manager can scale composition per encounter / wave.
# =============================================================================

demon_rush_stage<public> := enum{Lobby, Encounter, Intermission, Boss, Victory, Endless, Results}

DemonRushText<public> := module:
    Dynamic<public><localizes>(Text:string):message = "{Text}"
    EncounterStart<public><localizes>(Encounter:int, Name:string):message = "ENCOUNTER {Encounter}/5: {Name}"
    Intermission<public><localizes>(Seconds:int):message = "INTERMISSION: {Seconds}s - pick a perk and visit the Monster Part vendors"
    BossStart<public><localizes>:message = "FINAL BOSS: the Mega Ogre rises - break the Honmoon siege!"
    Victory<public><localizes>(Score:int):message = "VICTORY! Final Boss defeated | Score {Score} | Endless Demon Rush begins..."
    EndlessWave<public><localizes>(Wave:int, Combo:int):message = "ENDLESS DEMON RUSH - WAVE {Wave} | Combo x{Combo}"
    StatusV2<public><localizes>(Score:int, Parts:int, Wave:int, Mult:int, Remaining:int, Rank:int):message = "Score {Score} | Parts {Parts} | Wave {Wave} | x{Mult} | Demons left {Remaining} | Rank {Rank}"
    RoundCleared<public><localizes>(Round:int):message = "ROUND {Round} CLEARED!"
    Status<public><localizes>(Score:int, Parts:int, Wave:int, Mult:int):message = "Score {Score} | Monster Parts {Parts} | Wave {Wave} | x{Mult}"
    Results<public><localizes>(Score:int, Best:int, Wave:int, BestWave:int, Seconds:int):message = "RUN OVER | Score {Score} (Best {Best}) | Endless Wave {Wave} (Best {BestWave}) | Survived {Seconds}s"

demon_rush_wave_manager<public> := class(creative_device):

    # --- Sibling Verse devices ------------------------------------------------
    @editable StormDirector:honmoon_storm_director = honmoon_storm_director{}
    @editable PerkEngine:stackable_perk_engine = stackable_perk_engine{}
    @editable VendingAllies:demon_rush_vending_and_allies = demon_rush_vending_and_allies{}

    # --- V2 integrated modules (place each Verse device once) -----------------
    @editable VendBench:dr_vend_controller = dr_vend_controller{}
    @editable UseVendBench:logic = true
    @editable TigerStatue:dr_tiger_controller = dr_tiger_controller{}
    @editable UseTigerStatue:logic = true
    @editable RankProgression:dr_rank_progression = dr_rank_progression{}
    @editable UseRankProgression:logic = true
    @editable Minibosses:dr_mini_controller = dr_mini_controller{}
    @editable UseMinibosses:logic = true

    # --- V2 flow ---------------------------------------------------------------
    @editable AutoStartRun:logic = true
    @editable AutoStartDelaySeconds:float = 10.0
    # Clear-based rounds: a round ends when every spawned demon is eliminated.
    @editable EncounterDemonQuota:int = 14
    @editable EncounterQuotaPerRound:int = 6
    @editable EndlessDemonQuota:int = 18
    @editable EndlessQuotaPerWave:int = 3
    @editable RoundSafetyCapSeconds:float = 240.0
    # Straggler fallback: spawning finished and no demon killed / spawned for this long.
    @editable StragglerTimeoutSeconds:float = 20.0
    # If no demon spawns at all within this time, the round is cleared by fallback.
    @editable NoSpawnFallbackSeconds:float = 30.0
    @editable BaseDemonHealth:int = 100

    # --- V2 elimination drops ---------------------------------------------------
    # Item Granters that give the killer a weapon / ammo / consumable.
    @editable WeaponDropGranters:[]item_granter_device = array{}
    @editable AmmoDropGranters:[]item_granter_device = array{}
    @editable ConsumableDropGranters:[]item_granter_device = array{}
    # Item Spawners that drop a pickup in the arena.
    @editable DropItemSpawners:[]item_spawner_device = array{}
    # Mythics, index order: 0 Rumi's Empowered Sword, 1 Zoey's Bubble Shield,
    # 2 Mira's X-tra Spicy Ramyeon, 3 Tiger's Teleporting Mask.
    @editable MythicDropGranters:[]item_granter_device = array{}
    @editable MythicDropSpawners:[]item_spawner_device = array{}
    @editable LootOgreDropGranters:[]item_granter_device = array{}
    @editable DropChancePercent:int = 35
    @editable MythicDropChancePercent:int = 4

    # --- V2 Honmoon stations (buttons placed in every district) -----------------
    @editable HonmoonHealButtons:[]button_device = array{}
    @editable HonmoonShieldButtons:[]button_device = array{}
    @editable HonmoonHealAmount:float = 50.0
    @editable HonmoonShieldAmount:float = 50.0
    @editable StationHUD:hud_message_device = hud_message_device{}

    # --- Flow -----------------------------------------------------------------
    @editable StartRunButton:button_device = button_device{}
    @editable LobbyTeleporter:teleporter_device = teleporter_device{}
    @editable ArenaTeleporters:[]teleporter_device = array{}
    @editable PlayerSpawners:[]player_spawner_device = array{}
    @editable PlayerEliminations:elimination_manager_device = elimination_manager_device{}

    # --- Demon Spawners grouped by role --------------------------------------
    @editable BasicDemonSpawners:[]creature_spawner_device = array{}
    @editable SmallDemonSpawners:[]creature_spawner_device = array{}
    @editable ShieldDemonSpawners:[]creature_spawner_device = array{}
    @editable PoisonDemonSpawners:[]creature_spawner_device = array{}
    @editable RangedDemonSpawners:[]creature_spawner_device = array{}
    @editable IceDemonSpawners:[]creature_spawner_device = array{}
    @editable OgreSpawners:[]creature_spawner_device = array{}
    @editable ExplodingOgreSpawners:[]creature_spawner_device = array{}
    @editable PoisonOgreSpawners:[]creature_spawner_device = array{}
    @editable MegaOgreSpawners:[]creature_spawner_device = array{}
    @editable MegaLootOgreSpawners:[]creature_spawner_device = array{}
    # Demon Managers (Creature Manager based) for health / damage scaling.
    @editable DemonManagers:[]creature_manager_device = array{}

    # --- HUD / scoreboards ----------------------------------------------------
    @editable AnnounceHUD:hud_message_device = hud_message_device{}
    @editable StatusHUD:hud_message_device = hud_message_device{}
    @editable ResultsHUD:hud_message_device = hud_message_device{}
    @editable ScoreBoard:score_manager_device = score_manager_device{}
    @editable BestScoreBillboard:billboard_device = billboard_device{}
    @editable BestWaveBillboard:billboard_device = billboard_device{}
    @editable LongestSurvivalBillboard:billboard_device = billboard_device{}
    @editable VictoryAccolade:accolades_device = accolades_device{}
    @editable WaveAudio:audio_player_device = audio_player_device{}

    # --- Tuning ---------------------------------------------------------------
    @editable EncounterDurationSeconds:float = 90.0
    @editable IntermissionSeconds:float = 60.0
    @editable EndlessWaveDurationSeconds:float = 45.0
    @editable EndlessIntermissionSeconds:float = 20.0
    @editable ComboWindowSeconds:float = 3.0
    @editable SpawnPulseSeconds:float = 6.0

    var Stage:demon_rush_stage = demon_rush_stage.Lobby
    var CurrentEncounter:int = 0
    var EndlessWave:int = 0
    var AliveEnemies:int = 0
    var RunActive:logic = false
    var RunToken:int = 0

    var PlayerScore:[player]int = map{}
    var PlayerElims:[player]int = map{}
    var PlayerPartsEarned:[player]int = map{}
    var PlayerCombo:[player]int = map{}
    var PlayerLastKillTime:[player]float = map{}
    var PlayerAlive:[player]logic = map{}
    var PlayerRunStart:[player]float = map{}
    var PlayerEndlessReached:[player]int = map{}
    var PlayerBossCredited:[player]logic = map{}
    var BossEliminationCount:int = 0
    var BossEliminationsAtStart:int = 0

    # V2 clear tracking
    var CombatActive:logic = false
    var SpawnedEnemies:int = 0
    var KilledEnemies:int = 0
    var RoundQuota:int = 0
    var SpawningDone:logic = false
    var LastCombatEventTime:float = 0.0
    var CombatStartedAt:float = 0.0
    var RoundClearedByKills:logic = false

    OnBegin<override>()<suspends>:void =
        StartRunButton.InteractedWithEvent.Subscribe(OnStartRunClicked)
        PlayerEliminations.EliminatedEvent.Subscribe(OnPlayerEliminated)
        SubscribeSpawners(BasicDemonSpawners)
        SubscribeSpawners(SmallDemonSpawners)
        SubscribeSpawners(ShieldDemonSpawners)
        SubscribeSpawners(PoisonDemonSpawners)
        SubscribeSpawners(RangedDemonSpawners)
        SubscribeSpawners(IceDemonSpawners)
        SubscribeSpawners(OgreSpawners)
        SubscribeSpawners(ExplodingOgreSpawners)
        SubscribeSpawners(PoisonOgreSpawners)
        for (S : MegaOgreSpawners):
            S.EliminatedEvent.Subscribe(OnBossDemonEliminated)
        for (S : MegaLootOgreSpawners):
            S.EliminatedEvent.Subscribe(OnLootOgreEliminated)
            S.SpawnedEvent.Subscribe(OnDemonSpawned)
        DisableAllSpawners()
        GetPlayspace().PlayerAddedEvent().Subscribe(OnPlayerJoined)
        GetPlayspace().PlayerRemovedEvent().Subscribe(OnPlayerLeft)
        for (Player : GetPlayspace().GetPlayers()):
            OnPlayerJoined(Player)
        RefreshLeaderboards()
        for (B : HonmoonHealButtons):
            B.InteractedWithEvent.Subscribe(OnHonmoonHeal)
        for (B : HonmoonShieldButtons):
            B.InteractedWithEvent.Subscribe(OnHonmoonShield)
        if (AutoStartRun?):
            spawn{AutoStart()}

    AutoStart()<suspends>:void =
        Sleep(AutoStartDelaySeconds)
        if (not RunActive?):
            spawn{RunGame()}

    OnHonmoonHeal(Agent:agent):void =
        if (Player := player[Agent], C := Player.GetFortCharacter[]):
            C.SetHealth(Min(C.GetMaxHealth(), C.GetHealth() + HonmoonHealAmount))
            StationHUD.Show(DemonRushText.Dynamic("HONMOON HEAL +{Floor[HonmoonHealAmount] or 0}"), ?Players := array{Player}, ?Duration := 2.0)

    OnHonmoonShield(Agent:agent):void =
        if (Player := player[Agent], C := Player.GetFortCharacter[]):
            C.SetShield(Min(C.GetMaxShield(), C.GetShield() + HonmoonShieldAmount))
            StationHUD.Show(DemonRushText.Dynamic("HONMOON SHIELD +{Floor[HonmoonShieldAmount] or 0}"), ?Players := array{Player}, ?Duration := 2.0)

    SubscribeSpawners(Spawners:[]creature_spawner_device):void =
        for (S : Spawners):
            S.EliminatedEvent.Subscribe(OnDemonEliminated)
            S.SpawnedEvent.Subscribe(OnDemonSpawned)

    OnDemonSpawned(Spawned:agent):void =
        if (CombatActive?):
            set SpawnedEnemies += 1
            set LastCombatEventTime = GetSimulationElapsedTime()
            ShowStatusAll()

    OnPlayerJoined(Player:player):void =
        GetOrInitDemonRushSave(Player)
        if (set PlayerAlive[Player] = true) {}
        RefreshLeaderboards()

    OnPlayerLeft(Player:player):void =
        if (RunActive?):
            FinishPlayerRun(Player)

    # --- Small helpers --------------------------------------------------------

    EncounterName(Encounter:int)<transacts>:string =
        case (Encounter):
            1 => "Alleyway Ambush"
            2 => "Bathhouse Breach"
            3 => "Plaza Squeeze"
            4 => "Rooftop Shift"
            5 => "Honmoon Surge"
            _ => "Demon Rush"

    IsPlayerAlive(Player:player)<transacts>:logic =
        if (Alive := PlayerAlive[Player]):
            return Alive
        true

    CountAlivePlayers():int =
        var Count:int = 0
        for (Player : GetPlayspace().GetPlayers()):
            if (IsPlayerAlive(Player)?):
                set Count += 1
        Count

    GetScore(Player:player)<transacts>:int =
        if (S := PlayerScore[Player]):
            return S
        0

    AddScore(Player:player, Amount:int):void =
        if (Amount <= 0):
            return
        NewScore := GetScore(Player) + Amount
        if (set PlayerScore[Player] = NewScore) {}
        ScoreBoard.SetScoreAward(Amount)
        ScoreBoard.Activate(Player)

    GetCombo(Player:player)<transacts>:int =
        if (C := PlayerCombo[Player]):
            return C
        0

    # Combo multiplier in tenths: x1.0 at combo 0, +0.1 per combo step, max x5.0.
    GetComboMultiplierTenths(Player:player)<transacts>:int =
        var M:int = 10 + GetCombo(Player)
        if (M > 50):
            set M = 50
        M

    ShowStatusAll():void =
        for (Player : GetPlayspace().GetPlayers()):
            Wave := CurrentEncounter
            if (Stage = demon_rush_stage.Endless):
                set Wave = EndlessWave
            var Remaining:int = SpawnedEnemies - KilledEnemies
            if (Remaining < 0 or not CombatActive?):
                set Remaining = 0
            var Rank:int = GetLifetimeLevel(Player)
            if (UseRankProgression?):
                set Rank = dr_rank_SavedLevel(Player)
            StatusHUD.Show(DemonRushText.StatusV2(GetScore(Player), GetRunMonsterParts(Player), Wave, GetComboMultiplierTenths(Player), Remaining, Rank), ?Players := array{Player}, ?Duration := 0.0)

    RefreshLeaderboards():void =
        var BestScore:int = 0
        var BestWave:int = 0
        var Longest:int = 0
        for (Player : GetPlayspace().GetPlayers()):
            S := GetBestScore(Player)
            if (S > BestScore):
                set BestScore = S
            W := GetBestEndlessWave(Player)
            if (W > BestWave):
                set BestWave = W
            L := GetLongestSurvivalSeconds(Player)
            if (L > Longest):
                set Longest = L
        BestScoreBillboard.SetText(DemonRushText.Dynamic("BEST ENDLESS SCORE: {BestScore}"))
        BestWaveBillboard.SetText(DemonRushText.Dynamic("HIGHEST ENDLESS WAVE: {BestWave}"))
        LongestSurvivalBillboard.SetText(DemonRushText.Dynamic("LONGEST SURVIVAL: {Longest}s"))

    # --- Spawner control ------------------------------------------------------

    DisableAllSpawners():void =
        for (S : BasicDemonSpawners):
            S.Disable()
        for (S : SmallDemonSpawners):
            S.Disable()
        for (S : ShieldDemonSpawners):
            S.Disable()
        for (S : PoisonDemonSpawners):
            S.Disable()
        for (S : RangedDemonSpawners):
            S.Disable()
        for (S : IceDemonSpawners):
            S.Disable()
        for (S : OgreSpawners):
            S.Disable()
        for (S : ExplodingOgreSpawners):
            S.Disable()
        for (S : PoisonOgreSpawners):
            S.Disable()
        for (S : MegaOgreSpawners):
            S.Disable()
        for (S : MegaLootOgreSpawners):
            S.Disable()

    EliminateAllDemons():void =
        for (S : BasicDemonSpawners):
            S.EliminateCreatures()
        for (S : SmallDemonSpawners):
            S.EliminateCreatures()
        for (S : ShieldDemonSpawners):
            S.EliminateCreatures()
        for (S : PoisonDemonSpawners):
            S.EliminateCreatures()
        for (S : RangedDemonSpawners):
            S.EliminateCreatures()
        for (S : IceDemonSpawners):
            S.EliminateCreatures()
        for (S : OgreSpawners):
            S.EliminateCreatures()
        for (S : ExplodingOgreSpawners):
            S.EliminateCreatures()
        for (S : PoisonOgreSpawners):
            S.EliminateCreatures()
        for (S : MegaOgreSpawners):
            S.EliminateCreatures()
        for (S : MegaLootOgreSpawners):
            S.EliminateCreatures()
        set AliveEnemies = 0

    # Enables the first Count spawners of a group (Count clamped to size).
    EnableGroup(Spawners:[]creature_spawner_device, Count:int):void =
        var Enabled:int = 0
        for (S : Spawners):
            if (Enabled < Count):
                S.Enable()
                set Enabled += 1
            else:
                S.Disable()

    # Encounter composition (which roles appear) -------------------------------
    ApplyEncounterComposition(Encounter:int):void =
        Players := Max(1, CountAlivePlayers())
        EnableGroup(BasicDemonSpawners, 2 + Encounter + Players)
        EnableGroup(SmallDemonSpawners, Encounter + Players)
        if (Encounter >= 2):
            EnableGroup(RangedDemonSpawners, 1 + Players)
            EnableGroup(ShieldDemonSpawners, 1)
        else:
            EnableGroup(RangedDemonSpawners, 0)
            EnableGroup(ShieldDemonSpawners, 0)
        if (Encounter >= 3):
            EnableGroup(PoisonDemonSpawners, 1 + Quotient[Players, 2] or 0)
            EnableGroup(OgreSpawners, 1)
        else:
            EnableGroup(PoisonDemonSpawners, 0)
            EnableGroup(OgreSpawners, 0)
        if (Encounter >= 4):
            EnableGroup(IceDemonSpawners, 1 + Players)
            EnableGroup(ExplodingOgreSpawners, 1)
        else:
            EnableGroup(IceDemonSpawners, 0)
            EnableGroup(ExplodingOgreSpawners, 0)
        if (Encounter >= 5):
            EnableGroup(PoisonOgreSpawners, 1)
            EnableGroup(MegaLootOgreSpawners, 1)
        else:
            EnableGroup(PoisonOgreSpawners, 0)
            EnableGroup(MegaLootOgreSpawners, 0)
        EnableGroup(MegaOgreSpawners, 0)

    # Endless composition: all roles, ogres scale with wave number.
    ApplyEndlessComposition(Wave:int):void =
        Players := Max(1, CountAlivePlayers())
        EnableGroup(BasicDemonSpawners, 4 + Players + Quotient[Wave, 2] or 0)
        EnableGroup(SmallDemonSpawners, 3 + Players)
        EnableGroup(RangedDemonSpawners, 2 + Players)
        EnableGroup(ShieldDemonSpawners, 1 + Quotient[Wave, 4] or 0)
        EnableGroup(PoisonDemonSpawners, 1 + Quotient[Wave, 3] or 0)
        EnableGroup(IceDemonSpawners, 1 + Quotient[Wave, 3] or 0)
        EnableGroup(OgreSpawners, 1 + Quotient[Wave, 2] or 0)
        if (Mod[Wave, 3] = 0):
            EnableGroup(ExplodingOgreSpawners, 1 + Quotient[Wave, 6] or 0)
        else:
            EnableGroup(ExplodingOgreSpawners, Quotient[Wave, 6] or 0)
        if (Mod[Wave, 4] = 0):
            EnableGroup(PoisonOgreSpawners, 1 + Quotient[Wave, 8] or 0)
        else:
            EnableGroup(PoisonOgreSpawners, 0)
        if (Mod[Wave, 5] = 0):
            EnableGroup(MegaOgreSpawners, 1 + Quotient[Wave, 10] or 0)
        else:
            EnableGroup(MegaOgreSpawners, 0)
        if (Mod[Wave, 7] = 0):
            EnableGroup(MegaLootOgreSpawners, 1)
        else:
            EnableGroup(MegaLootOgreSpawners, 0)

    # Demon Manager scaling: +6% health per encounter, endless adds +4% per wave.
    ApplyDemonScaling(Level:int):void =
        var HealthMult:float = 1.0 + 0.06 * Level
        if (HealthMult > 4.0):
            set HealthMult = 4.0
        var TigerMult:float = 1.0
        if (UseTigerStatue?):
            set TigerMult = TigerStatue.dr_tiger_scale_health(1.0)
        NewHealth := Min(10000, Max(1, Floor[BaseDemonHealth * HealthMult * TigerMult] or BaseDemonHealth))
        for (M : DemonManagers):
            M.Enable()
            set M.MaxHealth = option{option{NewHealth}}

    # --- Elimination events ---------------------------------------------------

    PartsForElimination()<transacts>:int =
        if (Stage = demon_rush_stage.Boss):
            return 3
        if (Stage = demon_rush_stage.Endless):
            return 2 + Quotient[EndlessWave, 5] or 0
        2

    OnDemonEliminated(Result:device_ai_interaction_result):void =
        if (AliveEnemies > 0):
            set AliveEnemies -= 1
        if (CombatActive?):
            set KilledEnemies += 1
            set LastCombatEventTime = GetSimulationElapsedTime()
        if (MaybeAgent := Result.Source, Agent := MaybeAgent?, Player := player[Agent]):
            CreditElimination(Player)
            RollEliminationDrops(Player, false)
        ShowStatusAll()

    OnLootOgreEliminated(Result:device_ai_interaction_result):void =
        OnDemonEliminated(Result)
        if (MaybeAgent := Result.Source, Agent := MaybeAgent?, Player := player[Agent]):
            for (G : LootOgreDropGranters):
                G.GrantItem(Player)
            RollMythicDrop(Player, true)

    GrantRandom(Granters:[]item_granter_device, Player:player):void =
        if (Granters.Length > 0):
            Index := GetRandomInt(0, Granters.Length - 1)
            if (G := Granters[Index]):
                G.GrantItem(Player)

    SpawnRandomDrop(Spawners:[]item_spawner_device):void =
        if (Spawners.Length > 0):
            Index := GetRandomInt(0, Spawners.Length - 1)
            if (S := Spawners[Index]):
                S.Enable()
                S.SpawnItem()

    RollMythicDrop(Player:player, Force:logic):void =
        if (Force? or GetRandomInt(1, 100) <= MythicDropChancePercent):
            if (MythicDropGranters.Length > 0):
                GrantRandom(MythicDropGranters, Player)
            SpawnRandomDrop(MythicDropSpawners)
            AnnounceHUD.Show(DemonRushText.Dynamic("MYTHIC DROP!"), ?Players := array{Player}, ?Duration := 3.0)

    RollEliminationDrops(Player:player, Unused:logic):void =
        if (GetRandomInt(1, 100) <= DropChancePercent):
            Roll := GetRandomInt(0, 2)
            if (Roll = 0):
                GrantRandom(WeaponDropGranters, Player)
            else if (Roll = 1):
                GrantRandom(AmmoDropGranters, Player)
            else:
                GrantRandom(ConsumableDropGranters, Player)
            SpawnRandomDrop(DropItemSpawners)
        RollMythicDrop(Player, false)

    OnBossDemonEliminated(Result:device_ai_interaction_result):void =
        set BossEliminationCount += 1
        OnDemonEliminated(Result)

    CreditElimination(Player:player):void =
        Now := GetSimulationElapsedTime()
        var PrevKill:float = -100.0
        if (Seen := PlayerLastKillTime[Player]):
            set PrevKill = Seen
        var Combo:int = GetCombo(Player)
        if (Now - PrevKill <= ComboWindowSeconds):
            set Combo += 1
        else:
            set Combo = 0
        if (set PlayerCombo[Player] = Combo) {}
        if (set PlayerLastKillTime[Player] = Now) {}

        MultTenths := GetComboMultiplierTenths(Player)
        var Base:int = 100
        if (Stage = demon_rush_stage.Endless):
            set Base = 100 + 10 * EndlessWave
        AddScore(Player, Quotient[Base * MultTenths, 10] or Base)

        var Parts:int = PartsForElimination()
        BonusPct := GetMonsterPartBonusPercent(Player)
        set Parts += Quotient[Parts * BonusPct, 100] or 0
        AddRunMonsterParts(Player, Parts)
        var Earned:int = 0
        if (SeenEarned := PlayerPartsEarned[Player]):
            set Earned = SeenEarned
        if (set PlayerPartsEarned[Player] = Earned + Parts) {}

        var Elims:int = 0
        if (SeenElims := PlayerElims[Player]):
            set Elims = SeenElims
        if (set PlayerElims[Player] = Elims + 1) {}

        PerkEngine.OnPerkElimination(Player)
        if (UseRankProgression?):
            RankProgression.dr_rank_RecordKill(Player, 0)
        ShowStatusAll()

    OnPlayerEliminated(EliminatedAgent:agent):void =
        if (Player := player[EliminatedAgent]):
            if (set PlayerAlive[Player] = false) {}
            if (RunActive?):
                FinishPlayerRun(Player)
                AliveNow := CountAlivePlayers()
                if (AliveNow <= 0):
                    EndRun()

    # --- Run flow -------------------------------------------------------------

    OnStartRunClicked(Agent:agent):void =
        if (not RunActive?):
            spawn{RunGame()}

    ResetPlayersForRun():void =
        Now := GetSimulationElapsedTime()
        for (Player : GetPlayspace().GetPlayers()):
            if (set PlayerScore[Player] = 0) {}
            if (set PlayerElims[Player] = 0) {}
            if (set PlayerPartsEarned[Player] = 0) {}
            if (set PlayerCombo[Player] = 0) {}
            if (set PlayerLastKillTime[Player] = -100.0) {}
            if (set PlayerAlive[Player] = true) {}
            if (set PlayerRunStart[Player] = Now) {}
            if (set PlayerEndlessReached[Player] = 0) {}
            if (set PlayerBossCredited[Player] = false) {}
            ResetRunMonsterParts(Player)
            RecordRunStarted(Player)
            PerkEngine.ResetRunPerks(Player)
            AddRunMonsterParts(Player, GetStartingMonsterPartsBonus(Player))
            ScoreBoard.Reset()
        VendingAllies.OnRunStarted()
        if (UseTigerStatue?):
            TigerStatue.dr_tiger_begin_run()
        if (UseRankProgression?):
            RankProgression.dr_rank_BeginAllRuns()
            for (Player : GetPlayspace().GetPlayers()):
                AddRunMonsterParts(Player, RankProgression.dr_rank_TakePendingShards(Player))
        if (UseVendBench?):
            VendBench.dr_vend_start_run()
        if (UseMinibosses?):
            Minibosses.dr_mini_ResetRun()

    TeleportAllToArena(Index:int):void =
        if (Pad := ArenaTeleporters[Index]):
            for (Player : GetPlayspace().GetPlayers()):
                Pad.Teleport(Player)

    RunGame()<suspends>:void =
        set RunActive = true
        set RunToken += 1
        Token := RunToken
        set EndlessWave = 0
        ResetPlayersForRun()
        for (Encounter := 1..5):
            if (RunToken <> Token or not RunActive?):
                return
            RunEncounter(Encounter)
            if (RunToken <> Token or not RunActive?):
                return
            if (Encounter < 5):
                RunIntermission(Encounter, IntermissionSeconds)
        RunIntermission(5, IntermissionSeconds)
        if (RunToken <> Token or not RunActive?):
            return
        RunBoss()
        if (RunToken <> Token or not RunActive?):
            return
        RunVictory()
        RunEndless(Token)

    BeginCombatTracking(Quota:int):void =
        set CombatActive = true
        set SpawnedEnemies = 0
        set KilledEnemies = 0
        set RoundQuota = Max(1, Quota)
        set SpawningDone = false
        set RoundClearedByKills = false
        set CombatStartedAt = GetSimulationElapsedTime()
        set LastCombatEventTime = CombatStartedAt

    # True when the round is cleared by eliminations or by a safety fallback.
    RoundShouldEnd(Elapsed:float):logic =
        Now := GetSimulationElapsedTime()
        if (not SpawningDone?, SpawnedEnemies >= RoundQuota):
            DisableAllSpawners()
            set SpawningDone = true
            set LastCombatEventTime = Now
        if (Elapsed >= RoundSafetyCapSeconds):
            return true
        if (UseMinibosses?, Minibosses.dr_mini_HasActiveEncounter()?):
            return false
        if (SpawningDone?, SpawnedEnemies > 0, KilledEnemies >= SpawnedEnemies):
            set RoundClearedByKills = true
            return true
        if (SpawningDone?, SpawnedEnemies > KilledEnemies, Now - LastCombatEventTime >= StragglerTimeoutSeconds):
            return true
        if (SpawnedEnemies = 0, Elapsed >= NoSpawnFallbackSeconds):
            return true
        if (Elapsed >= RoundSafetyCapSeconds):
            return true
        false

    WaitForRoundClear()<suspends>:void =
        var Elapsed:float = 0.0
        var PulseClock:float = 0.0
        loop:
            if (not RunActive?):
                break
            ShouldEnd := RoundShouldEnd(Elapsed)
            if (ShouldEnd?):
                break
            Sleep(0.5)
            set Elapsed += 0.5
            set PulseClock += 0.5
            if (PulseClock >= SpawnPulseSeconds):
                set PulseClock = 0.0
                set AliveEnemies += 1
        set CombatActive = false
        DisableAllSpawners()
        EliminateAllDemons()
        if (UseMinibosses?):
            Minibosses.dr_mini_EndEncounter()

    RunEncounter(Encounter:int)<suspends>:void =
        set Stage = demon_rush_stage.Encounter
        set CurrentEncounter = Encounter
        TeleportAllToArena(Encounter - 1)
        StormDirector.StartEncounterStorm(Encounter)
        ApplyDemonScaling(Encounter)
        ApplyEncounterComposition(Encounter)
        if (UseVendBench?):
            VendBench.dr_vend_start_combat()
        if (UseMinibosses?):
            Minibosses.dr_mini_BeginRound(Encounter)
        PerkEngine.SetShrinePhase(false)
        AnnounceHUD.Show(DemonRushText.EncounterStart(Encounter, EncounterName(Encounter)))
        WaveAudio.Play()
        Players := Max(1, CountAlivePlayers())
        BeginCombatTracking(EncounterDemonQuota + EncounterQuotaPerRound * (Encounter - 1) + 2 * (Players - 1))
        ShowStatusAll()
        WaitForRoundClear()
        AnnounceHUD.Show(DemonRushText.RoundCleared(Encounter))

    RunIntermission(AfterEncounter:int, Seconds:float)<suspends>:void =
        set Stage = demon_rush_stage.Intermission
        StormDirector.StartIntermission()
        for (Player : GetPlayspace().GetPlayers()):
            if (IsPlayerAlive(Player)?):
                PerkEngine.OnSurvivePhaseEnded(Player)
        PerkEngine.SetShrinePhase(true)
        PerkEngine.OpenPerkDraftForAll()
        VendingAllies.OpenShopWindow()
        if (UseVendBench?):
            VendBench.dr_vend_open_intermission(Min(5, Max(1, AfterEncounter)))
        AnnounceHUD.Show(DemonRushText.Intermission(Floor[Seconds] or 0))
        Sleep(Seconds)
        VendingAllies.CloseShopWindow()
        PerkEngine.SetShrinePhase(false)

    RunBoss()<suspends>:void =
        set Stage = demon_rush_stage.Boss
        TeleportAllToArena(5)
        StormDirector.StartBossStorm()
        DisableAllSpawners()
        ApplyDemonScaling(8)
        EnableGroup(MegaOgreSpawners, 1)
        EnableGroup(BasicDemonSpawners, 3)
        EnableGroup(ShieldDemonSpawners, 2)
        EnableGroup(RangedDemonSpawners, 2)
        AnnounceHUD.Show(DemonRushText.BossStart)
        WaveAudio.Play()
        if (UseVendBench?):
            VendBench.dr_vend_start_combat()
        BeginCombatTracking(9999)
        # Boss fight lasts until the Mega Ogre falls; tracked via boss spawner
        # elimination count. Safety cap keeps a stuck boss from hanging the run.
        BossKillsNeeded := Max(1, MegaOgreSpawners.Length)
        var BossKills:int = 0
        var Elapsed:float = 0.0
        set BossEliminationsAtStart = BossEliminationCount
        loop:
            set BossKills = BossEliminationCount - BossEliminationsAtStart
            if (not RunActive? or BossKills >= BossKillsNeeded or Elapsed >= 600.0):
                break
            Sleep(1.0)
            set Elapsed += 1.0
        set CombatActive = false
        DisableAllSpawners()
        EliminateAllDemons()

    RunVictory()<suspends>:void =
        set Stage = demon_rush_stage.Victory
        StormDirector.StartIntermission()
        for (Player : GetPlayspace().GetPlayers()):
            if (IsPlayerAlive(Player)?):
                AddScore(Player, 5000)
                AddLifetimeXP(Player, 1000)
                RecordBossClear(Player)
                VictoryAccolade.Award(Player)
                if (set PlayerBossCredited[Player] = true) {}
                AnnounceHUD.Show(DemonRushText.Victory(GetScore(Player)), ?Players := array{Player}, ?Duration := 6.0)
        PerkEngine.SetShrinePhase(true)
        PerkEngine.OpenPerkDraftForAll()
        VendingAllies.OpenShopWindow()
        if (UseVendBench?):
            VendBench.dr_vend_open_intermission(5)
        Sleep(IntermissionSeconds)
        VendingAllies.CloseShopWindow()
        PerkEngine.SetShrinePhase(false)

    RunEndless(Token:int)<suspends>:void =
        set Stage = demon_rush_stage.Endless
        set EndlessWave = 0
        loop:
            if (RunToken <> Token or not RunActive?):
                break
            set EndlessWave += 1
            StormDirector.StartEndlessWaveStorm(EndlessWave)
            ApplyDemonScaling(8 + EndlessWave)
            ApplyEndlessComposition(EndlessWave)
            for (Player : GetPlayspace().GetPlayers()):
                if (IsPlayerAlive(Player)?):
                    if (set PlayerEndlessReached[Player] = EndlessWave) {}
            var BestCombo:int = 0
            for (Player : GetPlayspace().GetPlayers()):
                if (GetCombo(Player) > BestCombo):
                    set BestCombo = GetCombo(Player)
            AnnounceHUD.Show(DemonRushText.EndlessWave(EndlessWave, BestCombo))
            WaveAudio.Play()
            if (UseVendBench?):
                VendBench.dr_vend_start_combat()
            if (UseMinibosses?):
                Minibosses.dr_mini_BeginEndlessWave(EndlessWave)
            PerkEngine.SetShrinePhase(false)
            BeginCombatTracking(EndlessDemonQuota + EndlessQuotaPerWave * EndlessWave)
            ShowStatusAll()
            WaitForRoundClear()
            AnnounceHUD.Show(DemonRushText.RoundCleared(EndlessWave))
            # Short breather every wave; perk draft every 2nd wave.
            StormDirector.StartIntermission()
            for (Player : GetPlayspace().GetPlayers()):
                if (IsPlayerAlive(Player)?):
                    PerkEngine.OnSurvivePhaseEnded(Player)
                    AddLifetimeXP(Player, 50 + 10 * EndlessWave)
            PerkEngine.SetShrinePhase(true)
            if (Mod[EndlessWave, 2] = 0):
                PerkEngine.OpenPerkDraftForAll()
            VendingAllies.OpenShopWindow()
            if (UseVendBench?):
                VendBench.dr_vend_open_intermission(5)
            Sleep(EndlessIntermissionSeconds)
            VendingAllies.CloseShopWindow()
            PerkEngine.SetShrinePhase(false)
        EndRun()

    FinishPlayerRun(Player:player):void =
        var Start:float = GetSimulationElapsedTime()
        if (Seen := PlayerRunStart[Player]):
            set Start = Seen
        Survival := Floor[GetSimulationElapsedTime() - Start] or 0
        var Elims:int = 0
        if (SeenElims := PlayerElims[Player]):
            set Elims = SeenElims
        var Parts:int = 0
        if (SeenParts := PlayerPartsEarned[Player]):
            set Parts = SeenParts
        var Reached:int = 0
        if (SeenWave := PlayerEndlessReached[Player]):
            set Reached = SeenWave
        Score := GetScore(Player)
        RecordRunEnded(Player, Score, Reached, Survival, Elims, Parts)
        AddLifetimeXP(Player, Quotient[Score, 10] or 0)
        Saved := GetOrInitDemonRushSave(Player)
        ResultsHUD.Show(DemonRushText.Results(Score, Saved.BestScore, Reached, Saved.BestEndlessWave, Survival), ?Players := array{Player}, ?Duration := 10.0)

    EndRun():void =
        if (not RunActive?):
            return
        set RunActive = false
        set CombatActive = false
        set Stage = demon_rush_stage.Results
        if (UseVendBench?):
            VendBench.dr_vend_end_run()
        if (UseTigerStatue?):
            TigerStatue.dr_tiger_end_run()
        if (UseRankProgression?):
            RankProgression.dr_rank_EndAllRuns()
        if (UseMinibosses?):
            Minibosses.dr_mini_EndEncounter()
        PerkEngine.SetShrinePhase(false)
        DisableAllSpawners()
        EliminateAllDemons()
        StormDirector.StopAllStorms()
        for (Player : GetPlayspace().GetPlayers()):
            if (IsPlayerAlive(Player)?):
                FinishPlayerRun(Player)
            LobbyTeleporter.Teleport(Player)
        RefreshLeaderboards()
        set Stage = demon_rush_stage.Lobby

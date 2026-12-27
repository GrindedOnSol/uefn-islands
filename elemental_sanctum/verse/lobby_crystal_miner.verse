using { /Fortnite.com/Devices }
using { /Verse.org/Simulation }
using { /UnrealEngine.com/Temporary/Diagnostics }

# =============================================================================
# lobby_crystal_miner.verse
# Mineable Elemental Crystal in the Elemental Hub of Elemental Sanctum: Roguelike.
#
# Compile-readiness pass (Dec 26, 2026):
#   - VERIFIED prop_manipulator_device.DamagedEvent against official Epic docs
#     (dev.epicgames.com): listenable(payload) that sends the damaging `agent`.
#   - Fixed invalid `or 0` map-lookup fallbacks and immutable `set` assignments
#     on Combo, VisitShards, and Gold (now proper Verse `var` + `if` lookups).
#   - Wired CounterBillboard.SetText with a <localizes> message helper (verified
#     billboard_device.SetText(Text:message):void).
#   - Initialized already-present players and counter billboard in OnBegin.
#
# Rewards and caps:
#   - Each valid hit: +1 crystal gold. 25 crystal gold = 1 Spirit Shard.
#   - Throttle: at most 1 counted hit per 0.35 s per player.
#   - Per player, per hub visit: max 8 Spirit Shards from crystal hits.
#   - Every 50 party hits: "Crystal Shatter!" -> +5 Spirit Shards to each player
#     in the hub, at most once per 3 minutes (180.0 s cooldown).
#   - No idle income: shards only come from active pickaxe hits.
#   - Deterministic rewards, not a chance draw (Rule 1.11).
#
# NOT COMPILED YET: compile in UEFN (Verse > Build Verse Code) on first AirGPU session.
# =============================================================================

CrystalText<public> := module:
    PartyCounter<public><localizes>(Current:int, Target:int):message = "Crystal Party Hits: {Current}/{Target}"

lobby_crystal_miner<public> := class(creative_device):

    @editable CrystalProps:prop_manipulator_device = prop_manipulator_device{}
    @editable HitVFX:vfx_spawner_device = vfx_spawner_device{}
    @editable ShatterVFX:vfx_spawner_device = vfx_spawner_device{}
    @editable HitAudio:audio_player_device = audio_player_device{}
    @editable ShatterAudio:audio_player_device = audio_player_device{}
    @editable CounterBillboard:billboard_device = billboard_device{}
    # Run manager, used to award crystal shards only while players are in the hub.
    var HubActive:logic = true

    SetHubPhase<public>(Active:logic):void =
        set HubActive = Active

    HitThrottleSeconds:float = 0.35
    GoldPerHit:int = 1
    GoldPerShard:int = 25
    MaxShardsPerVisit:int = 8
    HitsPerShatter:int = 50
    ShatterBonusShards:int = 5
    ShatterCooldownSeconds:float = 180.0

    var LastHitTime:[player]float = map{}
    var CrystalGoldThisVisit:[player]int = map{}
    var CrystalShardsThisVisit:[player]int = map{}
    var PlayerCombo:[player]int = map{}
    var PartyHits:int = 0
    var LastShatterTime:float = -1000.0

    OnBegin<override>()<suspends>:void =
        CrystalProps.DamagedEvent.Subscribe(OnCrystalDamaged)
        GetPlayspace().PlayerAddedEvent().Subscribe(OnPlayerJoined)
        for (Player : GetPlayspace().GetPlayers()):
            ResetHubVisit(Player)
        UpdateCounter()

    OnPlayerJoined(Player:player):void =
        ResetHubVisit(Player)

    # Called by the manager when a player returns to the hub after a run.
    ResetHubVisit<public>(Player:player):void =
        if (set CrystalGoldThisVisit[Player] = 0) {}
        if (set CrystalShardsThisVisit[Player] = 0) {}
        if (set PlayerCombo[Player] = 0) {}

    # Verified Epic API: prop_manipulator_device.DamagedEvent sends the damaging agent.
    OnCrystalDamaged(Agent:agent):void =
        CrystalProps.RestoreHealth()
        if (Player := player[Agent]):
            Now := GetSimulationElapsedTime()
            if (PrevHitTime := LastHitTime[Player], Now - PrevHitTime < HitThrottleSeconds):
                return
            if (set LastHitTime[Player] = Now) {}
            CountHit(Player, Now)

    CountHit(Player:player, Now:float):void =
        InHub := HubActive
        if (not InHub?):
            return
        HitVFX.Enable()
        HitAudio.Play()

        var Combo:int = 0
        if (ExistingCombo := PlayerCombo[Player]):
            set Combo = ExistingCombo
        set Combo += 1
        if (set PlayerCombo[Player] = Combo) {}

        var VisitShards:int = 0
        if (ExistingShards := CrystalShardsThisVisit[Player]):
            set VisitShards = ExistingShards

        if (VisitShards < MaxShardsPerVisit):
            var Gold:int = 0
            if (ExistingGold := CrystalGoldThisVisit[Player]):
                set Gold = ExistingGold
            set Gold += GoldPerHit
            if (Gold >= GoldPerShard):
                set Gold -= GoldPerShard
                AddSpiritShards(Player, 1)
                set VisitShards += 1
                if (set CrystalShardsThisVisit[Player] = VisitShards) {}
                Print("Crystal: +1 Spirit Shard ({VisitShards}/{MaxShardsPerVisit} this visit)")
            if (set CrystalGoldThisVisit[Player] = Gold) {}
        else:
            Print("Crystal: visit limit reached ({MaxShardsPerVisit} Spirit Shards). Play a run to earn more.")

        set PartyHits += 1
        if (PartyHits >= HitsPerShatter):
            if (Now - LastShatterTime >= ShatterCooldownSeconds):
                CrystalShatter(Now)
            else:
                # Cooldown active: hold the counter at the threshold until 3-minute cooldown clears.
                set PartyHits = HitsPerShatter
        UpdateCounter()

    CrystalShatter(Now:float):void =
        set PartyHits = 0
        set LastShatterTime = Now
        ShatterVFX.Enable()
        ShatterAudio.Play()
        for (Player : GetPlayspace().GetPlayers()):
            InHub := HubActive
            if (InHub?):
                AddSpiritShards(Player, ShatterBonusShards)
        Print("Crystal Shatter! +{ShatterBonusShards} Spirit Shards to everyone in the Sanctum.")
        CrystalProps.RestoreHealth()

    UpdateCounter():void =
        CounterBillboard.SetText(CrystalText.PartyCounter(PartyHits, HitsPerShatter))
        Print("Crystal party hits: {PartyHits}/{HitsPerShatter}")

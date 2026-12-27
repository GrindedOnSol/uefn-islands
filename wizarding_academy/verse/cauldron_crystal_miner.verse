using { /Fortnite.com/Devices }
using { /Verse.org/Simulation }
using { /UnrealEngine.com/Temporary/Diagnostics }

# =============================================================================
# cauldron_crystal_miner.verse
# Grand Hall Enchanted Cauldron / Arcane Crystal miner for
# Wizarding Academy: Roguelike (original IP).
#
# Players strike the glowing Arcane Crystal rising from the Enchanted Cauldron
# in the Grand Hall between runs:
#   - Each hit awards GoldPerHit toward a 10-hit Arcane Shard (max 5/visit).
#   - Every 100 party hits triggers an Arcane Surge (+5 Arcane Shards to
#     everyone in the Grand Hall, 3-minute cooldown).
#   - Uses PrevHit (never Last) to satisfy UEFN 44.10 Verse scoping rules.
# =============================================================================

CauldronText<public> := module:
    PartyCounter<public><localizes>(Current:int, Target:int):message = "Arcane Cauldron Surge: {Current} / {Target} Hits"

cauldron_crystal_miner<public> := class(creative_device):

    @editable CauldronCrystalProps:prop_manipulator_device = prop_manipulator_device{}
    @editable HitVFX:vfx_spawner_device = vfx_spawner_device{}
    @editable SurgeVFX:vfx_spawner_device = vfx_spawner_device{}
    @editable HitAudio:audio_player_device = audio_player_device{}
    @editable SurgeAudio:audio_player_device = audio_player_device{}
    @editable CounterBillboard:billboard_device = billboard_device{}
    var InHubPhase:logic = true

    SetHubPhase<public>(Flag:logic):void =
        set InHubPhase = Flag

    @editable GoldPerHit:int = 1
    @editable GoldPerShard:int = 10
    @editable MaxShardsPerVisit:int = 5
    @editable HitsPerSurge:int = 100
    @editable SurgeBonusShards:int = 5
    @editable SurgeCooldownSeconds:float = 180.0
    @editable MinHitIntervalSeconds:float = 0.20

    var PartyHits:int = 0
    var LastSurgeTime:float = -1000.0
    var PlayerLastHitTime:[player]float = map{}
    var PlayerCombo:[player]int = map{}
    var CauldronGoldThisVisit:[player]int = map{}
    var CauldronShardsThisVisit:[player]int = map{}

    OnBegin<override>()<suspends>:void =
        CauldronCrystalProps.DamagedEvent.Subscribe(OnCrystalDamaged)
        GetPlayspace().PlayerAddedEvent().Subscribe(OnPlayerJoined)
        for (Player : GetPlayspace().GetPlayers()):
            ResetVisitForPlayer(Player)
        UpdateCounter()

    OnPlayerJoined(Player:player):void =
        ResetVisitForPlayer(Player)

    ResetVisitForPlayer<public>(Player:player):void =
        if (set CauldronGoldThisVisit[Player] = 0) {}
        if (set CauldronShardsThisVisit[Player] = 0) {}
        if (set PlayerCombo[Player] = 0) {}

    OnCrystalDamaged(Agent:agent):void =
        if (Player := player[Agent]):
            HandleCauldronHit(Player)

    HandleCauldronHit(Player:player):void =
        if (not InHubPhase?):
            return
        Now := GetSimulationElapsedTime()
        if (PrevHit := PlayerLastHitTime[Player]):
            if (Now - PrevHit < MinHitIntervalSeconds):
                return
        if (set PlayerLastHitTime[Player] = Now) {}

        HitVFX.Enable()
        HitAudio.Play()

        var Combo:int = 0
        if (ExistingCombo := PlayerCombo[Player]):
            set Combo = ExistingCombo
        set Combo += 1
        if (set PlayerCombo[Player] = Combo) {}

        var VisitShards:int = 0
        if (ExistingShards := CauldronShardsThisVisit[Player]):
            set VisitShards = ExistingShards

        if (VisitShards < MaxShardsPerVisit):
            var Gold:int = 0
            if (ExistingGold := CauldronGoldThisVisit[Player]):
                set Gold = ExistingGold
            set Gold += GoldPerHit
            if (Gold >= GoldPerShard):
                set Gold -= GoldPerShard
                AddArcaneShards(Player, 1)
                set VisitShards += 1
                if (set CauldronShardsThisVisit[Player] = VisitShards) {}
                Print("Arcane Cauldron: +1 Arcane Shard ({VisitShards}/{MaxShardsPerVisit} this visit)")
            if (set CauldronGoldThisVisit[Player] = Gold) {}
        else:
            Print("Arcane Cauldron: visit cap reached ({MaxShardsPerVisit} Arcane Shards). Enter the Castle to earn more.")

        set PartyHits += 1
        if (PartyHits >= HitsPerSurge):
            if (Now - LastSurgeTime >= SurgeCooldownSeconds):
                TriggerArcaneSurge(Now)
            else:
                set PartyHits = HitsPerSurge
        UpdateCounter()

    TriggerArcaneSurge(Now:float):void =
        set PartyHits = 0
        set LastSurgeTime = Now
        SurgeVFX.Enable()
        SurgeAudio.Play()
        if (InHubPhase?):
            for (Player : GetPlayspace().GetPlayers()):
                AddArcaneShards(Player, SurgeBonusShards)
        Print("Arcane Cauldron Surge! +{SurgeBonusShards} Arcane Shards to everyone in the Grand Hall.")
        CauldronCrystalProps.RestoreHealth()

    UpdateCounter():void =
        CounterBillboard.SetText(CauldronText.PartyCounter(PartyHits, HitsPerSurge))

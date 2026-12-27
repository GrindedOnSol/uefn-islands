using { /Fortnite.com/Devices }
using { /Fortnite.com/Characters }
using { /Verse.org/Simulation }
using { /Verse.org/Random }

# Demon Rush (October 2025) - permanent 20-rank Hunter progression.
# UEFN 44.10. Standalone module; place only one instance on the island.
# Rank order, health/shield bonuses and starting shards follow published guides.
# Other magnitudes and all Hunter XP thresholds are documented reconstruction values.
# All progression is free and earned by playing. No purchases or paid currency.

dr_rank_stats<public> := class<final>:
    dr_rank_Level<public>:int = 1
    dr_rank_HP<public>:int = 0
    dr_rank_Damage<public>:int = 0
    dr_rank_CritDamage<public>:int = 150
    dr_rank_CritChance<public>:int = 0
    dr_rank_AmmoDrip<public>:int = 0
    dr_rank_Regen<public>:int = 0
    dr_rank_Reload<public>:int = 100
    dr_rank_Ammo<public>:int = 0
    dr_rank_Shards<public>:int = 80

dr_rank_save<public> := class<final><persistable>:
    dr_rank_Version<public>:int = 1
    dr_rank_XP<public>:int = 0
    dr_rank_Level<public>:int = 1
    dr_rank_DemonKills<public>:int = 0
    dr_rank_Runs<public>:int = 0
    dr_rank_Migrated<public>:logic = false

var DRRankSaves:weak_map(player, dr_rank_save) = map{}

dr_rank_Clamp<public>(Value:int, Low:int, High:int)<transacts>:int =
    Min(High, Max(Low, Value))

dr_rank_Add<public>(Value:int, Amount:int)<transacts>:int =
    Safe := dr_rank_Clamp(Value, 0, 100000000)
    if (Amount <= 0):
        return Safe
    if (Amount >= 100000000 - Safe):
        return 100000000
    Safe + Amount

dr_rank_Threshold<public>(Level:int)<transacts>:int =
    case (dr_rank_Clamp(Level, 1, 20)):
        1 => 0
        2 => 200
        3 => 500
        4 => 900
        5 => 1400
        6 => 2000
        7 => 2700
        8 => 3500
        9 => 4400
        10 => 5400
        11 => 6500
        12 => 7700
        13 => 9000
        14 => 10400
        15 => 11900
        16 => 13500
        17 => 15200
        18 => 17000
        19 => 18900
        20 => 20900
        _ => 0

dr_rank_LevelForXP<public>(XP:int)<transacts>:int =
    var Level:int = 1
    for (Candidate := 2..20):
        if (XP >= dr_rank_Threshold(Candidate)):
            set Level = Candidate
    Level

dr_rank_GetStats<public>(Level:int)<transacts>:dr_rank_stats =
    case (dr_rank_Clamp(Level, 1, 20)):
        1 => dr_rank_stats{dr_rank_Level := 1, dr_rank_HP := 0, dr_rank_Damage := 0, dr_rank_CritDamage := 150, dr_rank_CritChance := 0, dr_rank_AmmoDrip := 0, dr_rank_Regen := 0, dr_rank_Reload := 100, dr_rank_Ammo := 0, dr_rank_Shards := 80}
        2 => dr_rank_stats{dr_rank_Level := 2, dr_rank_HP := 0, dr_rank_Damage := 0, dr_rank_CritDamage := 150, dr_rank_CritChance := 5, dr_rank_AmmoDrip := 0, dr_rank_Regen := 0, dr_rank_Reload := 100, dr_rank_Ammo := 0, dr_rank_Shards := 80}
        3 => dr_rank_stats{dr_rank_Level := 3, dr_rank_HP := 15, dr_rank_Damage := 0, dr_rank_CritDamage := 150, dr_rank_CritChance := 5, dr_rank_AmmoDrip := 0, dr_rank_Regen := 0, dr_rank_Reload := 100, dr_rank_Ammo := 0, dr_rank_Shards := 80}
        4 => dr_rank_stats{dr_rank_Level := 4, dr_rank_HP := 30, dr_rank_Damage := 0, dr_rank_CritDamage := 150, dr_rank_CritChance := 5, dr_rank_AmmoDrip := 0, dr_rank_Regen := 0, dr_rank_Reload := 100, dr_rank_Ammo := 30, dr_rank_Shards := 80}
        5 => dr_rank_stats{dr_rank_Level := 5, dr_rank_HP := 30, dr_rank_Damage := 10, dr_rank_CritDamage := 175, dr_rank_CritChance := 10, dr_rank_AmmoDrip := 0, dr_rank_Regen := 0, dr_rank_Reload := 100, dr_rank_Ammo := 30, dr_rank_Shards := 80}
        6 => dr_rank_stats{dr_rank_Level := 6, dr_rank_HP := 45, dr_rank_Damage := 10, dr_rank_CritDamage := 175, dr_rank_CritChance := 10, dr_rank_AmmoDrip := 0, dr_rank_Regen := 0, dr_rank_Reload := 100, dr_rank_Ammo := 30, dr_rank_Shards := 120}
        7 => dr_rank_stats{dr_rank_Level := 7, dr_rank_HP := 45, dr_rank_Damage := 10, dr_rank_CritDamage := 175, dr_rank_CritChance := 10, dr_rank_AmmoDrip := 0, dr_rank_Regen := 1, dr_rank_Reload := 100, dr_rank_Ammo := 30, dr_rank_Shards := 165}
        8 => dr_rank_stats{dr_rank_Level := 8, dr_rank_HP := 60, dr_rank_Damage := 10, dr_rank_CritDamage := 175, dr_rank_CritChance := 10, dr_rank_AmmoDrip := 0, dr_rank_Regen := 1, dr_rank_Reload := 100, dr_rank_Ammo := 30, dr_rank_Shards := 210}
        9 => dr_rank_stats{dr_rank_Level := 9, dr_rank_HP := 75, dr_rank_Damage := 10, dr_rank_CritDamage := 175, dr_rank_CritChance := 15, dr_rank_AmmoDrip := 0, dr_rank_Regen := 1, dr_rank_Reload := 100, dr_rank_Ammo := 30, dr_rank_Shards := 210}
        10 => dr_rank_stats{dr_rank_Level := 10, dr_rank_HP := 75, dr_rank_Damage := 20, dr_rank_CritDamage := 200, dr_rank_CritChance := 15, dr_rank_AmmoDrip := 0, dr_rank_Regen := 1, dr_rank_Reload := 115, dr_rank_Ammo := 30, dr_rank_Shards := 210}
        11 => dr_rank_stats{dr_rank_Level := 11, dr_rank_HP := 95, dr_rank_Damage := 20, dr_rank_CritDamage := 200, dr_rank_CritChance := 15, dr_rank_AmmoDrip := 0, dr_rank_Regen := 1, dr_rank_Reload := 115, dr_rank_Ammo := 30, dr_rank_Shards := 260}
        12 => dr_rank_stats{dr_rank_Level := 12, dr_rank_HP := 95, dr_rank_Damage := 20, dr_rank_CritDamage := 200, dr_rank_CritChance := 15, dr_rank_AmmoDrip := 10, dr_rank_Regen := 1, dr_rank_Reload := 115, dr_rank_Ammo := 60, dr_rank_Shards := 260}
        13 => dr_rank_stats{dr_rank_Level := 13, dr_rank_HP := 115, dr_rank_Damage := 20, dr_rank_CritDamage := 200, dr_rank_CritChance := 15, dr_rank_AmmoDrip := 10, dr_rank_Regen := 1, dr_rank_Reload := 115, dr_rank_Ammo := 60, dr_rank_Shards := 310}
        14 => dr_rank_stats{dr_rank_Level := 14, dr_rank_HP := 140, dr_rank_Damage := 20, dr_rank_CritDamage := 200, dr_rank_CritChance := 15, dr_rank_AmmoDrip := 10, dr_rank_Regen := 1, dr_rank_Reload := 115, dr_rank_Ammo := 60, dr_rank_Shards := 360}
        15 => dr_rank_stats{dr_rank_Level := 15, dr_rank_HP := 140, dr_rank_Damage := 30, dr_rank_CritDamage := 225, dr_rank_CritChance := 15, dr_rank_AmmoDrip := 10, dr_rank_Regen := 1, dr_rank_Reload := 130, dr_rank_Ammo := 60, dr_rank_Shards := 360}
        16 => dr_rank_stats{dr_rank_Level := 16, dr_rank_HP := 140, dr_rank_Damage := 30, dr_rank_CritDamage := 225, dr_rank_CritChance := 20, dr_rank_AmmoDrip := 10, dr_rank_Regen := 1, dr_rank_Reload := 130, dr_rank_Ammo := 60, dr_rank_Shards := 420}
        17 => dr_rank_stats{dr_rank_Level := 17, dr_rank_HP := 165, dr_rank_Damage := 30, dr_rank_CritDamage := 225, dr_rank_CritChance := 20, dr_rank_AmmoDrip := 10, dr_rank_Regen := 1, dr_rank_Reload := 130, dr_rank_Ammo := 90, dr_rank_Shards := 420}
        18 => dr_rank_stats{dr_rank_Level := 18, dr_rank_HP := 165, dr_rank_Damage := 30, dr_rank_CritDamage := 225, dr_rank_CritChance := 20, dr_rank_AmmoDrip := 10, dr_rank_Regen := 2, dr_rank_Reload := 130, dr_rank_Ammo := 90, dr_rank_Shards := 420}
        19 => dr_rank_stats{dr_rank_Level := 19, dr_rank_HP := 165, dr_rank_Damage := 30, dr_rank_CritDamage := 225, dr_rank_CritChance := 20, dr_rank_AmmoDrip := 20, dr_rank_Regen := 2, dr_rank_Reload := 130, dr_rank_Ammo := 90, dr_rank_Shards := 540}
        20 => dr_rank_stats{dr_rank_Level := 20, dr_rank_HP := 200, dr_rank_Damage := 40, dr_rank_CritDamage := 250, dr_rank_CritChance := 20, dr_rank_AmmoDrip := 20, dr_rank_Regen := 2, dr_rank_Reload := 130, dr_rank_Ammo := 90, dr_rank_Shards := 540}
        _ => dr_rank_stats{}

dr_rank_UpgradeText<public>(Level:int)<transacts>:string =
    case (dr_rank_Clamp(Level, 1, 20)):
        1 => "80 starting shards"
        2 => "+Crit chance"
        3 => "+15 health & shield"
        4 => "+30 health & shield; +Starting ammo"
        5 => "+Damage; +Crit damage; +Crit chance; Cursed Tiger unlock"
        6 => "+45 health & shield; 120 starting shards"
        7 => "+Health regen; 165 starting shards"
        8 => "+60 health & shield; 210 starting shards"
        9 => "+75 health & shield; +Crit chance"
        10 => "+Damage; +Crit damage; +Reload speed"
        11 => "+95 health & shield; 260 starting shards"
        12 => "+Ammo drip; +Starting ammo"
        13 => "+115 health & shield; 310 starting shards"
        14 => "+140 health & shield; 360 starting shards"
        15 => "+Damage; +Crit damage; +Reload speed"
        16 => "+Crit chance; 420 starting shards"
        17 => "+165 health & shield; +Starting ammo"
        18 => "+Health regen; 480 starting shards"
        19 => "+Ammo drip; 540 starting shards"
        20 => "+200 health & shield; +Damage; +Crit damage"
        _ => ""

dr_rank_Load<public>(Player:player)<transacts>:dr_rank_save =
    if (Existing := DRRankSaves[Player]):
        return Existing
    Fresh := dr_rank_save{}
    if (set DRRankSaves[Player] = Fresh) {}
    Fresh

dr_rank_Write<public>(Player:player, Data:dr_rank_save)<transacts>:void =
    if (set DRRankSaves[Player] = Data) {}

dr_rank_SavedLevel<public>(Player:player)<transacts>:int =
    Data := dr_rank_Load(Player)
    dr_rank_Clamp(Max(Data.dr_rank_Level, dr_rank_LevelForXP(Data.dr_rank_XP)), 1, 20)

dr_rank_Checkpoint<public>(Player:player)<transacts>:void =
    Data := dr_rank_Load(Player)
    Level := dr_rank_SavedLevel(Player)
    XP := Max(dr_rank_Clamp(Data.dr_rank_XP, 0, 100000000), dr_rank_Threshold(Level))
    dr_rank_Write(Player, dr_rank_save{
        dr_rank_Version := 1
        dr_rank_XP := XP
        dr_rank_Level := Level
        dr_rank_DemonKills := dr_rank_Clamp(Data.dr_rank_DemonKills, 0, 100000000)
        dr_rank_Runs := dr_rank_Clamp(Data.dr_rank_Runs, 0, 100000000)
        dr_rank_Migrated := Data.dr_rank_Migrated
    })

dr_rank_Text<public> := module:
    dr_rank_Dynamic<public><localizes>(Text:string):message = "{Text}"

dr_rank_session := class:
    Player:player
    var InRun:logic = false
    var ActiveLevel:int = 1
    var Alive:logic = false
    var ExtraHealth:float = 0.0
    var ExtraShield:float = 0.0
    var PendingShards:int = 0

dr_rank_handler := class:
    Owner:dr_rank_progression
    Kind:int

    OnTrigger(MaybeAgent:?agent):void =
        Owner.dr_rank_HandleTrigger(Kind, MaybeAgent)

dr_rank_progression<public> := class(creative_device):
    # Empty device arrays disable that hook.
    @editable dr_rank_ProgressHUD:[]hud_message_device = array{}
    @editable dr_rank_CombatHUD:[]hud_message_device = array{}
    @editable dr_rank_SupportHUD:[]hud_message_device = array{}
    @editable dr_rank_LevelUpHUD:[]hud_message_device = array{}
    @editable dr_rank_NoticeHUD:[]hud_message_device = array{}
    @editable dr_rank_RankTrackers:[]tracker_device = array{}
    @editable dr_rank_XPTrackers:[]tracker_device = array{}
    @editable dr_rank_LobbyBillboards:[]billboard_device = array{}
    @editable dr_rank_DetailsButtons:[]button_device = array{}

    # Binary granters: index I grants 2^I units. See BLUEPRINT_AND_WIRING.md.
    @editable dr_rank_StartingAmmoGranters:[]item_granter_device = array{}
    @editable dr_rank_StartingShardGranters:[]item_granter_device = array{}
    @editable dr_rank_AmmoDripGranters:[]item_granter_device = array{}

    @editable dr_rank_TigerButtons:[]button_device = array{}
    @editable dr_rank_TigerAcceptedOutputs:[]trigger_device = array{}
    @editable dr_rank_TigerDeniedOutputs:[]trigger_device = array{}
    @editable dr_rank_LevelUpOutputs:[]trigger_device = array{}

    @editable dr_rank_DemonKillInputs:[]trigger_device = array{}
    @editable dr_rank_MinibossKillInputs:[]trigger_device = array{}
    @editable dr_rank_BossKillInputs:[]trigger_device = array{}
    @editable dr_rank_BeginRunInputs:[]trigger_device = array{}
    @editable dr_rank_EndRunInputs:[]trigger_device = array{}
    @editable dr_rank_RespawnInputs:[]trigger_device = array{}
    @editable dr_rank_CheckpointInputs:[]trigger_device = array{}

    @editable dr_rank_DemonXP:int = 20
    @editable dr_rank_MinibossXP:int = 100
    @editable dr_rank_BossXP:int = 300
    @editable dr_rank_BaseHealth:float = 100.0
    @editable dr_rank_BaseShield:float = 100.0
    @editable dr_rank_ApplyVitalsAutomatically:logic = true
    @editable dr_rank_ApplyUpgradesImmediately:logic = true

    var Initialized:logic = false
    var Sessions:[]dr_rank_session = array{}
    var Difficulty:int = 1
    var TickCount:int = 0

    OnBegin<override>()<suspends>:void =
        dr_rank_Initialize()
        loop:
            Sleep(1.0)
            Tick()

    dr_rank_Initialize<public>():void =
        if (Initialized?):
            return
        set Initialized = true
        Bind(dr_rank_DemonKillInputs, 0)
        Bind(dr_rank_MinibossKillInputs, 1)
        Bind(dr_rank_BossKillInputs, 2)
        Bind(dr_rank_BeginRunInputs, 3)
        Bind(dr_rank_EndRunInputs, 4)
        Bind(dr_rank_RespawnInputs, 5)
        Bind(dr_rank_CheckpointInputs, 6)
        for (B : dr_rank_DetailsButtons):
            B.InteractedWithEvent.Subscribe(OnDetails)
        for (B : dr_rank_TigerButtons):
            B.InteractedWithEvent.Subscribe(OnTiger)
        GetPlayspace().PlayerAddedEvent().Subscribe(OnJoined)
        GetPlayspace().PlayerRemovedEvent().Subscribe(OnLeft)
        for (P : GetPlayspace().GetPlayers()):
            OnJoined(P)

    Bind(Triggers:[]trigger_device, Kind:int):void =
        for (T : Triggers):
            H := dr_rank_handler{Owner := Self, Kind := Kind}
            T.TriggeredEvent.Subscribe(H.OnTrigger)

    FindSession(Player:player)<transacts><decides>:dr_rank_session =
        var Result:?dr_rank_session = false
        for (S : Sessions, S.Player = Player):
            set Result = option{S}
        Result?

    EnsureSession(Player:player):dr_rank_session =
        if (S := FindSession[Player]):
            return S
        dr_rank_Checkpoint(Player)
        NewSession := dr_rank_session{Player := Player, ActiveLevel := dr_rank_SavedLevel(Player)}
        set Sessions += array{NewSession}
        for (T : dr_rank_RankTrackers):
            T.Assign(Player)
        for (T : dr_rank_XPTrackers):
            T.Assign(Player)
        NewSession

    OnJoined(Player:player):void =
        S := EnsureSession(Player)
        dr_rank_RefreshHUD(Player)

    OnLeft(Player:player):void =
        # Progress is saved on every change. A departing player's data may be inaccessible.
        set Sessions = for (S : Sessions, S.Player <> Player):
            S
        var AnyActive:logic = false
        for (S : Sessions):
            if (S.InRun?):
                set AnyActive = true
        if (not AnyActive?):
            set Difficulty = 1
        for (H : dr_rank_ProgressHUD):
            H.Hide(Player)
        for (H : dr_rank_CombatHUD):
            H.Hide(Player)
        for (H : dr_rank_SupportHUD):
            H.Hide(Player)
        for (H : dr_rank_LevelUpHUD):
            H.Hide(Player)
        for (H : dr_rank_NoticeHUD):
            H.Hide(Player)
        for (T : dr_rank_RankTrackers):
            T.Remove(Player)
        for (T : dr_rank_XPTrackers):
            T.Remove(Player)

    dr_rank_HandleTrigger<public>(Kind:int, MaybeAgent:?agent):void =
        if (Kind = 3):
            dr_rank_BeginAllRuns()
        else if (Kind = 4):
            dr_rank_EndAllRuns()
        else if (Kind = 6):
            if (A := MaybeAgent?, P := player[A]):
                dr_rank_SaveAndRefresh(P)
            else:
                for (P : GetPlayspace().GetPlayers()):
                    dr_rank_SaveAndRefresh(P)
        else if (A := MaybeAgent?, P := player[A]):
            if (Kind >= 0, Kind <= 2):
                dr_rank_RecordKill(P, Kind)
            else if (Kind = 5):
                dr_rank_OnRespawn(P)

    # --- Persistence and XP ---------------------------------------------------

    dr_rank_SaveAndRefresh<public>(Player:player):void =
        S := EnsureSession(Player)
        dr_rank_Checkpoint(Player)
        dr_rank_RefreshHUD(Player)

    # One-time migration. Pass the legacy saved rank; preserve the higher rank.
    dr_rank_ImportLegacyRank<public>(Player:player, LegacyLevel:int):logic =
        S := EnsureSession(Player)
        Old := dr_rank_Load(Player)
        if (Old.dr_rank_Migrated?):
            return false
        Level := Max(dr_rank_SavedLevel(Player), dr_rank_Clamp(LegacyLevel, 1, 20))
        XP := Max(dr_rank_Clamp(Old.dr_rank_XP, 0, 100000000), dr_rank_Threshold(Level))
        dr_rank_Write(Player, dr_rank_save{
            dr_rank_Version := 1
            dr_rank_XP := XP
            dr_rank_Level := Level
            dr_rank_DemonKills := Old.dr_rank_DemonKills
            dr_rank_Runs := Old.dr_rank_Runs
            dr_rank_Migrated := true
        })
        UpdateActiveLevel(S)
        dr_rank_RefreshHUD(Player)
        true

    dr_rank_AddXP<public>(Player:player, Amount:int):int =
        S := EnsureSession(Player)
        Old := dr_rank_Load(Player)
        OldLevel := dr_rank_SavedLevel(Player)
        if (Amount <= 0):
            return OldLevel
        BaseXP := Max(dr_rank_Clamp(Old.dr_rank_XP, 0, 100000000), dr_rank_Threshold(OldLevel))
        NewXP := dr_rank_Add(BaseXP, Amount)
        NewLevel := Max(OldLevel, dr_rank_LevelForXP(NewXP))
        dr_rank_Write(Player, dr_rank_save{
            dr_rank_Version := 1
            dr_rank_XP := NewXP
            dr_rank_Level := NewLevel
            dr_rank_DemonKills := Old.dr_rank_DemonKills
            dr_rank_Runs := Old.dr_rank_Runs
            dr_rank_Migrated := Old.dr_rank_Migrated
        })
        if (NewLevel > OldLevel):
            UpdateActiveLevel(S)
            Upgrade := dr_rank_UpgradeText(NewLevel)
            Notify(dr_rank_LevelUpHUD, Player, "HUNTER RANK {NewLevel}/20 | {Upgrade}", 5.0)
            for (T : dr_rank_LevelUpOutputs):
                T.Trigger(Player)
        dr_rank_RefreshHUD(Player)
        NewLevel

    # Kind: 0 = demon, 1 = miniboss, 2 = boss. Call once per confirmed demon kill.
    dr_rank_RecordKill<public>(Player:player, Kind:int):void =
        if (S := FindSession[Player], S.InRun?, Kind >= 0, Kind <= 2):
            var Reward:int = dr_rank_DemonXP
            if (Kind = 1):
                set Reward = dr_rank_MinibossXP
            else if (Kind = 2):
                set Reward = dr_rank_BossXP
            Old := dr_rank_Load(Player)
            dr_rank_Write(Player, dr_rank_save{
                dr_rank_Version := 1
                dr_rank_XP := Old.dr_rank_XP
                dr_rank_Level := Old.dr_rank_Level
                dr_rank_DemonKills := dr_rank_Add(Old.dr_rank_DemonKills, 1)
                dr_rank_Runs := Old.dr_rank_Runs
                dr_rank_Migrated := Old.dr_rank_Migrated
            })
            Stats := dr_rank_GetActiveStats(Player)
            if (Stats.dr_rank_AmmoDrip > 0, dr_rank_AmmoDripGranters.Length > 0):
                if (GetRandomInt(1, 100) <= Stats.dr_rank_AmmoDrip):
                    Index := GetRandomInt(0, dr_rank_AmmoDripGranters.Length - 1)
                    if (G := dr_rank_AmmoDripGranters[Index]):
                        G.GrantItem(Player)
            dr_rank_AddXP(Player, dr_rank_Clamp(Reward, 0, 100000000))

    # --- Run lifecycle --------------------------------------------------------

    dr_rank_GetActiveStats<public>(Player:player)<transacts>:dr_rank_stats =
        if (S := FindSession[Player], S.InRun?):
            return dr_rank_GetStats(S.ActiveLevel)
        dr_rank_GetStats(dr_rank_SavedLevel(Player))

    UpdateActiveLevel(S:dr_rank_session):void =
        if (not S.InRun? or dr_rank_ApplyUpgradesImmediately?):
            NewLevel := dr_rank_SavedLevel(S.Player)
            if (NewLevel <> S.ActiveLevel):
                set S.ActiveLevel = NewLevel
                if (S.InRun?):
                    ApplyVitals(S, false)

    GrantBinary(Granters:[]item_granter_device, Player:player, Amount:int):void =
        var Remaining:int = Max(0, Amount)
        for (G : Granters):
            if (Remaining > 0):
                if (Mod[Remaining, 2] = 1):
                    G.GrantItem(Player)
                set Remaining = Quotient[Remaining, 2] or 0

    # Returns starting shards only on the first successful call for this run.
    # Wallet integration: leave shard granters empty and drain the pending queue.
    dr_rank_BeginRun<public>(Player:player):int =
        S := EnsureSession(Player)
        if (S.InRun?):
            return 0
        dr_rank_Checkpoint(Player)
        Old := dr_rank_Load(Player)
        dr_rank_Write(Player, dr_rank_save{
            dr_rank_Version := 1
            dr_rank_XP := Old.dr_rank_XP
            dr_rank_Level := Old.dr_rank_Level
            dr_rank_DemonKills := Old.dr_rank_DemonKills
            dr_rank_Runs := dr_rank_Add(Old.dr_rank_Runs, 1)
            dr_rank_Migrated := Old.dr_rank_Migrated
        })
        set S.InRun = true
        set S.ActiveLevel = dr_rank_SavedLevel(Player)
        set S.Alive = false
        Stats := dr_rank_GetStats(S.ActiveLevel)
        ApplyVitals(S, true)
        GrantBinary(dr_rank_StartingAmmoGranters, Player, Stats.dr_rank_Ammo)
        if (dr_rank_StartingShardGranters.Length > 0):
            GrantBinary(dr_rank_StartingShardGranters, Player, Stats.dr_rank_Shards)
        else:
            set S.PendingShards = Stats.dr_rank_Shards
        dr_rank_RefreshHUD(Player)
        Stats.dr_rank_Shards

    # Drain once into an external Monster Parts wallet.
    dr_rank_TakePendingShards<public>(Player:player):int =
        if (S := FindSession[Player]):
            Amount := S.PendingShards
            set S.PendingShards = 0
            return Amount
        0

    dr_rank_BeginAllRuns<public>():void =
        var AnyActive:logic = false
        for (S : Sessions):
            if (S.InRun?):
                set AnyActive = true
        if (not AnyActive?):
            set Difficulty = 1
        for (P : GetPlayspace().GetPlayers()):
            dr_rank_BeginRun(P)

    dr_rank_EndRun<public>(Player:player):void =
        if (S := FindSession[Player], S.InRun?):
            set S.InRun = false
            set S.PendingShards = 0
            set S.ActiveLevel = dr_rank_SavedLevel(Player)
            set S.Alive = false
            dr_rank_Checkpoint(Player)
            if (dr_rank_ApplyVitalsAutomatically?, C := Player.GetFortCharacter[], C.IsActive[], C.GetHealth() > 0.0):
                MaxH := Max(1.0, dr_rank_BaseHealth + S.ExtraHealth)
                MaxS := Max(0.0, dr_rank_BaseShield + S.ExtraShield)
                H := C.GetHealth()
                Sh := C.GetShield()
                C.SetMaxHealth(MaxH)
                C.SetMaxShield(MaxS)
                C.SetHealth(Min(H, MaxH))
                C.SetShield(Min(Sh, MaxS))
            dr_rank_RefreshHUD(Player)
        var AnyActive:logic = false
        for (Other : Sessions):
            if (Other.InRun?):
                set AnyActive = true
        if (not AnyActive?):
            set Difficulty = 1

    dr_rank_EndAllRuns<public>():void =
        for (S : Sessions):
            dr_rank_EndRun(S.Player)
        set Difficulty = 1

    dr_rank_OnRespawn<public>(Player:player):void =
        if (S := FindSession[Player], S.InRun?):
            ApplyVitals(S, true)

    # Combine perk bonuses here instead of letting another device overwrite maxima.
    dr_rank_SetExternalBonuses<public>(Player:player, HealthBonus:float, ShieldBonus:float):void =
        S := EnsureSession(Player)
        set S.ExtraHealth = Max(0.0, HealthBonus)
        set S.ExtraShield = Max(0.0, ShieldBonus)
        if (S.InRun?):
            ApplyVitals(S, false)

    ApplyVitals(S:dr_rank_session, Full:logic):void =
        if (dr_rank_ApplyVitalsAutomatically?, C := S.Player.GetFortCharacter[], C.IsActive[], C.GetHealth() > 0.0):
            Stats := dr_rank_GetStats(S.ActiveLevel)
            OldH := C.GetHealth()
            OldS := C.GetShield()
            OldMaxH := C.GetMaxHealth()
            OldMaxS := C.GetMaxShield()
            MaxH := Max(1.0, dr_rank_BaseHealth + 1.0 * Stats.dr_rank_HP + S.ExtraHealth)
            MaxS := Max(0.0, dr_rank_BaseShield + 1.0 * Stats.dr_rank_HP + S.ExtraShield)
            C.SetMaxHealth(MaxH)
            C.SetMaxShield(MaxS)
            if (Full?):
                C.SetHealth(MaxH)
                C.SetShield(MaxS)
            else:
                C.SetHealth(Min(MaxH, OldH + Max(0.0, MaxH - OldMaxH)))
                C.SetShield(Min(MaxS, Max(0.0, OldS + Max(0.0, MaxS - OldMaxS))))
            set S.Alive = true

    Tick():void =
        set TickCount += 1
        for (S : Sessions):
            if (S.InRun?):
                if (C := S.Player.GetFortCharacter[], C.IsActive[], C.GetHealth() > 0.0):
                    if (not S.Alive?):
                        ApplyVitals(S, true)
                    else:
                        Stats := dr_rank_GetStats(S.ActiveLevel)
                        if (Stats.dr_rank_Regen > 0):
                            C.SetHealth(Min(C.GetMaxHealth(), C.GetHealth() + 1.0 * Stats.dr_rank_Regen))
                else:
                    set S.Alive = false
        if (Mod[TickCount, 5] = 0):
            for (S : Sessions):
                dr_rank_RefreshHUD(S.Player)

    # --- Combat integration ---------------------------------------------------

    # Apply once to each original hit in a custom damage pipeline.
    dr_rank_ComputeHitDamage<public>(Player:player, BaseDamage:float):float =
        if (BaseDamage <= 0.0):
            return 0.0
        Stats := dr_rank_GetActiveStats(Player)
        Damage := BaseDamage * (1.0 + 0.01 * Stats.dr_rank_Damage)
        if (Stats.dr_rank_CritChance > 0):
            if (GetRandomInt(1, 100) <= Stats.dr_rank_CritChance):
                return Damage * (0.01 * Stats.dr_rank_CritDamage)
        Damage

    dr_rank_GetReloadDuration<public>(Player:player, BaseSeconds:float)<transacts>:float =
        if (BaseSeconds <= 0.0):
            return 0.0
        Stats := dr_rank_GetActiveStats(Player)
        BaseSeconds * 100.0 / (1.0 * Stats.dr_rank_Reload)

    # --- Cursed Tiger Statue --------------------------------------------------

    dr_rank_IsTigerUnlocked<public>(Player:player)<transacts><decides>:void =
        dr_rank_SavedLevel(Player) >= 5

    dr_rank_CanUseTiger<public>(Player:player, Squad:[]player)<transacts><decides>:void =
        Squad.Length > 0
        dr_rank_IsTigerUnlocked[Player]
        var Found:logic = false
        var Allowed:logic = true
        for (Member : Squad):
            if (dr_rank_IsTigerUnlocked[Member]):
                if (Member = Player):
                    set Found = true
            else:
                set Allowed = false
        Allowed?
        Found?

    dr_rank_GetDifficulty<public>()<transacts>:int = Difficulty

    dr_rank_TryTiger<public>(Player:player):logic =
        Squad := GetPlayspace().GetPlayers()
        var AllInRun:logic = true
        for (P : Squad):
            if (S := FindSession[P], S.InRun?):
                true
            else:
                set AllInRun = false
        if (AllInRun?, Difficulty < 5, dr_rank_CanUseTiger[Player, Squad]):
            set Difficulty += 1
            for (T : dr_rank_TigerAcceptedOutputs):
                T.Trigger(Player)
            Notify(dr_rank_NoticeHUD, Player, "Cursed Tiger Statue | Difficulty {Difficulty}/5", 4.0)
            return true
        if (Difficulty >= 5):
            Notify(dr_rank_NoticeHUD, Player, "Cursed Tiger Statue | Maximum difficulty reached.", 4.0)
        else if (dr_rank_CanUseTiger[Player, Squad]):
            Notify(dr_rank_NoticeHUD, Player, "Cursed Tiger Statue | Every hunter must be in an active run.", 4.0)
        else:
            Notify(dr_rank_NoticeHUD, Player, "Cursed Tiger Statue locked | Every hunter needs rank 5 or higher.", 4.0)
        for (T : dr_rank_TigerDeniedOutputs):
            T.Trigger(Player)
        false

    OnTiger(Agent:agent):void =
        if (P := player[Agent]):
            dr_rank_TryTiger(P)

    # --- HUD ------------------------------------------------------------------

    Notify(HUDs:[]hud_message_device, Player:player, Text:string, Seconds:float):void =
        for (H : HUDs):
            H.Show(dr_rank_Text.dr_rank_Dynamic(Text), ?Players := array{Player}, ?Duration := Seconds)

    dr_rank_RefreshHUD<public>(Player:player):void =
        Data := dr_rank_Load(Player)
        Level := dr_rank_SavedLevel(Player)
        Stats := dr_rank_GetActiveStats(Player)
        var Progress:string = "HUNTER RANK {Level}/20 | MAX RANK"
        var Percent:int = 100
        if (Level < 20):
            Current := dr_rank_Threshold(Level)
            Next := dr_rank_Threshold(Level + 1)
            Earned := dr_rank_Clamp(Data.dr_rank_XP - Current, 0, Next - Current)
            Needed := Next - Current
            set Percent = Quotient[Earned * 100, Needed] or 0
            set Progress = "HUNTER RANK {Level}/20 | XP {Earned}/{Needed}"
        if (Stats.dr_rank_Level <> Level):
            Active := Stats.dr_rank_Level
            set Progress += " | Active rank {Active}; upgrade next run"
        Notify(dr_rank_ProgressHUD, Player, Progress, 0.0)
        MaxH := dr_rank_BaseHealth + 1.0 * Stats.dr_rank_HP
        MaxS := dr_rank_BaseShield + 1.0 * Stats.dr_rank_HP
        HP := Floor[MaxH] or 100
        Shield := Floor[MaxS] or 100
        DMG := Stats.dr_rank_Damage
        CC := Stats.dr_rank_CritChance
        CD := Stats.dr_rank_CritDamage
        Combat := "Health {HP} | Shield {Shield} | Damage +{DMG}% | Crit {CC}% | Crit damage {CD}%"
        Notify(dr_rank_CombatHUD, Player, Combat, 0.0)
        Drip := Stats.dr_rank_AmmoDrip
        Regen := Stats.dr_rank_Regen
        Reload := Stats.dr_rank_Reload
        Ammo := Stats.dr_rank_Ammo
        Shards := Stats.dr_rank_Shards
        Support := "Ammo drip {Drip}% | Regen {Regen}/s | Reload {Reload}% | Start ammo {Ammo} | Start shards {Shards}"
        Notify(dr_rank_SupportHUD, Player, Support, 0.0)
        for (T : dr_rank_RankTrackers):
            T.SetValue(Level, Player)
        for (T : dr_rank_XPTrackers):
            T.SetValue(Percent, Player)

    OnDetails(Agent:agent):void =
        if (P := player[Agent]):
            dr_rank_ShowDetails(P)

    dr_rank_ShowDetails<public>(Player:player):void =
        S := EnsureSession(Player)
        dr_rank_RefreshHUD(Player)
        Level := dr_rank_SavedLevel(Player)
        Data := dr_rank_Load(Player)
        XP := Data.dr_rank_XP
        Kills := Data.dr_rank_DemonKills
        var NextText:string = "Maximum rank reached"
        if (Level < 20):
            Next := Level + 1
            Upgrade := dr_rank_UpgradeText(Next)
            set NextText = "Rank {Next}: {Upgrade}"
        Notify(dr_rank_NoticeHUD, Player, NextText, 6.0)
        var Tiger:string = "Locked until rank 5"
        if (dr_rank_IsTigerUnlocked[Player]):
            set Tiger = "Unlocked (all hunters must be rank 5+)"
        for (B : dr_rank_LobbyBillboards):
            B.SetText(dr_rank_Text.dr_rank_Dynamic("Hunter rank {Level}/20 | Lifetime XP {XP} | Demon kills {Kills}\n{NextText}\nCursed Tiger Statue: {Tiger}"))

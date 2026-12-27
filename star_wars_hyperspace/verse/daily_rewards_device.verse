using { /Fortnite.com/Devices }
using { /Verse.org/Simulation }

# Dedicated walk-in Daily Rewards Treasure Alcove on the freighter.
daily_rewards_device<public> := class(creative_device):
    @editable Combat:sw_combat_engine = sw_combat_engine{}
    @editable ClaimZone:mutator_zone_device = mutator_zone_device{}
    @editable RewardVFX:vfx_spawner_device = vfx_spawner_device{}
    @editable RewardAudio:audio_player_device = audio_player_device{}
    @editable StatusBillboard:billboard_device = billboard_device{}
    @editable TreasureDrop:item_spawner_device = item_spawner_device{}

    OnBegin<override>()<suspends>:void =
        ClaimZone.AgentEntersEvent.Subscribe(OnEnter)
        StatusBillboard.SetText(SWText.Dynamic("Daily Rewards Treasure Alcove - walk in once per UTC day"))
        TreasureDrop.SetEnableRespawnTimer(false)

    OnEnter<public>(Agent:agent):void =
        if (P := player[Agent]):
            R := Combat.EnsureRunner(P)
            if (not R.Active?):
                Claim(P)

    Claim<public>(P:player):void =
        Day := SWDay()
        if (Day <= 0):
            Combat.Notify(P, "Daily reward clock unavailable. Try again shortly.")
            return
        Save := SWLoad(P)
        if (Save.LastDailyDay >= Day):
            Combat.Notify(P, "Daily reward already claimed. Streak: {Save.DailyStreak} day(s). Come back tomorrow (UTC).")
            return
        var Streak:int = 1
        if (Save.LastDailyDay = Day - 1, Save.DailyStreak > 0):
            set Streak = Save.DailyStreak + 1
        Beskar := Min(120, 50 + 10 * (Streak - 1))
        var Holo:int = 1
        var Tokens:int = Save.ReviveTokens
        if (SWMod(Streak, 7) = 0):
            set Holo = 3
            set Tokens += 1
        Updated := sw_player_save{
            BeskarCredits := Save.BeskarCredits + Beskar
            Holocrons := Save.Holocrons + Holo
            ReviveTokens := Tokens
            DailyStreak := Streak
            BestDailyStreak := Max(Save.BestDailyStreak, Streak)
            LastDailyDay := Day
            MakeSWPlayerSave<constructor>(Save)
        }
        if (SWSave(P, Updated)?):
            RewardVFX.Restart()
            RewardAudio.Play()
            TreasureDrop.Enable()
            TreasureDrop.SpawnItem()
            Combat.Notify(P, "Daily Rewards Treasure Alcove: +{Beskar} Beskar Credits, +{Holo} Holocron(s). Streak: {Streak} day(s).")
        else:
            Combat.Notify(P, "Daily reward could not be saved. Leave and re-enter to try again.")

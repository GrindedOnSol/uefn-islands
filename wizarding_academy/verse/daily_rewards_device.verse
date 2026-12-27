using { /Fortnite.com/Devices }
using { /Verse.org/Simulation }

# Walk-in Daily Rewards Treasure Alcove in the Grand Hall.
# One claim per UTC day: 50 Arcane Shards, +10 per consecutive day, up to 120.
# A missed day resets the streak to 1. Claims persist in AcademySaves.
DailyRewardText<public> := module:
    Label<public><localizes>:message = "Daily Rewards Treasure Alcove - walk in once per day"
    Dynamic<public><localizes>(Text:string):message = "{Text}"

daily_rewards_device<public> := class(creative_device):

    @editable ClaimZone:mutator_zone_device = mutator_zone_device{}
    @editable RewardVFX:vfx_spawner_device = vfx_spawner_device{}
    @editable RewardAudio:audio_player_device = audio_player_device{}
    @editable StatusBillboard:billboard_device = billboard_device{}
    @editable RewardHUD:hud_message_device = hud_message_device{}
    @editable Manager:wizarding_roguelike_manager = wizarding_roguelike_manager{}

    OnBegin<override>()<suspends>:void =
        ClaimZone.AgentEntersEvent.Subscribe(OnPlayerEnteredAlcove)
        StatusBillboard.SetText(DailyRewardText.Label)

    OnPlayerEnteredAlcove(Agent:agent):void =
        if (Player := player[Agent], Manager.IsInHub[Player]):
            var DayIdx:int = 0
            if (D := Quotient[Floor[GetSecondsSinceEpoch()], 86400]):
                set DayIdx = D
            Streak := TryClaimDaily(Player, DayIdx)
            if (Streak > 0):
                Reward := DailyRewardForStreak(Streak)
                RewardVFX.Enable()
                RewardAudio.Play()
                RewardHUD.Show(Player, DailyRewardText.Dynamic("Daily Reward: +{Reward} Arcane Shards (saved). Streak: {Streak} days."), ?DisplayTime := 6.0)
            else:
                Saved := GetOrInitSave(Player)
                RewardHUD.Show(Player, DailyRewardText.Dynamic("Daily Reward already claimed today. Streak: {Saved.DailyStreak} days. Come back after 00:00 UTC."), ?DisplayTime := 5.0)

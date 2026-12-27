using { /Fortnite.com/Devices }
using { /Verse.org/Simulation }
using { /UnrealEngine.com/Temporary/Diagnostics }

# =============================================================================
# daily_rewards_device.verse
# Walk-in Daily Rewards Treasure Alcove in the Sanctum Hub.
#
# Players walk into the alcove zone. Once per UTC day they receive Spirit Shards:
#   50 on streak day 1, +10 per consecutive day, capped at 120.
# Claim day and streak are saved in player_persistence.verse
# (DailyLastClaimDay, DailyStreak).
#
# Clock: GetSecondsSinceEpoch() returns Unix UTC seconds (Epic Verse API,
# /Verse.org/Verse, also available through /Verse.org/Simulation).
# Day index = Floor[GetSecondsSinceEpoch()] / 86400.
# =============================================================================

daily_rewards_device<public> := class(creative_device):

    # Walk-in volume covering the treasure alcove floor.
    @editable ClaimZone:mutator_zone_device = mutator_zone_device{}
    @editable RewardVFX:vfx_spawner_device = vfx_spawner_device{}
    @editable RewardAudio:audio_player_device = audio_player_device{}
    @editable StatusBillboard:billboard_device = billboard_device{}
    @editable RewardHUD:hud_message_device = hud_message_device{}
    # Run manager, so booth labels can refresh after shards are granted.
    @editable Manager:elemental_roguelike_manager = elemental_roguelike_manager{}

    OnBegin<override>()<suspends>:void =
        ClaimZone.AgentEntersEvent.Subscribe(OnPlayerEnteredAlcove)
        StatusBillboard.SetText(DailyText.AlcoveLabel)
        Print("Daily Rewards Treasure Alcove ready.")

    OnPlayerEnteredAlcove(Agent:agent):void =
        if (Player := player[Agent]):
            TryGrantDaily(Player)

    CurrentDayIndex():int =
        if (DayIdx := Quotient[Floor[GetSecondsSinceEpoch()], 86400]):
            return DayIdx
        0

    TryGrantDaily(Player:player):void =
        DayIdx := CurrentDayIndex()
        Streak := TryClaimDaily(Player, DayIdx)
        if (Streak > 0):
            Reward := DailyRewardForStreak(Streak)
            AddSpiritShards(Player, Reward)
            RewardVFX.Enable()
            RewardAudio.Play()
            RewardHUD.Show(Player, DailyText.Granted(Reward, Streak), ?DisplayTime := 6.0)
            Manager.RefreshBoothLabelsFor(Player)
            Print("Daily Reward granted: {Reward} Spirit Shards, streak {Streak}.")
        else:
            SavedStreak := GetDailyStreak(Player)
            RewardHUD.Show(Player, DailyText.AlreadyClaimed(SavedStreak), ?DisplayTime := 5.0)

DailyText<public> := module:
    AlcoveLabel<public><localizes>:message = "Daily Rewards Treasure Alcove - walk in once per day"
    Granted<public><localizes>(Reward:int, Streak:int):message = "Daily Reward: +{Reward} Spirit Shards (saved). Streak: {Streak} days."
    AlreadyClaimed<public><localizes>(Streak:int):message = "Daily Reward already claimed today. Streak: {Streak} days. Come back tomorrow."

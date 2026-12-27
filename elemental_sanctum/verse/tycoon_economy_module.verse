using { /Fortnite.com/Devices }
using { /Verse.org/Simulation }
using { /UnrealEngine.com/Temporary/Diagnostics }

# =============================================================================
# tycoon_economy_module.verse
# OPTIONAL secondary module. The locked first island is the Four-Element
# Roguelike; this is kept only in case a later island is a tycoon.
#
# Progression tycoon economy: cash generators (droppers) feed collectors,
# players buy generators, and a rebirth resets cash and generators in exchange
# for a permanent income multiplier.
#
# Persistence uses its own weak_map. An island may have at most four
# persistent weak_map(player, ...) variables (Epic: Using Persistable Data).
# Do not put this module and player_persistence.verse in the same island
# unless the total stays within that limit.
#
# NOT COMPILED YET - compile in UEFN before use.
# =============================================================================

tycoon_save_data<public> := class<final><persistable>:
    Version<public>:int = 1
    Cash<public>:int = 0
    GeneratorsOwned<public>:int = 1
    CollectorLevel<public>:int = 0
    Rebirths<public>:int = 0
    LifetimeCash<public>:int = 0

var SavedTycoonPlayers<public>:weak_map(player, tycoon_save_data) = map{}

MakeTycoonSave<constructor>(Src:tycoon_save_data)<transacts> := tycoon_save_data:
    Version := Src.Version
    Cash := Src.Cash
    GeneratorsOwned := Src.GeneratorsOwned
    CollectorLevel := Src.CollectorLevel
    Rebirths := Src.Rebirths
    LifetimeCash := Src.LifetimeCash

tycoon_economy_module<public> := class(creative_device):

    # TODO: wire purchase buttons / capture areas for generators, collector, rebirth.
    @editable BuyGeneratorButton:button_device = button_device{}
    @editable UpgradeCollectorButton:button_device = button_device{}
    @editable RebirthButton:button_device = button_device{}

    BaseDropValue:int = 5
    DropIntervalSeconds:float = 2.0
    GeneratorBaseCost:int = 50
    CollectorBaseCost:int = 200
    RebirthCashRequirement:int = 100000
    RebirthMultiplierPerLevel:float = 0.5

    OnBegin<override>()<suspends>:void =
        for (Player : GetPlayspace().GetPlayers()):
            InitTycoon(Player)
        GetPlayspace().PlayerAddedEvent().Subscribe(InitTycoon)
        BuyGeneratorButton.InteractedWithEvent.Subscribe(OnBuyGenerator)
        UpgradeCollectorButton.InteractedWithEvent.Subscribe(OnUpgradeCollector)
        RebirthButton.InteractedWithEvent.Subscribe(OnRebirth)
        loop:
            Sleep(DropIntervalSeconds)
            for (Player : GetPlayspace().GetPlayers()):
                CollectDrop(Player)

    InitTycoon(Player:player):void =
        if (not SavedTycoonPlayers[Player]):
            if (set SavedTycoonPlayers[Player] = tycoon_save_data{}) {}

    GetTycoon(Player:player)<transacts>:tycoon_save_data =
        if (Existing := SavedTycoonPlayers[Player]):
            return Existing
        tycoon_save_data{}

    IncomeMultiplier(Save:tycoon_save_data)<transacts>:float =
        1.0 + RebirthMultiplierPerLevel * Save.Rebirths

    # One drop cycle: each generator produces BaseDropValue, boosted by the
    # collector level (+10% per level) and rebirths.
    CollectDrop(Player:player):void =
        Save := GetTycoon(Player)
        CollectorBoost := 1.0 + 0.1 * Save.CollectorLevel
        Raw := BaseDropValue * Save.GeneratorsOwned
        # TODO: if the float-to-int conversion below does not compile, replace
        # with the conversion helper the UEFN compiler suggests.
        var Gained:int = 0
        if (Floored := Floor[Raw * CollectorBoost * IncomeMultiplier(Save)]):
            set Gained = Floored
        if (Gained > 0):
            if (set SavedTycoonPlayers[Player] = tycoon_save_data{Version := Save.Version, Cash := Save.Cash + Gained, GeneratorsOwned := Save.GeneratorsOwned, CollectorLevel := Save.CollectorLevel, Rebirths := Save.Rebirths, LifetimeCash := Save.LifetimeCash + Gained}) {}

    GeneratorCost(Save:tycoon_save_data)<transacts>:int =
        # Cost grows 15% per generator owned. Placeholder curve; tune in playtest.
        var Cost:float = GeneratorBaseCost * 1.0
        for (I := 1..Save.GeneratorsOwned):
            set Cost = Cost * 1.15
        if (Floored := Floor[Cost]):
            return Floored
        GeneratorBaseCost

    OnBuyGenerator(Agent:agent):void =
        if (Player := player[Agent]):
            Save := GetTycoon(Player)
            Cost := GeneratorCost(Save)
            if (Save.Cash >= Cost):
                if (set SavedTycoonPlayers[Player] = tycoon_save_data{Version := Save.Version, Cash := Save.Cash - Cost, GeneratorsOwned := Save.GeneratorsOwned + 1, CollectorLevel := Save.CollectorLevel, Rebirths := Save.Rebirths, LifetimeCash := Save.LifetimeCash}) {}

    OnUpgradeCollector(Agent:agent):void =
        if (Player := player[Agent]):
            Save := GetTycoon(Player)
            Cost := CollectorBaseCost * (Save.CollectorLevel + 1)
            if (Save.Cash >= Cost):
                if (set SavedTycoonPlayers[Player] = tycoon_save_data{Version := Save.Version, Cash := Save.Cash - Cost, GeneratorsOwned := Save.GeneratorsOwned, CollectorLevel := Save.CollectorLevel + 1, Rebirths := Save.Rebirths, LifetimeCash := Save.LifetimeCash}) {}

    OnRebirth(Agent:agent):void =
        if (Player := player[Agent]):
            Save := GetTycoon(Player)
            if (Save.Cash >= RebirthCashRequirement):
                if (set SavedTycoonPlayers[Player] = tycoon_save_data{Version := Save.Version, Cash := 0, GeneratorsOwned := 1, CollectorLevel := 0, Rebirths := Save.Rebirths + 1, LifetimeCash := Save.LifetimeCash}) {}

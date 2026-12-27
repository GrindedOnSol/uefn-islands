using { /Fortnite.com/Devices }
using { /Verse.org/Simulation }

# Disabled Release 2 shop stub: no Marketplace or texture dependencies.
in_island_shop<public> := class(creative_device):
    @editable ShopEnabled:logic = false

    OwnsShardBoost<public>(Player:player)<suspends>:logic =
        false

    UseOrPromptSuperRevive<public>(Player:player)<suspends>:void =
        Print("In-island shop disabled for Release 2.")

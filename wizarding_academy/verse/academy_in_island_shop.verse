using { /Fortnite.com/Devices }
using { /Verse.org/Simulation }

# Default launch shop: disabled, with no Marketplace or texture dependencies.
# The optional paid shop is stored separately in optional_shop/.
academy_in_island_shop<public> := class(creative_device):

    @editable ShopEnabled:logic = false
    @editable OpenShopButton:button_device = button_device{}

    OnBegin<override>()<suspends>:void =
        OpenShopButton.Disable()

    IsShopActive<public>(Player:player)<decides><transacts>:void =
        ShopEnabled?
        1 = 0

    OwnsShardBoost<public>(Player:player)<decides><transacts>:void =
        IsShopActive[Player]

    OwnsEnchantedBroom<public>(Player:player)<decides><transacts>:void =
        IsShopActive[Player]

    OwnsArmoryPass<public>(Player:player)<decides><transacts>:void =
        IsShopActive[Player]

    GrantArmoryWand<public>(Player:player, HouseID:int)<decides>:void =
        IsShopActive[Player]

    GrantImprovedLoot<public>(Player:player):void = {}

    GetCachedSuperReviveCount<public>(Player:player)<transacts>:int = 0

    TryUseSuperRevive<public>(Player:player)<suspends>:void = {}

    ShowStorefront<public>(Player:player)<suspends>:void = {}

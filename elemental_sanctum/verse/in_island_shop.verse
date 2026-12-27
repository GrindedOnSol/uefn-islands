using { /Fortnite.com/Devices }
using { /Verse.org/Simulation }
using { /UnrealEngine.com/Temporary/Diagnostics }

# =============================================================================
# in_island_shop.verse  (disabled Release 2 stub)
#
# The paid V-Bucks shop is NOT part of the default gameplay bundle. This stub
# keeps the class name and the <public> API that elemental_roguelike_manager
# calls, but has no Marketplace dependency and no texture references, so it
# compiles before any shop icons are imported (avoids error 3506
# "unknown identifier Textures.Shop.*").
#
# The fixed paid shop lives in uefn_vbucks_shops_pack.zip under
# elemental_sanctum/in_island_shop.verse. Swap it in only after the five icons
# are imported into Content/Textures/Shop/ (see SHOP_UEFN6_FIXES.md in the pack).
# =============================================================================

in_island_shop<public> := class(creative_device):

    @editable OpenShopButton:button_device = button_device{}
    @editable UseReviveButton:button_device = button_device{}
    @editable Manager:elemental_roguelike_manager = elemental_roguelike_manager{}
    @editable ShopEnabled:logic = false
    @editable GaleBootsModulator:movement_modulator_device = movement_modulator_device{}
    @editable ArmoryPassGranter:item_granter_device = item_granter_device{}

    OnBegin<override>()<suspends>:void =
        OpenShopButton.Disable()
        UseReviveButton.Disable()

    ShowStorefront<public>(Player:player)<suspends>:void = {}

    PromptBuyRevive<public>(Player:player)<suspends>:void = {}

    HasEntitlement<public>(Player:player)<suspends>:logic =
        false

    # <decides> so the manager's `if (Shop.OwnsShardBoost(Player)?)` is a valid failure context.
    OwnsShardBoost<public>(Player:player)<decides><transacts>:void =
        ShopEnabled?
        false?

    OwnsGaleBoots<public>(Player:player)<suspends>:logic =
        false

    OwnsArmoryPass<public>(Player:player)<suspends>:logic =
        false

    GetSuperReviveCount<public>(Player:player)<suspends>:int =
        0

    HasSuperRevive<public>(Player:player)<suspends>:logic =
        false

    UseOrPromptSuperRevive<public>(Player:player)<suspends>:void =
        Print("In-island shop disabled for Release 2.")

    TryUseSelfRevive<public>(Player:player)<suspends>:void = {}

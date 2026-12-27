using { /Fortnite.com/Devices }
using { /Verse.org/Simulation }

# Cross-discipline combo registry. wizarding_roguelike_manager applies every
# combat effect listed here to actual players and enemies.

combo_id<public> := enum{
    FirestormSpiral
    CursedFlame
    MoltenElixir
    UmbralComet
    AstralWard
    WitheringBrew
}

combo_def<public> := struct:
    ID:combo_id
    Name:string
    Summary:string
    PrefixA:string
    PrefixB:string

ComboText<public> := module:
    ComboUnlocked<public><localizes>(Name:string, Summary:string):message = "COMBO UNLOCKED: {Name} - {Summary}"

spell_synergy_controller<public> := class(creative_device):

    @editable ComboHUD:hud_message_device = hud_message_device{}
    @editable ComboAudio:audio_player_device = audio_player_device{}
    # Optional 6 VFX spawners matching combo_id order (0..5).
    @editable ComboVFX:[]vfx_spawner_device = array{}

    var ActiveCombos:[player][]combo_id = map{}

    Combos:[]combo_def = array{
        combo_def{ID := combo_id.FirestormSpiral, Name := "Firestorm Spiral", Summary := "+15% damage; eliminations burst for 40 damage in 4 m", PrefixA := "P", PrefixB := "S"}
        combo_def{ID := combo_id.CursedFlame, Name := "Cursed Flame", Summary := "+10% damage vs burning or cursed foes; burning deaths spread burn 5 m", PrefixA := "P", PrefixB := "H"}
        combo_def{ID := combo_id.MoltenElixir, Name := "Molten Elixir", Summary := "+25 max shield; attackers within 3 m take 15 fire damage", PrefixA := "P", PrefixB := "R"}
        combo_def{ID := combo_id.UmbralComet, Name := "Umbral Comet", Summary := "+20 max shield; dash or reload marks your next target for +12% party damage", PrefixA := "S", PrefixB := "H"}
        combo_def{ID := combo_id.AstralWard, Name := "Astral Ward", Summary := "+20 max HP; room-entry rune circle restores shield for 20 s", PrefixA := "S", PrefixB := "R"}
        combo_def{ID := combo_id.WitheringBrew, Name := "Withering Brew", Summary := "+20 max shield; cursed deaths leave a healing, slowing brew cloud", PrefixA := "H", PrefixB := "R"}
    }

    OnBegin<override>()<suspends>:void =
        GetPlayspace().PlayerRemovedEvent().Subscribe(OnPlayerLeft)

    OnPlayerLeft(Player:player):void =
        ResetPlayerCombos(Player)

    ResetPlayerCombos<public>(Player:player):void =
        if (set ActiveCombos[Player] = array{}) {}

    HasDisciplinePrefix(SpellIDs:[]string, Prefix:string)<transacts><decides>:void =
        var Found:logic = false
        for (SpellID : SpellIDs):
            if (FirstChar := SpellID[0], Expected := Prefix[0], FirstChar = Expected):
                set Found = true
        Found?

    HasActiveCombo<public>(Player:player, ID:combo_id)<transacts><decides>:void =
        List := ActiveCombos[Player]
        var Found:logic = false
        for (Item : List):
            if (Item = ID):
                set Found = true
        Found?

    GetCompletingComboName<public>(Player:player, HeldSpellIDs:[]string, CandidateSpellID:string)<transacts>:string =
        Combined := HeldSpellIDs + array{CandidateSpellID}
        for (Def : Combos):
            if (not HasActiveCombo[Player, Def.ID]):
                if (HasDisciplinePrefix[Combined, Def.PrefixA] and HasDisciplinePrefix[Combined, Def.PrefixB]):
                    return Def.Name
        ""

    CheckAndUnlockCombos<public>(Player:player, HeldSpellIDs:[]string):void =
        var Current:[]combo_id = array{}
        if (Existing := ActiveCombos[Player]):
            set Current = Existing
        for (Def : Combos):
            if (not HasActiveCombo[Player, Def.ID]):
                if (HasDisciplinePrefix[HeldSpellIDs, Def.PrefixA] and HasDisciplinePrefix[HeldSpellIDs, Def.PrefixB]):
                    set Current += array{Def.ID}
                    if (set ActiveCombos[Player] = Current) {}
                    ComboHUD.Show(Player, ComboText.ComboUnlocked(Def.Name, Def.Summary), ?DisplayTime := 5.0)
                    ComboAudio.Play()
                    TriggerComboVFX(Def.ID)

    GetActiveComboSummary<public>(Player:player)<transacts>:string =
        var Summary:string = ""
        for (Def : Combos):
            if (HasActiveCombo[Player, Def.ID]):
                if (Summary = ""):
                    set Summary = Def.Name
                else:
                    set Summary = "{Summary}, {Def.Name}"
        if (Summary = ""):
            return "No active combos"
        Summary

    TriggerComboVFX<public>(ID:combo_id):void =
        var Index:int = 0
        case (ID):
            combo_id.FirestormSpiral => set Index = 0
            combo_id.CursedFlame => set Index = 1
            combo_id.MoltenElixir => set Index = 2
            combo_id.UmbralComet => set Index = 3
            combo_id.AstralWard => set Index = 4
            combo_id.WitheringBrew => set Index = 5
        if (VFX := ComboVFX[Index]):
            VFX.Enable()

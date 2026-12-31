using RogueChess.Engine.Content.Abilities;
using RogueChess.Engine.Content.BoardEffects;
using RogueChess.Engine.Content.Consumables;
using RogueChess.Engine.Content.Relics;
using RogueChess.Engine.Content.Tiles;

namespace RogueChess.Engine.Content;

/// <summary>
/// All ported content, registered under its own id and the prototype's map names. Adding a new piece,
/// ability or tile means writing its class and adding one line here (see docs/CONTENT_GUIDE.md).
/// </summary>
public static class ContentLibrary
{
    public static Catalog CreateCatalog()
    {
        return Catalog.CreateStandard()
            // abilities
            .AddAbility(ExplodingAbility.Instance, "Exploding")
            .AddAbility(ScapegoatAbility.Instance, "Scapegoat")
            .AddAbility(PhantomAbility.Instance, "Phantom")
            .AddAbility(PredatorAbility.Instance, "Predator")
            .AddAbility(FrozenAbility.Instance, "Frozen")
            .AddAbility(UncorkedAbility.Instance, "Uncorked")
            .AddAbility(TrappedAbility.Instance, "Trapped")
            .AddAbility(OnFireAbility.Instance, "OnFire")
            .AddAbility(CasterAbility.FireMage, "FireMage")
            .AddAbility(CasterAbility.FreezeMage, "FreezeMage")
            .AddAbility(CasterAbility.WallPlacement, "WallPlacement")
            .AddAbility(PiercingAbility.Instance, "Piercing")
            .AddAbility(BouncerAbility.Instance, "Bouncer")
            .AddAbility(MarksmanAbility.Instance, "Marksman")
            .AddAbility(RevenantAbility.Instance, "Revenant")
            .AddAbility(CannibalAbility.Instance, "Cannibal")
            .AddAbility(ChronoCaptureAbility.Instance, "ChronoCapture")
            .AddAbility(InfectedAbility.Instance, "Infected")
            .AddAbility(ArmoredAbility.Instance, "Armored")
            // spell generators (power-ups that bank a spell for their side)
            .AddAbility(Spells.PeriodicSpellGenerator.NetThrower, "NetThrower")
            .AddAbility(Spells.PeriodicSpellGenerator.Mason, "Mason")
            .AddAbility(Spells.PeriodicSpellGenerator.Pyromancer, "Pyromancer")
            .AddAbility(Spells.PeriodicSpellGenerator.Cryomancer, "Cryomancer")
            // diseases (contagious statuses)
            .AddAbility(DiseaseAbility.Plague, "Plague")
            .AddAbility(DiseaseAbility.Rot, "Rot")
            .AddAbility(DiseaseAbility.Miasma, "Miasma")
            // tiles
            .AddTile(WallTile.Instance, "WallTile")
            .AddTile(GuardianTile.Instance, "GuardianTile")
            .AddTile(FogTile.Instance, "FogTile")
            .AddTile(FireTile.Instance, "FireTile")
            .AddTile(FreezeTile.Instance, "FreezeTile")
            .AddTile(SlipperyTile.Instance, "SlipperyTile")
            .AddTile(TombTile.Instance, "TombTile")
            .AddTile(CoinTile.Instance, "CoinTile")
            .AddTile(GoalTile.Instance, "GoalTile")
            .AddTile(RedHotTile.Instance, "RedHotTile")
            // relics (built per owner) and consumables, under the prototype's ids
            .AddRelic("time-bank", TimeBankRelic.For, "TimeBankRelic")
            .AddRelic("royal-promotion", RoyalPromotionRelic.For, "RoyalPromotionRelic")
            .AddConsumable(ExtraTurnPotion.Instance, "ExtraTurnPotion")
            .AddConsumable(FortifyPotion.Instance, "FortifyPotion")
            .AddConsumable(PawnInABottle.Instance, "PawnInABottle")
            // board effects (WallsPlacement, WindGust, CheckerboardWipe, TidalWave, Reinforcements, RandomTiles, ForgeHammer) and their conditions
            .AddBoardEffects()
            // handmade rosters (rosters/*.json, embedded); after the pieces and abilities they name
            .AddEmbeddedRosters();
    }
}

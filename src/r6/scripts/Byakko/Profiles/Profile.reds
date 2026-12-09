// Byakko - Iconic profiles
//
// A profile is one iconic melee weapon's stats, ready to be put onto a cyberarm. The player
// picks one per arm in the settings menu.
//
// ---------------------------------------------------------------------------
// These numbers are the fallback, not the source
//
// As of 1.6.0 the mod reads each iconic's real stat modifiers out of the game at equip time.
// Profiles/IconicResolver.reds has the walk. What follows is what it falls back to when that walk
// finds nothing on a weapon, and what it uses when a player switches the setting off.
//
// It is worth knowing how weak the fallback is, because it was the whole mod until 1.6.0:
//
//   - The blade values are transcribed by hand from the CDPR modding documentation's
//     iconic-effects table, a markdown file dated April 2024. Every stat NAME in it was checked
//     against this build. The VALUES never were.
//   - The blunt values are not transcribed at all, because no source has them. The modding table
//     lists blunt tweak ids and nothing else, and the wikis give only the *displayed*
//     percentages, which cannot be transplanted: Byakko and Satori both carry
//     BleedingApplicationRate +10 but display 30% and 17% bleed, because the displayed figure is
//     the rate after the weapon's tier scaling. Transplanting the percentage would make every
//     profile wrong in a way that looks plausible.
//
// So each profile still carries a `fidelity`, and F8 reports whether the stats on your arm were
// read from the game or came from here.
//
// The window and package fields below are a different matter: those are behaviour, and the
// resolver supplies the real thing for them now. They remain as the fallback for the same reason.

public func BYKFidelityTranscribed() -> Int32 = 0
public func BYKFidelityAuthored() -> Int32 = 1

public func BYKFamilyBlade() -> Int32 = 0
public func BYKFamilyBlunt() -> Int32 = 1

// Conditions a profile's extra modifiers can key off. See Combat/Conditions.reds.
public func BYKCondNone() -> Int32 = 0
public func BYKCondCamo() -> Int32 = 1
public func BYKCondSandevistan() -> Int32 = 2

// One stat modifier in a profile.
public class BYKStatMod {
  public let stat: gamedataStatType;
  public let kind: gameStatModifierType;
  public let value: Float;
}

func BYKMod(stat: gamedataStatType, kind: gameStatModifierType, value: Float) -> ref<BYKStatMod> {
  let m = new BYKStatMod();
  m.stat = stat;
  m.kind = kind;
  m.value = value;
  return m;
}

func BYKAdd(stat: gamedataStatType, value: Float) -> ref<BYKStatMod> {
  return BYKMod(stat, gameStatModifierType.Additive, value);
}

func BYKMul(stat: gamedataStatType, value: Float) -> ref<BYKStatMod> {
  return BYKMod(stat, gameStatModifierType.Multiplier, value);
}

public class BYKProfile {
  public let id: Int32;
  public let name: String;        // the weapon, for the diagnostic
  public let source: String;      // its record id
  public let family: Int32;
  public let fidelity: Int32;
  public let mods: array<ref<BYKStatMod>>;
  public let condition: Int32;              // when non-None, condMods apply while it holds
  public let condMods: array<ref<BYKStatMod>>;

  // A profile's own timed windows. Empty mods means this profile has no such window and the
  // global setting decides instead.
  //
  // This is where the speed and combo effects live. Several iconics are *defined* by one: the
  // Byakko's rapid combo on a kill, Sihil's combo after a dash. Leaving those out of profiles
  // made picking a profile feel gutted, and made the global windows incoherent besides, since
  // picking Scalpel still handed you the Byakko's combo.
  public let killWindowSeconds: Float;
  public let killWindowMods: array<ref<BYKStatMod>>;
  public let dashWindowSeconds: Float;
  public let dashWindowMods: array<ref<BYKStatMod>>;

  // Butcher's Cleaver's window, opened by landing a hit on a bleeding enemy rather than by a kill
  // or a dash. See Combat/BleedWindow.reds.
  public let bleedWindowSeconds: Float;
  public let bleedWindowMods: array<ref<BYKStatMod>>;

  // Gameplay logic packages named on the WEAPON record itself, as opposed to the ones the
  // resolver finds on the iconic's fitted mod. Only three melee weapons in the game put one here,
  // so this list stays short and is merged with whatever the resolver finds.
  // See Profiles/IconicResolver.reds and Profiles/PackageSet.reds.
  public let packages: array<String>;

  public let note: String;                  // what is not included, shown by the diagnostic
}

public func BYKProfileHasPackages(p: ref<BYKProfile>) -> Bool {
  return IsDefined(p) && ArraySize(p.packages) > 0;
}

public func BYKProfileHasKillWindow(p: ref<BYKProfile>) -> Bool {
  return IsDefined(p) && ArraySize(p.killWindowMods) > 0;
}

public func BYKProfileHasDashWindow(p: ref<BYKProfile>) -> Bool {
  return IsDefined(p) && ArraySize(p.dashWindowMods) > 0;
}

public func BYKProfileHasBleedWindow(p: ref<BYKProfile>) -> Bool {
  return IsDefined(p) && ArraySize(p.bleedWindowMods) > 0;
}

func BYKNewProfile(id: Int32, name: String, source: String, family: Int32, fidelity: Int32) -> ref<BYKProfile> {
  let p = new BYKProfile();
  p.id = id;
  p.name = name;
  p.source = source;
  p.family = family;
  p.fidelity = fidelity;
  p.condition = BYKCondNone();
  return p;
}

// Build a profile by id, or null for None or anything unrecognised.
//
// A switch rather than a table built at init: this runs when the player changes the setting or
// swaps arms, not on a tick, so the cost is irrelevant and nothing has to be kept alive.
//
// Returning null for an unknown id matters. The id comes from a Mod Settings ini that survives
// mod updates, so a value written by a future version can be read back by an older one. An
// unknown id must mean "no profile", never an out-of-range index.
public func BYKMakeProfile(id: Int32) -> ref<BYKProfile> {
  let p: ref<BYKProfile>;

  // ---- Blades, transcribed ---------------------------------------------

  if id == EnumInt(EBYKProfile.Byakko) {
    p = BYKNewProfile(id, "Byakko", "Items.Preset_Katana_Wakako", BYKFamilyBlade(), BYKFidelityTranscribed());
    ArrayPush(p.mods, BYKAdd(gamedataStatType.Range, 1.0));
    ArrayPush(p.mods, BYKAdd(gamedataStatType.CanMeleeLeap, 1.0));
    ArrayPush(p.mods, BYKAdd(gamedataStatType.CanMeleeLeapInAir, 1.0));
    ArrayPush(p.mods, BYKAdd(gamedataStatType.BleedingApplicationRate, 10.0));
    // The effect the weapon is known for: killing someone grants a short burst of speed with
    // the light-combo pause gone. Reported as about +17.5% for about 10 seconds.
    p.killWindowSeconds = 10.0;
    ArrayPush(p.killWindowMods, BYKMul(gamedataStatType.AttackSpeed, 1.175));
    ArrayPush(p.killWindowMods, BYKAdd(gamedataStatType.CanWeaponInfinitlyCombo, 1.0));
    p.note = "Kills open a combo window, which is the Byakko's signature.";
    return p;
  }
  if id == EnumInt(EBYKProfile.Satori) {
    p = BYKNewProfile(id, "Satori", "Items.Preset_Katana_Saburo", BYKFamilyBlade(), BYKFidelityTranscribed());
    ArrayPush(p.mods, BYKAdd(gamedataStatType.BleedingApplicationRate, 10.0));
    ArrayPush(p.mods, BYKAdd(gamedataStatType.CanMeleeLeap, 1.0));
    ArrayPush(p.mods, BYKMul(gamedataStatType.DamagePerHit, 0.9));
    p.note = "Sheathed quickdraw attack not included; it needs an animation that cyberarms do not have.";
    return p;
  }
  if id == EnumInt(EBYKProfile.JinchuMaru) {
    p = BYKNewProfile(id, "Jinchu-Maru", "Items.Preset_Katana_Takemura", BYKFamilyBlade(), BYKFidelityTranscribed());
    ArrayPush(p.mods, BYKAdd(gamedataStatType.BonusDmgVsRaresAndElites, 10.0));
    p.condition = BYKCondCamo();
    ArrayPush(p.condMods, BYKAdd(gamedataStatType.CritChance, 1.0));
    ArrayPush(p.condMods, BYKAdd(gamedataStatType.CanMeleeLeap, 1.0));
    p.note = "Guaranteed crits and the leap while Optical Camo is active.";
    return p;
  }
  if id == EnumInt(EBYKProfile.Scalpel) {
    p = BYKNewProfile(id, "Scalpel", "Items.Preset_Katana_Surgeon", BYKFamilyBlade(), BYKFidelityTranscribed());
    ArrayPush(p.mods, BYKAdd(gamedataStatType.ElectrocutedApplicationRate, 10.0));
    p.condition = BYKCondSandevistan();
    ArrayPush(p.condMods, BYKAdd(gamedataStatType.CritChance, 0.5));
    ArrayPush(p.condMods, BYKAdd(gamedataStatType.BleedingApplicationRate, 10.0));
    p.note = "Crit chance and bleed while a Sandevistan is running.";
    return p;
  }
  if id == EnumInt(EBYKProfile.Tsumetogi) {
    p = BYKNewProfile(id, "Tsumetogi", "Items.Preset_Katana_Hiromi", BYKFamilyBlade(), BYKFidelityTranscribed());
    ArrayPush(p.mods, BYKAdd(gamedataStatType.ElectricResistance, 10.0));
    ArrayPush(p.mods, BYKAdd(gamedataStatType.ElectrocutedApplicationRate, 5.0));
    ArrayPush(p.mods, BYKMul(gamedataStatType.DamagePerHit, 1.1));
    return p;
  }
  if id == EnumInt(EBYKProfile.CocktailStick) {
    p = BYKNewProfile(id, "Cocktail Stick", "Items.Preset_Katana_Cocktail", BYKFamilyBlade(), BYKFidelityTranscribed());
    ArrayPush(p.mods, BYKMul(gamedataStatType.DamagePerHit, 0.9));
    p.condition = BYKCondCamo();
    ArrayPush(p.condMods, BYKAdd(gamedataStatType.BleedingApplicationRate, 10.0));
    p.note = "Bleed while Optical Camo is active, which is how the original works.";
    return p;
  }
  if id == EnumInt(EBYKProfile.Errata) {
    p = BYKNewProfile(id, "Errata", "Items.Preset_Katana_E3", BYKFamilyBlade(), BYKFidelityTranscribed());
    ArrayPush(p.mods, BYKAdd(gamedataStatType.CanMeleeLeap, 1.0));
    ArrayPush(p.mods, BYKAdd(gamedataStatType.BurningApplicationRate, 10.0));
    ArrayPush(p.mods, BYKMul(gamedataStatType.DamagePerHit, 0.9));
    p.note = "Guaranteed crits against burning enemies not included.";
    return p;
  }
  if id == EnumInt(EBYKProfile.BlackUnicorn) {
    p = BYKNewProfile(id, "Black Unicorn", "Items.Preset_Katana_GoG", BYKFamilyBlade(), BYKFidelityTranscribed());
    ArrayPush(p.mods, BYKAdd(gamedataStatType.CanIgnoreWeaponStaminaPenaties, 1.0));
    p.note = "Attack speed stops sagging as stamina drains. One flag, large change, and the one iconic whose signature really is a raw speed stat.";
    return p;
  }
  if id == EnumInt(EBYKProfile.Gwynbleidd) {
    p = BYKNewProfile(id, "Gwynbleidd", "Items.Preset_Sword_Witcher", BYKFamilyBlade(), BYKFidelityTranscribed());
    ArrayPush(p.mods, BYKAdd(gamedataStatType.BonusDamageAgainstBosses, 10.0));
    ArrayPush(p.packages, "Items.Preset_Sword_Witcher_inline0");
    p.note = "Its kill-streak effect is the real one, transplanted as the weapon's own ability package rather than reimplemented here.";
    return p;
  }
  if id == EnumInt(EBYKProfile.Sihil) {
    p = BYKNewProfile(id, "Sihil", "Items.Preset_Sword_Sihil", BYKFamilyBlade(), BYKFidelityAuthored());
    // Fallback stats only. The resolver reads the real ones, which in 2.51 are
    // BonusDamageAgainstMechanicals +10 and Weight +1.
    ArrayPush(p.mods, BYKAdd(gamedataStatType.BleedingApplicationRate, 8.0));
    ArrayPush(p.mods, BYKAdd(gamedataStatType.CanWeaponIgnoreArmor, 0.25));

    // The dash window is THIS MOD'S effect, and the comment here used to call it "Sihil's actual
    // effect". Reading 2.51's own data shows Sihil's ability is a damage bonus against enemies
    // carrying Boar Carver's leg-crippling effects, with no dash involved anywhere.
    //
    // The window stays, because it is a good feature and players use it, and it stays on this
    // profile so existing installs keep behaving as they did. It is no longer described as
    // Sihil's, because it is not.
    p.dashWindowSeconds = 5.0;
    ArrayPush(p.dashWindowMods, BYKAdd(gamedataStatType.CanWeaponInfinitlyCombo, 1.0));

    // The weapon-record package, kept alongside whatever the resolver finds on the fitted mod.
    ArrayPush(p.packages, "Items.Preset_Sword_Sihil_inline0");
    p.note = "Its real 2.51 ability rewards hitting enemies crippled by the Boar Carver, so it does most for you if you carry one. The dash combo window is this mod's own addition.";
    return p;
  }

  if id == EnumInt(EBYKProfile.BoarCarver) {
    // New in game 2.51, which turned the Boar Carver knife into an iconic with its own effect.
    //
    // A blade by family, same reasoning as Butcher's Cleaver: what transplants is the behaviour,
    // not the weapon class. No hand-written stats at all, because there is no longer any need to
    // guess: the resolver reads Items.BoarCarverWeaponMod directly, and its ability record
    // applies the leg-crippling effects that 2.51 also built Sihil's new bonus around.
    p = BYKNewProfile(id, "Boar Carver", "Items.Preset_Knife_Boar_Carver", BYKFamilyBlade(), BYKFidelityTranscribed());
    p.note = "Cripples legs, which is its own ability read straight from the game. Pairs with Sihil, whose 2.51 bonus triggers on crippled enemies.";
    return p;
  }

  if id == EnumInt(EBYKProfile.ButchersCleaver) {
    // A blade by family even though the original is a knife, because what is being
    // transplanted is its behaviour, not its weapon class. Authored: the modding table has no
    // stat rows for any knife.
    p = BYKNewProfile(id, "Butcher's Cleaver", "Items.Preset_Butchers_Knife_Iconic", BYKFamilyBlade(), BYKFidelityAuthored());
    ArrayPush(p.mods, BYKAdd(gamedataStatType.CanWeaponIgnoreArmor, 0.25));
    ArrayPush(p.mods, BYKAdd(gamedataStatType.BleedingApplicationRate, 14.0));
    // The original attacks faster and uses less stamina while the enemy is bleeding, and that is
    // now the actual trigger. Earlier releases substituted a kill window and said so here,
    // because "is the target bleeding" was not state this mod tracked. It is: the hit hook
    // already has the victim resolved, so the question is asked at the one moment it means
    // something. See Combat/BleedWindow.reds.
    p.bleedWindowSeconds = 6.0;
    ArrayPush(p.bleedWindowMods, BYKMul(gamedataStatType.AttackSpeed, 1.15));
    // Both arms' stamina stats, because these two are arm-specific and a profile does not know
    // which arm it is going onto. The one that does not apply is a no-op on that arm, which costs
    // a single inert modifier and avoids plumbing the arm kind down into the profile registry.
    //
    // Worth stating because it was wrong: only the Mantis stat was here, so the Cleaver's stamina
    // relief silently did nothing on Gorilla Arms (L32). A stat named for one arm does not quietly
    // cover the other, the same lesson as S6 in a smaller place.
    ArrayPush(p.bleedWindowMods, BYKAdd(gamedataStatType.MantisBladesStaminaCostReduction, 0.25));
    ArrayPush(p.bleedWindowMods, BYKAdd(gamedataStatType.StrongArmsStaminaCostReduction, 0.25));
    p.note = "Speeds up while the enemy you are hitting is bleeding, which is the original's own condition. Its own bleed rate is what gets them there.";
    return p;
  }

  // ---- Blunt, authored -------------------------------------------------
  //
  // Rates below are chosen against the one calibration point available: Byakko's
  // BleedingApplicationRate of 10 displays as +30% bleed chance at Tier 5. They are not the
  // game's values.

  if id == EnumInt(EBYKProfile.GoldPlatedBat) {
    p = BYKNewProfile(id, "Gold-Plated Baseball Bat", "Items.Preset_Baseball_Bat_Denny", BYKFamilyBlunt(), BYKFidelityAuthored());
    ArrayPush(p.mods, BYKAdd(gamedataStatType.CanWeaponIgnoreArmor, 0.25));
    ArrayPush(p.mods, BYKAdd(gamedataStatType.BleedingApplicationRate, 12.0));
    ArrayPush(p.mods, BYKAdd(gamedataStatType.StunApplicationRate, 10.0));
    return p;
  }
  if id == EnumInt(EBYKProfile.SasquatchHammer) {
    p = BYKNewProfile(id, "Sasquatch's Hammer", "Items.w_melee_boss_hammer", BYKFamilyBlunt(), BYKFidelityAuthored());
    ArrayPush(p.mods, BYKAdd(gamedataStatType.CanWeaponIgnoreArmor, 0.75));
    ArrayPush(p.mods, BYKAdd(gamedataStatType.StunApplicationRate, 8.0));
    // The hammer has its own holding package. It is the heavy, slow, stamina-hungry profile the
    // weapon is known for, so transplanting it is the point rather than a side effect.
    ArrayPush(p.packages, "GLP.HoldingSasquatchHammer");
    p.note = "Carries its own holding package, which can be transplanted: heavy, slow, stamina-hungry.";
    return p;
  }
  if id == EnumInt(EBYKProfile.TinkerBell) {
    p = BYKNewProfile(id, "Tinker Bell", "Items.sq021_peter_pan_baton", BYKFamilyBlunt(), BYKFidelityAuthored());
    ArrayPush(p.mods, BYKAdd(gamedataStatType.CanWeaponIgnoreArmor, 0.5));
    ArrayPush(p.mods, BYKAdd(gamedataStatType.StunApplicationRate, 8.0));
    ArrayPush(p.mods, BYKAdd(gamedataStatType.ElectrocutedApplicationRate, 12.0));
    return p;
  }
  if id == EnumInt(EBYKProfile.CaretakersSpade) {
    p = BYKNewProfile(id, "Caretaker's Spade", "Items.Preset_Shovel_Caretaker", BYKFamilyBlunt(), BYKFidelityAuthored());
    ArrayPush(p.mods, BYKAdd(gamedataStatType.CanWeaponIgnoreArmor, 0.25));
    ArrayPush(p.mods, BYKAdd(gamedataStatType.StunApplicationRate, 10.0));
    p.note = "Health return on kills not included.";
    return p;
  }
  if id == EnumInt(EBYKProfile.Cottonmouth) {
    p = BYKNewProfile(id, "Cottonmouth", "Items.Preset_Cane_Fingers", BYKFamilyBlunt(), BYKFidelityAuthored());
    ArrayPush(p.mods, BYKAdd(gamedataStatType.CanWeaponIgnoreArmor, 0.25));
    ArrayPush(p.mods, BYKAdd(gamedataStatType.StunApplicationRate, 6.0));
    ArrayPush(p.mods, BYKAdd(gamedataStatType.ElectrocutedApplicationRate, 8.0));
    ArrayPush(p.mods, BYKAdd(gamedataStatType.PoisonedApplicationRate, 8.0));
    return p;
  }
  if id == EnumInt(EBYKProfile.MurphysLaw) {
    p = BYKNewProfile(id, "Murphy's Law", "Items.Preset_Baton_Murphy", BYKFamilyBlunt(), BYKFidelityAuthored());
    ArrayPush(p.mods, BYKAdd(gamedataStatType.CanWeaponIgnoreArmor, 0.5));
    ArrayPush(p.mods, BYKAdd(gamedataStatType.BleedingApplicationRate, 6.0));
    ArrayPush(p.mods, BYKAdd(gamedataStatType.StunApplicationRate, 6.0));
    ArrayPush(p.mods, BYKAdd(gamedataStatType.ElectrocutedApplicationRate, 6.0));
    return p;
  }

  return null;
}

// Highest profile id the registry knows. Used by the ripper to walk them all.
public func BYKLastProfileId() -> Int32 = 18

public func BYKProfileFidelityName(fidelity: Int32) -> String {
  if fidelity == BYKFidelityTranscribed() {
    return "from the game's own data";
  }
  return "approximated, not the game's values";
}

public func BYKProfileConditionName(condition: Int32) -> String {
  if condition == BYKCondCamo() {
    return "Optical Camo";
  }
  if condition == BYKCondSandevistan() {
    return "Sandevistan";
  }
  return "none";
}

// Is this condition true right now?
public func BYKConditionHolds(game: GameInstance, condition: Int32) -> Bool {
  if condition == BYKCondCamo() {
    return BYKCamoActive(game);
  }
  if condition == BYKCondSandevistan() {
    return BYKSandevistanActive(game);
  }
  return false;
}

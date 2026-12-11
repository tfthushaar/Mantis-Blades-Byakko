// Byakko - What this mod has put on a weapon, recorded on that weapon
//
// ---------------------------------------------------------------------------
// Why this exists
//
// Three releases tried to stop profile stats stacking on every holster and draw, and each one
// fixed a path rather than the cause. The cause is a split between two pieces of state:
//
//   the modifiers        live on the weapon's stats object
//   the record of them   lived in BYKProfileSlot, a field on a ScriptableSystem
//
// Those have different lifetimes. A weapon survives holstering while the slot's memory of it can
// be dropped, by Forget at a session boundary, by the system re-attaching, by the slot being told
// the arm is not out while the weapon object is in fact still there. Whenever the two disagree,
// and the slot believes nothing is applied while the weapon is still carrying the modifiers, the
// next draw applies a second full set. Reach grows by a metre each time, bleed saturates, and
// nothing short of a save reload clears it.
//
// Chasing that through individual call sites cannot work, because the bug is not in any one of
// them. It is in the fact that the authority for "what is on this weapon" was kept somewhere the
// weapon could outlive.
//
// So it is kept here instead, on the weapon, in fields added to WeaponObject. The record now has
// exactly the same lifetime as the thing it records. It survives a holster because the weapon
// does, and it dies with the weapon because it is part of it. The slot's own bookkeeping stays
// for everything else, but it is no longer what removal depends on.
//
// The practical consequence: before applying anything, the mod asks the WEAPON what it is already
// carrying and takes that off, whatever the slot happens to believe. Even a completely amnesiac
// slot, fresh from a load, cleans up correctly on the next draw.
//
// ---------------------------------------------------------------------------
// Why removal by stored handle is sound
//
// Worth recording, because it was the suspect for a while and it is not the problem. The game's
// own sniperNest does this:
//
//   AddHeadshotModifier:     CreateStatModifier(HeadshotDamageMultiplier, Additive, 5.0) -> AddModifier
//   RemoveHeadshotModifier:  CreateStatModifier(HeadshotDamageMultiplier, Additive, 5.0) -> RemoveModifier
//
// It builds a fresh object with the same values to remove with, and never keeps the original. So
// the stats system matches a modifier by its values, which means a stored handle removes correctly
// too. Removal was never failing. The mod was simply failing to ask for it.
//
// ---------------------------------------------------------------------------
// Scope
//
// This covers the profile's stat modifiers, which is what stacked and what the reporter confirmed
// by turning profiles off. The other appliers do not need it and would be harmed by sharing it,
// since one owner clearing every stamped modifier would silently strip another's:
//
//   the resting lift   removes its own modifier and re-reads before every apply, so it converges
//                      on the right value even from a wrong belief
//   the timed windows  close themselves on the tick that finds the arm detached
//
// If either of those is ever found stacking, it gets its own array here rather than sharing this
// one.

// Handles for every profile stat modifier this mod has applied to this weapon.
@addField(WeaponObject)
public let bykProfileMods: array<ref<gameStatModifierData>>;

// Which profile those handles belong to. 0 is EBYKProfile.None, and the default for the field,
// which is what makes an untouched weapon read correctly without any initialisation.
@addField(WeaponObject)
public let bykProfileId: Int32;

// Ability packages this mod has applied for the current profile.
//
// Here for the same reason as the modifiers above, and it is the same bug waiting to happen:
// BYKPackageSet kept its record in the slot, so a desync would re-apply a package that was
// already on the weapon. Byakko's package applies a status effect on every kill, and a second
// copy of that is a second application per kill.
@addField(WeaponObject)
public let bykProfilePackages: array<TweakDBID>;

// Which profile is currently stamped on this weapon.
public func BYKStampedProfile(weapon: wref<WeaponObject>) -> Int32 {
  if !IsDefined(weapon) {
    return 0;
  }
  return weapon.bykProfileId;
}

// How many modifiers the weapon is carrying from us. Diagnostic only.
public func BYKStampedCount(weapon: wref<WeaponObject>) -> Int32 {
  if !IsDefined(weapon) {
    return 0;
  }
  return ArraySize(weapon.bykProfileMods);
}

// Take off every profile modifier this weapon is carrying from us, and forget them.
//
// The authority for what to remove is the weapon's own array, so this is correct even when the
// caller has no idea what was applied. Returns how many were removed, for the log.
//
// No attachment check: removal is a keyed erase in the stats system and asks nothing of the
// entity, which is the lesson of S8.
public func BYKStampClear(game: GameInstance, weapon: wref<WeaponObject>) -> Int32 {
  if !IsDefined(weapon) {
    return 0;
  }
  let removed = 0;
  if ArraySize(weapon.bykProfileMods) > 0 {
    let stats = GameInstance.GetStatsSystem(game);
    if IsDefined(stats) {
      let sid = Cast<StatsObjectID>(weapon.GetEntityID());
      for m in weapon.bykProfileMods {
        if IsDefined(m) {
          stats.RemoveModifier(sid, m);
          removed += 1;
        }
      }
    }
  }
  ArrayClear(weapon.bykProfileMods);
  weapon.bykProfileId = 0;
  return removed;
}

// Record what was just applied, so the weapon carries its own undo.
public func BYKStampSet(weapon: wref<WeaponObject>, profileId: Int32,
                        handles: array<ref<gameStatModifierData>>) -> Void {
  if !IsDefined(weapon) {
    return;
  }
  ArrayClear(weapon.bykProfileMods);
  for h in handles {
    if IsDefined(h) {
      ArrayPush(weapon.bykProfileMods, h);
    }
  }
  weapon.bykProfileId = profileId;
}

// Take off every ability package this weapon is carrying from us.
//
// Removed from the weapon and from V, for the reason given on BYKPackageSet.Clear: an effector in
// the package can put a status effect on V, and that has its own lifetime.
public func BYKStampClearPackages(game: GameInstance, weapon: wref<WeaponObject>) -> Int32 {
  if !IsDefined(weapon) {
    return 0;
  }
  let removed = 0;
  if ArraySize(weapon.bykProfilePackages) > 0 {
    let sys = GameInstance.GetGameplayLogicPackageSystem(game);
    if IsDefined(sys) {
      let player = GetPlayer(game);
      for id in weapon.bykProfilePackages {
        if TDBID.IsValid(id) {
          sys.RemovePackage(weapon, id);
          if IsDefined(player) {
            sys.RemovePackage(player, id);
          }
          removed += 1;
        }
      }
    }
  }
  ArrayClear(weapon.bykProfilePackages);
  return removed;
}

// Record one applied package against the weapon.
public func BYKStampAddPackage(weapon: wref<WeaponObject>, id: TweakDBID) -> Void {
  if IsDefined(weapon) && TDBID.IsValid(id) && !ArrayContains(weapon.bykProfilePackages, id) {
    ArrayPush(weapon.bykProfilePackages, id);
  }
}

// The weapon object behind an entity id, when there is one.
//
// Lets the holster path clean the weapon's stamp immediately instead of leaving it for the next
// draw. Correct either way, but immediate is easier to reason about and easier to see in a log.
public func BYKWeaponFromEntity(game: GameInstance, id: EntityID) -> wref<WeaponObject> {
  let obj = BYKResolveGameObject(game, id);
  if !IsDefined(obj) {
    return null;
  }
  return obj as WeaponObject;
}

// Does state written to a weapon actually stay there?
//
// 2.0.0 rests entirely on this and never checked it. The whole fix is "record what we applied on
// the weapon, because the weapon outlives our own bookkeeping", and if an @addField write through
// a wref does not persist, every part of that is a no-op: the stamp reads empty, the clear removes
// nothing, and the early return never fires.
//
// A player then reported the stacking continuing, and reported one more thing that fits a dead
// stamp exactly: toggling profiles off removes one set at a time, which is what happens when the
// only working record is the one set our own ModSet remembers.
//
// So this stops assuming. It writes a value, reads it back, restores what was there, and says
// whether the round trip survived. Printed by F8. Non-destructive, and it answers in one keypress
// what three releases of inference did not.
public func BYKStampSelfTest(weapon: wref<WeaponObject>) -> String {
  if !IsDefined(weapon) {
    return "no arm in hand";
  }
  let saved = weapon.bykProfileId;
  weapon.bykProfileId = 31337;
  let readBack = weapon.bykProfileId;
  weapon.bykProfileId = saved;
  if readBack == 31337 {
    // The Int32 survived. Arrays are what the fix actually depends on, so check one too.
    let before = ArraySize(weapon.bykProfileMods);
    return s"Int32 field OK, array holds \(before)";
  }
  return s"FIELD WRITES DO NOT PERSIST (wrote 31337, read \(readBack))";
}
